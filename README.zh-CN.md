# AutomationDetect

[English](./README.md) | 简体中文 | [繁體中文](./README.zh-TW.md) | [日本語](./README.ja.md) | [한국어](./README.ko.md) | [Español](./README.es.md) | [Français](./README.fr.md) | [Deutsch](./README.de.md)

`AutomationDetect` 是一个面向 **WebDriverAgent (WDA)** 与 **XCTest / XCUITest** 场景的开源本地 iOS 自动化检测、触控行为判别与节点抓取防护验证工具。应用基于 SwiftUI 与 Objective-C/C 实现，所有探测与防护逻辑均在设备本地运行，不包含远端日志或任何网络请求，适用于验证 WDA、XCTest 及虚拟 HID 框架在真机上的特征暴露面与反抓取对抗效果。

---

## 1. 开关说明与检测原理（「自动化」标签页，每秒刷新）

### 控制开关：`XCTest / WDA 节点抓取防护`

位于首页顶部（对应 `AXTrapConfig.enabled`，**默认开启**）：

- **开启（阻断防护模式）**：一旦 WDA、XCUITest、`testmanagerd` 或纯 `AXUIElement` 尝试抓取界面节点树，立即将下方「AX 节点树抓取」置为 `ON` 并累加拦截次数，同时在主线程执行 `30` 秒受控忙等（超过常见 WDA/XCUITest 快照超时），令抓树请求超时失败、无法获取元素树。
- **关闭（仅记录不阻断模式）**：关闭主线程阻断，但保留全部检测与拦截计数——发生抓树时「AX 节点树抓取」依然会亮起 `ON` 并计数，只是不会卡住界面。适合在不断开自动化连接的前提下连续测试「触摸」页或观察多轮操作。

### 12 个环境与自动化检测开关的作用与触发条件

