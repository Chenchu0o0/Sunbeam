# Sunbeam App Store 上架检查清单

> 本文档供未来发布或新会话 AI 助手核对使用。在准备将 Sunbeam 上架 **TestFlight / App Store** 前，请逐项确认全部条目。

## 1. 移除自签预览编译宏（关键）

- 无签自签预览 CI（`.github/workflows/ios-build.yml`）当前显式传入了编译宏 `SUNBEAM_PREVIEW_STORE`，它同时隔离了 3 项仅限自签预览包的逻辑：
  1. 本地模拟订阅商品与模拟解锁（正式包只走纯原生 Apple StoreKit 2）；
  2. 「其他购买渠道（微信支付 / 支付宝）」入口与弹窗（符合 App Store 审核指南 3.1.1）；
  3. 检查更新数据源使用 GitHub Releases API（正式包自动切换为 Apple 官方 iTunes Lookup 接口，避免引导去站外下载 IPA 触发审核拒绝）。
- **正式上架 App Store / TestFlight 的 Archive 构建禁止携带 `SUNBEAM_PREVIEW_STORE`**（`project.yml` 默认不包含该宏），确保上述代码在编译期被彻底剔除。

## 2. Apple Developer 账号与能力

- 使用 Apple ID 开通 **Apple Developer Program**（\$99/年）。
- 在 Apple Developer 后台为最终 Bundle ID（当前为 `com.sunbeam.app`）启用 **In-App Purchase** 能力。

## 3. App Store Connect 协议与订阅商品

- 在 **商务（Agreements, Tax, and Banking）** 中签署《付费 App 协议》并完成税务、银行收款信息配置（未签署前 `Product.products(for:)` 会返回空数组）。
- 在 **订阅（Subscriptions）** 中创建订阅组 `Sunbeam Premium`，并添加 3 个与代码完全一致的自动续费商品：
  - `com.sunbeam.app.premium.monthly`（月度订阅，参考定价 **¥19 / 月**，配置 **首 7 天免费试用**）
  - `com.sunbeam.app.premium.quarterly`（季度订阅，参考定价 **¥49 / 季**，无试用）
  - `com.sunbeam.app.premium.yearly`（年度订阅，参考定价 **¥99 / 年**，无试用）
- 补全中英文显示名称、描述、价格与审核截图，确保状态为 **Ready to Submit**。

## 4. 法律条款 URL 替换

- 将 `ios_app/Shared/EntitlementManager.swift` 中 `SunbeamLegal.termsURL` 与 `SunbeamLegal.privacyURL` 的占位地址替换为真实可访问的《使用条款》与《隐私政策》网页链接。

## 5. 审核与真机验收

- 递增 `project.yml` 中的 `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`。
- 确认 `Info.plist` / `project.yml` 中所有权限用途描述（相机、本地网络、麦克风、语音识别、Face ID）准确清晰。
- 使用 App Store Connect 创建的 **Sandbox 测试账号**（或 TestFlight）完整验证：
  - 3 档商品列表与本地化价格加载（确认无微信/支付宝站外引导按钮）
  - 发起订阅与交易成功解锁 4 项 Pro 功能
  - 恢复购买（`AppStore.sync()`）
  - 系统原生管理订阅弹窗（`.manageSubscriptionsSheet`）
  - 订阅过期/撤销后自动关闭 Face ID 应用锁，不会锁死用户
  - 检查更新接口指向 App Store

## 6. 无 Mac 上架方案

- 无需购买 Mac：在 App Store Connect 网页后台创建 API Key（`.p8`）并准备好分发证书与描述文件后，可直接通过 GitHub Actions `macos-15` runner 自动执行纯净 Archive 签名并上传至 TestFlight / App Store。
