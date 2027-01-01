//
//  StatusCore.swift
//  AutomationDetect
//
//  Created by Rydin Jacquetta on 2027/1/1.
//

import CFNetwork
internal import Combine
import Darwin
import GameController
import Network
import SwiftUI
import UIKit

// MARK: - Private API Helpers

/// `AutomationMode.framework` is resolved dynamically as a private capability probe.
/// Symbols are loaded via `dlopen`/`dlsym` to avoid any link-time dependency.
private let automationModePath =
  "/System/Library/PrivateFrameworks/AutomationMode.framework/AutomationMode"

private typealias AutomationModeBoolFn = @convention(c) () -> Bool
private let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)

func xamAutomationModeEnabled() -> Bool {
  guard let handle = dlopen(automationModePath, RTLD_LAZY) else { return false }
  defer { dlclose(handle) }

  guard let sym = dlsym(handle, "XAMIsAutomationModeEnabled") else { return false }

  return unsafeBitCast(sym, to: AutomationModeBoolFn.self)()
}

func axsAutomationEnabled() -> Bool {
  if let sym = dlsym(rtldDefault, "_AXSAutomationEnabled") {
    return unsafeBitCast(sym, to: AutomationModeBoolFn.self)()
  }

  guard let handle = dlopen("/usr/lib/libAccessibility.dylib", RTLD_LAZY) else { return false }
  defer { dlclose(handle) }

  guard let sym = dlsym(handle, "_AXSAutomationEnabled") else { return false }

  return unsafeBitCast(sym, to: AutomationModeBoolFn.self)()
}

func screenCaptureDetected() -> Bool {
  UIScreen.main.isCaptured
}

/// Screenshot notifications fire once when taken; a short highlight window surfaces the event in the UI.
final class ScreenshotDetector {
  static let shared = ScreenshotDetector()

  private var lastScreenshotTime: Date?
  private var screenshotObserver: NSObjectProtocol?
  private let highlightDuration: TimeInterval = 1.5

  private init() {
    screenshotObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.userDidTakeScreenshotNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.lastScreenshotTime = Date()
    }
  }

  func screenshotJustTaken() -> Bool {
    guard let lastScreenshotTime else { return false }
    return Date().timeIntervalSince(lastScreenshotTime) <= highlightDuration
  }
}

func screenshotDetected() -> Bool {
  ScreenshotDetector.shared.screenshotJustTaken()
}

func keyboardConnected() -> Bool {
  if #available(iOS 14.0, *) {
    return GCKeyboard.coalesced != nil
  }
  return false
}

func mouseConnected() -> Bool {
  if #available(iOS 14.0, *) {
    return GCMouse.current != nil
  }
  return false
}

/// Uses `GCController.controllers()` to detect connected game controllers.
/// Not inherently risky, but indicates an additional external input source.
func gameControllerConnected() -> Bool {
  !GCController.controllers().isEmpty
}

/// Checks `UIScreen.screens` for connected secondary or mirrored displays.
func externalDisplayConnected() -> Bool {
  UIScreen.screens.count > 1
}

/// Public API check for Guided Access, indicating a locked single-app interaction environment.
func guidedAccessEnabled() -> Bool {
  UIAccessibility.isGuidedAccessEnabled
}

/// Reports whether AXTrap hooks observed recent UI testing or AXUIElement tree traversal.
func axUserTestingSnapshotDetected() -> Bool {
  AXTrapConfig.isRecentlyTriggered()
}

/// Uses `sysctl` (`P_TRACED`) to check whether a debugger is currently attached to this process.
func debuggerAttached() -> Bool {
  var info = kinfo_proc()
  var size = MemoryLayout<kinfo_proc>.stride
  var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]

  let result = sysctl(&name, u_int(name.count), &info, &size, nil, 0)
  guard result == 0 else { return false }
  return (info.kp_proc.p_flag & P_TRACED) != 0
}

