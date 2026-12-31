# Changelog

## Unreleased

## ios-v0.1.0 - 2026-12-31

- 初始化独立 `ios` 模块分支与 `VPSMonitoriOS.xcodeproj` 工程（iOS 17+，Swift 6）。
- 抽离共享 Swift Package `VPSMonitorCore`，包含 API Client（支持 HTTPS + Bearer Token 与 `/api/v1/widget` 自动回退）、Keychain Token 存储、App Group 快照缓存、流量增量分析、国旗目录、IP 脱敏解析与 CloudKit 偏好合并模型。
- 实现 iOS 原生 SwiftUI 客户端：总览卡片、状态/供应商筛选、自定义拖拽排序、节点详情、IP 脱敏与一键复制、24h/7d/30d Swift Charts 使用率与流量消耗图、供应商状态页、服务源配置与在线连接测试、iCloud 跨设备同步。
- 实现 WidgetKit 桌面与锁屏小组件：支持小号、中号、大号及锁屏圆形/矩形规格，支持 `AppIntentConfiguration` 自定义排序与指定优先展示节点。
- 支持 iOS Simulator 本地环回调试连接，便于在模拟器中直接预览真实监控数据。
