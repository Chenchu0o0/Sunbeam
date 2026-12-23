use axum::extract::connect_info::ConnectInfo;
use axum::extract::ws::{Message, WebSocket, WebSocketUpgrade};
use axum::extract::State;
use axum::http::StatusCode;
use axum::response::{Html, IntoResponse};
use axum::routing::{get, post};
use axum::{Json, Router};
use futures_util::{SinkExt, StreamExt};
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::net::SocketAddr;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::sync::{mpsc, watch, Notify};

use crate::auth::{build_pair_uri, make_paired_device, render_svg_qr, PairingState};
use crate::capture::{
    capture_target_bgra, encode_bgra_to_jpeg_with_quality, frame_fingerprint, list_windows,
};
use crate::config::{now_epoch_secs, HostConfig};
use crate::curtain::CurtainState;
use crate::discovery::{is_tailscale_ipv4, HostAddresses, TailscaleLinkStatus};
use crate::input::{
    current_cursor_normalized, get_clipboard_text, handle_image_paste, handle_key, handle_mouse,
    handle_text, is_process_elevated, lock_workstation, set_clipboard_text,
};
use crate::notifier::Notifier;
use crate::power::KeepAwakeGuard;
use crate::protocol::{
    decode_binary_frame, decode_image_paste_payload, effective_capture_params, encode_binary_frame,
    smooth_rtt_ms, ClientMessage, QualityPreset, ServerMessage, BIN_FRAME_IMAGE_PASTE,
    BIN_FRAME_PTY_IN, BIN_FRAME_PTY_OUT, BIN_FRAME_VIDEO, BIN_FRAME_VIDEO_ACK,
};
use crate::pty::PtyManager;

#[derive(Clone)]
pub struct AppState {
    pub config: Arc<Mutex<HostConfig>>,
    pub pairing: Arc<Mutex<PairingState>>,
    pub addresses: Arc<Mutex<HostAddresses>>,
    pub tailscale_status: Arc<Mutex<TailscaleLinkStatus>>,
    pub power: Arc<KeepAwakeGuard>,
    pub curtain: Arc<CurtainState>,
    pub pty: Arc<PtyManager>,
    pub notifier: Notifier,
    pub paused: Arc<AtomicBool>,
    pub active_clients: Arc<AtomicUsize>,
    pub revoke_tx: watch::Sender<u64>,
}

#[derive(Deserialize)]
pub struct PairClaimRequest {
    pub pin: String,
    pub device_id: String,
    pub device_name: String,
}

#[derive(Serialize)]
pub struct PairClaimResponse {
    pub ok: bool,
    pub host_id: String,
    pub host_name: String,
    pub token: String,
    pub fingerprint: String,
    pub lan_ips: Vec<String>,
    pub tailscale_ip: Option<String>,
    pub port: u16,
}

#[derive(Serialize)]
pub struct HealthResponse {
    pub ok: bool,
    pub host_id: String,
    pub host_name: String,
    pub version: String,
    pub paused: bool,
    pub elevated: bool,
}

pub fn build_router(state: AppState) -> Router {
    Router::new()
        .route("/pair", get(pair_page_handler))
        .route("/api/health", get(health_handler))
        .route("/api/info", get(info_handler))
        .route("/pair/claim", post(pair_claim_handler))
        .route("/ws/host", get(ws_handler))
        .with_state(state)
}

async fn pair_page_handler(State(state): State<AppState>) -> Html<String> {
    let cfg = state.config.lock().unwrap().clone();
    let addrs = state.addresses.lock().unwrap().clone();
    let pin = state.pairing.lock().unwrap().pin().to_string();
    let uri = build_pair_uri(
        &cfg.host_id,
        &cfg.host_name,
        &addrs.all_ips(),
        cfg.port,
        &pin,
        &cfg.cert_fingerprint,
    );
    let svg = render_svg_qr(&uri);
    Html(render_pair_html(&cfg.host_name, &pin, &cfg.cert_fingerprint, &addrs.all_ips(), cfg.port, &svg))
}

