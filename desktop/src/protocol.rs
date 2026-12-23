use serde::{Deserialize, Serialize};

/// 二进制帧类型字节（与移动端 lib/data/sunbeam_protocol.dart 严格对齐）
pub const BIN_FRAME_VIDEO: u8 = 0x01;
pub const BIN_FRAME_PTY_OUT: u8 = 0x02;
pub const BIN_FRAME_PTY_IN: u8 = 0x03;
pub const BIN_FRAME_IMAGE_PASTE: u8 = 0x04;
pub const BIN_FRAME_VIDEO_ACK: u8 = 0x05;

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

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ImagePasteMeta {
    pub target: Option<String>,
    pub caption: Option<String>,
    #[serde(default)]
    pub submit_enter: bool,
}

/// 解码图片粘贴二进制负载 `[meta_len: u32 BE][meta_json][image_bytes...]`
pub fn decode_image_paste_payload(payload: &[u8]) -> Option<(ImagePasteMeta, &[u8])> {
    if payload.len() < 4 {
        return None;
    }
    let meta_len = u32::from_be_bytes([payload[0], payload[1], payload[2], payload[3]]) as usize;
    let img_start = 4usize.checked_add(meta_len)?;
    if payload.len() <= img_start {
        return None;
    }
    let meta: ImagePasteMeta = serde_json::from_slice(&payload[4..img_start]).ok()?;
    Some((meta, &payload[img_start..]))
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "snake_case")]
pub enum QualityPreset {
    Eco,
    #[default]
    Balanced,
    Sharp,
    Ultra,
}

impl QualityPreset {
    pub fn max_width(self) -> u32 {
        match self {
            QualityPreset::Eco => 1280,
            QualityPreset::Balanced => 1600,
            QualityPreset::Sharp => 1920,
            QualityPreset::Ultra => 2560,
        }
    }

    pub fn fps(self) -> u64 {
        match self {
            QualityPreset::Eco => 30,
            QualityPreset::Balanced => 45,
            QualityPreset::Sharp => 60,
            QualityPreset::Ultra => 60,
        }
    }

    pub fn jpeg_quality(self) -> u8 {
        match self {
            QualityPreset::Eco => 70,
            QualityPreset::Balanced => 82,
            QualityPreset::Sharp => 88,
            QualityPreset::Ultra => 90,
        }
    }
}

/// RTT 指数加权平滑（70% 历史 + 30% 新采样），避免单次毛刺导致画质/帧率震荡
pub fn smooth_rtt_ms(prev: u32, sample: u32) -> u32 {
    if prev == 0 {
        return sample;
    }
    (prev.saturating_mul(7) + sample.saturating_mul(3) + 5) / 10
}

