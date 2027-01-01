//
//  AutomationDetectApp.swift
//  AutomationDetect
//
//  Created by Rydin Jacquetta on 2027/1/1.
//

import SwiftUI
import UIKit

@main
struct AutomationDetectApp: App {
  init() {
    // Per-frame touch capture: hooks sendEvent and writes Documents/touchprobe.jsonl.
    ADTouchProbe.install()
  }

  var body: some Scene {
    WindowGroup {
      ContentView()
    }
  }
}
