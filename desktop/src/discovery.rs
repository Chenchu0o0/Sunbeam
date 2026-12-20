use mdns_sd::{ServiceDaemon, ServiceInfo};
use std::net::{IpAddr, Ipv4Addr, UdpSocket};
use std::process::Command;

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
        if let Ok(output) = Command::new("ipconfig").output() {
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
    if let Ok(output) = Command::new("tailscale").args(["ip", "-4"]).output() {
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
}
