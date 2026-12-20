# Sunbeam（晴束）全方位重构与实施计划（纯 Sharkode 无服务器 B3 架构）

- **日期**：2026-12-19
- **关联规范**：[2026-12-19-sunbeam-b3-design.md](../specs/2026-12-19-sunbeam-b3-design.md)
- **项目目录**：`f:\Anti-os\Dsh-os\Sunbeam`（原 `dsh-sunlit`）

## 步骤清单
- [x] Step 0：重命名 `dsh-sunlit` → `Sunbeam` 并落盘规范与计划文档
- [x] Step 1：配置本机 Rust 工具链并实现 Windows 桌面伴侣（`Sunbeam/desktop/`）
- [x] Step 2：移动端品牌、依赖、iOS 配置脚本、GitHub Actions CI 与文档重构
- [x] Step 3：移动端数据层与协议客户端（`HostManager` / `SunbeamHostClient` / `DraftHistoryStore` / `VoiceInputService`）
- [x] Step 4：移动端 Sharkode 风格 UI（发现配对页 / 双模工作台 / 虚拟触摸板 / 原生终端 / 长按语音草稿栏 / 设置页）与单元测试
- [x] Step 5：Rust 测试构建、Python 配置脚本校验与旧引用零残留扫描

## 协议概要
- **HTTPS API**：`GET /api/health`、`GET /api/info`、`POST /pair/claim`
- **WSS `/ws/host`**：
  - JSON 文本帧：`auth`、`window.list` / `window.list.result`、`capture.start` / `capture.stop`、`input.mouse`、`input.key`、`input.text`、`pty.create` / `pty.close` / `pty.resize` / `pty.list` / `pty.list.result`、`power.keep_awake`、`notify.config` / `notify.test`、`ping` / `pong`、`cursor.pos`、`host.status`
  - 二进制帧：`[type: u8][session_id: u32 BE][payload...]`
    - `0x01`: JPEG 窗口/桌面画面帧（`session_id = 0`）
    - `0x02`: 服务端下行 PTY 输出字节
    - `0x03`: 客户端上行 PTY 输入字节
