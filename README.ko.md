# AutomationDetect

[English](./README.md) | [简体中文](./README.zh-CN.md) | [繁體中文](./README.zh-TW.md) | [日本語](./README.ja.md) | 한국어 | [Español](./README.es.md) | [Français](./README.fr.md) | [Deutsch](./README.de.md)

`AutomationDetect`는 **WebDriverAgent (WDA)** 및 **XCTest / XCUITest** 환경에 특화된 오픈소스 로컬 iOS 자동화 탐지, 터치/HID 동작 분석 및 접근성 트리 스크래핑 방어 검증 도구입니다. SwiftUI와 Objective-C/C로 구현되었으며, 모든 탐지 및 방어 로직은 원격 로깅이나 네트워크 통신 없이 기기 내부에서만 동작합니다.

---

## 1. 스위치 역할 및 탐지 원리 ("Automation" 탭, 1초 주기 갱신)

### 제어 토글: `XCTest / WDA 스냅샷 보호`

첫 화면 상단에 위치하며(`AXTrapConfig.enabled`, **기본값 ON**):

- **ON (차단 방어 모드)**: WDA, XCUITest, `testmanagerd` 또는 고빈도 `AXUIElement`가 뷰 계층 트리를 덤프하려 하면 즉시 아래의 **AX 트리 스냅샷 탐지**를 `ON`으로 표시하고 횟수를 누적하며, 메인 스레드를 `30`초간 점유하여(일반적인 WDA/XCUITest 타임아웃 초과) 상대측이 UI 노드를 가져가지 못하게 합니다.
- **OFF (탐지 전용 모드)**: 메인 스레드 차단을 끄고 탐지 및 횟수 기록만 유지합니다. 트리 수집 시 여전히 **AX 트리 스냅샷 탐지**가 `ON`으로 전환되어 기록되지만 화면은 멈추지 않으므로, 자동화 연결을 유지한 상태에서 **Touch** 탭의 연속 터치 테스트를 진행할 수 있습니다.

### 12개 상태 스위치의 역할 및 작동 조건

