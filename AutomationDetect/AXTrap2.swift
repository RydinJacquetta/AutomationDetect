//
//  AXTrap2.swift
//  AutomationDetect
//

import SwiftUI
import UIKit

enum AXTrapConfig2 {
  /// Master guard toggle.
  static var enabled = true
  /// Virtual row count exposed by the trap table. Opaque automation snapshots instantiate rows sequentially,
  /// exhausting scraper timeouts while normal scrolling and VoiceOver only materialize visible rows lazily.
  static var rowCount = 1_000_000
}

/// Trap table data source declaring a huge row count with transparent placeholder cells.
final class AXTrapDataSource: NSObject, UITableViewDataSource {
  func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int {
    AXTrapConfig2.enabled ? AXTrapConfig2.rowCount : 0
  }

  func tableView(_ tableView: UITableView, cellForRowAt _: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: AXTrapView2.cellID)
      ?? UITableViewCell(style: .default, reuseIdentifier: AXTrapView2.cellID)
    cell.backgroundColor = .clear
    cell.textLabel?.text = "·" // Must be non-empty so XCUITest snapshots cannot elide cell instantiation
    return cell
  }
}

/// Full-screen, transparent, non-interactive `UITableView` mounted as a snapshot exhaustion trap.
/// Automation opaque snapshots iterate and materialize rows one by one; normal use only renders visible rows lazily.
final class AXTrapView2: UIView {
  static let cellID = "axtrap.cell"
  private let table = UITableView()
  private let trapDataSource = AXTrapDataSource()

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isUserInteractionEnabled = false
    table.backgroundColor = .clear
    table.separatorStyle = .none
    table.isUserInteractionEnabled = false
    table.showsVerticalScrollIndicator = false
    table.dataSource = trapDataSource
    table.register(UITableViewCell.self, forCellReuseIdentifier: AXTrapView2.cellID)
    addSubview(table)
  }

  @available(*, unavailable)
  required init?(coder _: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    table.frame = bounds
  }
}

/// SwiftUI wrapper intended to be mounted behind the root view (see `ContentView`).
struct AXTrap2: UIViewRepresentable {
  func makeUIView(context _: Context) -> AXTrapView2 {
    AXTrapView2()
  }

  func updateUIView(_: AXTrapView2, context _: Context) {}
}
