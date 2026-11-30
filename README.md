# Dsh Sunlit

Dsh Sunlit 是一个基于 Flutter 的轻量级 iOS 移动客户端，用于远程控制 Windows 桌面端 DeepSeek Harness（DSH）。

## 核心功能

- **桌面端扫码配对**：扫描 Windows 桌面端 `ds-harness-remote` 插件生成的二维码，核对指纹并输入 8 位验证码完成绑定，同时支持账号密码及自托管服务器登录
- **主机列表与信任管理**：实时查看主机在线状态、平台与公钥信任状态，支持首次连接指纹确认
- **多会话管理**：浏览桌面端已有会话、新建对话或切换会话
- **实时对话与流式渲染**：基于 `DshClient.watch()` + `ChatTranscript` 驱动，支持 Markdown 渲染、思考过程折叠与中断执行
- **工具调用与审批面板**：可视化展示工具参数/输出/错误，支持在手机端一键「允许一次」或「拒绝」敏感工具操作
- **端到端加密通信**：复用 `dsh_remote`（Noise IK + Relay / WebRTC 直连）与 `dsh_client`

## 仓库结构

```text
lib/
  app.dart                          # GoRouter 路由配置
  main.dart                         # 应用入口与登录态初始化
  data/
    account_service.dart            # RemoteAccount 封装（登录/配对/主机连接）
    chat_provider.dart              # DshClient.watch + ChatTranscript 状态管理
    secret_store.dart               # iOS Keychain 安全存储实现
  pages/
    onboarding/login_page.dart      # 登录与配对入口页
    onboarding/qr_pairing_page.dart # 扫码配对与 8 位验证码页
    hosts/hosts_page.dart           # 主机列表与信任确认页
    sessions/session_page.dart      # 会话列表与新建页
    chat/chat_page.dart             # 对话、工具卡与审批页
  widgets/
    approval/approval_banner.dart   # 工具审批横幅
    message/tool_card.dart          # 工具执行卡片
scripts/
  configure_ios.py                  # 为自动生成的 iOS 工程注入权限与 iOS 15.0 目标
.github/workflows/
  ios-build.yml                     # 无 Mac 云端构建未签名 IPA 工作流
```

## 快速开始（Windows 被控端 + iOS 控制端）

### 1. 准备 Windows 桌面端（被控端）

1. 在 Windows 上安装并确认 DSH 可正常运行（`npm i -g @deepseek-ai/dsh`）。
2. 在桌面端 DSH 中安装并登录 `ds-harness-remote` 插件，在插件中打开**设备配对二维码**页面。

### 2. 构建并安装 iOS 端（控制端）

即使没有 Mac，也可以通过仓库内置的 GitHub Actions 在云端直接编出未签名 IPA，再用 Sideloadly 在 Windows 上安装到 iPhone。详细步骤见 [ios/README.md](ios/README.md)。

### 3. 配对并开始控制

1. 在 iPhone 上打开 **Dsh Sunlit**，点击「扫描桌面端配对码」（或粘贴配对链接）。
2. 在手机端核对电脑主机名与设备指纹，点击确认生成 8 位验证码。
3. 将手机上的 8 位验证码输入 Windows 桌面端 `ds-harness-remote` 插件完成绑定。
4. 在主机列表点击在线的 Windows 主机，进入会话即可远程发消息与审批操作。

## 许可证

AGPL-3.0 License