| 스위치 | 내부 메커니즘 | 역할 및 정확한 발동 조건 |
| --- | --- | --- |
| **XAM 자동화 모드** | `dlopen` / `dlsym`으로 `AutomationMode.framework`의 `XAMIsAutomationModeEnabled`를 동적 로드 | **시스템 수준 `testmanagerd` 채널 플래그.** Xcode UI Testing, `xcodebuild` 또는 WDA 등 `testmanagerd` 기반 자동화 드라이버가 연결되어 시스템에 **Automation** 상태가 표시/활성화되면 탭이나 트리 조회 전이라도 즉시 **`ON`**을 유지합니다. `testmanagerd` 연결을 종료하고 Automation 모드를 벗어나면 `OFF`로 돌아옵니다. |
| **AXS 자동화 활성화** | `libAccessibility.dylib`에서 `_AXSAutomationEnabled`를 동적 조회 | **손쉬운 사용 자동화 상태 플래그(`testmanagerd` / XCTest / WDA).** 마찬가지로 `testmanagerd` 세션이 연결되어 기기가 **Automation** 상태에 진입하고 손쉬운 사용 테스트 경로가 열리면 상시 **`ON`**이 됩니다. 아래의 "AX 트리 스냅샷 탐지"와 달리 트리 덤프 순간뿐만 아니라 세션 연결 동안 지속적으로 연결 상태를 나타냅니다. |
| **AX 트리 스냅샷 탐지** | `AXTrapView`가 `UserTesting` 셀렉터(`_accessibilityUserTestingChildrenCount`, `_accessibilityUserTestingElementAttributes`, `_accessibilityUserTestingSnapshotWithOptions:`, `_accessibilityUserTestingChildren` 등)를 후킹하고 VoiceOver/스위치 제어가 꺼져 있을 때의 고빈도 `accessibilityElements` 순회를 감시 | **실제 UI 트리 / Page Source 수집 포착.** `testmanagerd`에 연결만 되고 UI 트리를 읽지 않으면 `OFF`로 유지되며, WDA(`/source`, 요소 검색), XCUITest 또는 `AXUIElement`가 계층 탐색을 실행하는 순간 **`ON`**(60초 유지)으로 전환되고 차단 횟수를 기록합니다. 상단 보호 스위치가 ON이면 30초 차단이 동시에 동작합니다. |
| **주입된 라이브러리** | `ProcessInfo.processInfo.environment["DYLD_INSERT_LIBRARIES"]` 검사 | **동적 라이브러리 및 트윅 주입 탐지.** 외부 dylib, 트윅 또는 후킹 프레임워크가 프로세스에 주입된 경우 `ON`, 깨끗한 순정 실행 시 `OFF`입니다. |
| **테스트 세션** | `XCTestConfigurationFilePath`, `XCTestSessionIdentifier`, `XCInjectBundle`, `XCInjectBundleInto` 및 실행 인자 `xctest` / `uitesting` 확인 | **XCTest 러너 직접 실행 여부 탐지.** `xcodebuild test` 등의 테스트 호스트가 직접 앱을 실행하거나 테스트 번들을 주입한 경우 `ON`이 됩니다. 외부 WDA / `testmanagerd`가 독립 실행된 앱을 제어하는 경우에는 보통 `OFF`이며(이때는 `XAM`과 `AXS`가 `ON`), 직접 테스트 실행 시에만 켜집니다. |
| **디버거 연결** | `sysctl(CTL_KERN, KERN_PROC, KERN_PROC_PID)`로 `kp_proc.p_flag & P_TRACED` 확인 | **디버거 부착 탐지.** LLDB나 `debugserver` 등이 연결되어 있으면 `ON`, 홈 화면에서 단독 실행하면 `OFF`입니다. |
| **화면 캡처** | `UIScreen.main.isCaptured` 확인 | **실시간 화면 녹화/스트리밍 탐지.** 화면 기록, AirPlay 미러링 또는 WDA MJPEG/비디오 화면 스트림 전송 시 `ON`이 됩니다. |
| **외부 디스플레이** | `UIScreen.screens.count > 1` 확인 | **보조 디스플레이 연결 탐지.** 유/무선 외부 모니터나 가상 디스플레이가 연결되면 `ON`이 됩니다. |
| **최근 스크린샷** | `UIApplication.userDidTakeScreenshotNotification` 감지 (1.5초 유지) | **시스템 스크린샷 이벤트 탐지.** 시스템 스크린샷이 촬영되면 1.5초 동안 `ON`으로 점등되어 이미지 기반 자동화 폴링 여부를 파악할 수 있습니다. |
| **외부 키보드** | `GameController` 프레임워크 `GCKeyboard.coalesced != nil` | **물리/가상 HID 키보드 탐지.** 블루투스/유선 키보드 또는 가상 HID 키보드가 연결되면 `ON`이 됩니다. |
| **포인터 장치** | `GameController` 프레임워크 `GCMouse.current != nil` | **물리/가상 HID 마우스 탐지.** 마우스, 트랙패드 또는 가상 HID 포인터가 연결되면 `ON`이 됩니다. |
| **사용법 유도** | `UIAccessibility.isGuidedAccessEnabled` 확인 | **단일 앱 제한 모드 탐지.** iOS 사용법 유도가 활성화된 경우 `ON`이 됩니다. |

> **일반적인 동작 요약**: 순정 기기에서 앱을 수동 실행하면 전체 `OFF`(`0/12`)로 표시됩니다. `testmanagerd`를 통해 WDA / XCTest가 연결되어 시스템에 **Automation** 상태가 나타나면 **XAM 자동화 모드**와 **AXS 자동화 활성화**가 먼저 `ON`이 되며, 이후 `/source` 조회나 요소 탐색을 수행하면 **AX 트리 스냅샷 탐지**가 `ON`으로 전환됩니다(보호 토글 ON 시 30초 차단 실행).

---

## 2. 시스템 무결성 및 후킹 탐지 ("Jailbreak Detection" 탭)

상단의 **All / Hits** 필터 스위치로 전체 경로 결과와 탐지된 항목만 전환해 볼 수 있으며, **Refresh**로 다시 스캔할 수 있습니다:

- **직접 및 간접 `svc #0x80` 시스템 콜** (`JailbreakRawSyscall.c`): 18개의 주요 경로에 대해 `libc`(`access`, `stat`)와 ARM64 인라인 직접/간접(`x16 = 0`) `SYS_access`(33), `SYS_stat64`(338)를 동시에 호출합니다. 두 `svc` 호출이 모두 `ENOENT`(2)를 반환할 때만 통과하며, `libc`와 원시 `svc` 결과가 다를 경우 유저랜드 후킹(예: RootHide) 가능성으로 표시합니다.
- **부트 인자 및 부모 PID 검증**: `sysctlnametomib` + `SYS_sysctl`(202)로 `kern.bootargs` 마커(`amfi_get_out_of_my_way`, `cs_enforcement_disable`, `pe_i_can_has_debugger`, `rd=md0`, `wdt=-1`)를 확인하고 `P_TRACED`를 검사하며, `libc getppid()`와 `SYS_getppid`(39)를 비교해 실기기에서 부모 프로세스가 `launchd`(PID 1)인지 확인합니다.

