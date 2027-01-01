# AutomationDetect

[English](./README.md) | [简体中文](./README.zh-CN.md) | 繁體中文 | [日本語](./README.ja.md) | [한국어](./README.ko.md) | [Español](./README.es.md) | [Français](./README.fr.md) | [Deutsch](./README.de.md)

`AutomationDetect` 是一款專為 **WebDriverAgent (WDA)** 與 **XCTest / XCUITest** 場景打造的開源本地 iOS 自動化檢測、觸控行為判別與節點抓取防護驗證工具。應用程式採用 SwiftUI 與 Objective-C/C 實作，所有探測與防護邏輯完全在裝置本地執行，不含遠端日誌或任何網路請求。

---

## 1. 開關說明與檢測機制（「自動化」分頁，每秒更新）

### 控制開關：`XCTest / WDA 節點抓取防護`

位於首頁頂部（對應 `AXTrapConfig.enabled`，**預設開啟**）：

- **開啟（阻斷防護模式）**：一旦 WDA、XCUITest、`testmanagerd` 或高頻 `AXUIElement` 嘗試抓取介面節點樹，立即將下方「AX 節點樹抓取」置為 `ON` 並累加攔截次數，同時在主執行緒執行 `30` 秒受控忙等（超過常見 WDA/XCUITest 快照逾時），使抓取請求逾時失敗、無法取得元素樹。
- **關閉（僅記錄不阻斷模式）**：關閉主執行緒阻斷，但保留全部檢測與攔截計數——發生抓取時「AX 節點樹抓取」依然會亮起 `ON` 並計數，只是不會卡住介面。適合在不斷開自動化連線的前提下連續測試「觸摸」分頁或觀察多輪操作。

### 12 個環境與自動化檢測開關的作用與觸發條件

