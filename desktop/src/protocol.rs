use serde::{Deserialize, Serialize};

/// 二进制帧类型字节（与移动端 lib/data/sunbeam_protocol.dart 严格对齐）
pub const BIN_FRAME_VIDEO: u8 = 0x01;
pub const BIN_FRAME_PTY_OUT: u8 = 0x02;
pub const BIN_FRAME_PTY_IN: u8 = 0x03;

/// 二进制帧头长度: 1 字节类型 + 4 字节大端 session_id
pub const BIN_HEADER_LEN: usize = 5;

/// 特殊全桌面采集目标 ID
pub const TARGET_PRIMARY_DESKTOP: &str = "desktop:primary";

/// 编码二进制帧 `[type: u8][session_id: u32 BE][payload...]`
pub fn encode_binary_frame(frame_type: u8, session_id: u32, payload: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(BIN_HEADER_LEN + payload.len());
    out.push(frame_type);
    out.extend_from_slice(&session_id.to_be_bytes());
    out.extend_from_slice(payload);
    out
}

/// 解码二进制帧
pub fn decode_binary_frame(bytes: &[u8]) -> Option<(u8, u32, &[u8])> {
    if bytes.len() < BIN_HEADER_LEN {
        return None;
    }
    let frame_type = bytes[0];
    let session_id = u32::from_be_bytes([bytes[1], bytes[2], bytes[3], bytes[4]]);
    Some((frame_type, session_id, &bytes[BIN_HEADER_LEN..]))
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "snake_case")]
pub enum QualityPreset {
    Eco,
    #[default]
    Balanced,
    Sharp,
}

impl QualityPreset {
    pub fn max_width(self) -> u32 {
        match self {
            QualityPreset::Eco => 960,
            QualityPreset::Balanced => 1280,
            QualityPreset::Sharp => 1440,
        }
    }

    pub fn fps(self) -> u64 {
        match self {
            QualityPreset::Eco => 12,
            QualityPreset::Balanced => 20,
            QualityPreset::Sharp => 24,
        }
    }