| 状态开关 | 底层检测机制 | 作用与具体触发条件 |
| --- | --- | --- |
| **XAM 自动化模式** | 通过 `dlopen` / `dlsym` 动态解析 `AutomationMode.framework` 的 `XAMIsAutomationModeEnabled` | **系统级 `testmanagerd` 自动化总开关。** 属于 `testmanagerd` 控制链路的核心标志：只要设备连上了 Xcode UI Testing、`xcodebuild` 或 WebDriverAgent (WDA) 等自动化会话，并且系统进入/显示了 **Automation** 状态，即使还没开始点击或抓节点，该开关也会保持 **`ON`**；断开 `testmanagerd` 会话并退出 Automation 模式后恢复 `OFF`。 |
| **AXS 自动化开关** | 动态解析 `libAccessibility.dylib` 中的 `_AXSAutomationEnabled` | **辅助功能自动化测试开关（`testmanagerd` / XCTest / WDA）。** 同样属于 `testmanagerd` 自动化会话标志：只要自动化控制端建立连接、系统显示 **Automation** 状态并激活无障碍测试通路，就会常驻 **`ON`**。它表示“设备当前正处于自动化会话接入状态”，而下面的「AX 节点树抓取」则用于判断“是否真正发起过抓节点行为”。 |
| **AX 节点树抓取** | `AXTrapView` 覆盖传统及 iOS 17+/27 `UserTesting` 私有接口（`_accessibilityUserTestingChildrenCount`、`_accessibilityUserTestingElementAttributes`、`_accessibilityUserTestingSnapshotWithOptions:`、`_accessibilityUserTestingChildren` 等），并在未开 VoiceOver 与切换控制时监测高频 `accessibilityElements` 容器读取 | **实时捕捉抓节点树（Page Source）动作。** 仅连着 `testmanagerd` 但未读取控件树时仍为 `OFF`；一旦 WDA（如 `/source`、查找元素）、XCUITest 或 `AXUIElement` 发起层级遍历，立刻变为 **`ON`**（保持 60 秒激活窗口）并记录拦截次数；若上方防护开关为开启状态，还会同时触发 30 秒主线程阻断。 |
| **动态库注入环境** | 读取 `ProcessInfo.processInfo.environment["DYLD_INSERT_LIBRARIES"]` | **检测动态库或插件注入。** 当进程启动环境被注入第三方 Dylib、越狱 Tweak 或 Hook 框架时变为 `ON`；干净原版环境为 `OFF`。 |
| **测试会话环境** | 检查 `XCTestConfigurationFilePath`、`XCTestSessionIdentifier`、`XCInjectBundle`、`XCInjectBundleInto` 及启动参数 `xctest` / `uitesting` | **检测进程是否由 XCTest 测试宿主直接拉起。** 当 App 由 `xcodebuild test` / UI Testing Test Runner 直接注入并运行测试包时变为 `ON`；若只是外部 WDA / `testmanagerd` 进程控制独立打开的 App，本项通常为 `OFF`（此时主要由 `XAM` / `AXS` 亮起）。 |
| **调试器附加** | `sysctl(CTL_KERN, KERN_PROC, KERN_PROC_PID)` 检查 `kp_proc.p_flag & P_TRACED` | **检测调试器附加状态。** 当进程被 Xcode LLDB、`debugserver` 等调试器附加时为 `ON`；从手机桌面正常独立点击打开为 `OFF`。 |
| **画面采集状态** | 读取 `UIScreen.main.isCaptured` | **检测屏幕采集与视频流。** 系统开启录屏、AirPlay 镜像，或 WDA 持续拉取 MJPEG / 视频屏幕流进行图色识别时变为 `ON`。 |
| **外接显示屏** | 检查 `UIScreen.screens.count > 1` | **检测外接显示环境。** 设备连接有线/无线外接显示器或虚拟扩展屏幕时变为 `ON`。 |
| **最近截图事件** | 监听 `UIApplication.userDidTakeScreenshotNotification`（触发后维持 1.5 秒） | **捕捉系统截屏动作。** 每当触发一次系统截屏即闪烁为 `ON` 持续 1.5 秒，可用于观察自动化脚本是否在高频截图取色。 |
| **外接键盘** | `GameController` 框架 `GCKeyboard.coalesced != nil` | **检测物理或虚拟 HID 键盘接入。** 当系统接入蓝牙/有线键盘或注入虚拟 HID 键盘设备时变为 `ON`。 |
| **外接指针设备** | `GameController` 框架 `GCMouse.current != nil` | **检测物理或虚拟 HID 鼠标接入。** 当系统连接鼠标、触控板或虚拟 HID 指针设备时变为 `ON`。 |
| **引导式访问** | 读取 `UIAccessibility.isGuidedAccessEnabled` | **检测单应用锁定状态。** 当设备开启“引导式访问”受限交互模式时变为 `ON`。 |

> **典型现象速览**：真机手动打开 App 时通常全项 `OFF`（`0/12`）；一旦连上 WDA / XCTest 的 `testmanagerd` 会话并出现系统 **Automation** 标识，**XAM 自动化模式** 与 **AXS 自动化开关** 会率先常驻 `ON`；当控制端进一步拉取 `/source` 或定位控件时，**AX 节点树抓取** 变为 `ON`（若顶部防护开关开启则同步阻断返回超时）。

---

## 2. 系统完整性与 Hook 对抗（「越狱检测」标签页）

页面顶部提供 **全部 / 仅命中** 筛选开关及 **刷新** 按钮，用于查看所有路径探测明细或只聚焦异常结果：

- **直接 / 间接 `svc #0x80` 系统调用**（`JailbreakRawSyscall.c`）：对 18 条常见越狱/工具路径同时发起 `libc`（`access`、`stat`）与 ARM64 内联直接/间接（`x16 = 0`）`SYS_access`（33）、`SYS_stat64`（338）探测。两者均返回 `ENOENT`（2）才判为通过；若 `libc` 返回 `ENOENT` 而原始 `svc` 返回存在或其它错误，则标记为 **可能被 Hook**（如 RootHide 仅在用户态篡改 libc 的场景）。
- **内核参数与父进程核验**：通过 `sysctlnametomib("kern.bootargs")` 配合 `SYS_sysctl`（202）检查 `amfi_get_out_of_my_way`、`cs_enforcement_disable`、`pe_i_can_has_debugger`、`rd=md0`、`wdt=-1` 等引导标记；检查 `P_TRACED` 调试标志；通过 `SYS_getppid`（39）核验真机父进程是否为 `launchd`（PID 1）及是否与 `libc getppid()` 一致。

