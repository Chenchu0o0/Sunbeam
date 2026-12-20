use axum::extract::ws::{Message, WebSocket, WebSocketUpgrade};
use axum::extract::State;
use axum::http::StatusCode;
use axum::response::IntoResponse;
use axum::routing::{get, post};
use axum::{Json, Router};
use futures_util::{SinkExt, StreamExt};
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::sync::{mpsc, watch};

use crate::auth::{make_paired_device, PairingState};
use crate::capture::{capture_target_bgra, encode_bgra_to_jpeg, frame_fingerprint, list_windows};
use crate::config::HostConfig;
use crate::discovery::HostAddresses;
use crate::input::{current_cursor_normalized, handle_key, handle_mouse, handle_text, is_process_elevated};
use crate::notifier::Notifier;
use crate::power::KeepAwakeGuard;
use crate::protocol::{
    decode_binary_frame, encode_binary_frame, ClientMessage, QualityPreset, ServerMessage,
    BIN_FRAME_PTY_IN, BIN_FRAME_PTY_OUT, BIN_FRAME_VIDEO,
};
use crate::pty::PtyManager;

#[derive(Clone)]
pub struct AppState {
    pub config: Arc<Mutex<HostConfig>>,
    pub pairing: Arc<Mutex<PairingState>>,
    pub addresses: Arc<Mutex<HostAddresses>>,
    pub power: Arc<KeepAwakeGuard>,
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
        .route("/api/health", get(health_handler))
        .route("/api/info", get(info_handler))
        .route("/pair/claim", post(pair_claim_handler))
        .route("/ws/host", get(ws_handler))
        .with_state(state)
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
    Json(serde_json::json!({
        "host_id": cfg.host_id,
        "host_name": cfg.host_name,
        "version": env!("CARGO_PKG_VERSION"),
        "port": cfg.port,
        "fingerprint": cfg.cert_fingerprint,
        "lan_ips": addrs.lan_ips,
        "tailscale_ip": addrs.tailscale_ip,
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
    State(state): State<AppState>,
) -> impl IntoResponse {
    ws.on_upgrade(move |socket| handle_ws(socket, state))
}

#[derive(Clone)]
struct CaptureConfig {
    target: String,
    quality: QualityPreset,
}

async fn handle_ws(socket: WebSocket, state: AppState) {
    let (mut ws_tx, mut ws_rx) = socket.split();
    let (out_tx, mut out_rx) = mpsc::channel::<Message>(128);

    // 独立写入任务
    let writer = tokio::spawn(async move {
        while let Some(msg) = out_rx.recv().await {
            if ws_tx.send(msg).await.is_err() {
                break;
            }
        }
    });

    let mut authed = false;
    let mut revoke_rx = state.revoke_tx.subscribe();
    let mut pty_rx = state.pty.subscribe();
    let subscribed_ptys: Arc<Mutex<HashSet<u32>>> = Arc::new(Mutex::new(HashSet::new()));
    let capture_cfg: Arc<Mutex<Option<CaptureConfig>>> = Arc::new(Mutex::new(None));
    let mut last_frame_hash: u64 = 0;

    // 后台画面采集任务（仅在 authed && capture_cfg Some && !paused 时推帧）
    let cap_cfg_task = capture_cfg.clone();
    let out_tx_cap = out_tx.clone();
    let paused_cap = state.paused.clone();
    let capture_task = tokio::spawn(async move {
        let mut cursor_tick = 0u32;
        loop {
            let current = cap_cfg_task.lock().unwrap().clone();
            let Some(cfg) = current else {
                tokio::time::sleep(Duration::from_millis(80)).await;
                continue;
            };
            if paused_cap.load(Ordering::Relaxed) {
                tokio::time::sleep(Duration::from_millis(200)).await;
                continue;
            }
            let frame_interval = Duration::from_millis((1000 / cfg.quality.fps().max(1)).max(33));
            let target = cfg.target.clone();
            let quality = cfg.quality;

            let capture_res = tokio::task::spawn_blocking(move || {
                let (bgra, w, h) = capture_target_bgra(&target)?;
                let hash = frame_fingerprint(&bgra);
                let cursor = current_cursor_normalized(Some(&target));
                Some((bgra, w, h, hash, cursor))
            })
            .await
            .ok()
            .flatten();

            if let Some((bgra, w, h, hash, cursor)) = capture_res {
                if hash != last_frame_hash {
                    last_frame_hash = hash;
                    let encoded = tokio::task::spawn_blocking(move || {
                        encode_bgra_to_jpeg(&bgra, w, h, quality)
                    })
                    .await
                    .ok()
                    .flatten();
                    if let Some(jpeg) = encoded {
                        let bin = encode_binary_frame(BIN_FRAME_VIDEO, 0, &jpeg);
                        let _ = out_tx_cap.try_send(Message::Binary(bin));
                    }
                }
                cursor_tick = cursor_tick.wrapping_add(1);
                if cursor_tick % 4 == 0 {
                    if let Some((cx, cy)) = cursor {
                        send_json(&out_tx_cap, &ServerMessage::CursorPos { nx: cx, ny: cy }).await;
                    }
                }
            }
            tokio::time::sleep(frame_interval).await;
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
                        if state.paused.load(Ordering::Relaxed) {
                            continue;
                        }
                        if let Some((BIN_FRAME_PTY_IN, sid, payload)) = decode_binary_frame(&bytes) {
                            let _ = state.pty.write_input(sid, payload);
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
                                send_json(&out_tx, &ServerMessage::AuthOk {
                                    host_id: cfg.host_id,
                                    host_name: cfg.host_name,
                                    keep_awake: state.power.is_enabled(),
                                    paused: state.paused.load(Ordering::Relaxed),
                                    bark_url: cfg.notify.bark_url,
                                    ntfy_url: cfg.notify.ntfy_url,
                                    idle_secs: cfg.notify.idle_secs,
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
                                send_json(&out_tx, &ServerMessage::Pong { ts }).await;
                            }
                            ClientMessage::WindowList => {
                                let windows = tokio::task::spawn_blocking(list_windows).await.unwrap_or_default();
                                send_json(&out_tx, &ServerMessage::WindowListResult { windows }).await;
                            }
                            ClientMessage::CaptureStart { target, quality } => {
                                *capture_cfg.lock().unwrap() = Some(CaptureConfig { target, quality });
                            }
                            ClientMessage::CaptureStop => {
                                *capture_cfg.lock().unwrap() = None;
                            }
                            ClientMessage::InputMouse { kind, target, nx, ny, dx, dy, button, delta } => {
                                if state.paused.load(Ordering::Relaxed) {
                                    continue;
                                }
                                tokio::task::spawn_blocking(move || {
                                    handle_mouse(&kind, target.as_deref(), nx, ny, dx, dy, button.as_deref(), delta);
                                });
                            }
                            ClientMessage::InputKey { target, vk, modifiers, down } => {
                                if state.paused.load(Ordering::Relaxed) {
                                    continue;
                                }
                                tokio::task::spawn_blocking(move || {
                                    handle_key(target.as_deref(), vk, &modifiers, down);
                                });
                            }
                            ClientMessage::InputText { target, text, submit_enter } => {
                                if state.paused.load(Ordering::Relaxed) {
                                    continue;
                                }
                                tokio::task::spawn_blocking(move || {
                                    handle_text(target.as_deref(), &text, submit_enter);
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
                                }).await;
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
                                    .send(&settings, "Sunbeam 晴束", "这是一条来自 Windows 桌面伴侣的测试推送。")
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
        state.active_clients.fetch_sub(1, Ordering::Relaxed);
    }
    capture_task.abort();
    drop(out_tx);
    let _ = writer.await;
}

async fn send_json(tx: &mpsc::Sender<Message>, msg: &ServerMessage) {
    if let Ok(text) = serde_json::to_string(msg) {
        let _ = tx.send(Message::Text(text)).await;
    }
}
