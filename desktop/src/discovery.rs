use mdns_sd::{ServiceDaemon, ServiceInfo};
use std::collections::HashMap;
use std::net::{IpAddr, Ipv4Addr, UdpSocket};
use std::process::Command;

/// 创建隐藏窗口的子进程命令，彻底避免无控制台 GUI 进程调用 ipconfig/tailscale 时黑框频闪
fn new_hidden_command(program: &str) -> Command {
    #[allow(unused_mut)]
    let mut cmd = Command::new(program);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
    cmd
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct TailscaleLinkStatus {
    pub running: bool,
    pub self_relay: Option<String>,
    /// peer Tailscale IPv4 -> "direct" 或 "relay:<region>"
    pub peer_routes: HashMap<String, String>,
}

impl TailscaleLinkStatus {
    pub fn route_for_ip(&self, ip: &str) -> Option<String> {
        if !self.running {
            return Some("stopped".to_string());
        }
        if let Some(route) = self.peer_routes.get(ip) {
            return Some(route.clone());
        }
        self.self_relay.as_ref().map(|r| format!("relay:{r}"))
    }
}

pub fn parse_tailscale_status_json(raw: &str) -> TailscaleLinkStatus {
    let Ok(val) = serde_json::from_str::<serde_json::Value>(raw) else {
        return TailscaleLinkStatus::default();
    };
    let running = val
        .get("BackendState")
        .and_then(|v| v.as_str())
        .map(|s| s == "Running")
        .unwrap_or(false);
    let self_relay = val
        .get("Self")
        .and_then(|v| v.get("Relay"))
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string);

    let mut peer_routes = HashMap::new();
    if let Some(peers) = val.get("Peer").and_then(|v| v.as_object()) {
        for peer in peers.values() {
            let cur_addr = peer
                .get("CurAddr")
                .and_then(|v| v.as_str())
                .map(str::trim)
                .unwrap_or("");
            let relay = peer
                .get("Relay")
                .and_then(|v| v.as_str())
                .map(str::trim)
                .unwrap_or("");
            let route = if !cur_addr.is_empty() {
                Some("direct".to_string())
            } else if !relay.is_empty() {
                Some(format!("relay:{relay}"))
            } else {
                None
            };
            let Some(route) = route else {
                continue;
            };
            if let Some(ips) = peer.get("TailscaleIPs").and_then(|v| v.as_array()) {
                for ip_val in ips {
                    if let Some(ip_str) = ip_val.as_str() {
                        if ip_str.parse::<Ipv4Addr>().is_ok() {
                            peer_routes.insert(ip_str.to_string(), route.clone());
                        }
                    }
                }
            }
        }
    }

    TailscaleLinkStatus {
        running,
        self_relay,
        peer_routes,
    }
}

/// 探测本机 Tailscale 运行状态及各对端直连/中继路由
pub fn detect_tailscale_status() -> TailscaleLinkStatus {
    let Ok(output) = new_hidden_command("tailscale")
        .args(["status", "--json"])
        .output()
    else {
        return TailscaleLinkStatus::default();
    };
    if !output.status.success() {
        return TailscaleLinkStatus::default();
    }
    let text = String::from_utf8_lossy(&output.stdout);
    parse_tailscale_status_json(&text)
}

#[derive(Debug, Clone, Default)]
pub struct HostAddresses {
    pub lan_ips: Vec<String>,
    pub tailscale_ip: Option<String>,
}

impl HostAddresses {
    pub fn all_ips(&self) -> Vec<String> {
        let mut out = self.lan_ips.clone();
        if let Some(ts) = &self.tailscale_ip {
            if !out.contains(ts) {
                out.push(ts.clone());
            }
        }
        out
    }
}

/// 判断 IPv4 地址是否位于 Tailscale CGNAT 网段 100.64.0.0/10
pub fn is_tailscale_ipv4(ip: Ipv4Addr) -> bool {
    let octets = ip.octets();
    octets[0] == 100 && (octets[1] & 0xC0) == 64
}

/// 判断是否为可用于局域网直连的私有 IPv4
pub fn is_lan_ipv4(ip: Ipv4Addr) -> bool {
    if ip.is_loopback() || ip.is_link_local() || ip.is_unspecified() || is_tailscale_ipv4(ip) {
        return false;
    }
    ip.is_private()
}