    pub fn jpeg_quality(self) -> u8 {
        match self {
            QualityPreset::Eco => 60,
            QualityPreset::Balanced => 75,
            QualityPreset::Sharp => 85,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct WindowInfo {
    pub id: String,
    pub title: String,
    pub process_name: String,
    pub width: i32,
    pub height: i32,
    pub is_desktop: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct PtySessionInfo {
    pub id: u32,
    pub title: String,
    pub shell: String,
    pub cols: u16,
    pub rows: u16,
}

/// 客户端 -> 服务端 控制消息
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ClientMessage {
    Auth {
        token: String,
        device_name: Option<String>,
    },
    #[serde(rename = "window.list")]
    WindowList,
    #[serde(rename = "capture.start")]
    CaptureStart {
        target: String,
        #[serde(default)]
        quality: QualityPreset,
    },
    #[serde(rename = "capture.stop")]
    CaptureStop,
    #[serde(rename = "input.mouse")]
    InputMouse {
        kind: String, // move | move_rel | down | up | click | dblclick | wheel
        target: Option<String>,
        nx: Option<f64>,
        ny: Option<f64>,
        dx: Option<f64>,
        dy: Option<f64>,
        button: Option<String>, // left | right | middle
        delta: Option<i32>,
    },
    #[serde(rename = "input.key")]
    InputKey {
        target: Option<String>,
        vk: u16,
        #[serde(default)]
        modifiers: Vec<String>, // ctrl | alt | shift | win
        down: Option<bool>,     // None = press & release
    },
    #[serde(rename = "input.text")]
    InputText {
        target: Option<String>,
        text: String,
        #[serde(default)]
        submit_enter: bool,
    },
    #[serde(rename = "pty.create")]
    PtyCreate {
        shell: Option<String>,
        cols: Option<u16>,
        rows: Option<u16>,
        title: Option<String>,
    },
    #[serde(rename = "pty.close")]
    PtyClose {
        id: u32,
    },
    #[serde(rename = "pty.resize")]
    PtyResize {
        id: u32,
        cols: u16,
        rows: u16,
    },
    #[serde(rename = "pty.list")]
    PtyList,
    #[serde(rename = "pty.subscribe")]
    PtySubscribe {
        id: u32,
    },
    #[serde(rename = "power.keep_awake")]
    PowerKeepAwake {
        enabled: bool,
    },
    #[serde(rename = "curtain.set")]
    CurtainSet {
        enabled: bool,
    },
    #[serde(rename = "notify.config")]
    NotifyConfig {
        bark_url: Option<String>,
        ntfy_url: Option<String>,
        idle_secs: Option<u64>,
    },
    #[serde(rename = "notify.test")]
    NotifyTest,
    Ping {
        ts: u64,
    },
}

/// 服务端 -> 客户端 控制消息
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ServerMessage {
    #[serde(rename = "auth.ok")]
    AuthOk {
        host_id: String,
        host_name: String,
        keep_awake: bool,
        paused: bool,
        bark_url: Option<String>,
        ntfy_url: Option<String>,
        idle_secs: u64,
        #[serde(default)]
        lan_ips: Vec<String>,
        #[serde(default)]
        tailscale_ip: Option<String>,
        #[serde(default)]
        elevated: bool,
    },
    #[serde(rename = "auth.error")]
    AuthError {
        message: String,
    },
    #[serde(rename = "window.list.result")]
    WindowListResult {
        windows: Vec<WindowInfo>,
    },
    #[serde(rename = "pty.list.result")]
    PtyListResult {
        sessions: Vec<PtySessionInfo>,
    },
    #[serde(rename = "pty.created")]
    PtyCreated {
        session: PtySessionInfo,
    },
    #[serde(rename = "pty.closed")]
    PtyClosed {
        id: u32,
    },
    #[serde(rename = "cursor.pos")]
    CursorPos {
        nx: f64,
        ny: f64,
    },
    #[serde(rename = "host.status")]
    HostStatus {
        keep_awake: bool,
        paused: bool,
        elevated: bool,
        paired_count: usize,
    },
    #[serde(rename = "notify.result")]
    NotifyResult {
        ok: bool,
        message: String,
    },
    Error {
        message: String,
    },
    Pong {
        ts: u64,
    },
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn binary_frame_roundtrip() {
        let payload = b"\xff\xd8\xff\xe0jpegdata";
        let frame = encode_binary_frame(BIN_FRAME_VIDEO, 0, payload);
        assert_eq!(frame.len(), BIN_HEADER_LEN + payload.len());
        let (ft, sid, decoded) = decode_binary_frame(&frame).unwrap();
        assert_eq!(ft, BIN_FRAME_VIDEO);
        assert_eq!(sid, 0);
        assert_eq!(decoded, payload);
    }

    #[test]
    fn binary_frame_pty_session_id() {
        let frame = encode_binary_frame(BIN_FRAME_PTY_OUT, 42, b"ls -la\r\n");
        let (ft, sid, payload) = decode_binary_frame(&frame).unwrap();
        assert_eq!(ft, BIN_FRAME_PTY_OUT);
        assert_eq!(sid, 42);
        assert_eq!(payload, b"ls -la\r\n");
    }

    #[test]
    fn binary_frame_rejects_short() {
        assert!(decode_binary_frame(&[1, 2, 3]).is_none());
    }

    #[test]
    fn client_message_json_parse() {
        let raw = r#"{"type":"capture.start","target":"desktop:primary","quality":"sharp"}"#;
        let msg: ClientMessage = serde_json::from_str(raw).unwrap();
        match msg {
            ClientMessage::CaptureStart { target, quality } => {
                assert_eq!(target, TARGET_PRIMARY_DESKTOP);
                assert_eq!(quality, QualityPreset::Sharp);
            }
            _ => panic!("unexpected variant"),
        }
    }
}