| 狀態開關 | 底層檢測機制 | 作用與具體觸發條件 |
| --- | --- | --- |
| **XAM 自動化模式** | 透過 `dlopen` / `dlsym` 動態解析 `AutomationMode.framework` 的 `XAMIsAutomationModeEnabled` | **系統級 `testmanagerd` 自動化總開關。** 屬於 `testmanagerd` 控制鏈路的核心標誌：只要裝置連上了 Xcode UI Testing、`xcodebuild` 或 WebDriverAgent (WDA) 等自動化工作階段，並且系統進入/顯示了 **Automation** 狀態，即使尚未開始點擊或抓取節點，該開關也會保持 **`ON`**；斷開 `testmanagerd` 工作階段並退出 Automation 模式後恢復 `OFF`。 |
| **AXS 自動化開關** | 動態解析 `libAccessibility.dylib` 中的 `_AXSAutomationEnabled` | **輔助使用自動化測試開關（`testmanagerd` / XCTest / WDA）。** 同樣屬於 `testmanagerd` 自動化工作階段標誌：只要自動化控制端建立連線、系統顯示 **Automation** 狀態並啟用輔助使用測試通路，就會常駐 **`ON`**。它反映「裝置正處於自動化工作階段連線狀態」，而下面的「AX 節點樹抓取」則用於判斷「是否真正發起過抓取節點動作」。 |
| **AX 節點樹抓取** | `AXTrapView` 覆寫傳統及 iOS 17+/27 `UserTesting` 私有介面（`_accessibilityUserTestingChildrenCount`、`_accessibilityUserTestingElementAttributes`、`_accessibilityUserTestingSnapshotWithOptions:`、`_accessibilityUserTestingChildren` 等），並在未開旁白與切換控制時偵測高頻 `accessibilityElements` 容器讀取 | **即時捕捉抓取節點樹（Page Source）動作。** 僅連著 `testmanagerd` 但未讀取控制項樹時仍為 `OFF`；一旦 WDA（如 `/source`、尋找元素）、XCUITest 或 `AXUIElement` 發起階層走訪，立刻變為 **`ON`**（保持 60 秒啟用視窗）並記錄攔截次數；若上方防護開關開啟，還會同時觸發 30 秒主執行緒阻斷。 |
| **動態函式庫注入** | 讀取 `ProcessInfo.processInfo.environment["DYLD_INSERT_LIBRARIES"]` | **檢測動態函式庫或外掛注入。** 當行程啟動環境被注入第三方 Dylib、Tweak 或 Hook 框架時變為 `ON`；乾淨原版環境為 `OFF`。 |
| **測試工作階段** | 檢查 `XCTestConfigurationFilePath`、`XCTestSessionIdentifier`、`XCInjectBundle`、`XCInjectBundleInto` 與啟動參數 `xctest` / `uitesting` | **檢測行程是否由 XCTest 測試宿主直接啟動。** 當 App 由 `xcodebuild test` / UI Testing Test Runner 直接注入並執行測試套件時變為 `ON`；若僅是由外部 WDA / `testmanagerd` 行程控制獨立打開的 App，此項通常為 `OFF`（此時主要由 `XAM` / `AXS` 亮起）。 |
| **除錯器附加** | `sysctl(CTL_KERN, KERN_PROC, KERN_PROC_PID)` 檢查 `kp_proc.p_flag & P_TRACED` | **檢測除錯器附加狀態。** 當行程被 Xcode LLDB、`debugserver` 等除錯器附加時為 `ON`；從主畫面正常獨立開啟為 `OFF`。 |
| **螢幕擷取狀態** | 讀取 `UIScreen.main.isCaptured` | **檢測螢幕擷取與視訊串流。** 系統開啟螢幕錄製、AirPlay 鏡像，或 WDA 持續拉取 MJPEG / 視訊串流進行圖色辨識時變為 `ON`。 |
| **外接顯示器** | 檢查 `UIScreen.screens.count > 1` | **檢測外接顯示環境。** 裝置連接有線/無線外接顯示器或虛擬延伸螢幕時變為 `ON`。 |
| **近期截圖事件** | 監聽 `UIApplication.userDidTakeScreenshotNotification`（觸發後維持 1.5 秒） | **捕捉系統截圖動作。** 每當觸發一次系統截圖即閃爍為 `ON` 持續 1.5 秒，可用於觀察自動化腳本是否頻繁截圖取色。 |
| **外接鍵盤** | `GameController` 框架 `GCKeyboard.coalesced != nil` | **檢測實體或虛擬 HID 鍵盤接入。** 當系統接入藍牙/有線鍵盤或注入虛擬 HID 鍵盤裝置時變為 `ON`。 |
| **外接指標裝置** | `GameController` 框架 `GCMouse.current != nil` | **檢測實體或虛擬 HID 滑鼠接入。** 當系統連接滑鼠、觸控板或虛擬 HID 指標裝置時變為 `ON`。 |
| **引導使用模式** | 讀取 `UIAccessibility.isGuidedAccessEnabled` | **檢測單一 App 鎖定狀態。** 當裝置開啟「引導使用模式」受限互動時變為 `ON`。 |

> **典型現象速覽**：實機手動打開 App 時通常全項 `OFF`（`0/12`）；一旦連上 WDA / XCTest 的 `testmanagerd` 工作階段並出現系統 **Automation** 標誌，**XAM 自動化模式** 與 **AXS 自動化開關** 會率先常駐 `ON`；當控制端進一步拉取 `/source` 或定位控制項時，**AX 節點樹抓取** 變為 `ON`（若頂部防護開關開啟則同步阻斷並逾時）。

---

## 2. 系統完整性與 Hook 檢測（「越獄檢測」分頁）

頁面頂部提供 **全部 / 僅命中** 篩選開關與 **重新整理** 按鈕，可檢視全部路徑探測明細或僅聚焦異常項目：

