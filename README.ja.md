# AutomationDetect

[English](./README.md) | [简体中文](./README.zh-CN.md) | [繁體中文](./README.zh-TW.md) | 日本語 | [한국어](./README.ko.md) | [Español](./README.es.md) | [Français](./README.fr.md) | [Deutsch](./README.de.md)

`AutomationDetect` は、**WebDriverAgent (WDA)** および **XCTest / XCUITest** 向けのオープンソースなローカル iOS 自動化検知・タッチ/HID 挙動解析・アクセシビリティツリー取得防御検証ツールです。SwiftUI と Objective-C/C で構築されており、すべてのプローブと防御処理は端末内のみで完結し、リモートログ送信やネットワーク通信を一切行いません。

---

## 1. 各スイッチの役割と検知メカニズム（「Automation」タブ、1秒更新）

### 操作スイッチ：`XCTest / WDA スナップショット保護`

ホーム画面上部に配置されています（`AXTrapConfig.enabled`、**初期状態 ON**）：

- **ON（ブロック防御モード）**：WDA、XCUITest、`testmanagerd`、または高頻度な `AXUIElement` が UI 階層ツリーを取得しようとすると、下の **AX ツリースナップショット検知** を即座に `ON` にして捕捉回数を加算し、同時にメインスレッドを `30` 秒間ビジーウェイトで占有します（WDA/XCUITest のスナップショットタイムアウトを超過させるため、相手側はノードを取得できません）。
- **OFF（検知のみモード）**：メインスレッドのブロックを無効化し、検知とカウントのみを維持します。ツリー取得時には引き続き **AX ツリースナップショット検知** が `ON` になり記録されますが、UI は停止しません。自動接続を維持したまま **Touch** タブで連続タッチテストを行う際に使用します。

### 12 個のステータススイッチの役割と発火条件

