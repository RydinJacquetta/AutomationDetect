//
//  TouchProbeView.swift
//  AutomationDetect
//
//  Touch probe view displaying live per-frame telemetry and gesture verdicts.
//

internal import Combine
import SwiftUI
import UIKit

private enum TouchViewMode: String, CaseIterable, Identifiable {
  case frames
  case verdicts

  var id: String { rawValue }
}

struct TouchProbeView: View {
  let isPadLayout: Bool

  @State private var frames: [String] = []
  @State private var verdicts: [String] = []
  @State private var mode: TouchViewMode = .frames
  @State private var copiedToastVisible = false

  private let timer = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

  private var contentMaxWidth: CGFloat {
    isPadLayout ? 1080 : 680
  }

  private var suspectCount: Int {
    verdicts.filter { $0.contains("疑似") }.count
  }

  var body: some View {
    NavigationView {
      GeometryReader { proxy in
        let horizontalPadding: CGFloat = isPadLayout ? 24 : 16
        let availableContentWidth = max(0, proxy.size.width - horizontalPadding * 2)

        ZStack {
          AppBackgroundView(isAlert: suspectCount > 0)

          ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
              controlCard
              streamCard
            }
            .frame(maxWidth: min(contentMaxWidth, availableContentWidth))
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, isPadLayout ? 18 : 14)
          }
          .contentShape(Rectangle())
        }
      }
      .navigationBarTitleDisplayMode(.inline)
      .navigationTitle(loc("touch.title", comment: "Touch probe navigation title"))
      .toolbar {
        ToolbarItem(placement: .navigationBarTrailing) {
          Button(role: .destructive) {
            ADTouchProbe.reset()
            frames = []
            verdicts = []
          } label: {
            Text(loc("touch.action.clear", comment: "Clear logs"))
              .foregroundStyle(ApplePalette.red)
          }
        }
      }
    }
    .navigationViewStyle(.stack)
    .overlay(alignment: .bottom) {
      if copiedToastVisible {
        CopyToastView(message: loc("touch.toast.path_copied", comment: "Log path copied toast"))
          .padding(.bottom, 18)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .onAppear {
      refreshLogs()
    }
    .onReceive(timer) { _ in
      refreshLogs()
    }
  }

  private var controlCard: some View {
    GlassCard {
      VStack(alignment: .leading, spacing: 14) {
        Picker(loc("touch.mode.label", comment: "View mode picker"), selection: $mode) {
          Text(loc("touch.mode.frames", comment: "Frames mode")).tag(TouchViewMode.frames)
          Text(loc("touch.mode.verdicts", comment: "Verdicts mode")).tag(TouchViewMode.verdicts)
        }
        .pickerStyle(.segmented)

        HStack(spacing: 10) {
          miniStat(
            title: loc("touch.stat.frames", comment: "Captured frames count"),
            value: "\(frames.count)",
            tint: ApplePalette.blue
          )
          miniStat(
            title: loc("touch.stat.verdicts", comment: "Gesture verdicts count"),
            value: "\(verdicts.count)",
            tint: ApplePalette.green
          )
          miniStat(
            title: loc("touch.stat.suspect", comment: "Suspected gestures count"),
            value: "\(suspectCount)",
            tint: suspectCount > 0 ? ApplePalette.orange : ApplePalette.textSecondary
          )
        }

        HStack(spacing: 8) {
          Text(ADTouchProbe.logPath())
            .font(.caption2.monospaced())
            .foregroundStyle(ApplePalette.textSecondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)

          InlineActionButton(
            title: loc("touch.action.copy_path", comment: "Copy log path"),
            symbol: "doc.on.doc"
          ) {
            UIPasteboard.general.string = ADTouchProbe.logPath()
            withAnimation(.easeOut(duration: 0.2)) {
              copiedToastVisible = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
              withAnimation(.easeIn(duration: 0.2)) {
                copiedToastVisible = false
              }
            }
          }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
          ApplePalette.fillBackground,
          in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
      }
    }
  }

  private var streamCard: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(
          mode == .frames
            ? loc("touch.section.frames", comment: "Live frame section")
            : loc("touch.section.verdicts", comment: "Gesture verdicts section")
        )
        .font(.footnote.weight(.semibold))
        .foregroundStyle(ApplePalette.textSecondary)
        Spacer()
        Text(mode == .frames ? "\(frames.count)" : "\(verdicts.count)")
          .font(.footnote.monospacedDigit())
          .foregroundStyle(ApplePalette.textSecondary)
      }
      .padding(.horizontal, 12)

      GlassCard {
        VStack(alignment: .leading, spacing: 10) {
          Text(
            mode == .frames
              ? loc("touch.header.frames", comment: "Frame fields description")
              : loc("touch.header.verdicts", comment: "Verdict fields description")
          )
          .font(.caption2)
          .foregroundStyle(ApplePalette.textSecondary)
          .fixedSize(horizontal: false, vertical: true)

          if mode == .frames {
            if frames.isEmpty {
              emptyStreamPlaceholder
            } else {
              LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(frames.prefix(80).enumerated()), id: \.element) { index, raw in
                  let line = cleanLine(raw)
                  let isSummary = line.hasPrefix("──")
                  if isSummary {
                    let suspect = line.contains("疑似")
                    Text(line)
                      .font(.caption2.monospaced().weight(.medium))
                      .foregroundStyle(suspect ? ApplePalette.orange : ApplePalette.blue)
                      .frame(maxWidth: .infinity, alignment: .leading)
                      .padding(9)
                      .background(
                        (suspect ? ApplePalette.orange : ApplePalette.blue).opacity(0.1),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                      )
                      .padding(.vertical, 4)
                  } else {
                    Text(line)
                      .font(.system(size: 10, design: .monospaced))
                      .foregroundStyle(ApplePalette.textPrimary)
                      .frame(maxWidth: .infinity, alignment: .leading)
                      .padding(.vertical, 6)
                    if index < min(frames.count, 80) - 1 {
                      Divider()
                    }
                  }
                }
              }
            }
          } else {
            if verdicts.isEmpty {
              emptyStreamPlaceholder
            } else {
              LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(verdicts.prefix(40), id: \.self) { raw in
                  verdictRow(cleanLine(raw))
                }
              }
            }
          }
        }
      }
    }
  }

  private var emptyStreamPlaceholder: some View {
    VStack(spacing: 8) {
      Image(systemName: "hand.tap")
        .font(.system(size: 32, weight: .medium))
        .symbolRenderingMode(.hierarchical)
        .foregroundStyle(ApplePalette.blue)

      Text(loc("touch.empty.title", comment: "Waiting for touch"))
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(ApplePalette.textPrimary)

      Text(loc("touch.empty.body", comment: "Waiting for touch subtitle"))
        .font(.caption)
        .foregroundStyle(ApplePalette.textSecondary)
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 28)
  }

  private func verdictRow(_ line: String) -> some View {
    let suspect = line.contains("疑似")
    let tone = suspect ? ApplePalette.orange : ApplePalette.green

    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Circle()
          .fill(tone)
          .frame(width: 7, height: 7)

        Text(
          suspect
            ? loc("touch.verdict.suspected", comment: "Suspected automation")
            : loc("touch.verdict.human", comment: "Human touch")
        )
        .font(.caption2.weight(.semibold))
        .foregroundStyle(tone)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tone.opacity(0.14), in: Capsule())

        Spacer()
      }

      Text(line)
        .font(.system(size: 11, design: .monospaced))
        .foregroundStyle(ApplePalette.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(11)
    .background(
      suspect ? ApplePalette.orange.opacity(0.08) : ApplePalette.fillBackground,
      in: RoundedRectangle(cornerRadius: 12, style: .continuous)
    )
  }

  private func miniStat(title: String, value: String, tint: Color) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(value)
        .font(.title3.monospacedDigit().weight(.bold))
        .foregroundStyle(tint)
      Text(title)
        .font(.caption2)
        .foregroundStyle(ApplePalette.textSecondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 10)
    .padding(.vertical, 9)
    .background(
      ApplePalette.fillBackground,
      in: RoundedRectangle(cornerRadius: 12, style: .continuous)
    )
  }

  private func cleanLine(_ raw: String) -> String {
    String(raw.split(separator: "|", maxSplits: 1).last ?? "")
  }

  private func refreshLogs() {
    frames = ADTouchProbe.recentFrameLines()
    verdicts = ADTouchProbe.recentVerdicts()
  }
}
