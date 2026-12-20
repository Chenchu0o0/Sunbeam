use rcgen::generate_simple_self_signed;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fs;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PairedDevice {
    pub device_id: String,
    pub name: String,
    pub token_hash: String,
    pub created_at: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct NotifySettings {
    pub bark_url: Option<String>,
    pub ntfy_url: Option<String>,
    pub idle_secs: u64,
}

impl Default for NotifySettings {
    fn default() -> Self {
        Self {
            bark_url: None,
            ntfy_url: None,
            idle_secs: 8,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HostConfig {
    pub host_id: String,
    pub host_name: String,
    pub port: u16,
    pub cert_pem: String,
    pub key_pem: String,
    pub cert_fingerprint: String,
    pub keep_awake: bool,
    pub notify: NotifySettings,
    pub paired_devices: Vec<PairedDevice>,
}

pub fn config_path() -> PathBuf {
    let base = std::env::var_os("APPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."));
    base.join("SunbeamHost").join("config.json")
}

pub fn default_host_name() -> String {
    std::env::var("COMPUTERNAME")
        .or_else(|_| std::env::var("HOSTNAME"))
        .unwrap_or_else(|_| "Sunbeam-PC".to_string())
}

pub fn compute_cert_fingerprint_from_der(der: &[u8]) -> String {
    let digest = Sha256::digest(der);
    let hex_str = hex::encode_upper(digest);
    hex_str
        .as_bytes()
        .chunks(2)
        .map(|c| std::str::from_utf8(c).unwrap_or("00"))
        .collect::<Vec<_>>()
        .join(":")
}

pub fn hash_token(token: &str) -> String {
    hex::encode(Sha256::digest(token.as_bytes()))
}

pub fn now_epoch_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

pub fn generate_self_signed_cert(host_name: &str, extra_ips: &[String]) -> (String, String, String) {
    let mut sans = vec![
        "localhost".to_string(),
        "127.0.0.1".to_string(),
        host_name.to_string(),
    ];
    for ip in extra_ips {
        if !sans.contains(ip) {
            sans.push(ip.clone());
        }
    }
    let certified = generate_simple_self_signed(sans).expect("failed to generate self-signed cert");
    let cert_der = certified.cert.der();
    let fingerprint = compute_cert_fingerprint_from_der(cert_der);
    let cert_pem = certified.cert.pem();
    let key_pem = certified.key_pair.serialize_pem();
    (cert_pem, key_pem, fingerprint)
}

impl HostConfig {
    pub fn load_or_create(port_override: Option<u16>, extra_ips: &[String]) -> Self {
        let path = config_path();
        if let Ok(raw) = fs::read_to_string(&path) {
            if let Ok(mut cfg) = serde_json::from_str::<HostConfig>(&raw) {
                if let Some(p) = port_override {
                    cfg.port = p;
                }
                return cfg;
            }
        }
        let host_name = default_host_name();
        let host_id = format!("sb-{:012x}", rand::random::<u64>() & 0xffff_ffff_ffff);
        let (cert_pem, key_pem, cert_fingerprint) = generate_self_signed_cert(&host_name, extra_ips);
        let cfg = HostConfig {
            host_id,
            host_name,
            port: port_override.unwrap_or(9420),
            cert_pem,
            key_pem,
            cert_fingerprint,
            keep_awake: true,
            notify: NotifySettings::default(),
            paired_devices: Vec::new(),
        };
        let _ = cfg.save();
        cfg
    }

    pub fn save(&self) -> std::io::Result<()> {
        let path = config_path();
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)?;
        }
        let json = serde_json::to_string_pretty(self)
            .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
        fs::write(path, json)
    }

    pub fn verify_token(&self, token: &str) -> Option<&PairedDevice> {
        let h = hash_token(token);
        self.paired_devices.iter().find(|d| d.token_hash == h)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cert_fingerprint_formatted() {
        let fp = compute_cert_fingerprint_from_der(b"sunbeam-test-cert");
        let parts: Vec<&str> = fp.split(':').collect();
        assert_eq!(parts.len(), 32);
        assert!(parts.iter().all(|p| p.len() == 2 && p.chars().all(|c| c.is_ascii_hexdigit())));
    }

    #[test]
    fn token_hash_deterministic() {
        let h1 = hash_token("abc123");
        let h2 = hash_token("abc123");
        let h3 = hash_token("xyz789");
        assert_eq!(h1, h2);
        assert_ne!(h1, h3);
    }
}
