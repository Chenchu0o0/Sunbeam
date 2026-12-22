use rcgen::{date_time_ymd, CertificateParams, DnType, ExtendedKeyUsagePurpose, KeyPair, KeyUsagePurpose};

const CURRENT_CERT_VERSION: u8 = 2;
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
    #[serde(default)]
    pub cert_sans: Vec<String>,
    #[serde(default)]
    pub cert_compliant: bool,
    #[serde(default)]
    pub cert_version: u8,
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

/// Howard Hinnant 算法：将自 1970-01-01 起的天数转换为公历 (year, month, day)
fn civil_from_days(days_since_epoch: i64) -> (i32, u8, u8) {
    let z = days_since_epoch + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64; // [0, 146096]
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365; // [0, 399]
    let y = yoe as i64 + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100); // [0, 365]
    let mp = (5 * doy + 2) / 153; // [0, 11]
    let d = doy - (153 * mp + 2) / 5 + 1; // [1, 31]
    let m = if mp < 10 { mp + 3 } else { mp - 9 }; // [1, 12]
    let year = (y + if m <= 2 { 1 } else { 0 }) as i32;
    (year, m as u8, d as u8)
}

pub fn generate_self_signed_cert(
    host_name: &str,
    extra_ips: &[String],
) -> (String, String, String, Vec<String>) {
    let mut sans = vec![
        "localhost".to_string(),
        "127.0.0.1".to_string(),
        host_name.to_string(),
    ];
    for ip in extra_ips {
        let trimmed = ip.trim();
        if !trimmed.is_empty() && !sans.iter().any(|s| s == trimmed) {
            sans.push(trimmed.to_string());
        }
    }

    let today_days = (now_epoch_secs() / 86_400) as i64;
    let (y0, m0, d0) = civil_from_days(today_days - 1);
    let (y1, m1, d1) = civil_from_days(today_days + 730);

    let mut params =
        CertificateParams::new(sans.clone()).expect("failed to build self-signed cert params");
    params.not_before = date_time_ymd(y0, m0, d0);
    params.not_after = date_time_ymd(y1, m1, d1);
    params.distinguished_name.push(DnType::CommonName, host_name);
    params.key_usages = vec![
        KeyUsagePurpose::DigitalSignature,
        KeyUsagePurpose::KeyEncipherment,
    ];
    params.extended_key_usages = vec![ExtendedKeyUsagePurpose::ServerAuth];

    let key_pair = KeyPair::generate().expect("failed to generate cert key pair");
    let cert = params
        .self_signed(&key_pair)
        .expect("failed to generate self-signed cert");
    let cert_der = cert.der();
    let fingerprint = compute_cert_fingerprint_from_der(cert_der);
    let cert_pem = cert.pem();
    let key_pem = key_pair.serialize_pem();
    (cert_pem, key_pem, fingerprint, sans)
}

impl HostConfig {
    pub fn apply_cert_policy(
        &mut self,
        extra_ips: &[String],
        regen_cert: bool,
    ) -> (bool, bool) {
        let missing_ip = extra_ips
            .iter()
            .map(|s| s.trim())
            .filter(|s| !s.is_empty())
            .any(|ip| !self.cert_sans.iter().any(|s| s == ip));
        let must_regen =
            regen_cert || !self.cert_compliant || self.cert_version < CURRENT_CERT_VERSION;
        if must_regen {
            let mut merged_ips = self.cert_sans.clone();
            for ip in extra_ips {
                let trimmed = ip.trim();
                if !trimmed.is_empty() && !merged_ips.iter().any(|s| s == trimmed) {
                    merged_ips.push(trimmed.to_string());
                }
            }
            let (cert_pem, key_pem, cert_fingerprint, cert_sans) =
                generate_self_signed_cert(&self.host_name, &merged_ips);
            self.cert_pem = cert_pem;
            self.key_pem = key_pem;
            self.cert_fingerprint = cert_fingerprint;
            self.cert_sans = cert_sans;
            self.cert_compliant = true;
            self.cert_version = CURRENT_CERT_VERSION;
            return (true, missing_ip);
        }
        (false, missing_ip)
    }

    #[allow(dead_code)]
    pub fn load_or_create(port_override: Option<u16>, extra_ips: &[String]) -> Self {
        Self::load_or_create_with_regen(port_override, extra_ips, false)
    }