---

## 3. 터치 판별 및 보기 모드 ("Touch" 탭)

앱 시작 시 `-[UIApplication sendEvent:]`를 후킹하는 `ADTouchProbe`(`TouchProbe.m`)를 기반으로 동작합니다. 각 손가락 터치를 `UITouch` 포인터별로 분리 추적하며, 비공개 `_hidEvent` 디지타이저 필드(장/단반경 `20/21`, 압력 `10`, 접촉 `9`, Index/Identity `5/6`, `senderID`)와 `_pressure`를 읽어 `Documents/touchprobe.jsonl`에 기록합니다.

상단의 **Frames / Verdicts** 전환 스위치로 실시간 프레임 로그와 제스처 판정 결과를 전환하고, **Copy Path**로 파일 경로를 복사하거나 **Clear**로 기록을 초기화할 수 있습니다.

손가락이 화면에서 떨어질 때(`UITouchPhaseEnded` / `UITouchPhaseCancelled`), 다음 규칙으로 **Human(사람)** 또는 **Suspected Automation(자동화 의심)**을 판별합니다:

1. **반경 양자화 및 단계 변화율** (기기 `_pointsPerInch / 25.4` 기준 정규화):
   - `UITouchPhaseEnded`에서는 `majorRadius`가 `0`으로 초기화되어야 하며, 0이 아니면 탐지됩니다.
   - 다중 프레임(>= 5 프레임) 제스처에서 반경 단계 변화율이 30%를 초과하면 이상 신호로 기록됩니다.
2. **반경 허용 오차 (`majorRadiusTolerance`)**:
   - 제스처 도중 허용 오차가 변하거나, 터치 시작 시 0이 아니었다가 뗄 때 `0`으로 초기화되면 탐지됩니다.
3. **압력 및 3D Touch 하드웨어 일관성**:
   - 3D Touch 미지원 하드웨어에서 0이 아닌 `force` 또는 `_pressure`가 감지되면 탐지됩니다.
   - 3D Touch 기기에서 >= 4 프레임 동안 0이 아닌 압력이 완전히 일정하면 탐지됩니다.
4. **중복 타임스탬프**:
   - 동일 손가락 스트림 내에서 연속 프레임 간 시간 차 `dt <= 0.0001ms`가 발생하면 탐지됩니다.
5. **스와이프 운동학 (이동 거리 >= 30pt)**:
   - **등속 직선**: 5개 이상 속도 샘플에서 변동 계수 `std / mean < 15%`.
   - **가속 부재**: 중간 구간 속도가 시작 구간 속도의 `1.2`배를 넘지 못함.
   - **직선성**: 최대 횡방향 이탈 거리가 전체 길이의 `0.5%` 미만.
6. **HID `senderID` 및 제스처 간 다양성** (실제 사람 제스처 285회 기반 보정):
   - **송신자 변경**: 연속된 제스처 사이에서 `IOHIDEventGetSenderID`가 변경되면 가상 HID 이벤트 주입을 의미합니다.
   - **슬라이딩 윈도우 검사 (최근 30개 제스처)**:
     - 최근 20개 제스처의 시작 반경 단계가 모두 동일 (실제 손 오탐률 약 0.5%);
     - 최근 >= 25개의 다중 프레임 제스처(>= 3 프레임)에서 단계 전이가 전혀 없음;
     - 연속 4개의 다중 프레임 제스처(>= 4 프레임)가 완전히 동일한 단계 시퀀스를 가짐;
     - 3D Touch 기기에서 연속된 제스처의 압력 시퀀스가 완전히 동일함.

---

## 4. 스냅샷 스크래핑 방어 구조 (`AXTrap` & `AXTrap2`)

WebDriverAgent와 XCTest는 UI 요소를 찾기 위해 UIKit의 접근성 스냅샷 파이프라인에 의존하므로, 탈옥 없이 앱 레이어에서 동작하는 두 가지 방어 기법을 제공합니다:

