//
//  StatusCatalog.swift
//  AutomationDetect
//
//  Created by Rydin Jacquetta on 2027/1/1.
//

import Foundation

/// Minimal descriptor required to build an `AutomationItem`.
/// Keeps the catalog focused on registered checks while detection logic lives in `StatusCore.swift`.
struct StatusItemDefinition {
  let label: String
  let titleKey: String
  let detailKey: String
  let category: DetectionCategory
  let signalRisk: SignalRiskTier
  let detector: () -> Bool

  /// Executes the probe closure on each refresh so the UI always displays live state.
  func resolve() -> AutomationItem {
    AutomationItem(
      label: label,
      titleKey: titleKey,
      detailKey: detailKey,
      category: category,
      signalRisk: signalRisk,
      detected: detector()
    )
  }
}

/// Central catalog of publicly displayed automation and environment status items.
/// Ordering and visibility changes can be made here without modifying detection implementations.
enum StatusCatalog {
  /// Standard display order shared with snapshot sanitization and replay.
  static let supportedLabels: [String] = [
    "AutomationEnabled",
    "AXSAutomationEnabled",
    "AXUserTestingSnapshot",
    "InjectedLibraries",
    "TestSession",
    "Debugger",
    "ScreenCapture",
    "ExternalDisplay",
    "TakeScreenshot",
    "KeyBoard",
    "Mouse",
    "GuidedAccess",
  ]

  /// Declares display metadata alongside each probe function so views and sanitizers share one source of truth.
  static let definitions: [StatusItemDefinition] = [
    StatusItemDefinition(
      label: "AutomationEnabled",
      titleKey: "item.title.xam_automation_mode",
      detailKey: "item.detail.xam_automation_mode",
      category: .automation,
      signalRisk: .critical,
      detector: xamAutomationModeEnabled
    ),
    StatusItemDefinition(
      label: "AXSAutomationEnabled",
      titleKey: "item.title.axs_automation_enabled",
      detailKey: "item.detail.axs_automation_enabled",
      category: .automation,
      signalRisk: .critical,
      detector: axsAutomationEnabled
    ),
    StatusItemDefinition(
      label: "AXUserTestingSnapshot",
      titleKey: "item.title.ax_user_testing",
      detailKey: "item.detail.ax_user_testing",
      category: .automation,
      signalRisk: .critical,
      detector: axUserTestingSnapshotDetected
    ),
    StatusItemDefinition(
      label: "InjectedLibraries",
      titleKey: "item.title.injected_libraries",
      detailKey: "item.detail.injected_libraries",
      category: .integrity,
      signalRisk: .critical,
      detector: injectedLibraryEnvironmentDetected
    ),
    StatusItemDefinition(
      label: "TestSession",
      titleKey: "item.title.test_session",
      detailKey: "item.detail.test_session",
      category: .automation,
      signalRisk: .high,
      detector: testSessionDetected
    ),
    StatusItemDefinition(
      label: "Debugger",
      titleKey: "item.title.debugger",
      detailKey: "item.detail.debugger",
      category: .automation,
      signalRisk: .high,
      detector: debuggerAttached
    ),
    StatusItemDefinition(
      label: "ScreenCapture",
      titleKey: "item.title.screen_capture",
      detailKey: "item.detail.screen_capture_state",
      category: .capture,
      signalRisk: .high,
      detector: screenCaptureDetected
    ),
    StatusItemDefinition(
      label: "ExternalDisplay",
      titleKey: "item.title.external_display",
      detailKey: "item.detail.external_display",
      category: .capture,
      signalRisk: .medium,
      detector: externalDisplayConnected
    ),
    StatusItemDefinition(
      label: "TakeScreenshot",
      titleKey: "item.title.recent_screenshot",
      detailKey: "item.detail.screenshot_event",
      category: .capture,
      signalRisk: .low,
      detector: screenshotDetected
    ),
    StatusItemDefinition(
      label: "KeyBoard",
      titleKey: "item.title.external_keyboard",
      detailKey: "item.detail.keyboard_connection_state",
      category: .accessory,
      signalRisk: .low,
      detector: keyboardConnected
    ),
    StatusItemDefinition(
      label: "Mouse",
      titleKey: "item.title.pointer_device",
      detailKey: "item.detail.mouse_connection_state",
      category: .accessory,
      signalRisk: .low,
      detector: mouseConnected
    ),
    StatusItemDefinition(
      label: "GuidedAccess",
      titleKey: "item.title.guided_access",
      detailKey: "item.detail.guided_access",
      category: .accessory,
      signalRisk: .low,
      detector: guidedAccessEnabled
    ),
  ]

  static let supportedLabelSet = Set(supportedLabels)

  /// Builds all status items from the catalog so summary, detail, and sanitization logic stay consistent.
  static func buildItems() -> [AutomationItem] {
    definitions.map { $0.resolve() }
  }
}
