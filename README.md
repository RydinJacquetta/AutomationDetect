# AutomationDetect

English | [简体中文](./README.zh-CN.md) | [繁體中文](./README.zh-TW.md) | [日本語](./README.ja.md) | [한국어](./README.ko.md) | [Español](./README.es.md) | [Français](./README.fr.md) | [Deutsch](./README.de.md)

`AutomationDetect` is an open-source local iOS diagnostic and verification utility tailored for **WebDriverAgent (WDA)** and **XCTest / XCUITest** automation detection, touch/HID behavior analysis, and accessibility-tree anti-scraping defense. Built with SwiftUI and Objective-C/C, all probes and guards run entirely on-device without remote logging or network traffic.

---

## 1. Status Switches & Detection Mechanics ("Automation" Tab, 1s Refresh)

### Control Toggle: `XCTest / WDA Snapshot Guard`

Located at the top of the **Automation** tab (`AXTrapConfig.enabled`, **ON by default**):

- **When ON (Active Guard Mode)**: Whenever WDA, XCUITest, `testmanagerd`, or a burst `AXUIElement` client attempts to dump the view hierarchy, the app marks **AX Tree Snapshot Probe** as `ON`, increments the capture counter, and stalls the main thread for `30` seconds (exceeding typical WDA/XCUITest snapshot timeouts) so the caller receives no UI nodes.
- **When OFF (Detect-Only Mode)**: Disables the main-thread stall while keeping detection and capture counting active. **AX Tree Snapshot Probe** still flips to `ON` and logs triggers, allowing uninterrupted interaction and continuous touch testing in the **Touch** tab.

### What Each of the 12 Status Switches Does

| Switch | Underlying Mechanism | Purpose & Exact Trigger Behavior |
| --- | --- | --- |
| **XAM Automation Mode** | Dynamically resolves `XAMIsAutomationModeEnabled` from `AutomationMode.framework` (`dlopen` / `dlsym`) | **System-level `testmanagerd` channel flag.** Turns **`ON` automatically as soon as an automation driver (Xcode UI Testing, `xcodebuild`, or WDA) connects over `testmanagerd` and the system displays or enables the `Automation` session state**, even before any tap or tree dump occurs. Returns `OFF` after disconnecting `testmanagerd` and exiting Automation Mode. |
| **AXS Automation Enabled** | Dynamically resolves `_AXSAutomationEnabled` from `libAccessibility.dylib` | **Accessibility automation state flag (`testmanagerd` / XCTest / WDA).** Turns **`ON` whenever a `testmanagerd` / UI-testing session connects and puts the device into the active `Automation` state** where Accessibility test access is enabled. Unlike **AX Tree Snapshot Probe**, this remains `ON` for the duration of the connected session rather than only when a tree dump happens. |
| **AX Tree Snapshot Probe** | `AXTrapView` hooks `UserTesting` selectors (`_accessibilityUserTestingChildrenCount`, `_accessibilityUserTestingElementAttributes`, `_accessibilityUserTestingSnapshotWithOptions:`, `_accessibilityUserTestingChildren`, etc.) + high-frequency `accessibilityElements` container reads when VoiceOver and Switch Control are off | **Detects actual hierarchy / Page Source scraping.** Stays `OFF` if `testmanagerd` is merely connected without inspecting UI elements. Flips **`ON` (60s active window)** and increments the guard counter the moment WDA (`/source`, element lookup), XCUITest, or `AXUIElement` enumerates the view tree. |
| **Injected Libraries** | Checks `ProcessInfo.processInfo.environment["DYLD_INSERT_LIBRARIES"]` | **Detects dynamic library injection.** Turns `ON` if external tweaks, dylibs, or runtime injection hooks were injected into the process environment (`OFF` in clean stock launches). |
| **Test Session** | Checks `XCTestConfigurationFilePath`, `XCTestSessionIdentifier`, `XCInjectBundle`, `XCInjectBundleInto`, and `xctest` / `uitesting` launch arguments | **Detects direct XCTest Runner hosting.** Turns `ON` when the app itself is launched or injected by an active XCTest / UI Testing bundle (`xcodebuild test`). Typically stays `OFF` when an external WDA / `testmanagerd` process controls an independently launched app (in that case `XAM` and `AXS` turn `ON`). |
| **Debugger Attached** | `sysctl(CTL_KERN, KERN_PROC, KERN_PROC_PID)` checking `kp_proc.p_flag & P_TRACED` | **Detects debugger attachment.** Turns `ON` while LLDB, `debugserver`, or another debugger is attached (can also be set when launched via Xcode debug workflows); `OFF` when launched normally from the Home Screen. |
| **Screen Capture** | Reads `UIScreen.main.isCaptured` | **Detects live screen capture.** Turns `ON` during screen recording, AirPlay mirroring, or continuous MJPEG / video screen streaming (e.g., visual automation streams). |
| **External Display** | Checks `UIScreen.screens.count > 1` | **Detects secondary displays.** Turns `ON` when a wired/wireless external monitor or virtual display session is attached. |
| **Recent Screenshot Event** | Observes `UIApplication.userDidTakeScreenshotNotification` (1.5s highlight window) | **Detects system screenshots.** Flashes `ON` for `1.5` seconds whenever a system screenshot is taken, useful for spotting image-based automation polling. |
| **External Keyboard** | Checks `GCKeyboard.coalesced != nil` (`GameController` framework) | **Detects physical or virtual HID keyboards.** Turns `ON` when a hardware keyboard or virtual HID keyboard device is attached. |
| **Pointer Device** | Checks `GCMouse.current != nil` (`GameController` framework) | **Detects physical or virtual HID pointer devices.** Turns `ON` when a mouse, trackpad, or virtual HID pointer is connected. |
| **Guided Access** | Reads `UIAccessibility.isGuidedAccessEnabled` | **Detects single-app lock mode.** Turns `ON` when iOS Guided Access restricts the device to a single foreground app. |