1. **방어 1: `AXTrap` — 스냅샷 후킹 + 메인 스레드 점유 (루트 뷰 활성화)**
   - **소스**: [`AutomationDetect/AXTrap.swift`](./AutomationDetect/AXTrap.swift). [`ContentView.swift`](./AutomationDetect/ContentView.swift) 배경에 투명하고 사용자 상호작용을 가로채지 않는 뷰(`AXTrapView`)로 배치됩니다.
   - **동작 메커니즘**: `AXTrapView`에서 기존 셀렉터(`_accessibilityUserTestingChildren`)와 iOS 17+/27 스냅샷 셀렉터(`_accessibilityUserTestingChildrenCount`, `_accessibilityUserTestingElementAttributes`, `_accessibilityUserTestingSnapshotWithOptions:`, `_accessibilityUserTestingChildrenWithRange:`, `_accessibilityUserTestingSnapshotDescendantsWithAttributes:...`)를 모두 재정의하며, VoiceOver와 스위치 제어가 꺼져 있을 때의 고빈도 `accessibilityElements` 열거를 감지해 일반 사용과 보조 기능에 영향을 주지 않고 순수 `AXUIElement` 덤프까지 차단합니다. 첫 탭의 **XCTest / WDA 스냅샷 보호** 토글로 30초 차단 여부를 즉시 제어합니다.

2. **방어 2: `AXTrap2` — 100만 행 지연 로딩 `UITableView` 고갈 (내장 대안)**
   - **소스**: [`AutomationDetect/AXTrap2.swift`](./AutomationDetect/AXTrap2.swift) (`AXTrapView2`).
   - **동작 메커니즘**: 전체 화면 크기의 투명하고 비대화형인 `UITableView`에 자리 표시자 텍스트 `"·"`를 포함한 `1,000,000`개 행을 선언합니다. 일반 탐색이나 VoiceOver는 화면에 보이는 셀만 지연 생성하므로 부담이 없지만, XCUITest / WDA의 불투명(opaque) 스냅샷은 전체 행을 순차적으로 인스턴스화하려다 세션 타임아웃에 도달하게 됩니다.

---

## 프로젝트 구조

```text
AutomationDetect/
├── AutomationDetect/
│   ├── AutomationDetectApp.swift    # 진입점; ADTouchProbe sendEvent 후크 설치
│   ├── ContentView.swift            # AXTrap 및 1초 갱신 타이머가 포함된 루트 TabView
│   ├── StatusCatalog.swift          # 12개 자동화 및 환경 검사 항목 카탈로그
│   ├── StatusCore.swift             # 네이티브/비공개 API 프로브, 위험 모델 및 권장 가이드
│   ├── SystemInfoViews.swift        # 자동화 대시보드 및 AXTrap 방어 토글
│   ├── StatusDetailViews.swift      # 행 컴포넌트 및 탐지 상세 시트
│   ├── JailbreakDetection.swift     # 경로, sysctl, getppid 및 후킹 불일치 판별 엔진
│   ├── JailbreakRawSyscall.c/.h     # ARM64 직접/간접 svc #0x80 시스템 콜 프로브
│   ├── JailbreakDetectionView.swift # 탈옥 탐지 UI
│   ├── TouchProbe.m/.h              # UITouch + IOHIDEvent 프레임 캡처 및 판별 엔진
│   ├── TouchProbeView.swift         # 실시간 프레임 및 제스처 판별 UI
│   ├── AXTrap.swift / AXTrap2.swift # XCTest / WDA 스냅샷 탐지 및 스크래핑 방어
│   ├── SharedChrome.swift           # 네이티브 iOS 적응형 팔레트 및 공통 컴포넌트
│   ├── en.lproj/                    # 영어 현지화 리소스
│   └── zh-Hans.lproj/               # 중국어 간체 현지화 리소스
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

## 요구 사항 및 빌드

- Xcode가 설치된 macOS
- iOS 15.0 이상 (HID, 시스템 콜 및 자동화 테스트 검증을 위해 실기기 사용 권장)

커맨드라인 빌드:

```bash
xcodebuild -project AutomationDetect.xcodeproj \
  -scheme AutomationDetect \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  build
```

## 개인정보 보호

모든 탐지, 터치 분석 및 스크래핑 방어 검사는 기기 로컬에서만 실행됩니다. 앱에는 원격 로깅, 분석 수집 또는 네트워크 통신 기능이 전혀 포함되어 있지 않습니다.

## 라이선스

이 프로젝트는 [MIT License](./LICENSE)에 따라 배포됩니다.
