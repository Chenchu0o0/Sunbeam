# Dsh Sunlit iOS 构建与安装指南

支持**无 Mac 云端打包（GitHub Actions）**与**本地 Mac 编译**两种方式，最低支持 iOS 15.0。

---

## 方式一：没有 Mac —— GitHub Actions 云端打包 + Windows 侧载安装（推荐）

仓库已内置 [ios-build.yml](../.github/workflows/ios-build.yml)，可在 GitHub 提供的 macOS Runner 上自动完成：
- 生成纯净标准 `ios/` Xcode 工程；
- 运行 `scripts/configure_ios.py` 注入 `NSCameraUsageDescription`（扫码权限）、`NSLocalNetworkUsageDescription`（局域网权限）和 iOS 15.0 部署目标；
- 自动拉取 `dsh_client` / `dsh_remote` 依赖包并执行 `flutter analyze`、`flutter test` 与 `flutter build ios --release --no-codesign`；
- 输出未签名安装包 `DshSunlit-unsigned.ipa`。

### 操作步骤

1. **推送到你的 GitHub 仓库**
   将 `dsh-sunlit` 目录初始化为 Git 仓库并推送到 GitHub（支持 `main` 或 `master` 分支自动触发，也可在 Actions 页面点击 **Run workflow** 手动触发）。
2. **下载 IPA 构建产物**
   构建完成后，进入 GitHub 仓库的 **Actions** → 对应运行记录 → **Artifacts**，下载 `DshSunlit-unsigned-ipa`，解压得到 `DshSunlit-unsigned.ipa`。
3. **在 Windows 上签名并安装到 iPhone**
   - 下载并打开 **Sideloadly**（或其他支持自签 IPA 的工具）并安装 iTunes / Apple Devices 驱动；
   - 用 USB 数据线连接 iPhone 并信任电脑；
   - 将 `DshSunlit-unsigned.ipa` 拖入 Sideloadly，填入你的 Apple ID（普通免费账号即可，无需 \$99 开发者计划）点击 **Start** 签名安装；
   - 安装后在 iPhone 打开：**设置 → 通用 → VPN 与设备管理**，信任你的 Apple ID 证书即可启动。
   - **免费账号说明**：个人免费签名证书有效期为 7 天（到期前可在同一 Wi-Fi 下由 Sideloadly 自动续签，或重新安装覆盖以保留数据）。

---

## 方式二：有 Mac 本地编译

1. 确保同级目录存在 `dsh-Go-repo/packages/dsh_client` 与 `dsh_remote`（参考 `pubspec.yaml`）。
2. 生成标准 iOS 工程并注入权限（首次执行）：
   ```bash
   rm -f ios/Runner/GeneratedPluginRegistrant.swift
   flutter create --platforms=ios --org com.dsh --project-name dsh_sunlit .
   python3 scripts/configure_ios.py
   ```
3. 安装依赖并运行：
   ```bash
   flutter pub get
   open ios/Runner.xcworkspace   # 在 Xcode 中为 Runner 选择你的 Signing Team
   flutter run --release -d <设备>
   ```