/// Inspects public `ProcessInfo` environment variables and launch arguments for active XCTest / UI Testing sessions.
func testSessionDetected() -> Bool {
  let environment = ProcessInfo.processInfo.environment
  let arguments = ProcessInfo.processInfo.arguments

  let suspiciousEnvironmentKeys = [
    "XCTestConfigurationFilePath",
    "XCTestSessionIdentifier",
    "XCInjectBundle",
    "XCInjectBundleInto",
  ]

  if suspiciousEnvironmentKeys.contains(where: { environment[$0] != nil }) {
    return true
  }

  let suspiciousArgumentFragments = [
    "xctest",
    "uitesting",
    "ui-testing",
  ]

  return arguments.contains { argument in
    let lowercasedArgument = argument.lowercased()
    return suspiciousArgumentFragments.contains { lowercasedArgument.contains($0) }
  }
}

/// Probes multiple common jailbreak filesystem paths to detect potential system integrity modifications.
func jailbreakSuspiciousPathsDetected() -> Bool {
  let suspiciousPaths = [
    "/Applications/Cydia.app",
    "/Applications/Sileo.app",
    "/Library/MobileSubstrate/MobileSubstrate.dylib",
    "/bin/bash",
    "/usr/sbin/sshd",
    "/etc/apt",
    "/var/jb",
  ]

  return suspiciousPaths.contains { FileManager.default.fileExists(atPath: $0) }
}

/// Attempts a transient write outside the app container (`/private`) to detect relaxed sandbox enforcement.
func jailbreakSandboxEscapeDetected() -> Bool {
  let probePath = "/private/automation_detect_jailbreak_probe.txt"
  let probeContent = "sandbox-check"

  do {
    try probeContent.write(toFile: probePath, atomically: true, encoding: .utf8)
    try? FileManager.default.removeItem(atPath: probePath)
    return true
  } catch {
    return false
  }
}

/// Checks whether `DYLD_INSERT_LIBRARIES` is populated in the current process environment.
func injectedLibraryEnvironmentDetected() -> Bool {
  let environment = ProcessInfo.processInfo.environment
  guard let value = environment["DYLD_INSERT_LIBRARIES"] else { return false }
  return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

/// Reads CFNetwork proxy settings to detect configured HTTP, HTTPS, or SOCKS proxies.
func proxyConfiguredDetected() -> Bool {
  guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any]
  else {
    return false
  }

  let enabledKeys = [
    kCFNetworkProxiesHTTPEnable as String,
    "HTTPSEnable",
    "SOCKSEnable",
  ]

  return enabledKeys.contains { key in
    (settings[key] as? NSNumber)?.boolValue == true
  }
}

/// Inspects CFNetwork `__SCOPED__` interfaces for active VPN virtual adapters (`utun`, `ppp`, `ipsec`, etc.).
func vpnTunnelDetected() -> Bool {
  guard
    let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any],
    let scoped = settings["__SCOPED__"] as? [String: Any]
  else {
    return false
  }

  let suspiciousInterfaceFragments = ["tap", "tun", "utun", "ipsec", "ppp"]

  return scoped.keys.contains { key in
    suspiciousInterfaceFragments.contains { key.localizedCaseInsensitiveContains($0) }
  }
}

/// Checks whether iOS Data Protection currently restricts access to protected files.
func protectedDataUnavailableDetected() -> Bool {
  !UIApplication.shared.isProtectedDataAvailable
}

/// Surfaces Low Power Mode as runtime context because it alters background scheduling.
func lowPowerModeEnabledDetected() -> Bool {
  ProcessInfo.processInfo.isLowPowerModeEnabled
}

/// Checks whether system Background App Refresh is restricted or denied.
func backgroundRefreshRestrictedDetected() -> Bool {
  UIApplication.shared.backgroundRefreshStatus != .available
}

