use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use qrcode::{Color, QrCode};
use rand::Rng;

use crate::config::{hash_token, now_epoch_secs, PairedDevice};

#[derive(Debug, Clone)]
pub struct PairingState {
    pin: String,
    expires_at: u64,
}

impl PairingState {
    pub fn new(ttl_secs: u64) -> Self {
        let mut rng = rand::thread_rng();
        let code: u32 = rng.gen_range(0..1_000_000);
        Self {
            pin: format!("{code:06}"),
            expires_at: now_epoch_secs() + ttl_secs,
        }
    }

    pub fn pin(&self) -> &str {
        &self.pin
    }

    pub fn is_valid(&self, input_pin: &str) -> bool {
        now_epoch_secs() <= self.expires_at && self.pin == input_pin.trim()
    }

    pub fn rotate(&mut self, ttl_secs: u64) {
        *self = Self::new(ttl_secs);
    }
}

pub fn generate_bearer_token() -> String {
    let mut bytes = [0u8; 32];
    rand::thread_rng().fill(&mut bytes);
    format!("sb_{}", URL_SAFE_NO_PAD.encode(bytes))
}

pub fn make_paired_device(device_id: String, name: String) -> (PairedDevice, String) {
    let raw_token = generate_bearer_token();
    let device = PairedDevice {
        device_id,
        name,
        token_hash: hash_token(&raw_token),
        created_at: now_epoch_secs(),
    };
    (device, raw_token)
}

pub fn build_pair_uri(
    host_id: &str,
    host_name: &str,
    ips: &[String],
    port: u16,
    pin: &str,
    fingerprint: &str,
) -> String {
    let encoded_name = urlencoding::encode(host_name);
    let ips_joined = ips.join(",");
    format!(
        "sunbeam://pair?host={host_id}&name={encoded_name}&ips={ips_joined}&port={port}&pin={pin}&fp={fingerprint}"
    )
}

/// 标准 ANSI 白底黑块双空格二维码（纯 ASCII 空格，在任何 Windows 黑框与中文字体下都笔直对齐、可秒扫）
#[allow(dead_code)]
pub fn render_ascii_qr(data: &str) -> String {
    let Ok(code) = QrCode::new(data.as_bytes()) else {
        return "[QR generation failed]".to_string();
    };
    let w = code.width();
    let quiet = 2usize;
    let total = w + quiet * 2;
    let is_dark = |x: usize, y: usize| -> bool {
        if x < quiet || y < quiet || x >= w + quiet || y >= w + quiet {
            false
        } else {
            code[(x - quiet, y - quiet)] == Color::Dark
        }
    };

    let mut out = String::new();
    for y in 0..total {
        out.push_str("  ");
        let mut current_dark: Option<bool> = None;
        for x in 0..total {
            let dark = is_dark(x, y);
            if current_dark != Some(dark) {
                if dark {
                    out.push_str("\x1b[40m");
                } else {
                    out.push_str("\x1b[107m");
                }
                current_dark = Some(dark);
            }
            out.push_str("  ");
        }
        out.push_str("\x1b[0m\n");
    }
    out
}

/// 生成纯净矢量 SVG 二维码（供本机浏览器打开高清扫码）
pub fn render_svg_qr(data: &str) -> String {
    let Ok(code) = QrCode::new(data.as_bytes()) else {
        return String::new();
    };
    let w = code.width();
    let quiet = 2usize;
    let total = w + quiet * 2;
    let mut rects = String::new();
    for y in 0..w {
        for x in 0..w {
            if code[(x, y)] == Color::Dark {
                rects.push_str(&format!(
                    r#"<rect x="{}" y="{}" width="1" height="1"/>"#,
                    x + quiet,
                    y + quiet
                ));
            }
        }
    }
    format!(
        r##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {total} {total}" width="260" height="260" shape-rendering="crispEdges"><rect width="{total}" height="{total}" fill="#ffffff"/><g fill="#0a0a0a">{rects}</g></svg>"##
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pin_format_and_verification() {
        let state = PairingState::new(300);
        assert_eq!(state.pin().len(), 6);
        assert!(state.pin().chars().all(|c| c.is_ascii_digit()));
        assert!(state.is_valid(state.pin()));
        assert!(!state.is_valid("12345"));
    }

    #[test]
    fn pair_uri_and_compact_qr() {
        let uri = build_pair_uri(
            "sb-1234",
            "My PC",
            &["192.168.1.10".to_string(), "100.80.1.2".to_string()],
            9420,
            "654321",
            "AA:BB:CC",
        );
        assert!(uri.starts_with("sunbeam://pair?"));
        assert!(uri.contains("ips=192.168.1.10,100.80.1.2"));
        assert!(uri.contains("fp=AA:BB:CC"));
        assert!(!uri.contains("%3A"));
        let ascii = render_ascii_qr(&uri);
        assert!(ascii.contains("\x1b[107m"));
        assert!(ascii.contains("\x1b[40m"));
        assert!(ascii.contains("\x1b[0m"));
        assert!(!ascii.contains('█') && !ascii.contains('▀') && !ascii.contains('▄'));
        let svg = render_svg_qr(&uri);
        assert!(svg.starts_with("<svg"));
    }

    #[test]
    fn token_creation_matches_hash() {
        let (dev, token) = make_paired_device("dev-1".to_string(), "iPhone".to_string());
        assert!(token.starts_with("sb_"));
        assert_eq!(dev.token_hash, hash_token(&token));
    }
}
