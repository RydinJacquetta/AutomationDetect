//
//  SystemInfoViews.swift
//  AutomationDetect
//
//  Created by Rydin Jacquetta on 2027/1/1.
//

import SwiftUI
// MARK: - Status Page

struct StatusToolView: View {
  let items: [AutomationItem]
  let isPadLayout: Bool

  @State private var selectedItem: AutomationItem?
  @State private var axTrapEnabled = AXTrapConfig.enabled

  private var contentMaxWidth: CGFloat {
    isPadLayout ? 1080 : 680
  }

  private var snapshot: ScanSnapshot {
    ScanSnapshot(items: items)
  }

  private var riskLevel: RiskLevel {
    snapshot.riskLevel
  }

  private var detectedCount: Int {
    snapshot.detectedCount
  }

  private var sortedItems: [AutomationItem] {
    items.sorted {
      if $0.detected != $1.detected {
        return $0.detected && !$1.detected
      }
      if $0.signalRisk.weight != $1.signalRisk.weight {
        return $0.signalRisk.weight > $1.signalRisk.weight
      }
      return loc($0.titleKey, comment: "Status item title sorting.")
        < loc($1.titleKey, comment: "Status item title sorting.")
    }
  }

  private var summaryAccent: Color {
    switch riskLevel {
    case .safe:
      return ApplePalette.green
    case .caution:
      return ApplePalette.orange
    case .alert:
      return ApplePalette.red
    }
  }

  var body: some View {
    NavigationView {
      GeometryReader { proxy in
        let horizontalPadding: CGFloat = isPadLayout ? 24 : 16
        let availableContentWidth = max(0, proxy.size.width - horizontalPadding * 2)

        ZStack {
          AppBackgroundView(isAlert: riskLevel == .alert)

          ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
              summaryCard
              axTrapCard

              VStack(alignment: .leading, spacing: 6) {
                Text(loc("section.detection_items", comment: "Detection items section"))
                  .font(.footnote.weight(.semibold))
                  .foregroundStyle(ApplePalette.textSecondary)
                  .padding(.horizontal, 12)

                GlassCard(padding: 0) {
                  VStack(spacing: 0) {
                    ForEach(Array(sortedItems.enumerated()), id: \.element.id) { index, item in
                      AutomationItemRow(
                        item: item,
                        detailText: loc(
                          item.detailKey,
                          comment: "Localized detail text for a status item."
                        ),
                        flagText: item.detected
                          ? loc("state.on", comment: "Active state text.")
                          : loc("state.off", comment: "Inactive state text."),
                        isPadLayout: isPadLayout,
                        onTap: {
                          selectedItem = item
                        }
                      )

                      if index < sortedItems.count - 1 {
                        Divider()
                          .padding(.leading, 56)
                      }
                    }
                  }
                }

                Text(
                  detectedCount > 0
                    ? loc("status.summary.alert", comment: "Alert footer summary")
                    : loc("status.summary.safe", comment: "Safe footer summary")
                )
                .font(.caption)
                .foregroundStyle(ApplePalette.textSecondary)
                .padding(.horizontal, 12)
                .padding(.top, 2)
              }
            }
            .frame(maxWidth: min(contentMaxWidth, availableContentWidth))
            .padding(.horizontal, horizontalPadding)
            .padding(.top, isPadLayout ? 16 : 10)
            .padding(.bottom, 20)
          }
        }
      }
      .navigationBarTitleDisplayMode(.inline)
      .navigationTitle(loc("status.title", comment: "Status navigation title."))
    }
    .navigationViewStyle(.stack)
    .sheet(item: $selectedItem) { item in
      DetectionItemDetailView(item: item)
    }
  }

  private var axTrapCard: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(loc("axtrap.section", comment: "AXTrap section title"))
          .font(.footnote.weight(.semibold))
          .foregroundStyle(ApplePalette.textSecondary)

        Spacer()

        if AXTrapConfig.triggerCount > 0 {
          Text(locf("axtrap.captured", comment: "Captured count", AXTrapConfig.triggerCount))
            .font(.caption2.monospacedDigit().weight(.semibold))
            .foregroundStyle(ApplePalette.red)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(ApplePalette.red.opacity(0.13), in: Capsule())
        }
      }
      .padding(.horizontal, 12)

      GlassCard(padding: 12) {
        HStack(alignment: .center, spacing: 12) {
          AppleIconBadge(
            symbol: "shield.lefthalf.filled",
            color: axTrapEnabled ? Color(.systemPurple) : Color(.systemGray),
            size: isPadLayout ? 34 : 30
          )

          VStack(alignment: .leading, spacing: 3) {
            Text(loc("axtrap.title", comment: "AXTrap title"))
              .font((isPadLayout ? Font.body : Font.subheadline).weight(.medium))
              .foregroundStyle(ApplePalette.textPrimary)
              .lineLimit(1)
              .minimumScaleFactor(0.85)

            Text(
              axTrapEnabled
                ? loc("axtrap.subtitle.on", comment: "AXTrap active subtitle")
                : loc("axtrap.subtitle.off", comment: "AXTrap passive subtitle")
            )
            .font(.caption)
            .foregroundStyle(ApplePalette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
          }

          Spacer(minLength: 4)

          Toggle("", isOn: $axTrapEnabled)
            .labelsHidden()
            .tint(ApplePalette.blue)
            .onChange(of: axTrapEnabled) { newValue in
              AXTrapConfig.enabled = newValue
            }
        }
      }
    }
  }

  private var summaryCard: some View {
    GlassCard {
      HStack(alignment: .center, spacing: 14) {
        Image(systemName: riskLevel == .safe ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
          .font(.system(size: 38, weight: .semibold))
          .symbolRenderingMode(.hierarchical)
          .foregroundStyle(summaryAccent)

        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 8) {
            StatusBadgeView(riskLevel: riskLevel)

            Text(loc("status.refresh_interval", comment: "Refresh interval"))
              .font(.caption2.weight(.medium))
              .foregroundStyle(ApplePalette.textSecondary)
              .padding(.horizontal, 8)
              .padding(.vertical, 4)
              .background(ApplePalette.fillBackground, in: Capsule())
          }

          Text(
            detectedCount > 0
              ? loc("status.subtitle.controlled", comment: "Active signals detected subtitle")
              : loc("status.subtitle.safe", comment: "Clean status subtitle")
          )
          .font(.subheadline)
          .foregroundStyle(ApplePalette.textPrimary)
          .fixedSize(horizontal: false, vertical: true)
        }

        Spacer(minLength: 4)

        VStack(alignment: .trailing, spacing: 2) {
          Text("\(detectedCount)/\(sortedItems.count)")
            .font(.title3.monospacedDigit().weight(.bold))
            .foregroundStyle(detectedCount > 0 ? summaryAccent : ApplePalette.textPrimary)

          Text(loc("metric.active_signals", comment: "Active signals label"))
            .font(.caption2)
            .foregroundStyle(ApplePalette.textSecondary)
        }
      }
    }
  }
}