---

## 3. 触摸判别与模式开关（逐帧 `UITouch` + `IOHIDEvent`，「触摸」标签页）

由 `ADTouchProbe`（`TouchProbe.m`）驱动，在 App 启动时 Hook `-[UIApplication sendEvent:]`，按 `UITouch` 指针分轨采集逐帧触控数据，通过私有 `_hidEvent` 读取 IOKit `IOHIDEvent` digitizer 字段（长/短半径 `20/21`、压感 `10`、接触 `9`、Index/Identity `5/6`、`senderID`）及私有 `_pressure`，同步写入 `Documents/touchprobe.jsonl`。

顶部切换开关可在 **逐帧（Frames）** 与 **判定（Verdicts）** 视图间切换，配合 **复制路径** 导出 JSONL 文件位置、**清空** 重置日志与计数。

当单指手势结束（`UITouchPhaseEnded` / `UITouchPhaseCancelled`）时，依据以下规则综合判定「真人」或「疑似自动化」：

1. **接触面半径网格与跳变规则**（基于屏幕 `_pointsPerInch / 25.4` 换算 mm 档位）：
   - 正常抬手结束帧（`UITouchPhaseEnded`）的长半径 `majorRadius` 必须归 `0`，抬手帧半径未归 `0` 直接判为疑似自动化。
   - 多帧（>= 5 帧）手势内档位逐帧乱跳（变档率 > 30%）判为异常；同时统计非整档或半径为 `0` 的帧数。
2. **容差异常（`majorRadiusTolerance`）**：
   - 同一手势内 `majorRadiusTolerance` 发生变化，或抬手帧容差被异常清零而首帧非零，判为异常。
3. **压力与 3D Touch 硬件校验**：
   - 非 3D Touch 机型出现非零 `force` 或 `_pressure` 判为疑似自动化。
   - 支持 3D Touch 的机型在多帧（>= 4 帧）下压力恒定不变且非零，判为压力整段恒定异常。
4. **帧间隔与重复帧**：
   - 仅在同一手指内部计算相邻帧时间间隔，出现 `dt <= 0.0001ms` 的同时间戳重复帧即判定异常。
5. **滑动轨迹动力学特征（位移 >= 30pt）**：
   - **匀速直线**：速度样本 >= 5 且变异系数 `std / mean < 15%` 判定为机器匀速。
   - **加减速曲线**：将速度分段后，中段最高均速不高于起段 `1.2` 倍（起步无加速）判定为异常。
   - **横向偏移**：整段轨迹最大横向偏移占总长度比例 `< 0.5%` 判定为机械直线。
6. **HID 发送端身份与跨手势序列多样性**（基于 285 次真手手势标定）：
   - **HID `senderID` 跳变**：相邻手势的 `IOHIDEventGetSenderID` 发生变化（真机触摸屏驱动 ID 稳定，虚拟 HID 注入常产生不同 senderID）。
   - **跨手势重复性（近 30 手势滑动窗口）**：
     - 近 20 个手势起手档位完全单一（真手出现概率约 0.5%）；
     - 近 >= 25 个多帧手势（>= 3 帧）无一发生变档（真手约 17% 存在变档）；
     - 连续 4 个多帧手势（>= 4 帧）档位序列完全一致；
     - 3D Touch 机型连续手势压力序列完全一致。

---

## 4. 节点抓取防护实现方案（`AXTrap` 与 `AXTrap2`）

针对 WebDriverAgent / XCUITest 依赖无障碍层级快照（Accessibility Snapshot）定位元素并执行自动化的特性，项目提供了两种无需越狱、纯 App 层生效的反抓取防护方案：

