use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use qrcode::QrCode;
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

    pub fn expires_at(&self) -> u64 {
        self.expires_at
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
    let encoded_ips = urlencoding::encode(&ips_joined);
    let encoded_fp = urlencoding::encode(fingerprint);
    format!(
        "sunbeam://pair?host={host_id}&name={encoded_name}&ips={encoded_ips}&port={port}&pin={pin}&fp={encoded_fp}"
    )
}

pub fn render_ascii_qr(data: &str) -> String {
    let Ok(code) = QrCode::new(data.as_bytes()) else {
        return "[QR generation failed]".to_string();
    };
    code.render::<char>()
        .quiet_zone(true)
        .module_dimensions(2, 1)
        .dark_color('█')
        .light_color(' ')
        .build()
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
        assert!(!state.is_valid("000000") || state.pin() == "000000");
        assert!(!state.is_valid("12345"));
    }

    #[test]
    fn pair_uri_contains_required_fields() {
        let uri = build_pair_uri(
            "sb-1234",
            "My PC",
            &["192.168.1.10".to_string(), "100.80.1.2".to_string()],
            9420,
            "654321",
            "AA:BB:CC",
        );
        assert!(uri.starts_with("sunbeam://pair?"));
        assert!(uri.contains("host=sb-1234"));
        assert!(uri.contains("port=9420"));
        assert!(uri.contains("pin=654321"));
        assert!(uri.contains("AA%3ABB%3ACC"));
    }

    #[test]
    fn token_creation_matches_hash() {
        let (dev, token) = make_paired_device("dev-1".to_string(), "iPhone".to_string());
        assert!(token.starts_with("sb_"));
        assert_eq!(dev.token_hash, hash_token(&token));
    }
}
