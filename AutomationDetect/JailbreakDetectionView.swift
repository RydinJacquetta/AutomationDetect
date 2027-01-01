//
//  JailbreakDetectionView.swift
//  AutomationDetect
//

internal import Combine
import SwiftUI

private enum PathFilter: String, CaseIterable, Identifiable {
  case all
  case hitsOnly

  var id: String { rawValue }
}

private struct ProbeChip: Identifiable {
  let title: String
  let value: String
  let hot: Bool
  var id: String { title }
}

struct JailbreakDetectionView: View {
  let isPadLayout: Bool

  @State private var report = JailbreakDetection.run()
  @State private var pathFilter: PathFilter = .all

  private let refreshTimer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

  private var contentMaxWidth: CGFloat {
    isPadLayout ? 1080 : 680
  }

  private var filteredPaths: [JailbreakPathResult] {
    let sorted = report.paths.sorted { lhs, rhs in
      if lhs.detected != rhs.detected { return lhs.detected && !rhs.detected }
      return lhs.path < rhs.path
    }
    switch pathFilter {
    case .all:
      return sorted
    case .hitsOnly:
      return sorted.filter(\.detected)
    }
  }

  private var accent: Color {
    report.signalsDetected ? ApplePalette.orange : ApplePalette.green
  }

  var body: some View {
    NavigationView {
      GeometryReader { proxy in
        let horizontalPadding: CGFloat = isPadLayout ? 24 : 16
        let availableContentWidth = max(0, proxy.size.width - horizontalPadding * 2)

        ZStack {
          AppBackgroundView(isAlert: report.signalsDetected)

          ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
              heroCard
              metricStrip
              systemProbesCard
              pathListCard
            }
            .frame(maxWidth: min(contentMaxWidth, availableContentWidth))
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, isPadLayout ? 18 : 14)
          }
        }
      }
      .navigationBarTitleDisplayMode(.inline)
      .navigationTitle(loc("jailbreak.title", comment: "Title"))
      .toolbar {
        ToolbarItem(placement: .navigationBarTrailing) {
          Button {
            report = JailbreakDetection.run()
          } label: {
            Image(systemName: "arrow.clockwise")
              .font(.body.weight(.semibold))
          }
          .accessibilityLabel(loc("jailbreak.refresh", comment: "Refresh"))
        }
      }
    }
    .navigationViewStyle(.stack)
    .onReceive(refreshTimer) { _ in
      report = JailbreakDetection.run()
    }
  }

  private var heroCard: some View {
    GlassCard {
      VStack(alignment: .leading, spacing: 12) {
        HStack(alignment: .center, spacing: 14) {
          Image(systemName: report.signalsDetected ? "lock.slash.fill" : "lock.shield.fill")
            .font(.system(size: 38, weight: .semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(accent)

          VStack(alignment: .leading, spacing: 4) {
            Text(
              report.signalsDetected
                ? loc("jailbreak.hero.alert", comment: "Hero alert")
                : loc("jailbreak.hero.safe", comment: "Hero safe")
            )
            .font(.headline.weight(.bold))
            .foregroundStyle(ApplePalette.textPrimary)

            Text(
              locf(
                "jailbreak.hero.subtitle",
                comment: "Hero subtitle",
                report.pathHitCount,
                report.paths.count,
                report.stat64HitCount,
                report.paths.count
              )
            )
            .font(.footnote)
            .foregroundStyle(ApplePalette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
          }
        }

        progressBar

        Text(
          locf(
            "jailbreak.last_scan",
            comment: "Last scan",
            formatTimestamp(report.scannedAt)
          )
        )
        .font(.caption2)
        .foregroundStyle(ApplePalette.textTertiary)
      }
    }
  }

  private var progressBar: some View {
    let total = max(report.paths.count, 1)
    let fraction = CGFloat(report.anyPathHitCount) / CGFloat(total)

    return GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule()
          .fill(ApplePalette.fillBackground)
        Capsule()
          .fill(accent)
          .frame(width: max(fraction > 0 ? 8 : 0, geo.size.width * fraction))
      }
    }
    .frame(height: 6)
  }

  private var metricStrip: some View {
    HStack(spacing: 10) {
      statTile(
        value: "\(report.pathHitCount)",
        caption: loc("jailbreak.metric.path_hits", comment: "SYS"),
        tint: report.pathHitCount > 0 ? ApplePalette.orange : ApplePalette.textPrimary
      )
      statTile(
        value: "\(report.stat64HitCount)",
        caption: loc("jailbreak.metric.stat64", comment: "stat64"),
        tint: report.stat64HitCount > 0 ? ApplePalette.orange : ApplePalette.textPrimary
      )
      statTile(
        value: "\(report.roothideMismatchCount)",
        caption: loc("jailbreak.metric.hook_delta", comment: "delta"),
        tint: report.roothideMismatchCount > 0 ? ApplePalette.red : ApplePalette.textPrimary
      )
    }
  }

  private var systemProbesCard: some View {
    GlassCard {
      VStack(alignment: .leading, spacing: 10) {
        SectionTitleView(
          title: loc("jailbreak.system.title", comment: "System probes"),
          symbol: "cpu"
        )

        probeRow(
          symbol: "gearshape.fill",
          label: "kern.bootargs",
          detail: bootargsDetail,
          hit: report.sysctlBootargs.detected || report.sysctlBootargs.hookMismatch,
          hook: report.sysctlBootargs.hookMismatch,
          chips: bootargsChips
        )

        if !report.sysctlBootargs.payloadPreview.isEmpty {
          Text(report.sysctlBootargs.payloadPreview)
            .font(.caption2.monospaced())
            .foregroundStyle(ApplePalette.textPrimary)
            .lineLimit(3)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
              ApplePalette.fillBackground,
              in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }

        probeRow(
          symbol: "ladybug.fill",
          label: "P_TRACED",
          detail: (report.ptrace.pTraced || report.ptrace.rawTraced)
            ? loc("jailbreak.ptrace.yes", comment: "Traced")
            : loc("jailbreak.ptrace.no", comment: "Not traced"),
          hit: report.ptrace.detected || report.ptrace.hookMismatch,
          hook: report.ptrace.hookMismatch,
          chips: ptraceChips
        )

        probeRow(
          symbol: "person.2.fill",
          label: "SYS_getppid",
          detail: getppidDetail,
          hit: report.getppid.detected,
          hook: report.getppid.hookMismatch,
          chips: getppidChips
        )
      }
    }
  }

  private var pathListCard: some View {
    GlassCard {
      VStack(alignment: .leading, spacing: 12) {
        HStack(alignment: .center) {
          SectionTitleView(
            title: loc("jailbreak.paths.title", comment: "Paths"),
            symbol: "folder.fill"
          )
          Spacer(minLength: 8)
          filterChips
        }

        Text(loc("jailbreak.summary.rule", comment: "Rule"))
          .font(.caption2)
          .foregroundStyle(ApplePalette.textSecondary)
          .fixedSize(horizontal: false, vertical: true)

        if filteredPaths.isEmpty {
          Text(loc("jailbreak.filter.empty", comment: "Empty"))
            .font(.footnote)
            .foregroundStyle(ApplePalette.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
        } else {
          VStack(spacing: 10) {
            ForEach(filteredPaths) { item in
              pathRow(item)
            }
          }
        }
      }
    }
  }

  private var filterChips: some View {
    Picker("", selection: $pathFilter) {
      Text(loc("jailbreak.filter.all", comment: "All")).tag(PathFilter.all)
      Text(loc("jailbreak.filter.hits", comment: "Hits")).tag(PathFilter.hitsOnly)
    }
    .pickerStyle(.segmented)
    .frame(width: 140)
  }

  private var bootargsDetail: String {
    let item = report.sysctlBootargs
    if !item.resolved {
      return loc("jailbreak.bootargs.unresolved", comment: "Bootargs node missing")
    }
    if item.detected {
      return loc("jailbreak.bootargs.suspicious", comment: "Suspicious bootargs")
    }
    if item.readable {
      return loc("jailbreak.bootargs.readable_clean", comment: "Readable but clean")
    }
    return loc("jailbreak.bootargs.denied", comment: "Sandbox deny is expected")
  }

  private var getppidDetail: String {
    let item = report.getppid
    if item.hookMismatch {
      return locf(
        "jailbreak.getppid.hooked",
        comment: "Hooked parent",
        item.libcParent,
        item.syscallParent
      )
    }
    if !item.directOK || !item.indirectOK {
      return locf("jailbreak.getppid.failed", comment: "getppid failed", item.directValue)
    }
    if item.simulatorSuppressed {
      return locf("jailbreak.getppid.simulator", comment: "Simulator parent", item.syscallParent)
    }
    if item.detected {
      return locf(
        "jailbreak.getppid.other",
        comment: "Parent is not launchd",
        item.libcParent,
        item.syscallParent
      )
    }
    return loc("jailbreak.getppid.launchd", comment: "Parent is launchd")
  }

  private var bootargsChips: [ProbeChip] {
    let item = report.sysctlBootargs
    let hot = item.detected || item.hookMismatch
    return [
      ProbeChip(title: "libc", value: shortCode(item.libcDescription), hot: hot && item.sysctlReturn == 0),
      ProbeChip(title: "SYS", value: shortCode(item.rawDescription), hot: hot && !item.rawFailed),
    ]
  }

  private var ptraceChips: [ProbeChip] {
    let item = report.ptrace
    let yes = loc("jailbreak.ptrace.chip_yes", comment: "Set")
    let no = loc("jailbreak.ptrace.chip_no", comment: "Clear")
    let rawValue = item.rawFailed ? item.rawChip : (item.rawTraced ? yes : no)
    return [
      ProbeChip(title: "libc", value: item.pTraced ? yes : no, hot: item.pTraced),
      ProbeChip(title: "SYS", value: rawValue, hot: item.rawTraced || (item.rawFailed && item.hookMismatch)),
    ]
  }

  private var getppidChips: [ProbeChip] {
    let item = report.getppid
    var chips = [
      ProbeChip(title: "libc", value: "\(item.libcParent)", hot: item.hookMismatch),
      ProbeChip(
        title: "SYS",
        value: item.directOK ? "\(item.directValue)" : "err \(item.directValue)",
        hot: item.detected && !item.simulatorSuppressed
      ),
    ]
    let indirectDiffers = item.directOK != item.indirectOK
      || (item.directOK && item.indirectOK && item.directValue != item.indirectValue)
    if indirectDiffers {
      chips.append(
        ProbeChip(
          title: "ind",
          value: item.indirectOK ? "\(item.indirectValue)" : "err \(item.indirectValue)",
          hot: true
        )
      )
    }
    return chips
  }

  private func statTile(value: String, caption: String, tint: Color) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(value)
        .font(.title2.monospacedDigit().weight(.bold))
        .foregroundStyle(tint)
        .minimumScaleFactor(0.75)
        .lineLimit(1)
      Text(caption)
        .font(.caption2)
        .foregroundStyle(ApplePalette.textSecondary)
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .background(
      ApplePalette.cardBackground,
      in: RoundedRectangle(cornerRadius: 14, style: .continuous)
    )
  }

  private func pathRow(_ item: JailbreakPathResult) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .center, spacing: 8) {
        Circle()
          .fill(item.detected ? ApplePalette.orange : ApplePalette.green)
          .frame(width: 8, height: 8)

        Text(shortPath(item.path))
          .font(.caption.monospaced().weight(.semibold))
          .foregroundStyle(ApplePalette.textPrimary)
          .lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .leading)

        statusCapsule(hit: item.detected)
      }

      HStack(spacing: 6) {
        codeChip(title: "access", value: shortCode(item.syscallDescription), hot: item.syscallDetected)
        codeChip(title: "libc", value: shortCode(item.libcDescription), hot: item.libcDetected)
      }

      HStack(spacing: 6) {
        codeChip(title: "stat64", value: shortCode(item.stat64Description), hot: item.stat64Detected)
        codeChip(title: "stat", value: shortCode(item.libcStatDescription), hot: item.libcStatDetected)
      }

      if item.roothideMismatch || item.path.count > 28 {
        HStack(spacing: 8) {
          if item.roothideMismatch {
            Text(loc("jailbreak.hook_mismatch", comment: "Hook"))
              .font(.caption2.weight(.semibold))
              .foregroundStyle(ApplePalette.orange)
          }
          Text(item.path)
            .font(.caption2.monospaced())
            .foregroundStyle(ApplePalette.textTertiary)
            .lineLimit(2)
        }
      }
    }
    .padding(11)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(item.detected ? ApplePalette.orange.opacity(0.09) : ApplePalette.fillBackground)
    )
  }

  private func statusCapsule(hit: Bool) -> some View {
    let tone = hit ? ApplePalette.orange : ApplePalette.green
    return Text(hit ? loc("jailbreak.hit", comment: "Hit") : loc("jailbreak.miss", comment: "Miss"))
      .font(.caption2.weight(.semibold))
      .foregroundStyle(tone)
      .padding(.horizontal, 8)
      .padding(.vertical, 3)
      .background(tone.opacity(0.14), in: Capsule())
  }

  private func codeChip(title: String, value: String, hot: Bool) -> some View {
    HStack(spacing: 5) {
      Text(title)
        .font(.caption2.weight(.semibold))
        .foregroundStyle(hot ? ApplePalette.orange : ApplePalette.textSecondary)
      Text(value)
        .font(.caption2.monospaced())
        .foregroundStyle(hot ? ApplePalette.orange : ApplePalette.textPrimary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 5)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      ApplePalette.cardBackground,
      in: RoundedRectangle(cornerRadius: 8, style: .continuous)
    )
  }

  private func probeRow(
    symbol: String,
    label: String,
    detail: String,
    hit: Bool,
    hook: Bool = false,
    chips: [ProbeChip] = []
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .center, spacing: 10) {
        AppleIconBadge(
          symbol: symbol,
          color: hit ? ApplePalette.orange : ApplePalette.blue,
          size: 30
        )

        VStack(alignment: .leading, spacing: 2) {
          Text(label)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ApplePalette.textPrimary)
          Text(detail)
            .font(.caption)
            .foregroundStyle(ApplePalette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }

        Spacer(minLength: 6)
        statusCapsule(hit: hit)
      }

      if !chips.isEmpty {
        HStack(spacing: 6) {
          ForEach(chips) { chip in
            codeChip(title: chip.title, value: chip.value, hot: chip.hot)
          }
        }
      }

      if hook {
        Text(loc("jailbreak.hook_mismatch", comment: "Hook"))
          .font(.caption2.weight(.semibold))
          .foregroundStyle(ApplePalette.orange)
      }
    }
    .padding(11)
    .background(
      ApplePalette.fillBackground,
      in: RoundedRectangle(cornerRadius: 12, style: .continuous)
    )
  }

  private func shortPath(_ path: String) -> String {
    if path.count <= 36 { return path }
    let name = (path as NSString).lastPathComponent
    return "…/\(name)"
  }

  private func shortCode(_ text: String) -> String {
    if let open = text.firstIndex(of: "("), let close = text.firstIndex(of: ")") {
      let name = text[text.index(after: open)..<close]
      let head = text[..<open].trimmingCharacters(in: .whitespaces)
      let token = head.split(separator: " ").first.map(String.init) ?? head
      return "\(token) \(name)"
    }
    return text
  }
}
