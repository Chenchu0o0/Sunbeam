mod auth;
mod capture;
mod config;
mod curtain;
mod discovery;
mod input;
mod notifier;
mod power;
mod protocol;
mod pty;
mod server;

use axum_server::tls_rustls::RustlsConfig;
use clap::Parser;
use std::net::SocketAddr;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::sync::watch;

use crate::auth::{build_pair_uri, render_svg_qr, PairingState};
use crate::config::HostConfig;
use crate::curtain::CurtainState;
use crate::discovery::{detect_host_addresses, detect_tailscale_status, MdnsAdvertiser};
use crate::input::is_process_elevated;
use crate::notifier::Notifier;
use crate::power::KeepAwakeGuard;
use crate::pty::PtyManager;
use crate::server::{build_router, render_pair_html, AppState};

#[derive(Parser, Debug)]
#[command(name = "sunbeam-host", about = "Sunbeam Windows 无服务器桌面伴侣")]
struct Cli {
    /// 监听端口（默认 9420）
    #[arg(long)]
    port: Option<u16>,

    /// 吊销所有已配对设备后继续运行
    #[arg(long)]
    revoke_all: bool,

    /// 强制重新生成自签 TLS 证书（会导致已配对设备需重新扫码）
    #[arg(long)]
    regen_cert: bool,

    /// 刷新并打印新的配对二维码
    #[arg(long)]
    show_qr: bool,

    /// 启动时不自动打开浏览器配对二维码
    #[arg(long)]
    no_browser: bool,
}

fn open_pair_qr_in_browser(
    host_id: &str,
    host_name: &str,
    ips: &[String],
    port: u16,
    pin: &str,
    fingerprint: &str,
) {
    let uri = build_pair_uri(host_id, host_name, ips, port, pin, fingerprint);
    let html = render_pair_html(
        host_name,
        pin,
        fingerprint,
        ips,
        port,
        &render_svg_qr(&uri),
    );
    let path = std::env::temp_dir().join("sunbeam-pair.html");
    if std::fs::write(&path, html).is_ok() {
        #[cfg(windows)]
        let _ = std::process::Command::new("cmd")
            .args(["/C", "start", "", &path.to_string_lossy()])
            .spawn();
        println!("[Sunbeam] 已在浏览器打开高清配对二维码: {}", path.display());
    } else {
        println!("[Sunbeam] 写入配对二维码页面失败: {}", path.display());
    }
}

#[cfg(windows)]
fn enable_dpi_awareness() {
    use windows::Win32::UI::HiDpi::{
        SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2,
    };
    use windows::Win32::UI::WindowsAndMessaging::SetProcessDPIAware;
    unsafe {
        if SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2).is_err() {
            let _ = SetProcessDPIAware();
        }
    }
}

#[cfg(not(windows))]
fn enable_dpi_awareness() {}

#[cfg(windows)]
fn enable_console_vt() -> bool {
    use windows::Win32::System::Console::{
        GetConsoleMode, GetStdHandle, SetConsoleMode, CONSOLE_MODE,
        ENABLE_VIRTUAL_TERMINAL_PROCESSING, STD_OUTPUT_HANDLE,
    };
    unsafe {
        let Ok(handle) = GetStdHandle(STD_OUTPUT_HANDLE) else {
            return false;
        };
        let mut mode = CONSOLE_MODE::default();
        if GetConsoleMode(handle, &mut mode).is_err() {
            return false;
        }
        SetConsoleMode(handle, mode | ENABLE_VIRTUAL_TERMINAL_PROCESSING).is_ok()
    }
}

#[cfg(not(windows))]
fn enable_console_vt() -> bool {
    true
}

