//
//  ContentView.swift
//  AutomationDetect
//
//  Created by Rydin Jacquetta on 2027/1/1.
//

internal import Combine
import SwiftUI
import UIKit

// MARK: - Root View

struct ContentView: View {
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  /// Refreshes every second so the Automation tab reflects live environment changes.
  @State private var items = buildItems()

  private let refreshTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

  /// Adapts spacing for wider layouts on iPad and regular horizontal size classes.
  private var isPadLayout: Bool {
    UIDevice.current.userInterfaceIdiom == .pad || horizontalSizeClass == .regular
  }

  var body: some View {
    TabView {
      StatusToolView(items: items, isPadLayout: isPadLayout)
        .tabItem {
          Label(
            loc("tab.automation", comment: "Automation tab"),
            systemImage: "hand.raised.fill"
          )
        }

      JailbreakDetectionView(isPadLayout: isPadLayout)
        .tabItem {
          Label(
            loc("tab.jailbreak", comment: "Jailbreak detection tab"),
            systemImage: "lock.slash.fill"
          )
        }

      TouchProbeView(isPadLayout: isPadLayout)
        .tabItem {
          Label(
            loc("tab.touch", comment: "Touch tab"),
            systemImage: "hand.tap.fill"
          )
        }
    }
    .tint(ApplePalette.blue)
    // Anti-scraping guard: detects and blocks XCUITest/WDA/AXUIElement hierarchy traversal.
    .background(AXTrap().accessibilityHidden(false))
    .onAppear {
      refreshItems()
    }
    .onReceive(refreshTimer) { _ in
      refreshItems()
    }
    .onReceive(NotificationCenter.default.publisher(for: .axTrapDidTrigger)) { _ in
      refreshItems()
    }
  }

  /// Records an automatic snapshot only when signals change to prevent duplicate history noise.
  private func refreshItems() {
    let latestItems = buildItems()
    items = latestItems
  }
}

#Preview {
  ContentView()
}
