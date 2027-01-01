//
//  StatusDetailViews.swift
//  AutomationDetect
//
//  Created by Rydin Jacquetta on 2027/1/1.
//

import SwiftUI

private func itemIconStyle(for item: AutomationItem) -> (symbol: String, color: Color) {
  switch item.label {
  case "AutomationEnabled":
    return ("gearshape.2.fill", Color(.systemPurple))
  case "AXSAutomationEnabled":
    return ("figure.wave", Color(.systemIndigo))
  case "AXUserTestingSnapshot":
    return ("magnifyingglass.circle.fill", Color(.systemRed))
  case "InjectedLibraries":
    return ("puzzlepiece.fill", Color(.systemRed))
  case "TestSession":
    return ("hammer.fill", Color(.systemIndigo))
  case "Debugger":
    return ("ladybug.fill", Color(.systemOrange))
  case "ScreenCapture":
    return ("record.circle.fill", Color(.systemPink))
  case "ExternalDisplay":
    return ("display.2", Color(.systemTeal))
  case "TakeScreenshot":
    return ("camera.viewfinder", Color(.systemOrange))
  case "KeyBoard":
    return ("keyboard.fill", Color(.systemBlue))
  case "Mouse":
    return ("computermouse.fill", Color(.systemTeal))
  case "GuidedAccess":
    return ("lock.rectangle.fill", Color(.systemGray))
  default:
    return ("sensor.tag.radiowaves.forward.fill", Color(.systemBlue))
  }
}

/// Settings-style grouped detection item row.
struct AutomationItemRow: View {
  let item: AutomationItem
  let detailText: String
  let flagText: String
  let isPadLayout: Bool
  let onTap: () -> Void

  private var iconStyle: (symbol: String, color: Color) {
    itemIconStyle(for: item)
  }