/// 探测本机活跃局域网与 Tailscale IPv4 地址
pub fn detect_host_addresses() -> HostAddresses {
    let mut lan_ips: Vec<String> = Vec::new();
    let mut tailscale_ip: Option<String> = None;

    // 1. 尝试通过 UDP connect 探测默认出口 IP
    if let Ok(sock) = UdpSocket::bind("0.0.0.0:0") {
        if sock.connect("8.8.8.8:80").is_ok() {
            if let Ok(local) = sock.local_addr() {
                if let IpAddr::V4(v4) = local.ip() {
                    if is_tailscale_ipv4(v4) {
                        tailscale_ip = Some(v4.to_string());
                    } else if is_lan_ipv4(v4) {
                        lan_ips.push(v4.to_string());
                    }
                }
            }
        }
    }

    // 2. 在 Windows 上通过 `ipconfig` 解析全部 IPv4 地址（零额外原生依赖）
    #[cfg(windows)]
    {
        if let Ok(output) = new_hidden_command("ipconfig").output() {
            let text = String::from_utf8_lossy(&output.stdout);
            for line in text.lines() {
                if let Some(pos) = line.find(':') {
                    let candidate = line[pos + 1..].trim();
                    if let Ok(v4) = candidate.parse::<Ipv4Addr>() {
                        if is_tailscale_ipv4(v4) && tailscale_ip.is_none() {
                            tailscale_ip = Some(v4.to_string());
                        } else if is_lan_ipv4(v4) {
                            let s = v4.to_string();
                            if !lan_ips.contains(&s) {
                                lan_ips.push(s);
                            }
                        }
                    }
                }
            }
        }
    }

    // 3. 尝试静默调用 `tailscale ip -4`（优先使用 Tailscale 官方返回值）
    if let Ok(output) = new_hidden_command("tailscale").args(["ip", "-4"]).output() {
        if output.status.success() {
            let text = String::from_utf8_lossy(&output.stdout);
            for line in text.lines() {
                if let Ok(v4) = line.trim().parse::<Ipv4Addr>() {
                    tailscale_ip = Some(v4.to_string());
                    break;
                }
            }
        }
    }

    HostAddresses {
        lan_ips,
        tailscale_ip,
    }
}

pub struct MdnsAdvertiser {
    daemon: ServiceDaemon,
    fullname: String,
}

impl MdnsAdvertiser {
    pub fn start(host_id: &str, host_name: &str, port: u16, addrs: &HostAddresses) -> Option<Self> {
        let daemon = ServiceDaemon::new().ok()?;
        let service_type = "_sunbeam._tcp.local.";
        let safe_host = format!("{host_id}.local.");
        let ip_list = addrs.all_ips().join(",");
        let properties = [
            ("host_id", host_id),
            ("name", host_name),
            ("ver", env!("CARGO_PKG_VERSION")),
            ("port", &port.to_string()),
        ];

        let info = ServiceInfo::new(
            service_type,
            host_name,
            &safe_host,
            ip_list.as_str(),
            port,
            &properties[..],
        )
        .ok()?;
        let fullname = info.get_fullname().to_string();
        if daemon.register(info).is_err() {
            return None;
        }
        Some(Self { daemon, fullname })
    }
}

impl Drop for MdnsAdvertiser {
    fn drop(&mut self) {
        let _ = self.daemon.unregister(&self.fullname);
        let _ = self.daemon.shutdown();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tailscale_cidr_detection() {
        assert!(is_tailscale_ipv4(Ipv4Addr::new(100, 64, 0, 1)));
        assert!(is_tailscale_ipv4(Ipv4Addr::new(100, 127, 255, 254)));
        assert!(!is_tailscale_ipv4(Ipv4Addr::new(100, 63, 255, 255)));
        assert!(!is_tailscale_ipv4(Ipv4Addr::new(100, 128, 0, 1)));
        assert!(!is_tailscale_ipv4(Ipv4Addr::new(192, 168, 1, 10)));
    }

    #[test]
    fn lan_ip_classification() {
        assert!(is_lan_ipv4(Ipv4Addr::new(192, 168, 1, 20)));
        assert!(is_lan_ipv4(Ipv4Addr::new(10, 0, 0, 5)));
        assert!(!is_lan_ipv4(Ipv4Addr::new(127, 0, 0, 1)));
        assert!(!is_lan_ipv4(Ipv4Addr::new(169, 254, 1, 2)));
        assert!(!is_lan_ipv4(Ipv4Addr::new(100, 80, 1, 2)));
    }

    #[test]
    fn parse_tailscale_status_running_and_stopped() {
        let running_json = r#"{
            "BackendState": "Running",
            "Self": { "Relay": "hkg" },
            "Peer": {
                "p1": {
                    "TailscaleIPs": ["100.85.181.3", "fd7a::1"],
                    "CurAddr": "183.1.2.3:41641",
                    "Relay": "hkg"
                },
                "p2": {
                    "TailscaleIPs": ["100.85.181.9"],
                    "CurAddr": "",
                    "Relay": "sfo"
                }
            }
        }"#;
        let st = parse_tailscale_status_json(running_json);
        assert!(st.running);
        assert_eq!(st.route_for_ip("100.85.181.3").as_deref(), Some("direct"));
        assert_eq!(st.route_for_ip("100.85.181.9").as_deref(), Some("relay:sfo"));
        assert_eq!(st.route_for_ip("100.99.0.1").as_deref(), Some("relay:hkg"));

        let stopped_json = r#"{ "BackendState": "Stopped", "Self": { "Relay": "" } }"#;
        let st2 = parse_tailscale_status_json(stopped_json);
        assert!(!st2.running);
        assert_eq!(st2.route_for_ip("100.85.181.3").as_deref(), Some("stopped"));
    }
}