1. **方案一：`AXTrap` — 私有测试节点枚举钩子 + 主线程阻断（当前根视图已挂载）**
   - **实现位置**：[`AutomationDetect/AXTrap.swift`](./AutomationDetect/AXTrap.swift)，作为透明、不拦截用户交互的 `AXTrapView` 挂载在 [`ContentView.swift`](./AutomationDetect/ContentView.swift) 根视图背景。
   - **防护原理**：在 `AXTrapView` 上同时覆盖传统入口（`_accessibilityUserTestingChildren`）与 iOS 17+/27 新版快照接口（`_accessibilityUserTestingChildrenCount`、`_accessibilityUserTestingElementAttributes`、`_accessibilityUserTestingSnapshotWithOptions:`、`_accessibilityUserTestingChildrenWithRange:`、`_accessibilityUserTestingSnapshotDescendantsWithAttributes:...`），并在确认未开启 VoiceOver 与切换控制的前提下识别高频 `accessibilityElements` 容器枚举（兼顾阻断纯 `AXUIElement` 抓节点模式，且不影响正常点击操作与盲人辅助功能），通过首页的 **XCTest / WDA 节点抓取防护** 开关实时控制是否执行 30 秒阻断。

2. **方案二：`AXTrap2` — 超大规模惰性列表快照耗尽（内置备选）**
   - **实现位置**：[`AutomationDetect/AXTrap2.swift`](./AutomationDetect/AXTrap2.swift)（`AXTrapView2`）。
   - **防护原理**：在视图树底层挂载全屏透明、禁交互的 `UITableView`，数据源声明 `1,000,000` 行并返回带占位字符（`"·"`）的透明 Cell。普通用户和 VoiceOver 仅惰性实例化屏幕上可见的十几行，完全无感；而 XCUITest / WDA 的 opaque 完整快照会逐行尝试实例化百万级 Cell，从而拖垮或耗尽快照会话超时时间。

---

## 项目结构

```text
AutomationDetect/
├── AutomationDetect/
│   ├── AutomationDetectApp.swift    # 入口，安装 ADTouchProbe SendEvent Hook
│   ├── ContentView.swift            # 根 TabView，挂载 AXTrap 与 1 秒定时刷新
│   ├── StatusCatalog.swift          # 12 项自动化与环境检测目录
│   ├── StatusCore.swift             # 底层探测函数、风险模型与建议映射
│   ├── SystemInfoViews.swift        # 「自动化」主界面与 AXTrap 开关
│   ├── StatusDetailViews.swift      # 检测行视图与详情页
│   ├── JailbreakDetection.swift     # 越狱、sysctl、getppid、Hook 对照引擎
│   ├── JailbreakRawSyscall.c/.h     # ARM64 svc #0x80 直接/间接系统调用实现
│   ├── JailbreakDetectionView.swift # 「越狱检测」界面
│   ├── TouchProbe.m/.h              # UITouch + IOHIDEvent 逐帧采集与手势判定
│   ├── TouchProbeView.swift         # 「触摸」实时帧流与判定展示页
│   ├── AXTrap.swift / AXTrap2.swift # XCTest / WDA 节点快照检测与防抓取实现
│   ├── SharedChrome.swift           # 苹果原生自适应样式与通用组件
│   ├── en.lproj/                    # 英文资源
│   └── zh-Hans.lproj/               # 简体中文资源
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

## 环境要求与构建

- macOS 与 Xcode
- iOS 15.0 或更高版本（建议在真机运行以完整验证 HID、系统调用与自动化状态）

命令行构建：

```bash
xcodebuild -project AutomationDetect.xcodeproj \
  -scheme AutomationDetect \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  build
```

## 隐私

所有检测、触控判别与防抓取逻辑均在当前设备本地完成。项目不包含远端日志、数据埋点或任何网络通信逻辑。

## License

本项目使用 [MIT License](./LICENSE)。
