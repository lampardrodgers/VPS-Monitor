# VPS Monitor iOS

本分支（`ios`）独立维护 **VPS Monitor** 的 iOS 客户端与桌面/锁屏小组件（WidgetKit）。

## 目录结构

- `VPSMonitoriOS.xcodeproj` — Xcode 工程（包含主 App Target `VPSMonitoriOS` 与小组件 Target `VPSMonitorWidget`）
- `Packages/VPSMonitorCore` — App 与小组件共享的 Swift Package（API Client、数据模型、Keychain 凭证管理、App Group 快照缓存、流量历史分析、国家/IP 工具与 CloudKit 合并逻辑）
- `VPSMonitoriOS/` — iOS SwiftUI 客户端（总览、筛选排序、详情页、Swift Charts 趋势与流量分析图、供应商状态、设置与服务管理）
- `VPSMonitorWidget/` — WidgetKit 扩展（支持小号、中号、大号桌面小组件及锁屏圆形/矩形小组件，支持长按编辑排序方式与优先节点）

## 功能特性

- **HTTPS 服务直连 + Bearer Token 鉴权**：适配 iOS 沙盒，直接连接部署在自建服务器（如 Caddy 反向代理）上的 `vpsmonitor-api`，Token 安全存入系统 Keychain 并与小组件共享。
- **桌面与锁屏小组件（WidgetKit）**：
  - 支持 `systemSmall`、`systemMedium`、`systemLarge`、`accessoryCircular`、`accessoryRectangular`。
  - 通过 App Group（`group.com.lampardrodgers.vpsmonitor`）与主 App 共享快照，无网时平滑回退到缓存；后台按 15 分钟周期更新，优先请求 `/api/v1/widget` 并自动兼容回退至 `/api/v1/summary` + `/api/v1/instances`。
  - 长按小组件可切换「流量占比最高」或「App 自定义顺序」，或固定优先展示某一台 VPS。
- **跨设备 iCloud 同步**：与 macOS 客户端共用同一私有 CloudKit 容器（`iCloud.com.lampardrodgers.vpsmonitor.menubar`），自动同步自定义备注名、国旗、手动流量重置时间与排序。
- **隐私与图表**：IP 地址默认脱敏隐藏（点按复制），内置 24 小时 / 7 天 / 30 天使用率折线图与周期流量增量柱状图。

## 本地开发与验证

1. 运行核心逻辑单元测试：

```sh
swift test --package-path Packages/VPSMonitorCore
```

2. 命令行编译验证 iOS App + 小组件：

```sh
xcodebuild -project VPSMonitoriOS.xcodeproj \
  -scheme VPSMonitoriOS \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

3. 使用 Xcode 打开 `VPSMonitoriOS.xcodeproj`，选择你的真机或 Archive 上传 TestFlight（默认 Team ID：`SYL39J56SB`，首次签名请在 Apple Developer 后台确认已开启 App Groups `group.com.lampardrodgers.vpsmonitor` 与 CloudKit 容器 `iCloud.com.lampardrodgers.vpsmonitor.menubar`）。
