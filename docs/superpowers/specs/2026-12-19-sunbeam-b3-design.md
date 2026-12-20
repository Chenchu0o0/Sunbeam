# Sunbeam（晴束）无服务器移动编程遥控器设计规格书

- **日期**：2026-12-19
- **原项目**：`dsh-sunlit` → **新品牌与目录**：**Sunbeam（晴束）**（`f:\Anti-os\Dsh-os\Sunbeam`）
- **状态**：已批准并进入实施阶段

---

## 1. 意图与背景（Intent & Why）

将原依赖 `dsh_remote` 与 `dsh_client` 的 `dsh-sunlit` 彻底转型，对标 **Sharkode（沙扣）** 的产品理念与操控体验，打造一个**完全独立、无自建公网服务器、跨工具通用的移动 AI 编程遥控器 —— Sunbeam（晴束）**。

核心目标与痛点解决：
1. **彻底脱离 `dsh-Go-repo` 依赖**：同时移除 `dsh_remote` 与 `dsh_client`，不再依赖外部中继（`dsh.r2049.cn`）、账号体系或本机 `dsh web` 协议绑定，使 `Sunbeam` 成为完全独立的单仓项目。
2. **通用桌面 AI 编程遥控（Sharkode 核心形态）**：通过自研 Windows 轻量桌面伴侣，直接采集并操控电脑上的任意窗口（Cursor、VS Code、Claude Code、Codex、DSH CLI 或任意桌面应用），同时内置原生多标签终端（ConPTY）作为极低流量的命令行通道。
3. **无服务器直连与极简单手闭环**：通过「mDNS 局域网自动发现直连 + Tailscale 异地虚拟内网直连」实现零服务器随时连通；移动端聚焦“系统原生语音转可编辑草稿 + 防丢草稿历史箱 + 虚拟触摸板/悬浮快捷键 + Bark/ntfy 离线提醒”。

---

## 2. 目标、非目标与反目标

### 目标（Goals）
- **品牌与目录全面焕新**：目录名改为 `Sunbeam`，展示名、包名、几何光束图标、视觉配色、文档及 GitHub Actions 打包脚本全面升级为 **Sunbeam**。
- **零外部服务器直连**：局域网 Wi-Fi 下自动 mDNS 发现直连，外出 4G/5G 时自动切换 Tailscale 虚拟内网直连，支持扫码与 6 位 PIN 快速配对。
- **双模遥控工作台**：
  - **桌面视窗模式（主视图）**：支持「指定窗口 ↔ 全桌面」一键切换、实时自适应画面流、双指缩放、直接点击与虚拟触摸板模式、悬浮快捷键栏；
  - **原生终端模式（副视图）**：多标签 Windows ConPTY 终端 + 手机单手控制按键栏（`Esc`/`Tab`/`Ctrl`/`Ctrl+C`/方向键）。
- **Sharkode 灵魂输入与提醒**：iOS 系统自带原生语音识别（Hold-to-Speak）转入可编辑草稿、本地持久化防丢草稿箱、一键将草稿注入当前电脑窗口或终端；桌面端直推 Bark / ntfy 提醒。

### 非目标（Non-Goals）
- 不保留 `dsh_remote` 或 `dsh_client` 依赖，不做 DSH 专属结构化协议反代（若需使用 DSH，可直接在窗口模式或 ConPTY 终端中操作）。
- 不自建任何公网中转服务器、用户账号登录体系或云端数据库。
- 不接入 Apple APNs 官方服务端推送（由桌面伴侣直连 Bark / ntfy 替代）。
- 第一阶段仅支持 Windows 10/11 桌面伴侣端，暂不开发 macOS / Linux 桌面端。

### 反目标（Anti-Goals）
- **不可在离网/无外网时失效**：同局域网断外网环境下必须 100% 可发现、可配对、可操控。
- **不可丢失未发送的语音/文字指令**：切换窗口、断线重连或切后台时，草稿与语音转写历史必须本地持久化且一键找回。
- **不可盲点误触遮挡窗口**：桌面端执行键鼠注入前必须强制前置激活目标窗口，杜绝点错到其他前景应用。

---

## 3. 约束与环境前提（Constraints）

1. **移动端技术栈**：Flutter（Dart SDK `^3.13.4`），最低支持 **iOS 15.0**。
2. **云端打包方式**：当前 Windows 本机无 macOS 与本地 `flutter` CLI，继续通过仓库内 `.github/workflows/ios-build.yml` 在 `macos-15` Runner 上构建并输出 `Sunbeam-unsigned.ipa`（移除原 checkout `dsh-Go` 的步骤）。
3. **桌面伴侣技术栈**：Windows x64，使用 Rust 编写，源码置于 `Sunbeam/desktop/`，编译为单文件轻量 `.exe`。
4. **Windows 系统级前提（策略一）**：
   - 窗口采集与 `SendInput` 要求电脑处于**解锁亮屏状态**（桌面伴侣提供默认开启的 `SetThreadExecutionState` 防自动息屏开关）；
   - 注入操作前强制前置激活目标窗口，支持「单窗口 ↔ 全桌面」一键切换；
   - 如需遥控以管理员权限运行的窗口，受 Windows UIPI 机制限制，桌面伴侣也需以管理员身份运行。

---

## 4. 已确认的核心决策

- **品牌与目录名**：`Sunbeam`（晴束），工程目录 `f:\Anti-os\Dsh-os\Sunbeam`，包名 `sunbeam`，Bundle ID `com.sunbeam.app`。
- **架构路线**：纯 Sharkode 风格 B3 独立架构（**彻底移除 `dsh_remote` 与 `dsh_client`**）。
- **窗口遥控策略（策略一）**：注入操作前强制前置激活目标窗口 + 「单窗口 ↔ 全桌面」一键切换 + 默认提供防自动息屏开关。
- **安全模型**：全程采用 **自签 TLS（`HTTPS`/`WSS`）+ `Authorization: Bearer <token>`**（取消冗余 `hmac_secret`）；扫码配对自动锁定二维码内 SHA-256 指纹，mDNS 点击/手输配对时弹窗核对指纹 + 校验 6 位 PIN。
- **语音与通知**：iOS 系统自带原生语音转文字（`speech_to_text`）+ Bark / ntfy 免服务器推送。