/// Reports elevated thermal states (`serious` or `critical`) as runtime environment context.
func highThermalStateDetected() -> Bool {
  let thermalState = ProcessInfo.processInfo.thermalState
  return thermalState == .serious || thermalState == .critical
}

/// Flags when system uptime is under 30 minutes, indicating a recent device reboot.
func recentBootDetected() -> Bool {
  ProcessInfo.processInfo.systemUptime < 30 * 60
}

// MARK: - Localization

/// Centralized localization lookup helper.
func loc(_ key: String, comment: String) -> String {
  NSLocalizedString(key, tableName: "Localizable", bundle: .main, value: key, comment: comment)
}

/// Localized string formatting helper for `%d`, `%@`, and similar placeholders.
func locf(_ key: String, comment: String, _ arguments: CVarArg...) -> String {
  let format = loc(key, comment: comment)
  return String(format: format, locale: Locale.current, arguments: arguments)
}

// MARK: - Models

struct AutomationItem: Identifiable, Codable, Hashable {
  /// Stable internal identifier used for recommendations, history signatures, and persistence.
  let label: String
  /// Localization key for the user-facing display title.
  let titleKey: String
  let detailKey: String
  /// Logical category grouping checks by automation, integrity, capture, or accessories.
  let category: DetectionCategory
  /// Per-signal risk weight separating minor context signals from critical automation indicators.
  let signalRisk: SignalRiskTier
  let detected: Bool

  var id: String { label }

  enum CodingKeys: String, CodingKey {
    case label
    case titleKey
    case detailKey
    case category
    case signalRisk
    case detected
  }

  init(
    label: String,
    titleKey: String,
    detailKey: String,
    category: DetectionCategory,
    signalRisk: SignalRiskTier,
    detected: Bool
  ) {
    self.label = label
    self.titleKey = titleKey
    self.detailKey = detailKey
    self.category = category
    self.signalRisk = signalRisk
    self.detected = detected
  }

  /// Backward compatibility for stored snapshots lacking `category` or `signalRisk` fields.
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    label = try container.decode(String.self, forKey: .label)
    titleKey = try container.decode(String.self, forKey: .titleKey)
    detailKey = try container.decode(String.self, forKey: .detailKey)
    detected = try container.decode(Bool.self, forKey: .detected)
    category =
      try container.decodeIfPresent(DetectionCategory.self, forKey: .category)
      ?? defaultDetectionCategory(for: label)
    signalRisk =
      try container.decodeIfPresent(SignalRiskTier.self, forKey: .signalRisk)
      ?? defaultSignalRisk(for: label)
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(label, forKey: .label)
    try container.encode(titleKey, forKey: .titleKey)
    try container.encode(detailKey, forKey: .detailKey)
    try container.encode(category, forKey: .category)
    try container.encode(signalRisk, forKey: .signalRisk)
    try container.encode(detected, forKey: .detected)
  }
}

/// Groups checks by domain so users can quickly identify where active signals are concentrated.
enum DetectionCategory: String, Codable, CaseIterable, Identifiable {
  case automation
  case integrity
  case network
  case runtime
  case capture
  case accessory

  var id: String { rawValue }

  var titleKey: String {
    switch self {
    case .automation:
      return "category.automation"
    case .integrity:
      return "category.integrity"
    case .network:
      return "category.network"
    case .runtime:
      return "category.runtime"
    case .capture:
      return "category.capture"
    case .accessory:
      return "category.accessory"
    }
  }

  var symbol: String {
    switch self {
    case .automation:
      return "lock.shield.fill"
    case .integrity:
      return "lock.slash.fill"
    case .network:
      return "network.badge.shield.half.filled"
    case .runtime:
      return "speedometer"
    case .capture:
      return "record.circle.fill"
    case .accessory:
      return "keyboard.badge.ellipsis"
    }
  }

