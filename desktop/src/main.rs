#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]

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
mod tray_ui;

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

    /// 启动后静默隐藏至右下角系统托盘（供开机自启使用）
    #[arg(long)]
    minimized: bool,

    /// 以管理员身份重启时等待旧实例释放端口
    #[arg(long)]
    elevated_restart: bool,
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
        {
            use std::os::windows::process::CommandExt;
            const CREATE_NO_WINDOW: u32 = 0x0800_0000;
            let _ = std::process::Command::new("cmd")
                .args(["/C", "start", "", &path.to_string_lossy()])
                .creation_flags(CREATE_NO_WINDOW)
                .spawn();
        }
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

fn main() {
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
    if cli.elevated_restart {
        std::thread::sleep(Duration::from_millis(500));
    }

    let instance_guard = tray_ui::acquire_single_instance_or_activate();
    if instance_guard.is_none() {
        return;
    }

    let rt = tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()
        .expect("无法创建 Tokio 运行时");

    let (state, tls_config, port) = rt.block_on(async {
        let addrs = detect_host_addresses();
        let ts_status = detect_tailscale_status();
        let mut cfg =
            HostConfig::load_or_create_with_regen(cli.port, &addrs.all_ips(), cli.regen_cert);

        if cli.revoke_all {
            cfg.paired_devices.clear();
            let _ = cfg.save();
            println!("[Sunbeam] 已吊销所有已配对设备。");
        }

        let port = cfg.port;
        let host_id = cfg.host_id.clone();
        let host_name = cfg.host_name.clone();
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
            pairing,
            addresses: Arc::new(Mutex::new(addrs.clone())),
            tailscale_status: Arc::new(Mutex::new(ts_status)),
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
                        if guard.lan_ips != fresh.lan_ips
                            || guard.tailscale_ip != fresh.tailscale_ip
                        {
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
                        *slot = None;
                        *slot =
                            MdnsAdvertiser::start(&mdns_host_id, &mdns_host_name, port, &new_addrs);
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

        if cli.show_qr && !cli.no_browser {
            let cfg = state.config.lock().unwrap().clone();
            let cur_addrs = state.addresses.lock().unwrap().clone();
            let cur_pin = state.pairing.lock().unwrap().pin().to_string();
            open_pair_qr_in_browser(
                &cfg.host_id,
                &cfg.host_name,
                &cur_addrs.all_ips(),
                cfg.port,
                &cur_pin,
                &cfg.cert_fingerprint,
            );
        }

        (state, tls_config, port)
    });

    // 后台线程运行 HTTPS/WSS 服务，主线程运行 Windows 原生托盘与宣雪白控制小窗
    let srv_state = state.clone();
    std::thread::spawn(move || {
        rt.block_on(async move {
            let app = build_router(srv_state);
            let addr = SocketAddr::from(([0, 0, 0, 0], port));
            let _ = axum_server::bind_rustls(addr, tls_config)
                .serve(app.into_make_service_with_connect_info::<SocketAddr>())
                .await;
        });
    });

    tray_ui::run_tray_and_window(state, cli.minimized, instance_guard);
}
