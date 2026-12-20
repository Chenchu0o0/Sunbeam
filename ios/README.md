# Sunbeam（晴束）iOS 构建与安装指南

支持**无 Mac 云端打包（GitHub Actions）**与**本地 Mac 编译**两种方式，最低支持 iOS 15.0，已完全脱离外部仓库依赖。

---

## 方式一：没有 Mac —— GitHub Actions 云端打包 + Windows 侧载安装（推荐）

仓库内置 [.github/workflows/ios-build.yml](../.github/workflows/ios-build.yml)，在 `macos-15` Runner 上自动完成：
- 生成纯净标准 `ios/` Xcode 工程（`--org com.sunbeam --project-name sunbeam`）；
- 运行 `scripts/configure_ios.py` 注入显示名 `Sunbeam`、相机、局域网/Bonjour（`_sunbeam._tcp`）、麦克风与语音识别权限，并生成晴束几何 AppIcon；
- 执行 `flutter pub get`、`flutter analyze`、`flutter test` 与 `flutter build ios --release --no-codesign`；
- 输出未签名安装包 `Sunbeam-unsigned.ipa`。

### 操作步骤
1. 将 `Sunbeam` 仓库推送到 GitHub（支持 `main` / `master` 自动触发，也可在 Actions 手动触发）。
2. 构建完成后在 **Actions → Artifacts** 下载 `Sunbeam-unsigned-ipa`，解压获得 `Sunbeam-unsigned.ipa`。
3. 使用 Windows 上的 **Sideloadly** 连接 iPhone 签名安装，并在手机 **设置 → 通用 → VPN 与设备管理** 中信任开发者证书即可使用。

---

## 方式二：有 Mac 本地编译

```bash
rm -f ios/Runner/GeneratedPluginRegistrant.swift
flutter create --platforms=ios --org com.sunbeam --project-name sunbeam .
python3 scripts/configure_ios.py
flutter pub get
open ios/Runner.xcworkspace
flutter run --release -d <设备>
```