  var descriptionKey: String {
    switch self {
    case .automation:
      return "category.description.automation"
    case .integrity:
      return "category.description.integrity"
    case .network:
      return "category.description.network"
    case .runtime:
      return "category.description.runtime"
    case .capture:
      return "category.description.capture"
    case .accessory:
      return "category.description.accessory"
    }
  }
}

/// Fallback risk tier mapping when decoding legacy snapshots.
func defaultSignalRisk(for label: String) -> SignalRiskTier {
  switch label {
  case "AutomationEnabled", "AXSAutomationEnabled", "AXUserTestingSnapshot", "SandboxEscape",
    "InjectedLibraries":
    return .critical
  case "TestSession", "Debugger", "JailbreakFiles", "ScreenCapture":
    return .high
  case "ProxyConfigured", "VPNTunnel", "ProtectedDataUnavailable",
    "HighThermalState", "ExternalDisplay":
    return .medium
  default:
    return .low
  }
}

/// Fallback category mapping when decoding legacy snapshots.
func defaultDetectionCategory(for label: String) -> DetectionCategory {
  switch label {
  case "AutomationEnabled", "AXSAutomationEnabled", "AXUserTestingSnapshot", "TestSession",
    "Debugger":
    return .automation
  case "JailbreakFiles", "SandboxEscape", "InjectedLibraries", "ProtectedDataUnavailable":
    return .integrity
  case "ProxyConfigured", "VPNTunnel":
    return .network
  case "LowPowerMode", "BackgroundRefreshRestricted", "HighThermalState", "RecentBoot":
    return .runtime
  case "ScreenCapture", "ExternalDisplay", "TakeScreenshot":
    return .capture
  default:
    return .accessory
  }
}

/// Individual signal severity tier used for total risk scoring, badges, and breakdowns.
enum SignalRiskTier: String, Codable, CaseIterable {
  case low
  case medium
  case high
  case critical

  /// Weight contributed by an active signal toward the snapshot risk score.
  var weight: Int {
    switch self {
    case .low:
      return 1
    case .medium:
      return 2
    case .high:
      return 4
    case .critical:
      return 6
    }
  }

  var titleKey: String {
    switch self {
    case .low:
      return "risk.signal.low"
    case .medium:
      return "risk.signal.medium"
    case .high:
      return "risk.signal.high"
    case .critical:
      return "risk.signal.critical"
    }
  }
}

/// Aggregate risk level used for status copy, tint colors, and history badges.
enum RiskLevel: String, Codable {
  case safe
  case caution
  case alert
}

/// Captures all detection items at a point in time for audit and history playback.
struct ScanSnapshot: Identifiable, Codable, Hashable {
  let id: UUID
  let timestamp: Date
  let items: [AutomationItem]

  init(id: UUID = UUID(), timestamp: Date = Date(), items: [AutomationItem]) {
    self.id = id
    self.timestamp = timestamp
    self.items = items
  }

  var detectedCount: Int {
    items.filter(\.detected).count
  }

  /// Sum of risk weights across currently active signals.
  var activeRiskScore: Int {
    items.filter(\.detected).reduce(0) { $0 + $1.signalRisk.weight }
  }

  var riskLevel: RiskLevel {
    switch activeRiskScore {
    case 0:
      return .safe
    case 1...6:
      return .caution
    default:
      return .alert
    }
  }

  /// Ordered signature used to detect state changes and prevent duplicate automatic snapshots.
  var signature: String {
    items.map { "\($0.label)=\($0.detected ? 1 : 0)" }.joined(separator: "|")
  }

  var activeLabels: [String] {
    items.filter(\.detected).map(\.label)
  }

  var activeTitleKeys: [String] {
    items.filter(\.detected).map(\.titleKey)
  }
}

/// Per-category rollup used for compact summary views.
struct CategorySummary: Identifiable {
  let category: DetectionCategory
  let totalCount: Int
  let activeCount: Int
  let activeRiskScore: Int
  let highestDetectedRisk: SignalRiskTier?

  var id: DetectionCategory { category }