pub fn render_pair_html(
    host_name: &str,
    pin: &str,
    fingerprint: &str,
    ips: &[String],
    port: u16,
    svg_qr: &str,
) -> String {
    let ip_line = if ips.is_empty() {
        "未检测到局域网 IP".to_string()
    } else {
        ips.join(" · ")
    };
    format!(
        r#"<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><title>Sunbeam 配对</title>
<style>body{{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:#F8F7F3;color:#1B1B1B;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;}}
.card{{background:#fff;border:1px solid rgba(27,27,27,.14);border-radius:24px;padding:32px 36px;max-width:400px;text-align:center;box-shadow:0 12px 36px rgba(0,0,0,.06);}}
h1{{margin:0 0 6px;font-size:22px;letter-spacing:-.4px;}}.sub{{color:#6E6D68;font-size:13px;margin-bottom:20px;}}
.qr{{display:inline-block;padding:12px;border-radius:16px;border:1px solid rgba(27,27,27,.12);background:#fff;}}
.pin{{margin:18px 0 8px;font-size:28px;font-weight:700;letter-spacing:6px;}}
.meta{{font-size:11.5px;color:#6E6D68;word-break:break-all;line-height:1.5;}}</style></head>
<body><div class="card"><h1>Sunbeam · {host_name}</h1><div class="sub">用 iPhone 打开 Sunbeam 扫描下方二维码</div>
<div class="qr">{svg_qr}</div><div class="pin">{pin}</div>
<div class="meta">地址：{ip_line} · 端口 {port}<br>指纹：{fingerprint}</div></div></body></html>"#
    )
}

async fn health_handler(State(state): State<AppState>) -> Json<HealthResponse> {
    let cfg = state.config.lock().unwrap();
    Json(HealthResponse {
        ok: true,
        host_id: cfg.host_id.clone(),
        host_name: cfg.host_name.clone(),
        version: env!("CARGO_PKG_VERSION").to_string(),
        paused: state.paused.load(Ordering::Relaxed),
        elevated: is_process_elevated(),
    })
}

async fn info_handler(State(state): State<AppState>) -> Json<serde_json::Value> {
    let cfg = state.config.lock().unwrap();
    let addrs = state.addresses.lock().unwrap();
    let ts = state.tailscale_status.lock().unwrap();
    Json(serde_json::json!({
        "host_id": cfg.host_id,
        "host_name": cfg.host_name,
        "version": env!("CARGO_PKG_VERSION"),
        "port": cfg.port,
        "fingerprint": cfg.cert_fingerprint,
        "lan_ips": addrs.lan_ips,
        "tailscale_ip": addrs.tailscale_ip,
        "tailscale_running": ts.running,
        "tailscale_relay": ts.self_relay,
    }))
}

async fn pair_claim_handler(
    State(state): State<AppState>,
    Json(req): Json<PairClaimRequest>,
) -> impl IntoResponse {
    let valid = {
        let pairing = state.pairing.lock().unwrap();
        pairing.is_valid(&req.pin)
    };
    if !valid {
        return (
            StatusCode::UNAUTHORIZED,
            Json(serde_json::json!({
                "ok": false,
                "message": "配对 PIN 无效或已过期"
            })),
        )
            .into_response();
    }

    let (device, raw_token) = make_paired_device(req.device_id, req.device_name);
    let resp = {
        let mut cfg = state.config.lock().unwrap();
        cfg.paired_devices.retain(|d| d.device_id != device.device_id);
        cfg.paired_devices.push(device);
        let _ = cfg.save();

        let addrs = state.addresses.lock().unwrap();
        PairClaimResponse {
            ok: true,
            host_id: cfg.host_id.clone(),
            host_name: cfg.host_name.clone(),
            token: raw_token,
            fingerprint: cfg.cert_fingerprint.clone(),
            lan_ips: addrs.lan_ips.clone(),
            tailscale_ip: addrs.tailscale_ip.clone(),
            port: cfg.port,
        }
    };

    // 配对成功后自动轮换一次性 PIN
    state.pairing.lock().unwrap().rotate(600);
    (StatusCode::OK, Json(resp)).into_response()
}

async fn ws_handler(
    ws: WebSocketUpgrade,
    ConnectInfo(peer_addr): ConnectInfo<SocketAddr>,
    State(state): State<AppState>,
) -> impl IntoResponse {
    ws.on_upgrade(move |socket| handle_ws(socket, state, peer_addr))
}

#[derive(Clone)]
struct CaptureConfig {
    target: String,
    quality: QualityPreset,
    route: String,
    flow_control: bool,
    revision: u64,
}

fn infer_route_from_peer(peer_addr: SocketAddr) -> String {
    match peer_addr.ip() {
        std::net::IpAddr::V4(v4) if is_tailscale_ipv4(v4) => "tailscale".to_string(),
        std::net::IpAddr::V4(v4) if v4.is_private() || v4.is_loopback() => "lan".to_string(),
        _ => "custom".to_string(),
    }
}

fn tailscale_route_for_peer(state: &AppState, peer_addr: SocketAddr, route_hint: Option<&str>) -> Option<String> {
    let ip_str = peer_addr.ip().to_string();
    let is_ts_peer = match peer_addr.ip() {
        std::net::IpAddr::V4(v4) => is_tailscale_ipv4(v4),
        _ => false,
    };
    let is_non_lan = route_hint.map(|r| !r.eq_ignore_ascii_case("lan")).unwrap_or(false);
    if !is_ts_peer && !is_non_lan {
        return None;
    }
    let ts = state.tailscale_status.lock().unwrap();
    ts.route_for_ip(&ip_str)
}

async fn handle_ws(socket: WebSocket, state: AppState, peer_addr: SocketAddr) {
    let (mut ws_tx, mut ws_rx) = socket.split();
    let (out_tx, mut out_rx) = mpsc::channel::<Message>(128);
    let (video_tx, mut video_rx) = watch::channel::<Option<Vec<u8>>>(None);

    // 独立写入任务：控制/PTY 消息优先，视频帧采用最新帧覆盖（零积压低延迟）
    let writer = tokio::spawn(async move {
        loop {
            tokio::select! {
                biased;
                maybe_msg = out_rx.recv() => {
                    let Some(msg) = maybe_msg else { break; };
                    if ws_tx.send(msg).await.is_err() {
                        break;
                    }
                }
                changed = video_rx.changed() => {
                    if changed.is_err() {
                        break;
                    }
                    let maybe_frame = video_rx.borrow_and_update().clone();
                    if let Some(bin) = maybe_frame {
                        if ws_tx.send(Message::Binary(bin)).await.is_err() {
                            break;
                        }
                    }
                }
            }
        }
    });

    let mut authed = false;
    let mut revoke_rx = state.revoke_tx.subscribe();
    let mut pty_rx = state.pty.subscribe();
    let subscribed_ptys: Arc<Mutex<HashSet<u32>>> = Arc::new(Mutex::new(HashSet::new()));
    let capture_cfg: Arc<Mutex<Option<CaptureConfig>>> = Arc::new(Mutex::new(None));
    let mut capture_revision: u64 = 0;
    let mut last_frame_hash: u64 = 0;
    let mut last_capture_revision: u64 = 0;
    let last_uipi_warn: Arc<Mutex<Option<std::time::Instant>>> = Arc::new(Mutex::new(None));
    let default_route = infer_route_from_peer(peer_addr);
    let rtt_ms = Arc::new(AtomicU32::new(if default_route == "lan" { 20 } else { 150 }));
    let sent_frame_id = Arc::new(AtomicU32::new(0));
    let acked_frame_id = Arc::new(AtomicU32::new(0));
    let last_frame_sent_ms = Arc::new(AtomicU64::new(0));
    let ack_notify = Arc::new(Notify::new());
    let current_effective_fps = Arc::new(AtomicU64::new(0));

    // 后台画面采集任务（精准帧间隔补偿 + 帧在途 ACK 流控 + 跨网 RTT 自适应降档）
    let cap_cfg_task = capture_cfg.clone();
    let out_tx_cap = out_tx.clone();
    let video_tx_cap = video_tx.clone();
    let paused_cap = state.paused.clone();
    let rtt_cap = rtt_ms.clone();
    let sent_cap = sent_frame_id.clone();
    let acked_cap = acked_frame_id.clone();
    let last_sent_cap = last_frame_sent_ms.clone();
    let ack_notify_cap = ack_notify.clone();
    let eff_fps_cap = current_effective_fps.clone();
    let capture_task = tokio::spawn(async move {
        let mut cursor_tick = 0u32;
        let mut last_change_at: Option<std::time::Instant> = None;
        let mut still_upgraded = true;
        loop {
            let tick_start = std::time::Instant::now();
            let current = cap_cfg_task.lock().unwrap().clone();
            let Some(cfg) = current else {
                tokio::time::sleep(Duration::from_millis(60)).await;
                continue;
            };
            if paused_cap.load(Ordering::Relaxed) {
                tokio::time::sleep(Duration::from_millis(200)).await;
                continue;
            }
            let cur_rtt = rtt_cap.load(Ordering::Relaxed);
            let (max_width, eff_fps, jpeg_q) =
                effective_capture_params(cfg.quality, &cfg.route, cur_rtt);
            eff_fps_cap.store(eff_fps, Ordering::Relaxed);

            // 若客户端启用流控，限制在途帧数防止弱网/中继队头阻塞导致 9999ms
            if cfg.flow_control {
                let max_in_flight = if cfg.route.eq_ignore_ascii_case("lan") && cur_rtt < 120 {
                    2u32
                } else {
                    1u32
                };
                let sent = sent_cap.load(Ordering::Relaxed);
                let acked = acked_cap.load(Ordering::Relaxed);
                let in_flight = sent.wrapping_sub(acked);
                let now_ms = now_epoch_ms();
                let last_ms = last_sent_cap.load(Ordering::Relaxed);
                if in_flight >= max_in_flight && now_ms.saturating_sub(last_ms) < 1500 {
                    tokio::select! {
                        _ = ack_notify_cap.notified() => {},
                        _ = tokio::time::sleep(Duration::from_millis(80)) => {},
                    }
                    continue;
                }
            }

            let frame_interval = Duration::from_millis((1000 / eff_fps.max(1)).max(16));
            let target = cfg.target.clone();
            let force_push = cfg.revision != last_capture_revision;
            if force_push {
                last_capture_revision = cfg.revision;
                last_frame_hash = 0;
                last_change_at = None;
                still_upgraded = true;
            }
            let prev_hash = last_frame_hash;
            let full_width = cfg.quality.max_width();
            let full_q = cfg.quality.jpeg_quality();
            let need_still_upgrade = !still_upgraded
                && last_change_at
                    .map(|t| t.elapsed() >= Duration::from_millis(350))
                    .unwrap_or(false);

            let capture_res = tokio::task::spawn_blocking(move || {
                let (bgra, w, h) = capture_target_bgra(&target, max_width)?;
                let hash = frame_fingerprint(&bgra);
                let cursor = current_cursor_normalized(Some(&target));
                if hash != prev_hash {
                    let jpeg = encode_bgra_to_jpeg_with_quality(&bgra, w, h, jpeg_q);
                    return Some((hash, jpeg, cursor, false));
                }
                if need_still_upgrade {
                    let (hi_bgra, hi_w, hi_h) = if max_width < full_width {
                        capture_target_bgra(&target, full_width).unwrap_or((bgra, w, h))
                    } else {
                        (bgra, w, h)
                    };
                    let jpeg = encode_bgra_to_jpeg_with_quality(&hi_bgra, hi_w, hi_h, full_q);
                    return Some((hash, jpeg, cursor, true));
                }
                Some((hash, None, cursor, false))
            })
            .await
            .ok()
            .flatten();

            if let Some((hash, jpeg_opt, cursor, is_still_upgrade)) = capture_res {
                if hash != last_frame_hash {
                    last_frame_hash = hash;
                    last_change_at = Some(std::time::Instant::now());
                    still_upgraded = max_width >= full_width && jpeg_q >= full_q;
                    if let Some(jpeg) = jpeg_opt {
                        let frame_id = sent_cap.fetch_add(1, Ordering::Relaxed).wrapping_add(1);
                        last_sent_cap.store(now_epoch_ms(), Ordering::Relaxed);
                        let bin = encode_binary_frame(BIN_FRAME_VIDEO, frame_id, &jpeg);
                        let _ = video_tx_cap.send(Some(bin));
                    }
                } else if is_still_upgrade {
                    still_upgraded = true;
                    if let Some(jpeg) = jpeg_opt {
                        let frame_id = sent_cap.fetch_add(1, Ordering::Relaxed).wrapping_add(1);
                        last_sent_cap.store(now_epoch_ms(), Ordering::Relaxed);
                        let bin = encode_binary_frame(BIN_FRAME_VIDEO, frame_id, &jpeg);
                        let _ = video_tx_cap.send(Some(bin));
                    }
                }
                cursor_tick = cursor_tick.wrapping_add(1);
                if cursor_tick % 4 == 0 {
                    if let Some((cx, cy)) = cursor {
                        send_json(&out_tx_cap, &ServerMessage::CursorPos { nx: cx, ny: cy }).await;
                    }
                }
            }
            let elapsed = tick_start.elapsed();
            if elapsed < frame_interval {
                tokio::time::sleep(frame_interval - elapsed).await;
            }
        }
    });

    // 主事件循环
    loop {
        tokio::select! {
            changed = revoke_rx.changed() => {
                if changed.is_ok() && authed {
                    send_json(&out_tx, &ServerMessage::AuthError { message: "设备授权已被桌面端吊销".to_string() }).await;
                    break;
                }
            }
            pty_chunk = pty_rx.recv(), if authed => {
                if let Ok(chunk) = pty_chunk {
                    let interested = subscribed_ptys.lock().unwrap().contains(&chunk.session_id);
                    if interested {
                        let frame = encode_binary_frame(BIN_FRAME_PTY_OUT, chunk.session_id, &chunk.bytes);
                        let _ = out_tx.try_send(Message::Binary(frame));
                    }
                }
            }
            incoming = ws_rx.next() => {
                let Some(Ok(msg)) = incoming else {
                    break;
                };
                match msg {
                    Message::Close(_) => break,
                    Message::Binary(bytes) if authed => {
                        if let Some((frame_type, sid, payload)) = decode_binary_frame(&bytes) {
                            if frame_type == BIN_FRAME_VIDEO_ACK {
                                let cur = acked_frame_id.load(Ordering::Relaxed);
                                if (sid.wrapping_sub(cur) as i32) > 0 {
                                    acked_frame_id.store(sid, Ordering::Relaxed);
                                    ack_notify.notify_one();
                                }
                                continue;
                            }
                            if state.paused.load(Ordering::Relaxed) {
                                continue;
                            }
                            match frame_type {
                                BIN_FRAME_PTY_IN => {
                                    let _ = state.pty.write_input(sid, payload);
                                }
                                BIN_FRAME_IMAGE_PASTE => {
                                    const MAX_IMAGE_BYTES: usize = 12 * 1024 * 1024;
                                    if payload.len() > MAX_IMAGE_BYTES {
                                        send_json(
                                            &out_tx,
                                            &ServerMessage::ImagePasteResult {
                                                ok: false,
                                                message: "图片过大（超过 12MB）".to_string(),
                                            },
                                        )
                                        .await;
                                        continue;
                                    }
                                    let Some((meta, img_slice)) = decode_image_paste_payload(payload) else {
                                        send_json(
                                            &out_tx,
                                            &ServerMessage::ImagePasteResult {
                                                ok: false,
                                                message: "图片数据格式无效".to_string(),
                                            },
                                        )
                                        .await;
                                        continue;
                                    };
                                    let img_vec = img_slice.to_vec();
                                    let tx = out_tx.clone();
                                    tokio::spawn(async move {
                                        let res = tokio::task::spawn_blocking(move || {
                                            handle_image_paste(
                                                meta.target.as_deref(),
                                                &img_vec,
                                                meta.caption.as_deref(),
                                                meta.submit_enter,
                                            )
                                        })
                                        .await;
                                        let (ok, message) = match res {
                                            Ok(Ok(msg)) => (true, msg),
                                            Ok(Err(err)) => (false, err),
                                            Err(e) => (false, format!("处理图片失败: {e}")),
                                        };
                                        send_json(&tx, &ServerMessage::ImagePasteResult { ok, message }).await;
                                    });
                                }
                                _ => {}
                            }
                        }
                    }
                    Message::Text(text) => {
                        let Ok(cmd) = serde_json::from_str::<ClientMessage>(&text) else {
                            send_json(&out_tx, &ServerMessage::Error { message: "无法解析的指令格式".to_string() }).await;
                            continue;
                        };
                        match cmd {
                            ClientMessage::Auth { token, device_name } => {
                                let verified = {
                                    let cfg = state.config.lock().unwrap();
                                    cfg.verify_token(&token).is_some()
                                };
                                if !verified {
                                    send_json(&out_tx, &ServerMessage::AuthError {
                                        message: "Token 无效或已失效，请重新配对".to_string(),
                                    }).await;
                                    break;
                                }
                                if !authed {
                                    authed = true;
                                    state.active_clients.fetch_add(1, Ordering::Relaxed);
                                }
                                tracing::info!("已认证移动端接入: {:?}", device_name);
                                let cfg = state.config.lock().unwrap().clone();
                                let addrs = state.addresses.lock().unwrap().clone();
                                let ts_route = tailscale_route_for_peer(&state, peer_addr, Some(&default_route));
                                send_json(&out_tx, &ServerMessage::AuthOk {
                                    host_id: cfg.host_id,
                                    host_name: cfg.host_name,
                                    keep_awake: state.power.is_enabled(),
                                    paused: state.paused.load(Ordering::Relaxed),
                                    bark_url: cfg.notify.bark_url,
                                    ntfy_url: cfg.notify.ntfy_url,
                                    idle_secs: cfg.notify.idle_secs,
                                    lan_ips: addrs.lan_ips,
                                    tailscale_ip: addrs.tailscale_ip,
                                    elevated: is_process_elevated(),
                                    curtain_enabled: state.curtain.is_enabled(),
                                    tailscale_route: ts_route,
                                }).await;
                                let windows = tokio::task::spawn_blocking(list_windows).await.unwrap_or_default();
                                send_json(&out_tx, &ServerMessage::WindowListResult { windows }).await;
                                send_json(&out_tx, &ServerMessage::PtyListResult { sessions: state.pty.list() }).await;
                            }
                            _ if !authed => {
                                send_json(&out_tx, &ServerMessage::AuthError { message: "请先完成认证".to_string() }).await;
                                break;
                            }
                            ClientMessage::Ping { ts } => {
                                let route_hint = capture_cfg
                                    .lock()
                                    .unwrap()
                                    .as_ref()
                                    .map(|c| c.route.clone());
                                let ts_route = tailscale_route_for_peer(
                                    &state,
                                    peer_addr,
                                    route_hint.as_deref().or(Some(&default_route)),
                                );
                                let fps_val = current_effective_fps.load(Ordering::Relaxed);
                                send_json(
                                    &out_tx,
                                    &ServerMessage::Pong {
                                        ts,
                                        tailscale_route: ts_route,
                                        effective_fps: if fps_val > 0 { Some(fps_val) } else { None },
                                    },
                                )
                                .await;
                            }
                            ClientMessage::WindowList => {
                                let windows = tokio::task::spawn_blocking(list_windows).await.unwrap_or_default();
                                send_json(&out_tx, &ServerMessage::WindowListResult { windows }).await;
                            }
                            ClientMessage::CaptureStart {
                                target,
                                quality,
                                route,
                                flow_control,
                            } => {
                                capture_revision = capture_revision.wrapping_add(1);
                                let resolved_route = route
                                    .map(|r| r.trim().to_ascii_lowercase())
                                    .filter(|r| !r.is_empty())
                                    .unwrap_or_else(|| default_route.clone());
                                *capture_cfg.lock().unwrap() = Some(CaptureConfig {
                                    target,
                                    quality,
                                    route: resolved_route,
                                    flow_control,
                                    revision: capture_revision,
                                });
                                let cur_sent = sent_frame_id.load(Ordering::Relaxed);
                                acked_frame_id.store(cur_sent, Ordering::Relaxed);
                                ack_notify.notify_one();
                            }
                            ClientMessage::CaptureStop => {
                                *capture_cfg.lock().unwrap() = None;
                            }
                            ClientMessage::NetworkHint { route, rtt_ms: hint_rtt } => {
                                if let Some(r) = hint_rtt {
                                    let prev = rtt_ms.load(Ordering::Relaxed);
                                    rtt_ms.store(smooth_rtt_ms(prev, r), Ordering::Relaxed);
                                }
                                if let Some(rt) = route {
                                    let clean = rt.trim().to_ascii_lowercase();
                                    if !clean.is_empty() {
                                        if let Some(cfg) = capture_cfg.lock().unwrap().as_mut() {
                                            cfg.route = clean;
                                        }
                                    }
                                }
                            }
                            ClientMessage::InputMouse { kind, target, nx, ny, dx, dy, button, delta } => {
                                if state.paused.load(Ordering::Relaxed) {
                                    continue;
                                }
                                let warn_tx = out_tx.clone();
                                let warn_gate = last_uipi_warn.clone();
                                tokio::task::spawn_blocking(move || {
                                    let ok = handle_mouse(&kind, target.as_deref(), nx, ny, dx, dy, button.as_deref(), delta);
                                    if !ok && !is_process_elevated() {
                                        notify_uipi_blocked_throttled(&warn_tx, &warn_gate);
                                    }
                                });
                            }
                            ClientMessage::InputKey { target, vk, modifiers, down } => {
                                if state.paused.load(Ordering::Relaxed) {
                                    continue;
                                }
                                let warn_tx = out_tx.clone();
                                let warn_gate = last_uipi_warn.clone();
                                tokio::task::spawn_blocking(move || {
                                    let ok = handle_key(target.as_deref(), vk, &modifiers, down);
                                    if !ok && !is_process_elevated() {
                                        notify_uipi_blocked_throttled(&warn_tx, &warn_gate);
                                    }
                                });
                            }
                            ClientMessage::InputText { target, text, submit_enter } => {
                                if state.paused.load(Ordering::Relaxed) {
                                    continue;
                                }
                                let warn_tx = out_tx.clone();
                                let warn_gate = last_uipi_warn.clone();
                                tokio::task::spawn_blocking(move || {
                                    let ok = handle_text(target.as_deref(), &text, submit_enter);
                                    if !ok && !is_process_elevated() {
                                        notify_uipi_blocked_throttled(&warn_tx, &warn_gate);
                                    }
                                });
                            }
                            ClientMessage::PtyList => {
                                send_json(&out_tx, &ServerMessage::PtyListResult { sessions: state.pty.list() }).await;
                            }
                            ClientMessage::PtyCreate { shell, cols, rows, title } => {
                                match state.pty.create(shell, title, cols.unwrap_or(80), rows.unwrap_or(24)) {
                                    Ok(session) => {
                                        subscribed_ptys.lock().unwrap().insert(session.id);
                                        send_json(&out_tx, &ServerMessage::PtyCreated { session }).await;
                                    }
                                    Err(e) => {
                                        send_json(&out_tx, &ServerMessage::Error { message: e }).await;
                                    }
                                }
                            }
                            ClientMessage::PtySubscribe { id } => {
                                subscribed_ptys.lock().unwrap().insert(id);
                                if let Some(snap) = state.pty.snapshot(id) {
                                    if !snap.is_empty() {
                                        let bin = encode_binary_frame(BIN_FRAME_PTY_OUT, id, &snap);
                                        let _ = out_tx.try_send(Message::Binary(bin));
                                    }
                                }
                            }
                            ClientMessage::PtyResize { id, cols, rows } => {
                                let _ = state.pty.resize(id, cols, rows);
                            }
                            ClientMessage::PtyClose { id } => {
                                subscribed_ptys.lock().unwrap().remove(&id);
                                if state.pty.close(id) {
                                    send_json(&out_tx, &ServerMessage::PtyClosed { id }).await;
                                }
                            }
                            ClientMessage::PowerKeepAwake { enabled } => {
                                state.power.set_enabled(enabled);
                                let paired_count = {
                                    let mut cfg = state.config.lock().unwrap();
                                    cfg.keep_awake = enabled;
                                    let _ = cfg.save();
                                    cfg.paired_devices.len()
                                };
                                send_json(&out_tx, &ServerMessage::HostStatus {
                                    keep_awake: enabled,
                                    paused: state.paused.load(Ordering::Relaxed),
                                    elevated: is_process_elevated(),
                                    paired_count,
                                    curtain_enabled: state.curtain.is_enabled(),
                                }).await;
                            }
                            ClientMessage::PowerLock => {
                                let ok = tokio::task::spawn_blocking(lock_workstation)
                                    .await
                                    .unwrap_or(false);
                                send_json(
                                    &out_tx,
                                    &ServerMessage::NotifyResult {
                                        ok,
                                        message: if ok {
                                            "电脑已锁定".to_string()
                                        } else {
                                            "远程锁屏失败".to_string()
                                        },
                                    },
                                )
                                .await;
                            }
                            ClientMessage::ClipboardPull => {
                                let res = tokio::task::spawn_blocking(get_clipboard_text)
                                    .await
                                    .unwrap_or_else(|e| Err(format!("读取失败: {e}")));
                                let msg = match res {
                                    Ok(text) => ServerMessage::ClipboardResult {
                                        ok: true,
                                        text: Some(text),
                                        message: "已读取电脑剪贴板".to_string(),
                                    },
                                    Err(err) => ServerMessage::ClipboardResult {
                                        ok: false,
                                        text: None,
                                        message: err,
                                    },
                                };
                                send_json(&out_tx, &msg).await;
                            }
                            ClientMessage::ClipboardPush { text } => {
                                let res = tokio::task::spawn_blocking(move || set_clipboard_text(&text))
                                    .await
                                    .unwrap_or_else(|e| Err(format!("写入失败: {e}")));
                                let msg = match res {
                                    Ok(()) => ServerMessage::ClipboardResult {
                                        ok: true,
                                        text: None,
                                        message: "已写入电脑剪贴板".to_string(),
                                    },
                                    Err(err) => ServerMessage::ClipboardResult {
                                        ok: false,
                                        text: None,
                                        message: err,
                                    },
                                };
                                send_json(&out_tx, &msg).await;
                            }
                            ClientMessage::CurtainSet { enabled } => {
                                state.curtain.set_enabled(enabled);
                                let tx = out_tx.clone();
                                let st = state.clone();
                                tokio::spawn(async move {
                                    tokio::time::sleep(Duration::from_millis(60)).await;
                                    let actual = st.curtain.is_enabled();
                                    tracing::info!("隐私幕布实际状态: {}", if actual { "开启" } else { "关闭" });
                                    let paired_count = st.config.lock().unwrap().paired_devices.len();
                                    send_json(&tx, &ServerMessage::HostStatus {
                                        keep_awake: st.power.is_enabled(),
                                        paused: st.paused.load(Ordering::Relaxed),
                                        elevated: is_process_elevated(),
                                        paired_count,
                                        curtain_enabled: actual,
                                    }).await;
                                });
                            }
                            ClientMessage::NotifyConfig { bark_url, ntfy_url, idle_secs } => {
                                {
                                    let mut cfg = state.config.lock().unwrap();
                                    cfg.notify.bark_url = bark_url;
                                    cfg.notify.ntfy_url = ntfy_url;
                                    if let Some(s) = idle_secs {
                                        cfg.notify.idle_secs = s.clamp(3, 300);
                                    }
                                    let _ = cfg.save();
                                }
                                send_json(&out_tx, &ServerMessage::NotifyResult {
                                    ok: true,
                                    message: "推送配置已保存到桌面端".to_string(),
                                }).await;
                            }
                            ClientMessage::NotifyTest => {
                                let settings = state.config.lock().unwrap().notify.clone();
                                let res = state
                                    .notifier
                                    .send(&settings, "Sunbeam", "这是一条来自 Windows 桌面伴侣的测试推送。")
                                    .await;
                                match res {
                                    Ok(message) => send_json(&out_tx, &ServerMessage::NotifyResult { ok: true, message }).await,
                                    Err(message) => send_json(&out_tx, &ServerMessage::NotifyResult { ok: false, message }).await,
                                }
                            }
                        }
                    }
                    _ => {}
                }
            }
        }
    }

    if authed {
        let prev = state.active_clients.fetch_sub(1, Ordering::Relaxed);
        if prev <= 1 && state.curtain.is_enabled() {
            state.curtain.set_enabled(false);
            tracing::info!("所有客户端已断开，自动关闭隐私幕布以防黑屏");
        }
    }
    capture_task.abort();
    drop(video_tx);
    drop(out_tx);
    let _ = writer.await;
}

fn notify_uipi_blocked_throttled(
    tx: &mpsc::Sender<Message>,
    last_warn: &Arc<Mutex<Option<std::time::Instant>>>,
) {
    let should_warn = {
        let mut guard = last_warn.lock().unwrap();
        let now = std::time::Instant::now();
        match *guard {
            Some(prev) if now.duration_since(prev) < Duration::from_secs(5) => false,
            _ => {
                *guard = Some(now);
                true
            }
        }
    };
    if should_warn {
        let msg = ServerMessage::Error {
            message: "输入被 Windows 拦截：当前目标窗口需要管理员权限，请右键以管理员身份运行 sunbeam-host.exe".to_string(),
        };
        if let Ok(text) = serde_json::to_string(&msg) {
            let _ = tx.try_send(Message::Text(text));
        }
    }
}

async fn send_json(tx: &mpsc::Sender<Message>, msg: &ServerMessage) {
    if let Ok(text) = serde_json::to_string(msg) {
        let _ = tx.send(Message::Text(text)).await;
    }
}

fn now_epoch_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or_else(|_| now_epoch_secs().saturating_mul(1000))
}