> **Quick Reference for Typical States**: Launching the app manually on a stock device shows `0/12` (`OFF`). As soon as a WDA / XCTest controller connects via `testmanagerd` and activates system `Automation`, **XAM Automation Mode** and **AXS Automation Enabled** turn `ON`. Once the controller requests `/source` or locates UI nodes, **AX Tree Snapshot Probe** turns `ON` (and triggers the 30s main-thread stall if the **Snapshot Guard** switch is `ON`).

---

## 2. System Integrity & Hook Detection ("Jailbreak Detection" Tab)

Use the top **All / Hits** segmented filter to inspect all probed paths or focus only on triggered anomalies, and tap **Refresh** to run a fresh scan:

- **Direct & Indirect `svc #0x80` Syscalls** (`JailbreakRawSyscall.c`): Probes 18 common paths via both `libc` (`access`, `stat`) and raw ARM64 inline direct/indirect (`x16 = 0`) `SYS_access` (33) and `SYS_stat64` (338). A path passes only when both `svc` calls return `ENOENT` (2). If `libc` reports `ENOENT` while raw `svc` sees a non-`ENOENT` result, the row is flagged as a potential userland hook (e.g., RootHide).
- **Boot Args & Parent PID**: Resolves `kern.bootargs` via `sysctlnametomib` + `SYS_sysctl` (202) to check markers (`amfi_get_out_of_my_way`, `cs_enforcement_disable`, `pe_i_can_has_debugger`, `rd=md0`, `wdt=-1`), verifies `P_TRACED`, and compares `libc getppid()` against `SYS_getppid` (39) to confirm `launchd` (PID 1) on physical hardware.

---

## 3. Touch Behavior Verdict (`UITouch` + `IOHIDEvent` Analysis, "Touch" Tab)

Powered by `ADTouchProbe` (`TouchProbe.m`), this tab hooks `-[UIApplication sendEvent:]` at launch, isolates each contact stream by `UITouch` pointer, extracts private `_hidEvent` digitizer attributes (major/minor radius `20/21`, pressure `10`, touch `9`, Index/Identity `5/6`, `senderID`) alongside `_pressure`, and appends JSONL telemetry to `Documents/touchprobe.jsonl`.

Use the **Frames / Verdicts** segmented switch to inspect live per-frame samples or gesture classification summaries, **Copy Path** to copy the log path, and **Clear** to reset logs and counters.

When a finger lifts (`UITouchPhaseEnded` / `UITouchPhaseCancelled`), the gesture is classified as **Human** or **Suspected Automation** by these rules:

1. **Radius Quantization & Step Variance** (normalized to `_pointsPerInch / 25.4`):
   - `UITouchPhaseEnded` must reset `majorRadius` to `0`; a non-zero lift radius triggers a hit.
   - Multi-frame gestures (>= 5 frames) with a radius tier change rate > 30% are flagged.
2. **Radius Tolerance (`majorRadiusTolerance`)**:
   - Tolerance changing mid-gesture or resetting to `0` on lift when non-zero at touch-down is flagged.
3. **Force & 3D Touch Hardware Consistency**:
   - Non-zero `force` or `_pressure` on non-3D Touch hardware triggers a hit.
   - Constant non-zero pressure across >= 4 frames on 3D Touch hardware triggers a hit.
4. **Duplicate Timestamps**:
   - Consecutive frames within the same finger stream where `dt <= 0.0001ms` are flagged.
5. **Swipe Kinematics (Distance >= 30pt)**:
   - **Constant velocity**: Coefficient of variation `std / mean < 15%` across >= 5 speed samples.
   - **Missing acceleration**: Middle segments fail to exceed the initial segment speed by `1.2x`.
   - **Linearity**: Maximum lateral deviation `< 0.5%` of total swipe length.
