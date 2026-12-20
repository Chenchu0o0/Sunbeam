use reqwest::Client;
use serde_json::json;
use std::time::Duration;

use crate::config::NotifySettings;

#[derive(Clone)]
pub struct Notifier {
    client: Client,
}

impl Default for Notifier {
    fn default() -> Self {
        Self::new()
    }
}

impl Notifier {
    pub fn new() -> Self {
        let client = Client::builder()
            .timeout(Duration::from_secs(8))
            .build()
            .unwrap_or_else(|_| Client::new());
        Self { client }
    }

    pub async fn send(
        &self,
        settings: &NotifySettings,
        title: &str,
        body: &str,
    ) -> Result<String, String> {
        let mut sent = Vec::new();
        let mut errors = Vec::new();

        if let Some(bark) = settings.bark_url.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
            let url = normalize_bark_url(bark);
            let res = self
                .client
                .post(&url)
                .json(&json!({
                    "title": title,
                    "body": body,
                    "group": "Sunbeam"
                }))
                .send()
                .await;
            match res {
                Ok(r) if r.status().is_success() => sent.push("Bark".to_string()),
                Ok(r) => errors.push(format!("Bark HTTP {}", r.status())),
                Err(e) => errors.push(format!("Bark err: {e}")),
            }
        }

        if let Some(ntfy) = settings.ntfy_url.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
            let res = self
                .client
                .post(ntfy)
                .header("Title", title)
                .header("Tags", "sun,computer")
                .body(body.to_string())
                .send()
                .await;
            match res {
                Ok(r) if r.status().is_success() => sent.push("ntfy".to_string()),
                Ok(r) => errors.push(format!("ntfy HTTP {}", r.status())),
                Err(e) => errors.push(format!("ntfy err: {e}")),
            }
        }

        if sent.is_empty() && errors.is_empty() {
            return Err("未配置 Bark 或 ntfy 推送地址".to_string());
        }
        if !errors.is_empty() && sent.is_empty() {
            return Err(errors.join("; "));
        }
        let mut msg = format!("已发送至 {}", sent.join(", "));
        if !errors.is_empty() {
            msg.push_str(&format!("（部分失败：{}）", errors.join("; ")));
        }
        Ok(msg)
    }
}

/// 标准化 Bark 推送 URL：允许填写完整地址或带 DeviceKey 的根地址
pub fn normalize_bark_url(raw: &str) -> String {
    let trimmed = raw.trim().trim_end_matches('/');
    if trimmed.ends_with("/push") {
        trimmed.to_string()
    } else if let Some(idx) = trimmed.find("://") {
        let after_scheme = &trimmed[idx + 3..];
        if !after_scheme.contains('/') {
            // 仅填了服务器域名，无 device key
            format!("{trimmed}/push")
        } else {
            trimmed.to_string()
        }
    } else {
        format!("https://api.day.app/{trimmed}")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalize_bark_formats() {
        assert_eq!(
            normalize_bark_url("mykey123"),
            "https://api.day.app/mykey123"
        );
        assert_eq!(
            normalize_bark_url("https://api.day.app/mykey123/"),
            "https://api.day.app/mykey123"
        );
        assert_eq!(
            normalize_bark_url("https://bark.example.com/push"),
            "https://bark.example.com/push"
        );
    }
}