- **直接 / 間接 `svc #0x80` 系統呼叫**（`JailbreakRawSyscall.c`）：針對 18 個常見路徑同時透過 `libc`（`access`、`stat`）與 ARM64 內聯直接/間接（`x16 = 0`）`SYS_access`（33）及 `SYS_stat64`（338）探測。唯有兩項 `svc` 均回傳 `ENOENT`（2）才判為通過；若 `libc` 與原始 `svc` 結果不一致，則標記為潛在使用者態 Hook（例如 RootHide）。
- **開機參數與父行程查驗**：透過 `sysctlnametomib` 搭配 `SYS_sysctl`（202）檢查 `kern.bootargs` 標記（`amfi_get_out_of_my_way`、`cs_enforcement_disable`、`pe_i_can_has_debugger`、`rd=md0`、`wdt=-1`），驗證 `P_TRACED`，並比對 `libc getppid()` 與 `SYS_getppid`（39），在實機上確認父行程為 `launchd`（PID 1）。

---

## 3. 觸控判別與模式開關（逐幀 `UITouch` + `IOHIDEvent`，「觸摸」分頁）

由 `ADTouchProbe`（`TouchProbe.m`）驅動，在應用啟動時掛鉤 `-[UIApplication sendEvent:]`，依 `UITouch` 指標分軌追蹤每個觸控流，讀取私有 `_hidEvent` 數位板欄位（長/短半徑 `20/21`、壓力 `10`、接觸 `9`、Index/Identity `5/6`、`senderID`）與私有 `_pressure`，並將 JSONL 日誌寫入 `Documents/touchprobe.jsonl`。

頂部切換開關可在 **逐幀（Frames）** 與 **判定（Verdicts）** 檢視間切換，並提供 **複製路徑** 與 **清空** 操作。

當手指離屏（`UITouchPhaseEnded` / `UITouchPhaseCancelled`）時，依下列規則綜合判定為「真人」或「疑似自動化」：

1. **半徑量化與級距跳變**（依據裝置 `_pointsPerInch / 25.4` 換算）：
   - `UITouchPhaseEnded` 必須將 `majorRadius` 歸零；離屏半徑非零即觸發異常。
   - 多幀手勢（>= 5 幀）中半徑檔位變動率 > 30% 即標記異常。
2. **半徑容差（`majorRadiusTolerance`）**：
   - 同一手勢中容差發生變化，或落指非零而離屏歸零即標記異常。
3. **壓力與 3D Touch 硬體一致性**：
   - 不支援 3D Touch 的裝置出現非零 `force` 或 `_pressure` 即觸發異常。
   - 支援 3D Touch 的裝置於 >= 4 幀期間壓力非零且完全恆定即標記異常。
4. **重複時間戳記**：
   - 同一手指序列內出現 `dt <= 0.0001ms` 的連續幀即標記異常。
5. **滑動軌跡動力學特徵（位移 >= 30pt）**：
   - **等速直線**：>= 5 個速度樣本的變異係數 `std / mean < 15%`。
   - **缺乏加速**：中段速度未超過起始段速度的 `1.2` 倍。
   - **線性度**：最大橫向偏移量小於總長度的 `0.5%`。
6. **HID `senderID` 與跨手勢多樣性**（基於 285 次真人手勢標定）：
   - **發送端切換**：相鄰手勢間 `IOHIDEventGetSenderID` 改變，代表存在虛擬 HID 事件注入。
   - **滑動視窗檢查（最近 30 次手勢）**：
     - 最近 20 次手勢起始半徑檔位完全相同（真人誤判率約 0.5%）；
     - 最近 >= 25 次多幀手勢（>= 3 幀）零檔位切換；
     - 連續 4 次多幀手勢（>= 4 幀）擁有完全相同的檔位序列；
     - 3D Touch 裝置連續手勢壓力序列完全相同。

---

## 4. 節點抓取防護實作方案（`AXTrap` 與 `AXTrap2`）

針對 WebDriverAgent 與 XCTest 仰賴 UIKit 無障礙快照流程擷取元素的特性，專案提供兩種無需越獄的應用層防護方案：