| スイッチ | 内部実装 | 役割・発火タイミング |
| --- | --- | --- |
| **XAM 自動化モード** | `dlopen` / `dlsym` で `AutomationMode.framework` の `XAMIsAutomationModeEnabled` を動的解決 | **システムレベルの `testmanagerd` チャネルフラグ。** Xcode UI Testing、`xcodebuild`、または WDA などの `testmanagerd` 経由のセッションが接続され、端末側が **Automation** 状態になると、操作やツリー取得前でも自動的に **`ON`** になります。接続を終了し Automation モードを抜けると `OFF` に戻ります。 |
| **AXS 自動化状態** | `libAccessibility.dylib` から `_AXSAutomationEnabled` を動的解決 | **アクセシビリティ自動化状態フラグ（`testmanagerd` / XCTest / WDA）。** 同じく `testmanagerd` セッションが確立され **Automation** 状態が有効になると常時 **`ON`** になります。下の「AX ツリースナップショット検知」と異なり、ツリーダンプの瞬間だけでなく接続セッション中ずっと有効状態を示します。 |
| **AX ツリースナップショット検知** | `AXTrapView` が `UserTesting` セレクタ（`_accessibilityUserTestingChildrenCount`、`_accessibilityUserTestingElementAttributes`、`_accessibilityUserTestingSnapshotWithOptions:`、`_accessibilityUserTestingChildren` 等）をフックし、VoiceOver/スイッチコントロール無効時の高頻度 `accessibilityElements` 列挙を監視 | **実際の UI ツリー / Page Source 取得を捕捉。** `testmanagerd` に接続しただけでは `OFF` のままで、WDA（`/source` や要素検索）、XCUITest、`AXUIElement` が実際に階層走査を実行した瞬間に **`ON`**（60秒保持）となり捕捉回数がカウントされます。上の保護スイッチが ON の場合は同時に30秒ブロックが発動します。 |
| **動的ライブラリ注入** | `ProcessInfo.processInfo.environment["DYLD_INSERT_LIBRARIES"]` を検査 | **動的ライブラリや Tweak 注入の検知。** 外部の dylib やフックフレームワークがプロセスに注入されていると `ON`、クリーンな通常起動時は `OFF` になります。 |
| **テストセッション** | `XCTestConfigurationFilePath`、`XCTestSessionIdentifier`、`XCInjectBundle`、`XCInjectBundleInto` および起動引数の `xctest` / `uitesting` を確認 | **XCTest ランナーからの直接起動・バンドル注入を検知。** `xcodebuild test` 等により対象アプリ自体がテストランナーとして起動された場合に `ON`。外部 WDA / `testmanagerd` が通常のアプリを操作している場合は原則 `OFF`（代わりに `XAM` と `AXS` が `ON`）となります。 |
| **デバッガ接続** | `sysctl(CTL_KERN, KERN_PROC, KERN_PROC_PID)` で `kp_proc.p_flag & P_TRACED` を確認 | **デバッガ接続の検知。** LLDB や `debugserver` 等のデバッガがアタッチされていると `ON`、ホーム画面からの通常起動時は `OFF` になります。 |
| **画面キャプチャ** | `UIScreen.main.isCaptured` を読み取り | **画面収録・映像ストリームの検知。** 画面収録、AirPlay ミラーリング、または WDA による MJPEG / 動画キャプチャストリーム稼働中に `ON` になります。 |
| **外部ディスプレイ** | `UIScreen.screens.count > 1` を確認 | **セカンダリディスプレイ接続の検知。** 有線/無線の外部モニターや仮想ミラー画面が接続されると `ON` になります。 |
| **直近のスクリーンショット** | `UIApplication.userDidTakeScreenshotNotification` を監視（1.5秒表示） | **システムスクリーンショットの検知。** スクリーンショット撮影が行われると 1.5 秒間 `ON` に点灯し、画像ベース自動化のポーリング等を判別できます。 |
| **外部キーボード** | `GameController` フレームワーク `GCKeyboard.coalesced != nil` | **物理/仮想 HID キーボードの検知。** Bluetooth/有線キーボードまたは仮想 HID キーボードが接続されると `ON` になります。 |
| **外部ポインタデバイス** | `GameController` フレームワーク `GCMouse.current != nil` | **物理/仮想 HID マウスの検知。** マウス、トラックパッド、または仮想 HID ポインタが接続されると `ON` になります。 |
| **アクセスガイド** | `UIAccessibility.isGuidedAccessEnabled` を読み取り | **単一アプリ制限モードの検知。** iOS のアクセスガイドが有効な場合に `ON` になります。 |

> **典型的な状態変化**：通常の手動起動時はすべて `OFF`（`0/12`）です。`testmanagerd` 経由で WDA / XCTest が接続しシステムに **Automation** が表示されると、まず **XAM 自動化モード** と **AXS 自動化状態** が `ON` になります。さらに `/source` 取得や要素検索が走ると **AX ツリースナップショット検知** が `ON` になり（保護スイッチが ON なら30秒ブロックが動作します）。

---

## 2. システム整合性・フック検知（「Jailbreak Detection」タブ）

上部の **All / Hits** フィルターで全項目表示とヒット項目のみの表示を切り替え、**Refresh** で再スキャンできます：

- **直接 / 間接 `svc #0x80` システムコール**（`JailbreakRawSyscall.c`）：18 個の一般的なパスに対し、`libc`（`access`、`stat`）および ARM64 インライン直接/間接（`x16 = 0`）`SYS_access`（33）と `SYS_stat64`（338）の両方で検証します。両方の `svc` 呼び出しが `ENOENT`（2）を返した場合のみ合格とし、`libc` と生システムコール間の不一致をユーザーランドフック（RootHide 等）の兆候として報告します。
- **ブート引数と親プロセス確認**：`sysctlnametomib` + `SYS_sysctl`（202）で `kern.bootargs`（`amfi_get_out_of_my_way`、`cs_enforcement_disable`、`pe_i_can_has_debugger`、`rd=md0`、`wdt=-1`）を確認し、`P_TRACED` の検証と `libc getppid()` / `SYS_getppid`（39）の比較により実機上の親プロセスが `launchd`（PID 1）であることを検証します。

