# Sunbeam（晴束）

Sunbeam（晴束）是一个**无自建公网服务器、独立单仓的移动 AI 编程遥控器**：让你离开电脑时，通过 iPhone 随时随地直连掌控 Windows 桌面上的任意窗口（Cursor、VS Code、Claude Code、Codex、DSH 等）与原生终端。

## 核心特性

- **零外部服务器直连**：局域网 Wi-Fi 下通过 **mDNS（`_sunbeam._tcp`）** 自动发现直连，外出 4G/5G 时自动切换 **Tailscale** 虚拟内网直连，支持并发测速优选与无感切流重连。
- **桌面视窗遥控**：支持「指定窗口 ↔ 全桌面」一键切换、帧哈希防抖与三档 JPEG 画质压缩（省流/均衡/清晰）、双指缩放、直接点击与**虚拟触摸板**双模式、悬浮快捷键栏（`Esc`/`Tab`/`Enter`/`Ctrl+C/V/Z`/方向键），注入前自动强制前置激活目标窗口。
- **原生多标签终端（ConPTY）**：内置 Windows ConPTY 伪终端，支持 64 KB 环形输出缓冲回放与手机单手控制按键栏（含粘滞 `Ctrl`）。
- **Hold-to-Speak 原生语音转草稿**：调用 iOS 系统自带语音识别（`SFSpeechRecognizer`），长按说话实时转成可编辑草稿（支持上滑锁定/左滑取消），核对修改后再一键注入目标窗口或终端。
- **防丢草稿历史箱**：本地持久化保存历史草稿与语音转写快照，支持搜索与一键回填。
- **免服务器离线推送**：桌面伴侣监测到终端输出静默且无活跃客户端时，异步直推 **Bark / ntfy** 通知。
- **安全与隐私**：全程自签 TLS（`HTTPS`/`WSS`）+ `Authorization: Bearer <token>`；扫码自动锁定证书指纹，mDNS/手输配对时弹窗核对指纹并校验 6 位 PIN；桌面端支持一键暂停与一键吊销全部设备。

## 仓库结构

```text
Sunbeam/
  desktop/                          # Windows 桌面伴侣（Rust，单文件 exe）
    Cargo.toml
    src/
      main.rs                       # CLI 入口、配对二维码与交互命令
      server.rs                     # HTTPS/WSS 统一网关
      protocol.rs                   # JSON 控制帧 + 二进制帧协议
      config.rs                     # 配置与自签 TLS 证书持久化
      auth.rs                       # 6 位 PIN 与 Bearer Token 签发
      discovery.rs                  # mDNS 广播 + Tailscale/LAN 探测
      capture.rs                    # 窗口枚举 + PrintWindow/GDI 采集与防抖压缩
      input.rs                      # Win32 SendInput + 强制前置 + Unicode 直输
      power.rs                      # SetThreadExecutionState 防自动息屏
      pty.rs                        # Windows ConPTY 多标签终端 + 64KB 缓冲
      notifier.rs                   # Bark / ntfy 推送触发器
  lib/                              # iOS / Flutter 移动端
    main.dart                       # 入口与 Provider 初始化
    app.dart                        # GoRouter 路由与主题装配
    theme/                          # Sunbeam 深空暗黑 / 纯白双主题
    data/                           # SecretStore / HostManager / SunbeamHostClient / DraftHistory / Voice
    pages/
      onboarding/pairing_page.dart  # mDNS 发现 + 扫码 + 手输指纹配对页
      workspace/workspace_page.dart # 桌面视窗 / 原生终端双模主工作台
      settings/settings_page.dart   # 主机、画质、防息屏、Bark/ntfy、语音设置
    widgets/
      common/                       # Sunbeam 几何晴束品牌标与加载态
      workspace/                    # 视窗画布/虚拟触摸板、终端工作台、语音草稿栏
  scripts/configure_ios.py          # iOS 权限、图标与部署目标注入脚本
  .github/workflows/
    ios-build.yml                   # 无 Mac 云端构建 Sunbeam-unsigned.ipa
    desktop-build.yml               # Windows 云端构建 sunbeam-host.exe
```

## 快速开始

### 1. 启动 Windows 桌面伴侣

```powershell
cd desktop
cargo build --release
.\target\release\sunbeam-host.exe
```

启动后终端会打印：
- 局域网 IP / Tailscale IP 与端口（默认 `9420`）
- 自签 TLS 证书指纹与 6 位配对 PIN（10 分钟有效）
- 配对二维码（`sunbeam://pair?...`）

控制台快捷键：`p` 暂停/恢复远程控制、`r` 刷新配对 PIN 与二维码、`x` 吊销所有已配对设备。

### 2. 构建并安装 iOS 客户端

无需 Mac，推送至 GitHub 即可由内置 GitHub Actions 自动产出 `Sunbeam-unsigned.ipa`，再用 Sideloadly 安装到 iPhone。详细说明见 [ios/README.md](ios/README.md)。

> **上架提醒**：无签预览包在 CI 中通过 `SUNBEAM_PREVIEW_STORE` 开启本地模拟订阅以供体验；未来正式上架 TestFlight / App Store 前请务必核对 [docs/APP_STORE_RELEASE_CHECKLIST.md](docs/APP_STORE_RELEASE_CHECKLIST.md)。

## 许可证

MIT License