  var hasActiveSignal: Bool {
    activeCount > 0
  }
}

/// Filters legacy snapshots to active catalog entries and restores canonical display order.
func sanitizeItemsForCurrentExperience(_ items: [AutomationItem]) -> [AutomationItem] {
  let filteredItems = items.filter { StatusCatalog.supportedLabelSet.contains($0.label) }

  return StatusCatalog.supportedLabels.compactMap { label in
    filteredItems.first(where: { $0.label == label })
  }
}

func sanitizeSnapshotForCurrentExperience(_ snapshot: ScanSnapshot) -> ScanSnapshot {
  ScanSnapshot(
    id: snapshot.id, timestamp: snapshot.timestamp,
    items: sanitizeItemsForCurrentExperience(snapshot.items))
}

// MARK: - Builders

/// Builds live status items directly from `StatusCatalog`.
func buildItems() -> [AutomationItem] {
  StatusCatalog.buildItems()
}

/// Aggregates status items into per-category summaries.
func buildCategorySummaries(items: [AutomationItem]) -> [CategorySummary] {
  DetectionCategory.allCases.compactMap { category in
    let categoryItems = items.filter { $0.category == category }
    guard !categoryItems.isEmpty else { return nil }

    let activeItems = categoryItems.filter(\.detected)
    let highestRisk = activeItems.max(by: { $0.signalRisk.weight < $1.signalRisk.weight })?
      .signalRisk

    return CategorySummary(
      category: category,
      totalCount: categoryItems.count,
      activeCount: activeItems.count,
      activeRiskScore: activeItems.reduce(0) { $0 + $1.signalRisk.weight },
      highestDetectedRisk: highestRisk
    )
  }
}

/// Maps each risk tier to localized explanation copy for overview and detail views.
func riskExplanationKeys(for item: AutomationItem) -> (titleKey: String, bodyKey: String) {
  switch item.signalRisk {
  case .low:
    return ("risk.explanation.low.title", "risk.explanation.low.body")
  case .medium:
    return ("risk.explanation.medium.title", "risk.explanation.medium.body")
  case .high:
    return ("risk.explanation.high.title", "risk.explanation.high.body")
  case .critical:
    return ("risk.explanation.critical.title", "risk.explanation.critical.body")
  }
}

/// Maps an item to localized guidance copy shared across summary and detail sheets.
func detailRecommendationKeys(for item: AutomationItem) -> (
  titleKey: String, bodyKey: String
) {
  switch item.label {
  case "AutomationEnabled", "AXSAutomationEnabled", "AXUserTestingSnapshot":
    return ("recommendation.automation.title", "recommendation.automation.body")
  case "TestSession", "Debugger":
    return ("recommendation.development.title", "recommendation.development.body")
  case "InjectedLibraries", "JailbreakFiles", "SandboxEscape":
    return ("recommendation.jailbreak.title", "recommendation.jailbreak.body")
  case "ScreenCapture":
    return ("recommendation.capture.title", "recommendation.capture.body")
  case "ExternalDisplay":
    return ("recommendation.display.title", "recommendation.display.body")
  case "TakeScreenshot":
    return ("recommendation.screenshot.title", "recommendation.screenshot.body")
  case "KeyBoard":
    return ("recommendation.keyboard.title", "recommendation.keyboard.body")
  case "Mouse":
    return ("recommendation.mouse.title", "recommendation.mouse.body")
  case "GuidedAccess":
    return ("recommendation.guided_access.title", "recommendation.guided_access.body")
  case "ProxyConfigured", "VPNTunnel":
    return ("recommendation.network_environment.title", "recommendation.network_environment.body")
  default:
    return ("recommendation.safe.title", "recommendation.safe.body")
  }
}

func formatTimestamp(_ date: Date) -> String {
  let formatter = DateFormatter()
  formatter.dateStyle = .medium
  formatter.timeStyle = .medium
  return formatter.string(from: date)
}