---

## 3. タッチ判定と表示切替（「Touch」タブ）

`ADTouchProbe`（`TouchProbe.m`）により起動時に `-[UIApplication sendEvent:]` をフックし、`UITouch` ポインタごとにタッチストリームを分離追跡します。非公開 `_hidEvent` デジタイザフィールド（長/短半径 `20/21`、筆圧 `10`、接触 `9`、Index/Identity `5/6`、`senderID`）と `_pressure` を読み取り、`Documents/touchprobe.jsonl` に記録します。

上部の **Frames / Verdicts** 切替スイッチでリアルタイムフレーム一覧とジェスチャ判定一覧を切り替え、**Copy Path** でログパスをコピー、**Clear** でログとカウンタをリセットできます。

指が離れると（`UITouchPhaseEnded` / `UITouchPhaseCancelled`）、以下のルールにより **Human（人間）** または **Suspected Automation（自動化の疑い）** を判定します：

1. **半径量子化とティア変動**（端末の `_pointsPerInch / 25.4` で正規化）：
   - `UITouchPhaseEnded` では `majorRadius` が `0` に戻る必要があり、離指時に非ゼロの場合は検出対象となります。
   - 複数フレーム（>= 5 フレーム）のジェスチャで半径ティア変化率が 30% を超える場合にフラグを立てます。
2. **半径トレランス（`majorRadiusTolerance`）**：
   - ジェスチャ途中でトレランスが変化した場合、または着指時に非ゼロで離指時に `0` にリセットされた場合にフラグを立てます。
3. **筆圧と 3D Touch ハードウェア整合性**：
   - 3D Touch 非対応ハードウェアで非ゼロの `force` または `_pressure` が観測された場合に検出します。
   - 3D Touch 対応端末で >= 4 フレームにわたり非ゼロの筆圧が完全に一定である場合にフラグを立てます。
4. **重複タイムスタンプ**：
   - 同一指ストリーム内で連続フレーム間の時間差 `dt <= 0.0001ms` が発生した場合にフラグを立てます。
5. **スワイプ動力学（移動距離 >= 30pt）**：
   - **等速直線**：5 サンプル以上の速度で変動係数 `std / mean < 15%`。
   - **加速欠如**：中盤区間の速度が初動区間の `1.2` 倍を上回らない。
   - **直線性**：最大横方向逸脱が総移動距離の `0.5%` 未満。
6. **HID `senderID` とジェスチャ間の多様性**（285 回の実手ジェスチャでキャリブレーション済み）：
   - **送信元切り替え**：連続するジェスチャ間で `IOHIDEventGetSenderID` が変化する場合、仮想 HID イベント注入を示唆します。
   - **スライディングウィンドウ検査（直近 30 ジェスチャ）**：
     - 直近 20 ジェスチャの開始半径ティアがすべて同一（実手での誤検知率約 0.5%）；
     - 直近 >= 25 回の複数フレームジェスチャ（>= 3 フレーム）でティア遷移がゼロ；
     - 連続 4 回の複数フレームジェスチャ（>= 4 フレーム）のティア配列が完全一致；
     - 3D Touch 端末における連続ジェスチャの筆圧配列が完全一致。

---

## 4. アクセシビリティツリー取得防御（`AXTrap` & `AXTrap2`）

WebDriverAgent と XCTest は UIKit のアクセシビリティスナップショットパイプラインを利用して要素を取得するため、脱獄不要のアプリ層防御を 2 種類実装しています：

