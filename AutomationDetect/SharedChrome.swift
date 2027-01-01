//
//  SharedChrome.swift
//  AutomationDetect
//
//  Created by Rydin Jacquetta on 2027/1/1.
//

import SwiftUI
import UIKit

// MARK: - Apple Native Palette

enum ApplePalette {
  static let groupedBackground = Color(.systemGroupedBackground)
  static let cardBackground = Color(.secondarySystemGroupedBackground)
  static let fillBackground = Color(.tertiarySystemFill)
  static let separator = Color(.separator).opacity(0.45)
  static let textPrimary = Color.primary
  static let textSecondary = Color.secondary
  static let textTertiary = Color(.tertiaryLabel)
  static let blue = Color.accentColor
  static let green = Color(.systemGreen)
  static let orange = Color(.systemOrange)
  static let red = Color(.systemRed)
}

// MARK: - Shared Views

/// Native grouped list background adapting to system Light and Dark modes.
struct AppBackgroundView: View {
  let isAlert: Bool

  var body: some View {
    ApplePalette.groupedBackground
      .ignoresSafeArea()
  }
}

/// Native grouped card container (InsetGrouped style).
struct GlassCard<Content: View>: View {
  var borderColor: Color = .clear
  var padding: CGFloat = 16
  @ViewBuilder let content: Content

  var body: some View {
    content
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(padding)
      .background(
        ApplePalette.cardBackground,
        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
      )
      .overlay {
        if borderColor != .clear {
          RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(borderColor, lineWidth: 1)
        }
      }
  }
}

/// Settings-style tinted rounded-square icon badge.
struct AppleIconBadge: View {
  let symbol: String
  let color: Color
  var size: CGFloat = 30

  var body: some View {
    Image(systemName: symbol)
      .font(.system(size: size * 0.48, weight: .semibold))
      .foregroundStyle(.white)
      .frame(width: size, height: size)
      .background(
        LinearGradient(
          colors: [color.opacity(0.86), color],
          startPoint: .top,
          endPoint: .bottom
        ),
        in: RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
      )
  }
}

struct SectionTitleView: View {
  let title: String
  let symbol: String
  var trailing: String? = nil

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: symbol)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(ApplePalette.blue)

      Text(title)
        .font(.headline)
        .foregroundStyle(ApplePalette.textPrimary)

      Spacer(minLength: 4)

      if let trailing {
        Text(trailing)
          .font(.subheadline.monospacedDigit().weight(.medium))
          .foregroundStyle(ApplePalette.textSecondary)
      }
    }
  }
}

/// Soft capsule badge used for signal status labels.
struct StatusBadgeView: View {
  let riskLevel: RiskLevel

  private var title: String {
    switch riskLevel {
    case .safe:
      return loc("risk.level.safe", comment: "Safe risk label.")
    case .caution:
      return loc("risk.level.caution", comment: "Caution risk label.")
    case .alert:
      return loc("risk.level.alert", comment: "Alert risk label.")
    }
  }

  private var tone: Color {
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
    HStack(spacing: 5) {
      Circle()
        .fill(tone)
        .frame(width: 7, height: 7)

      Text(title)
        .font(.caption.weight(.semibold))
        .foregroundStyle(tone)
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 5)
    .background(tone.opacity(0.14), in: Capsule())
  }
}

struct MetricCard: View {
  let title: String
  let value: String
  let symbol: String

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Image(systemName: symbol)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(ApplePalette.blue)

      Text(value)
        .font(.title3.monospacedDigit().weight(.bold))
        .foregroundStyle(ApplePalette.textPrimary)

      Text(title)
        .font(.caption)
        .foregroundStyle(ApplePalette.textSecondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .background(
      ApplePalette.cardBackground,
      in: RoundedRectangle(cornerRadius: 14, style: .continuous)
    )
  }
}

struct InlineActionButton: View {
  let title: String
  let symbol: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) {
        Image(systemName: symbol)
          .font(.caption.weight(.semibold))

        Text(title)
          .font(.caption.weight(.semibold))
      }
      .foregroundStyle(ApplePalette.blue)
      .padding(.horizontal, 11)
      .padding(.vertical, 7)
      .background(ApplePalette.blue.opacity(0.12), in: Capsule())
    }
    .buttonStyle(.plain)
  }
}

struct CopyToastView: View {
  let message: String

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "checkmark.circle.fill")
        .foregroundStyle(ApplePalette.green)

      Text(message)
        .font(.footnote.weight(.medium))
        .foregroundStyle(ApplePalette.textPrimary)
        .lineLimit(2)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .background(.ultraThickMaterial, in: Capsule())
    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
  }
}

struct SignalRiskBadgeView: View {
  let riskTier: SignalRiskTier

  private var color: Color {
    switch riskTier {
    case .low:
      return ApplePalette.blue
    case .medium:
      return ApplePalette.orange
    case .high:
      return .orange
    case .critical:
      return ApplePalette.red
    }
  }

  var body: some View {
    Text(loc(riskTier.titleKey, comment: "Signal risk tier label."))
      .font(.caption2.weight(.semibold))
      .foregroundStyle(color)
      .padding(.horizontal, 7)
      .padding(.vertical, 3)
      .background(color.opacity(0.13), in: Capsule())
  }
}

struct CategorySummaryRowView: View {
  let summary: CategorySummary

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      AppleIconBadge(
        symbol: summary.category.symbol,
        color: summary.hasActiveSignal ? ApplePalette.blue : Color(.systemGray)
      )

      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          Text(loc(summary.category.titleKey, comment: "Category summary title."))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ApplePalette.textPrimary)

          if let highestRisk = summary.highestDetectedRisk {
            SignalRiskBadgeView(riskTier: highestRisk)
          }
        }

        Text(loc(summary.category.descriptionKey, comment: "Category summary description."))
          .font(.caption)
          .foregroundStyle(ApplePalette.textSecondary)
      }

      Spacer(minLength: 0)

      VStack(alignment: .trailing, spacing: 3) {
        Text("\(summary.activeCount)/\(summary.totalCount)")
          .font(.subheadline.monospacedDigit().weight(.semibold))
          .foregroundStyle(ApplePalette.textPrimary)

        Text(
          locf(
            "history.risk_score",
            comment: "Category summary risk score.",
            summary.activeRiskScore
          )
        )
        .font(.caption2.monospacedDigit())
        .foregroundStyle(ApplePalette.textSecondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .background(
      ApplePalette.cardBackground,
      in: RoundedRectangle(cornerRadius: 14, style: .continuous)
    )
  }
}