/// 根据线路类型（lan / tailscale / custom）与实时 RTT 动态计算采集与编码参数
/// 跨网策略：优先控帧率不打满 4M 中继，保留文字清晰度（静止后由 server 补发满血高清帧）
/// 返回 (max_width, fps, jpeg_quality)
pub fn effective_capture_params(quality: QualityPreset, route: &str, rtt_ms: u32) -> (u32, u64, u8) {
    let is_lan = route.eq_ignore_ascii_case("lan");
    if is_lan && rtt_ms < 120 {
        return (quality.max_width(), quality.fps(), quality.jpeg_quality());
    }
    if !is_lan && rtt_ms <= 80 {
        return (
            quality.max_width(),
            quality.fps().min(12),
            quality.jpeg_quality().min(78),
        );
    }
    if rtt_ms <= 220 {
        return (
            quality.max_width().min(1600),
            quality.fps().min(8),
            quality.jpeg_quality().min(72),
        );
    }
    (
        quality.max_width().min(1440),
        quality.fps().min(4),
        quality.jpeg_quality().min(68),
    )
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
        #[serde(default)]
        route: Option<String>, // "lan" | "tailscale" | "custom"
        #[serde(default)]
        flow_control: bool,
    },
    #[serde(rename = "capture.stop")]
    CaptureStop,
    #[serde(rename = "network.hint")]
    NetworkHint {
        #[serde(default)]
        route: Option<String>,
        #[serde(default)]
        rtt_ms: Option<u32>,
    },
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
    #[serde(rename = "power.lock")]
    PowerLock,
    #[serde(rename = "clipboard.pull")]
    ClipboardPull,
    #[serde(rename = "clipboard.push")]
    ClipboardPush {
        text: String,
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
        #[serde(default)]
        curtain_enabled: bool,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        tailscale_route: Option<String>,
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
        #[serde(default)]
        curtain_enabled: bool,
    },
    #[serde(rename = "notify.result")]
    NotifyResult {
        ok: bool,
        message: String,
    },
    #[serde(rename = "image.paste.result")]
    ImagePasteResult {
        ok: bool,
        message: String,
    },
    #[serde(rename = "clipboard.result")]
    ClipboardResult {
        ok: bool,
        text: Option<String>,
        message: String,
    },
    Error {
        message: String,
    },
    Pong {
        ts: u64,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        tailscale_route: Option<String>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        effective_fps: Option<u64>,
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
    fn image_paste_payload_roundtrip_and_rejects_invalid() {
        let meta = r#"{"target":"desktop:primary","caption":"看看这个报错","submit_enter":true}"#;
        let meta_bytes = meta.as_bytes();
        let img = b"\xff\xd8\xff\xe0fakejpeg";
        let mut payload = Vec::new();
        payload.extend_from_slice(&(meta_bytes.len() as u32).to_be_bytes());
        payload.extend_from_slice(meta_bytes);
        payload.extend_from_slice(img);

        let (parsed, out_img) = decode_image_paste_payload(&payload).unwrap();
        assert_eq!(parsed.target.as_deref(), Some(TARGET_PRIMARY_DESKTOP));
        assert_eq!(parsed.caption.as_deref(), Some("看看这个报错"));
        assert!(parsed.submit_enter);
        assert_eq!(out_img, img);

        assert!(decode_image_paste_payload(&[0, 0]).is_none());
        assert!(decode_image_paste_payload(&[0, 0, 0, 10, b'{', b'}']).is_none());
        let mut empty_img = Vec::new();
        empty_img.extend_from_slice(&2u32.to_be_bytes());
        empty_img.extend_from_slice(b"{}");
        assert!(decode_image_paste_payload(&empty_img).is_none());
    }

    #[test]
    fn client_message_json_parse() {
        let raw = r#"{"type":"capture.start","target":"desktop:primary","quality":"sharp"}"#;
        let msg: ClientMessage = serde_json::from_str(raw).unwrap();
        match msg {
            ClientMessage::CaptureStart {
                target,
                quality,
                route,
                flow_control,
            } => {
                assert_eq!(target, TARGET_PRIMARY_DESKTOP);
                assert_eq!(quality, QualityPreset::Sharp);
                assert!(route.is_none());
                assert!(!flow_control);
            }
            _ => panic!("unexpected variant"),
        }

        let raw_v2 = r#"{"type":"capture.start","target":"desktop:primary","quality":"balanced","route":"tailscale","flow_control":true}"#;
        let msg_v2: ClientMessage = serde_json::from_str(raw_v2).unwrap();
        match msg_v2 {
            ClientMessage::CaptureStart {
                route,
                flow_control,
                ..
            } => {
                assert_eq!(route.as_deref(), Some("tailscale"));
                assert!(flow_control);
            }
            _ => panic!("unexpected variant"),
        }

        let hint_raw = r#"{"type":"network.hint","route":"tailscale","rtt_ms":420}"#;
        let hint: ClientMessage = serde_json::from_str(hint_raw).unwrap();
        match hint {
            ClientMessage::NetworkHint { route, rtt_ms } => {
                assert_eq!(route.as_deref(), Some("tailscale"));
                assert_eq!(rtt_ms, Some(420));
            }
            _ => panic!("unexpected variant"),
        }
    }

    #[test]
    fn effective_capture_params_adapts_to_route_and_rtt() {
        assert_eq!(
            effective_capture_params(QualityPreset::Sharp, "lan", 20),
            (1920, 60, 88)
        );
        assert_eq!(
            effective_capture_params(QualityPreset::Balanced, "lan", 20),
            (1600, 45, 82)
        );
        assert_eq!(
            effective_capture_params(QualityPreset::Eco, "lan", 20),
            (1280, 30, 70)
        );
        assert_eq!(
            effective_capture_params(QualityPreset::Sharp, "tailscale", 60),
            (1920, 12, 78)
        );
        assert_eq!(
            effective_capture_params(QualityPreset::Ultra, "tailscale", 150),
            (1600, 8, 72)
        );
        assert_eq!(
            effective_capture_params(QualityPreset::Balanced, "tailscale", 400),
            (1440, 4, 68)
        );
        assert_eq!(
            effective_capture_params(QualityPreset::Eco, "tailscale", 400),
            (1280, 4, 68)
        );
    }

    #[test]
    fn smooth_rtt_ms_filters_spikes() {
        assert_eq!(smooth_rtt_ms(0, 120), 120);
        assert_eq!(smooth_rtt_ms(40, 240), 100);
        assert_eq!(smooth_rtt_ms(40, 40), 40);
    }

    #[test]
    fn server_pong_skips_none_optional_fields() {
        let p = ServerMessage::Pong {
            ts: 123,
            tailscale_route: None,
            effective_fps: None,
        };
        let s = serde_json::to_string(&p).unwrap();
        assert!(!s.contains("tailscale_route"));
        assert!(!s.contains("effective_fps"));

        let p2 = ServerMessage::Pong {
            ts: 123,
            tailscale_route: Some("relay:hkg".to_string()),
            effective_fps: Some(12),
        };
        let s2 = serde_json::to_string(&p2).unwrap();
        assert!(s2.contains("relay:hkg"));
        assert!(s2.contains("\"effective_fps\":12"));
    }
}