1. **防御 1: `AXTrap` — スナップショットフック + メインスレッド占有（ルートビューで有効）**
   - **ソース**：[`AutomationDetect/AXTrap.swift`](./AutomationDetect/AXTrap.swift)。透明かつ操作を妨げないビュー（`AXTrapView`）として [`ContentView.swift`](./AutomationDetect/ContentView.swift) の背面に配置されます。
   - **動作原理**：`AXTrapView` 上で従来のセレクタ（`_accessibilityUserTestingChildren`）と iOS 17+/27 向けスナップショットセレクタ（`_accessibilityUserTestingChildrenCount`、`_accessibilityUserTestingElementAttributes`、`_accessibilityUserTestingSnapshotWithOptions:`、`_accessibilityUserTestingChildrenWithRange:`、`_accessibilityUserTestingSnapshotDescendantsWithAttributes:...`）をすべてオーバーライドします。さらに VoiceOver とスイッチコントロールが無効な状態での高頻度な `accessibilityElements` 列挙を監視して純粋な `AXUIElement` 取得モードも遮断し、最初のタブの **XCTest / WDA スナップショット保護** トグルで 30 秒ブロックの有効・無効を切り替えられます。

2. **防御 2: `AXTrap2` — 100 万行遅延ロード `UITableView` による枯渇防御（同梱代替方式）**
   - **ソース**：[`AutomationDetect/AXTrap2.swift`](./AutomationDetect/AXTrap2.swift)（`AXTrapView2`）。
   - **動作原理**：全画面・透明・操作無効の `UITableView` に `1,000,000` 行とプレースホルダ文字 `"·"` を設定します。通常操作や VoiceOver では画面内の可視セルのみが遅延生成されるため負荷は皆無ですが、XCUITest / WDA の不透明（opaque）スナップショットは全行を順次インスタンス化しようとしてセッションタイムアウトを引き起こします。

---

## プロジェクト構成

```text
AutomationDetect/
├── AutomationDetect/
│   ├── AutomationDetectApp.swift    # エントリポイント；ADTouchProbe sendEvent フックを登録
│   ├── ContentView.swift            # AXTrap と 1秒更新タイマーを備えたルート TabView
│   ├── StatusCatalog.swift          # 12 項目の自動化・環境チェックカタログ
│   ├── StatusCore.swift             # ネイティブ/非公開 API プローブ、リスクモデルと推奨事項
│   ├── SystemInfoViews.swift        # Automation ダッシュボードと AXTrap 防護トグル
│   ├── StatusDetailViews.swift      # リスト行コンポーネントと検知詳細シート
│   ├── JailbreakDetection.swift     # パス、sysctl、getppid およびフック差分検証エンジン
│   ├── JailbreakRawSyscall.c/.h     # ARM64 直接/間接 svc #0x80 プローブ
│   ├── JailbreakDetectionView.swift # 脱獄検知 UI
│   ├── TouchProbe.m/.h              # UITouch + IOHIDEvent フレーム収集・判定エンジン
│   ├── TouchProbeView.swift         # リアルタイムフレーム・ジェスチャ判定 UI
│   ├── AXTrap.swift / AXTrap2.swift # XCTest / WDA スナップショット検知・取得防御
│   ├── SharedChrome.swift           # ネイティブ iOS アダプティブパレット・共通 UI コンポーネント
│   ├── en.lproj/                    # 英語ローカライズ
│   └── zh-Hans.lproj/               # 簡体字中国語ローカライズ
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

## 動作要件とビルド

- Xcode がインストールされた macOS
- iOS 15.0 以降（HID、システムコール、自動化テストの完全な検証には実機推奨）

コマンドラインからのビルド：

```bash
xcodebuild -project AutomationDetect.xcodeproj \
  -scheme AutomationDetect \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  build
```

## プライバシー

すべての検知、タッチ解析、および取得防御チェックは端末内のみで完結します。本アプリにはリモートログ送信、アナリティクス、またはネットワーク通信機能は含まれていません。

## ライセンス

本プロジェクトは [MIT License](./LICENSE) のもとで公開されています。