#[tokio::main]
async fn main() {
    enable_dpi_awareness();
    let vt_ok = enable_console_vt();
    #[allow(deprecated)]
    let _ = rustls::crypto::ring::default_provider().install_default();
    tracing_subscriber::fmt()
        .with_ansi(vt_ok)
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info")),
        )
        .init();

    let cli = Cli::parse();
    let addrs = detect_host_addresses();
    let ts_status = detect_tailscale_status();
    let mut cfg = HostConfig::load_or_create_with_regen(cli.port, &addrs.all_ips(), cli.regen_cert);

    if cli.revoke_all {
        cfg.paired_devices.clear();
        let _ = cfg.save();
        println!("[Sunbeam] 已吊销所有已配对设备。");
    }

    let port = cfg.port;
    let host_id = cfg.host_id.clone();
    let host_name = cfg.host_name.clone();
    let fingerprint = cfg.cert_fingerprint.clone();
    let keep_awake_init = cfg.keep_awake;

    let tls_config = RustlsConfig::from_pem(
        cfg.cert_pem.clone().into_bytes(),
        cfg.key_pem.clone().into_bytes(),
    )
    .await
    .expect("无法加载自签 TLS 证书");

    let pairing = Arc::new(Mutex::new(PairingState::new(600)));
    let (revoke_tx, _) = watch::channel(0u64);
    let state = AppState {
        config: Arc::new(Mutex::new(cfg)),
        pairing: pairing.clone(),
        addresses: Arc::new(Mutex::new(addrs.clone())),
        tailscale_status: Arc::new(Mutex::new(ts_status.clone())),
        power: Arc::new(KeepAwakeGuard::new(keep_awake_init)),
        curtain: Arc::new(CurtainState::new()),
        pty: PtyManager::new(),
        notifier: Notifier::new(),
        paused: Arc::new(AtomicBool::new(false)),
        active_clients: Arc::new(AtomicUsize::new(0)),
        revoke_tx,
    };

    // 启动 mDNS 局域网广播（IP 变更时支持重建刷新）
    let mdns_slot: Arc<Mutex<Option<MdnsAdvertiser>>> =
        Arc::new(Mutex::new(MdnsAdvertiser::start(&host_id, &host_name, port, &addrs)));
    if mdns_slot.lock().unwrap().is_some() {
        tracing::info!("mDNS 服务已广播: _sunbeam._tcp.local. (port={port})");
    } else {
        tracing::warn!("mDNS 广播启动失败，仍可使用扫码或手动 IP 连接");
    }

    // 启动后台终端静默提醒任务（免服务器 Bark / ntfy）
    let notify_state = state.clone();
    tokio::spawn(async move {
        loop {
            tokio::time::sleep(Duration::from_secs(2)).await;
            let active = notify_state.active_clients.load(Ordering::Relaxed);
            if active > 0 {
                continue;
            }
            let settings = notify_state.config.lock().unwrap().notify.clone();
            if settings.bark_url.is_none() && settings.ntfy_url.is_none() {
                continue;
            }
            let idle_dur = Duration::from_secs(settings.idle_secs.max(3));
            let idle_sessions = notify_state.pty.drain_idle_notifications(idle_dur);
            for s in idle_sessions {
                let title = "Sunbeam · 终端任务已静默";
                let body = format!("「{}」可能已完成或正在等待你的输入", s.title);
                let _ = notify_state.notifier.send(&settings, title, &body).await;
            }
        }
    });

    // 后台定期刷新本机局域网 / Tailscale IP 与链路状态（支持网络切换后动态更新与重建 mDNS）
    let addr_state = state.clone();
    let mdns_bg = mdns_slot.clone();
    let mdns_host_id = host_id.clone();
    let mdns_host_name = host_name.clone();
    tokio::spawn(async move {
        loop {
            tokio::time::sleep(Duration::from_secs(15)).await;
            if let Ok((fresh, fresh_ts)) = tokio::task::spawn_blocking(|| {
                (detect_host_addresses(), detect_tailscale_status())
            })
            .await
            {
                let mut changed_addrs = None;
                {
                    let mut guard = addr_state.addresses.lock().unwrap();
                    if guard.lan_ips != fresh.lan_ips || guard.tailscale_ip != fresh.tailscale_ip {
                        tracing::info!(
                            "检测到网络地址变化: lan={:?}, tailscale={:?}",
                            fresh.lan_ips,
                            fresh.tailscale_ip
                        );
                        *guard = fresh.clone();
                        changed_addrs = Some(fresh);
                    }
                }
                if let Some(new_addrs) = changed_addrs {
                    let mut slot = mdns_bg.lock().unwrap();
                    *slot = None; // 先注销旧广播
                    *slot = MdnsAdvertiser::start(&mdns_host_id, &mdns_host_name, port, &new_addrs);
                    if slot.is_some() {
                        tracing::info!("已刷新 mDNS 广播地址: {:?}", new_addrs.all_ips());
                    }
                }
                {
                    let mut ts_guard = addr_state.tailscale_status.lock().unwrap();
                    *ts_guard = fresh_ts;
                }
            }
        }
    });

    // 打印清爽启动摘要并自动在浏览器打开高清矢量二维码
    let pin = pairing.lock().unwrap().pin().to_string();
    let all_ips = addrs.all_ips();
    println!("============================================================");
    println!("  Sunbeam · Windows 桌面伴侣已启动");
    println!("  主机名称 : {host_name} ({host_id})");
    println!("  监听端口 : {port} (HTTPS / WSS 自签 TLS)");
    println!("  局域网 IP: {}", if addrs.lan_ips.is_empty() { "未检测到".to_string() } else { addrs.lan_ips.join(", ") });
    println!("  Tailscale: {}", addrs.tailscale_ip.as_deref().unwrap_or("未检测到"));
    if addrs.tailscale_ip.is_some() && !ts_status.running {
        println!("  Tailscale提示: 当前处于停止状态，跨网连接前请先点击托盘 Connect");
    } else if addrs.tailscale_ip.is_none() {
        println!("  跨网提示 : 在电脑与 iPhone 登录同一 Tailscale 账号后，出门 4G/5G 自动切换外网直连");
    }
    println!("  管理员权限: {}", if is_process_elevated() { "是（可遥控提权窗口）" } else { "否（仅可遥控普通权限窗口）" });
    println!("  证书指纹 : {fingerprint}");
    println!("  配对 PIN : {pin}（10 分钟内有效，可随时按 r 刷新）");
    println!("  快捷键   : q 重新打开浏览器二维码 | p 暂停/恢复 | c 切换幕布 | r 刷新PIN并更新二维码 | x 吊销设备");
    println!("============================================================");
    if !cli.no_browser {
        open_pair_qr_in_browser(&host_id, &host_name, &all_ips, port, &pin, &fingerprint);
    }

    // 简易控制台交互命令（打开高清二维码页、暂停/恢复、刷新 PIN、吊销所有设备）
    let cmd_state = state.clone();
    std::thread::spawn(move || {
        use std::io::{self, BufRead};
        let stdin = io::stdin();
        for line in stdin.lock().lines().map_while(Result::ok) {
            match line.trim().to_ascii_lowercase().as_str() {
                "q" => {
                    let cfg = cmd_state.config.lock().unwrap().clone();
                    let cur_addrs = cmd_state.addresses.lock().unwrap().clone();
                    let cur_pin = cmd_state.pairing.lock().unwrap().pin().to_string();
                    open_pair_qr_in_browser(
                        &cfg.host_id,
                        &cfg.host_name,
                        &cur_addrs.all_ips(),
                        cfg.port,
                        &cur_pin,
                        &cfg.cert_fingerprint,
                    );
                }
                "p" => {
                    let prev = cmd_state.paused.load(Ordering::Relaxed);
                    let next = !prev;
                    cmd_state.paused.store(next, Ordering::Relaxed);
                    println!("[Sunbeam] 远程操控已{}", if next { "暂停" } else { "恢复" });
                }
                "c" => {
                    let next = !cmd_state.curtain.is_enabled();
                    cmd_state.curtain.set_enabled(next);
                    println!("[Sunbeam] 隐私幕布已{}", if next { "开启" } else { "关闭" });
                }
                "r" => {
                    let mut p = cmd_state.pairing.lock().unwrap();
                    p.rotate(600);
                    let new_pin = p.pin().to_string();
                    drop(p);
                    let cfg = cmd_state.config.lock().unwrap().clone();
                    let cur_addrs = cmd_state.addresses.lock().unwrap().clone();
                    println!("[Sunbeam] 新配对 PIN: {new_pin}");
                    open_pair_qr_in_browser(
                        &cfg.host_id,
                        &cfg.host_name,
                        &cur_addrs.all_ips(),
                        cfg.port,
                        &new_pin,
                        &cfg.cert_fingerprint,
                    );
                }
                "x" => {
                    {
                        let mut cfg = cmd_state.config.lock().unwrap();
                        cfg.paired_devices.clear();
                        let _ = cfg.save();
                    }
                    let next = *cmd_state.revoke_tx.borrow() + 1;
                    let _ = cmd_state.revoke_tx.send(next);
                    println!("[Sunbeam] 已吊销所有设备并断开连接。");
                }
                _ => {}
            }
        }
    });

    let app = build_router(state);
    let addr = SocketAddr::from(([0, 0, 0, 0], port));
    axum_server::bind_rustls(addr, tls_config)
        .serve(app.into_make_service_with_connect_info::<SocketAddr>())
        .await
        .expect("Sunbeam HTTPS/WSS 服务运行失败");
}