1. **方案一：`AXTrap` — 快照攔截 + 主執行緒阻斷（已於根視圖啟用）**
   - **原始碼**：[`AutomationDetect/AXTrap.swift`](./AutomationDetect/AXTrap.swift)，以透明且不攔截互動的視圖（`AXTrapView`）掛載於 [`ContentView.swift`](./AutomationDetect/ContentView.swift) 背景。
   - **運作原理**：在 `AXTrapView` 上同時覆寫傳統入口（`_accessibilityUserTestingChildren`）與 iOS 17+/27 快照選擇器（`_accessibilityUserTestingChildrenCount`、`_accessibilityUserTestingElementAttributes`、`_accessibilityUserTestingSnapshotWithOptions:`、`_accessibilityUserTestingChildrenWithRange:`、`_accessibilityUserTestingSnapshotDescendantsWithAttributes:...`），並在確認未開啟旁白與切換控制時監測高頻 `accessibilityElements` 容器列舉（阻斷純 `AXUIElement` 抓取模式而不影響正常使用或無障礙輔助功能），由首頁的 **XCTest / WDA 節點抓取防護** 開關即時控制是否執行 30 秒阻斷。

2. **方案二：`AXTrap2` — 百萬列惰性 `UITableView` 資源耗盡（內建備選方案）**
   - **原始碼**：[`AutomationDetect/AXTrap2.swift`](./AutomationDetect/AXTrap2.swift)（`AXTrapView2`）。
   - **運作原理**：於底層掛載全螢幕透明且停用互動的 `UITableView`，回報 `1,000,000` 列並提供帶有佔位符 `"·"` 的透明 Cell。一般瀏覽與旁白僅會惰性具現化螢幕可見列而毫無負擔，而 XCUITest / WDA 的完整 opaque 快照會逐列嘗試具現化百萬級 Cell 直到工作階段逾時。

---

## 專案結構

```text
AutomationDetect/
├── AutomationDetect/
│   ├── AutomationDetectApp.swift    # 進入點；安裝 ADTouchProbe sendEvent 掛鉤
│   ├── ContentView.swift            # 根 TabView，掛載 AXTrap 與 1 秒定時重新整理
│   ├── StatusCatalog.swift          # 12 項自動化與環境檢測目錄
│   ├── StatusCore.swift             # 原生/私有 API 探測、風險模型與建議對應
│   ├── SystemInfoViews.swift        # 自動化總覽與 AXTrap 防護開關
│   ├── StatusDetailViews.swift      # 列表列元件與檢測詳情頁
│   ├── JailbreakDetection.swift     # 路徑、sysctl、getppid 與 Hook 差異比對引擎
│   ├── JailbreakRawSyscall.c/.h     # ARM64 直接/間接 svc #0x80 探測
│   ├── JailbreakDetectionView.swift # 越獄檢測介面
│   ├── TouchProbe.m/.h              # UITouch + IOHIDEvent 逐幀採集與判定引擎
│   ├── TouchProbeView.swift         # 即時幀資料與手勢判定介面
│   ├── AXTrap.swift / AXTrap2.swift # XCTest / WDA 快照檢測與反抓取防護
│   ├── SharedChrome.swift           # 原生 iOS 自適應色板與共用元件
│   ├── en.lproj/                    # 英文在地化資源
│   └── zh-Hans.lproj/               # 簡體中文在地化資源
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

## 環境需求與建置

- 安裝 Xcode 的 macOS
- iOS 15.0 或以上版本（建議於實機執行以完整驗證 HID、系統呼叫與自動化測試）

命令列建置方式：

```bash
xcodebuild -project AutomationDetect.xcodeproj \
  -scheme AutomationDetect \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  build
```

## 隱私權說明

所有檢測、觸控分析與反抓取檢查皆在裝置本地執行。本應用程式不包含任何遠端日誌、分析統計或網路傳輸。

## 授權條款

本專案採用 [MIT License](./LICENSE) 授權。