  var body: some View {
    Button(action: onTap) {
      HStack(alignment: .center, spacing: 12) {
        AppleIconBadge(
          symbol: iconStyle.symbol,
          color: item.detected ? ApplePalette.red : iconStyle.color,
          size: isPadLayout ? 34 : 30
        )

        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 6) {
            Text(loc(item.titleKey, comment: "User-facing title for a detection item."))
              .font((isPadLayout ? Font.body : Font.subheadline).weight(.medium))
              .foregroundStyle(ApplePalette.textPrimary)
              .lineLimit(1)
              .minimumScaleFactor(0.85)

            SignalRiskBadgeView(riskTier: item.signalRisk)
          }

          Text(detailText)
            .font(isPadLayout ? .footnote : .caption)
            .foregroundStyle(ApplePalette.textSecondary)
            .lineLimit(2)
        }

        Spacer(minLength: 6)

        HStack(spacing: 6) {
          Text(flagText)
            .font(.caption.monospacedDigit().weight(.semibold))
            .foregroundStyle(item.detected ? ApplePalette.red : ApplePalette.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
              item.detected ? ApplePalette.red.opacity(0.14) : ApplePalette.fillBackground,
              in: Capsule()
            )

          Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(ApplePalette.textTertiary)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 14)
      .padding(.vertical, 9)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

/// Detail sheet displaying current status, risk explanation, and guidance in grouped cards.
struct DetectionItemDetailView: View {
  let item: AutomationItem

  @Environment(\.dismiss) private var dismiss

  private var recommendationKeys: (titleKey: String, bodyKey: String) {
    detailRecommendationKeys(for: item)
  }

  private var explanationKeys: (titleKey: String, bodyKey: String) {
    riskExplanationKeys(for: item)
  }

  private var iconStyle: (symbol: String, color: Color) {
    itemIconStyle(for: item)
  }

  var body: some View {
    NavigationView {
      ZStack {
        AppBackgroundView(isAlert: item.detected)

        ScrollView(showsIndicators: false) {
          VStack(spacing: 16) {
            GlassCard {
              HStack(alignment: .center, spacing: 14) {
                AppleIconBadge(
                  symbol: iconStyle.symbol,
                  color: item.detected ? ApplePalette.red : iconStyle.color,
                  size: 44
                )

                VStack(alignment: .leading, spacing: 4) {
                  HStack(spacing: 8) {
                    Text(loc(item.titleKey, comment: "Detail page title for detection item."))
                      .font(.headline)
                      .foregroundStyle(ApplePalette.textPrimary)

                    SignalRiskBadgeView(riskTier: item.signalRisk)
                  }

                  Text(loc(item.detailKey, comment: "Detail page explanation text."))
                    .font(.caption)
                    .foregroundStyle(ApplePalette.textSecondary)
                }
              }
            }

            VStack(alignment: .leading, spacing: 8) {
              Text(loc("detail.section.current_state", comment: "Current state section title."))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ApplePalette.textSecondary)
                .padding(.horizontal, 12)

              GlassCard(padding: 0) {
                VStack(spacing: 0) {
                  DetailFactRowView(
                    title: loc("detail.current_status", comment: "Current status title."),
                    value: item.detected
                      ? loc("state.on", comment: "Active state text.")
                      : loc("state.off", comment: "Inactive state text."),
                    accent: item.detected ? ApplePalette.red : ApplePalette.green
                  )
                  Divider().padding(.leading, 14)
                  DetailFactRowView(
                    title: loc("detail.risk_level", comment: "Risk level title."),
                    value: loc(item.signalRisk.titleKey, comment: "Signal risk level value.")
                  )
                  Divider().padding(.leading, 14)
                  DetailFactRowView(
                    title: loc("detail.risk_score", comment: "Risk score title."),
                    value: "\(item.signalRisk.weight)"
                  )
                  Divider().padding(.leading, 14)
                  DetailFactRowView(
                    title: loc("detail.category", comment: "Detail category title."),
                    value: loc(item.category.titleKey, comment: "Detail category value.")
                  )
                }
              }
            }

            VStack(alignment: .leading, spacing: 8) {
              Text(
                loc(
                  "detail.section.risk_explanation",
                  comment: "Risk explanation section title."
                )
              )
              .font(.footnote.weight(.semibold))
              .foregroundStyle(ApplePalette.textSecondary)
              .padding(.horizontal, 12)

              GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                  Text(loc(explanationKeys.titleKey, comment: "Risk explanation title."))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ApplePalette.textPrimary)

                  Text(loc(explanationKeys.bodyKey, comment: "Risk explanation body."))
                    .font(.footnote)
                    .foregroundStyle(ApplePalette.textSecondary)

                  Text(loc(item.category.descriptionKey, comment: "Category explanation body."))
                    .font(.caption)
                    .foregroundStyle(ApplePalette.textTertiary)
                }
              }
            }

            VStack(alignment: .leading, spacing: 8) {
              Text(
                loc(
                  "detail.section.recommendation", comment: "Detail recommendation section title."
                )
              )
              .font(.footnote.weight(.semibold))
              .foregroundStyle(ApplePalette.textSecondary)
              .padding(.horizontal, 12)

              GlassCard {
                VStack(alignment: .leading, spacing: 6) {
                  Text(loc(recommendationKeys.titleKey, comment: "Recommendation title."))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ApplePalette.textPrimary)

                  Text(loc(recommendationKeys.bodyKey, comment: "Recommendation body."))
                    .font(.footnote)
                    .foregroundStyle(ApplePalette.textSecondary)
                }
              }
            }
          }
          .padding(.horizontal, 16)
          .padding(.vertical, 16)
        }
      }
      .navigationBarTitleDisplayMode(.inline)
      .navigationTitle(loc("detail.nav_title", comment: "Detail page navigation title."))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(loc("detail.action.close", comment: "Close detail page action.")) {
            dismiss()
          }
        }
      }
    }
    .navigationViewStyle(.stack)
  }
}

struct DetailFactRowView: View {
  let title: String
  let value: String
  var accent: Color? = nil

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      Text(title)
        .font(.subheadline)
        .foregroundStyle(ApplePalette.textPrimary)

      Spacer(minLength: 0)

      Text(value)
        .font(.subheadline.monospacedDigit())
        .foregroundStyle(accent ?? ApplePalette.textSecondary)
        .multilineTextAlignment(.trailing)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 14)
    .padding(.vertical, 11)
  }
}
