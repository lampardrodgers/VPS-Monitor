# 项目协作说明（iOS 分支）

- 本仓库按模块分分支独立维护：`ios` 分支仅维护 iOS App、WidgetKit 小组件与共享 `VPSMonitorCore` Swift Package，不合并 `mac`、`web`、`api` 分支代码。
- iOS 发布 Tag 使用 `ios-v<版本号>`，同步更新 `VPSMonitoriOS.xcodeproj/project.pbxproj` 中的所有 `MARKETING_VERSION`、`CURRENT_PROJECT_VERSION` 以及 `CHANGELOG.md`。
- 使用 GitHub 账号 `lampardrodgers`，提交邮箱 `sunjh42a3@163.com`。
- 密码、Bearer Token、API Key、私钥、签名凭据和本地配置不得提交到 Git。
