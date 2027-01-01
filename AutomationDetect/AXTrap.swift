//
//  AXTrap.swift
//  AutomationDetect
//
//

import SwiftUI
import UIKit

extension Notification.Name {
  static let axTrapDidTrigger = Notification.Name("com.automationdetect.AutomationDetect.axTrapDidTrigger")
}

enum AXTrapConfig {
  /// Master guard toggle. When disabled, scrapes are still recorded without blocking the main thread.
  static var enabled = true
  /// Seconds to stall the main thread when a snapshot trap fires; should exceed WDA/XCUITest snapshot timeouts.
  static var hangSeconds: Double = 30

  private static let lock = NSLock()
  private static var _triggerCount = 0
  private static var _lastTriggeredAt: Date?
  private static var _isBlocking = false
  private static var _cooldownUntil: Date?
  private static var _axContainerWindowStart: Date?
  private static var _axContainerAccessCount = 0

  static var triggerCount: Int {
    lock.lock()
    defer { lock.unlock() }
    return _triggerCount
  }

  static func recordTrigger() {
    lock.lock()
    let now = Date()
    if let last = _lastTriggeredAt, now.timeIntervalSince(last) < 1.0 {
      _lastTriggeredAt = now
      lock.unlock()
      return
    }
    _triggerCount += 1
    _lastTriggeredAt = now
    lock.unlock()
  }

  static func isRecentlyTriggered(within window: TimeInterval = 60) -> Bool {
    lock.lock()
    let last = _lastTriggeredAt
    lock.unlock()
    guard let last else { return false }
    return Date().timeIntervalSince(last) <= window
  }

  /// Detects high-frequency AXUIElement container traversal when VoiceOver and Switch Control are off.
  static func recordContainerAccessIfBurst() -> Bool {
    guard !UIAccessibility.isVoiceOverRunning, !UIAccessibility.isSwitchControlRunning else {
      return false
    }
    lock.lock()
    let now = Date()
    if let start = _axContainerWindowStart, now.timeIntervalSince(start) <= 1.5 {
      _axContainerAccessCount += 1
    } else {
      _axContainerWindowStart = now
      _axContainerAccessCount = 1
    }
    let burst = _axContainerAccessCount >= 8
    if burst {
      _axContainerAccessCount = 0
      _axContainerWindowStart = nil
    }
    lock.unlock()
    return burst
  }

  static func handleScrapeDetected() {
    lock.lock()
    let now = Date()
    if _isBlocking {
      lock.unlock()
      return
    }
    if let cooldown = _cooldownUntil, now < cooldown {
      lock.unlock()
      return
    }
    lock.unlock()

    recordTrigger()
    guard enabled else {
      DispatchQueue.main.async {
        NotificationCenter.default.post(name: .axTrapDidTrigger, object: nil)
      }
      return
    }

    lock.lock()
    if _isBlocking {
      lock.unlock()
      return
    }
    _isBlocking = true
    lock.unlock()

    let seconds = hangSeconds
    if Thread.isMainThread {
      AXTrap.blockMainThread(seconds: seconds)
    } else {
      DispatchQueue.main.async {
        AXTrap.blockMainThread(seconds: seconds)
      }
      Thread.sleep(forTimeInterval: seconds)
    }

    lock.lock()
    _isBlocking = false
    _cooldownUntil = Date().addingTimeInterval(3.0)
    lock.unlock()

    DispatchQueue.main.async {
      NotificationCenter.default.post(name: .axTrapDidTrigger, object: nil)
    }
  }
}

/// Full-screen, transparent, non-interactive trap view mounted in the view hierarchy
/// covering XCUITest / testmanagerd / WDA / AXUIElement traversal entry points across iOS versions.
final class AXTrapView: UIView {
  override init(frame: CGRect) {
    super.init(frame: frame)
    isAccessibilityElement = false
    isUserInteractionEnabled = false
    backgroundColor = .clear
  }

  @available(*, unavailable)
  required init?(coder _: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  /// Pure AXUIElement scrapers rapidly enumerate container `accessibilityElements` when assistive technologies are off.
  override var accessibilityElements: [Any]? {
    get {
      if AXTrapConfig.recordContainerAccessIfBurst() {
        AXTrapConfig.handleScrapeDetected()
      }
      return super.accessibilityElements
    }
    set { super.accessibilityElements = newValue }
  }

  /// Legacy XCUITest / testmanagerd child enumeration hook.
  @objc(_accessibilityUserTestingChildren)
  func axTrap_userTestingChildren() -> [Any]? {
    AXTrapConfig.handleScrapeDetected()
    return nil
  }

  /// Modern iOS 17+ / 27 XCTest / WDA snapshot selectors querying child counts and attributes first.
  @objc(_accessibilityUserTestingChildrenCount)
  func axTrap_userTestingChildrenCount() -> Int {
    AXTrapConfig.handleScrapeDetected()
    return 0
  }

  @objc(_accessibilityUserTestingChildrenWithRange:)
  func axTrap_userTestingChildrenWithRange(_: NSRange) -> [Any]? {
    AXTrapConfig.handleScrapeDetected()
    return nil
  }

  @objc(_accessibilityUserTestingChildrenInAccessibilitySortedOrder:)
  func axTrap_userTestingChildrenSorted(_: Bool) -> [Any]? {
    AXTrapConfig.handleScrapeDetected()
    return nil
  }

  @objc(_accessibilityUserTestingElementAttributes)
  func axTrap_userTestingElementAttributes() -> Any? {
    AXTrapConfig.handleScrapeDetected()
    return nil
  }

  @objc(_accessibilityUserTestingSnapshot)
  func axTrap_userTestingSnapshot() -> Any? {
    AXTrapConfig.handleScrapeDetected()
    return nil
  }

  @objc(_accessibilityUserTestingSnapshotWithOptions:)
  func axTrap_userTestingSnapshotWithOptions(_: Any?) -> Any? {
    AXTrapConfig.handleScrapeDetected()
    return nil
  }

  @objc(_accessibilityUserTestingSnapshotDescendantsWithAttributes:maxDepth:maxChildren:maxArrayCount:honorsModalViews:)
  func axTrap_userTestingSnapshotDescendants(
    _: Any?,
    maxDepth _: Any?,
    maxChildren _: Any?,
    maxArrayCount _: Any?,
    honorsModalViews _: Bool
  ) -> Any? {
    AXTrapConfig.handleScrapeDetected()
    return nil
  }
}

/// SwiftUI wrapper mounted behind the root view (see `ContentView`).
struct AXTrap: UIViewRepresentable {
  func makeUIView(context _: Context) -> AXTrapView {
    AXTrapView()
  }

  func updateUIView(_: AXTrapView, context _: Context) {}

  /// Busy-waits on the main thread until the deadline to stall scraper snapshots.
  static func blockMainThread(seconds: Double) {
    let deadline = Date(timeIntervalSinceNow: seconds)
    var sink = 0
    while Date() < deadline {
      for i in 0 ..< 20000 {
        sink = sink &+ i
      } // Perform real work so the compiler cannot optimize the busy-wait away
    }
    if sink == Int.min { print(sink) }
  }
}