6. **HID `senderID` & Cross-Gesture Diversity** (calibrated on 285 real human gestures):
   - **Sender switch**: `IOHIDEventGetSenderID` changing between consecutive gestures indicates injected virtual HID events.
   - **Sliding window checks (last 30 gestures)**:
     - Last 20 gestures sharing identical initial radius tier (~0.5% false positive on real hands);
     - >= 25 recent multi-frame gestures (>= 3 frames) with zero tier transitions;
     - 4 consecutive multi-frame gestures (>= 4 frames) sharing the exact same tier sequence;
     - Identical pressure sequences across consecutive 3D Touch gestures.

---

## 4. Accessibility Snapshot Protection Architecture (`AXTrap` & `AXTrap2`)

Because WebDriverAgent and XCTest rely on UIKit's accessibility snapshot pipeline to locate elements, the repository implements two non-jailbreak, app-layer defenses:

1. **Defense 1: `AXTrap` — Snapshot Hook + Main-Thread Stall (Active in Root View)**
   - **Source**: [`AutomationDetect/AXTrap.swift`](./AutomationDetect/AXTrap.swift), mounted as a transparent, non-interactive view (`AXTrapView`) behind [`ContentView.swift`](./AutomationDetect/ContentView.swift).
   - **Mechanism**: Overrides both legacy (`_accessibilityUserTestingChildren`) and iOS 17+/27 snapshot selectors (`_accessibilityUserTestingChildrenCount`, `_accessibilityUserTestingElementAttributes`, `_accessibilityUserTestingSnapshotWithOptions:`, `_accessibilityUserTestingChildrenWithRange:`, `_accessibilityUserTestingSnapshotDescendantsWithAttributes:...`) on `AXTrapView`, and monitors high-frequency `accessibilityElements` enumeration when `UIAccessibility.isVoiceOverRunning` and `isSwitchControlRunning` are false (blocking pure `AXUIElement` dump modes while leaving normal interaction and VoiceOver unaffected). Controlled by the **XCTest / WDA Snapshot Guard** switch on the first tab.

2. **Defense 2: `AXTrap2` — Million-Row Lazy `UITableView` Exhaustion (Included Alternative)**
   - **Source**: [`AutomationDetect/AXTrap2.swift`](./AutomationDetect/AXTrap2.swift) (`AXTrapView2`).
   - **Mechanism**: Places a full-screen, transparent, non-interactive `UITableView` reporting `1,000,000` rows with placeholder text `"·"`. Normal scrolling and VoiceOver lazily materialize only visible cells with negligible cost, whereas opaque XCUITest / WDA snapshots attempt to instantiate cells sequentially across the table and exhaust session timeouts.

---

## Project Structure

```text
AutomationDetect/
├── AutomationDetect/
│   ├── AutomationDetectApp.swift    # Entry point; installs ADTouchProbe sendEvent hook
│   ├── ContentView.swift            # Root TabView with AXTrap and 1s refresh timer
│   ├── StatusCatalog.swift          # 12 automation & environment checks catalog
│   ├── StatusCore.swift             # Native/private API probes, risk model & recommendations
│   ├── SystemInfoViews.swift        # Automation dashboard & AXTrap guard toggle
│   ├── StatusDetailViews.swift      # Row components and detection detail sheet
│   ├── JailbreakDetection.swift     # Path, sysctl, getppid & hook mismatch engine
│   ├── JailbreakRawSyscall.c/.h     # ARM64 direct/indirect svc #0x80 probes
│   ├── JailbreakDetectionView.swift # Jailbreak detection UI
│   ├── TouchProbe.m/.h              # UITouch + IOHIDEvent frame capture & verdict engine
│   ├── TouchProbeView.swift         # Live frame & gesture verdict UI
│   ├── AXTrap.swift / AXTrap2.swift # XCTest / WDA snapshot detection & anti-scraping guards
│   ├── SharedChrome.swift           # Native iOS adaptive palette & shared components
│   ├── en.lproj/                    # English localization
│   └── zh-Hans.lproj/               # Simplified Chinese localization
├── AutomationDetect.xcodeproj/
├── LICENSE
├── README.md
├── README.zh-CN.md
├── README.zh-TW.md
├── README.ja.md
├── README.ko.md
├── README.es.md
├── README.fr.md
└── README.de.md
```

## Requirements & Build

- macOS with Xcode
- iOS 15.0 or later (physical device recommended for HID, syscall, and automation tests)

Build from the command line:

```bash
xcodebuild -project AutomationDetect.xcodeproj \
  -scheme AutomationDetect \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  build
```

## Privacy

All detection, touch analysis, and anti-scraping checks execute locally on-device. The app contains no remote logging, analytics, or network communication.

## License

This project is licensed under the [MIT License](./LICENSE).
