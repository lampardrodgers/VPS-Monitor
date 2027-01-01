# Changelog

## Unreleased

## ios-v0.1.5 - 2027-01-01

- 优化长按卡片拖拽手感，彻底消除长按瞬间的抖动/跳位问题：移除按压态与抬起态互相冲突的缩放动画、在抬起瞬间锁定手指相对卡片中心的垂直偏移并增加 0.5pt 防微颤死区，改用无过冲的平滑抬起动效与浅/深色自适应阴影。
- 修复浅色模式下顶部导航栏出现突兀白色色块与分界线的问题：将分组背景（`systemGroupedBackground`）无缝延伸至顶部安全区并隐藏导航栏纯白底色，使状态栏与悬浮玻璃按钮与主界面融为一体。
- 增强下拉刷新结束后的顶部归位校验，确保每次刷新均 0pt 精确回弹。

## ios-v0.1.4 - 2027-01-01

- 使用原生 `UICollectionView` 交互重排（`ReorderableServerCollectionView`）重构主页与排序页列表：主界面长按卡片即可抬起并上下 120fps 丝滑拖动排序（仅圆角卡片高亮放大、蓝色边框阴影与触觉反馈），排序页同时支持按住右侧 `≡` 手柄零延迟拖动。
- 改用原生 `UIRefreshControl` 并在收起与手指未松开期间延后刷新重载，同时将导航栏改为紧凑居中样式（`.inline`）并以原生内嵌搜索栏替换系统 `.searchable`，彻底解决下拉刷新卡半截、顶部跳位与搜索框挤压消失的问题。
- 新增 `VPSMonitoriOSUITests` 自动化真机手势回归测试（覆盖主界面长按拖拽、常规/按住慢速下拉刷新回弹、卡片跳转详情、紧凑排序页手柄拖拽与持久化验证）。

## ios-v0.1.3 - 2027-01-01

- 重构主页服务器列表为 `ScrollView` + `LazyVStack` 卡片流并增加按压反馈，消除系统列表样式限制。
- 新增丝滑拖拽排序模式（`SmoothReorderListView`）：支持按住右侧 `≡` 手柄即时拖动或长按卡片拖动，带卡片高亮放大、弹簧实时换位与触觉反馈，松手后自动持久化并同步 iCloud 排序。
- 更新应用图标，并在 `Info.plist` 中声明 `ITSAppUsesNonExemptEncryption = false` 以简化 TestFlight 出口合规提交。

## ios-v0.1.2 - 2026-12-31

- 小号（Small）桌面小组件升级为紧凑展示最多 3 台 VPS（含国旗、完整名称、百分比、进度条与 `已用/总额`），彻底消除留白并减少名称截断。
- 小号、中号、大号桌面小组件均支持独立配置右上角流量统计口径（`全部 VPS 总流量` 或 `当前展示 VPS 流量`），并在小组件预览页同步提供实时切换。
- 新增 `VPSFormat.compactBytes` 紧凑流量格式器，确保小尺寸卡片顶部数值清晰不截断。

## ios-v0.1.1 - 2026-12-31

- 抽离主 App 与 WidgetKit 共用的 `VPSWidgetContentView`，保证预览与真实桌面小组件 1:1 一致。
- 优化小组件布局密度、消除底部大片留白：小号默认展示 2 台 VPS（单节点指定时自动切换为大字专注卡片），中号升级为 4 台均分填满，大号升级为最多 8 台均分填满。
- 升级 `VPSWidgetConfigurationIntent` 支持多选指定展示的具体 VPS 节点及「仅显示指定节点」开关，每个桌面小组件可独立配置展示列表。
- 在「设置 → 桌面与锁屏小组件」中新增实时小组件样式预览页，支持切换排序方式与多选节点试看效果。

## ios-v0.1.0 - 2026-12-31

- 初始化独立 `ios` 模块分支与 `VPSMonitoriOS.xcodeproj` 工程（iOS 17+，Swift 6）。
- 抽离共享 Swift Package `VPSMonitorCore`，包含 API Client（支持 HTTPS + Bearer Token 与 `/api/v1/widget` 自动回退）、Keychain Token 存储、App Group 快照缓存、流量增量分析、国旗目录、IP 脱敏解析与 CloudKit 偏好合并模型。
- 实现 iOS 原生 SwiftUI 客户端：总览卡片、状态/供应商筛选、自定义拖拽排序、节点详情、IP 脱敏与一键复制、24h/7d/30d Swift Charts 使用率与流量消耗图、供应商状态页、服务源配置与在线连接测试、iCloud 跨设备同步。
- 实现 WidgetKit 桌面与锁屏小组件：支持小号、中号、大号及锁屏圆形/矩形规格，支持 `AppIntentConfiguration` 自定义排序与指定优先展示节点。
- 支持 iOS Simulator 本地环回调试连接，便于在模拟器中直接预览真实监控数据。