    pub fn load_or_create_with_regen(
        port_override: Option<u16>,
        extra_ips: &[String],
        regen_cert: bool,
    ) -> Self {
        let path = config_path();
        if let Ok(raw) = fs::read_to_string(&path) {
            if let Ok(mut cfg) = serde_json::from_str::<HostConfig>(&raw) {
                let mut dirty = false;
                if let Some(p) = port_override {
                    if cfg.port != p {
                        cfg.port = p;
                        dirty = true;
                    }
                }
                let (regenerated, missing_ip) = cfg.apply_cert_policy(extra_ips, regen_cert);
                if regenerated {
                    dirty = true;
                    if regen_cert {
                        println!(
                            "[Sunbeam] 已按 --regen-cert 重新生成自签 TLS 证书（含最新 IP），请在手机端重新扫码更新指纹。"
                        );
                    } else {
                        println!(
                            "[Sunbeam] 已自动升级为符合 Apple TLS 规范的自签证书（含最新 IP、ServerAuth EKU 与 730 天有效期），请在手机端重新扫码更新指纹。"
                        );
                    }
                } else if missing_ip {
                    println!(
                        "[Sunbeam] 检测到新网络 IP，已保留原自签证书指纹，已配对的跨网 Tailscale 设备无需重新扫码（如需强制重建证书请使用 --regen-cert）。"
                    );
                }
                if dirty {
                    let _ = cfg.save();
                }
                return cfg;
            }
        }
        let host_name = default_host_name();
        let host_id = format!("sb-{:012x}", rand::random::<u64>() & 0xffff_ffff_ffff);
        let (cert_pem, key_pem, cert_fingerprint, cert_sans) =
            generate_self_signed_cert(&host_name, extra_ips);
        let cfg = HostConfig {
            host_id,
            host_name,
            port: port_override.unwrap_or(9420),
            cert_pem,
            key_pem,
            cert_fingerprint,
            cert_sans,
            cert_compliant: true,
            cert_version: CURRENT_CERT_VERSION,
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

    #[test]
    fn self_signed_cert_includes_tailscale_and_valid_window() {
        assert_eq!(civil_from_days(0), (1970, 1, 1));
        assert_eq!(civil_from_days(19723), (2024, 1, 1));

        let extra = vec!["100.115.169.39".to_string(), "172.20.10.2".to_string()];
        let (cert_pem, key_pem, fp, sans) = generate_self_signed_cert("Sunbeam-Test", &extra);
        assert!(cert_pem.contains("BEGIN CERTIFICATE"));
        assert!(key_pem.contains("BEGIN PRIVATE KEY"));
        assert_eq!(fp.split(':').count(), 32);
        assert!(sans.iter().any(|s| s == "100.115.169.39"));
        assert!(sans.iter().any(|s| s == "172.20.10.2"));
    }

    #[test]
    fn cert_policy_preserves_fingerprint_on_new_lan_ip_and_honors_regen() {
        let initial_ips = vec!["192.168.1.10".to_string(), "100.115.169.39".to_string()];
        let (cert_pem, key_pem, fp, sans) = generate_self_signed_cert("Sunbeam-PC", &initial_ips);
        let mut cfg = HostConfig {
            host_id: "sb-test".to_string(),
            host_name: "Sunbeam-PC".to_string(),
            port: 9420,
            cert_pem,
            key_pem,
            cert_fingerprint: fp.clone(),
            cert_sans: sans,
            cert_compliant: true,
            cert_version: CURRENT_CERT_VERSION,
            keep_awake: true,
            notify: NotifySettings::default(),
            paired_devices: Vec::new(),
        };

        let new_lan = vec!["192.168.50.88".to_string(), "100.115.169.39".to_string()];
        let (regen, missing) = cfg.apply_cert_policy(&new_lan, false);
        assert!(!regen);
        assert!(missing);
        assert_eq!(cfg.cert_fingerprint, fp);

        let (regen2, _) = cfg.apply_cert_policy(&new_lan, true);
        assert!(regen2);
        assert_ne!(cfg.cert_fingerprint, fp);
        assert!(cfg.cert_sans.iter().any(|s| s == "192.168.50.88"));
    }
}
