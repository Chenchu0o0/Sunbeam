use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

/// 远程真·物理隐私幕布控制器（Windows 上创建全屏防窥黑幕并通过 WDA_EXCLUDEFROMCAPTURE 让截屏穿透）
pub struct CurtainState {
    enabled: Arc<AtomicBool>,
    #[cfg(windows)]
    tx: std::sync::mpsc::Sender<CurtainCmd>,
}

#[cfg(windows)]
enum CurtainCmd {
    Show,
    Hide,
    Shutdown,
}

impl Default for CurtainState {
    fn default() -> Self {
        Self::new()
    }
}

impl CurtainState {
    pub fn new() -> Self {
        let enabled = Arc::new(AtomicBool::new(false));
        #[cfg(windows)]
        {
            let (tx, rx) = std::sync::mpsc::channel::<CurtainCmd>();
            let enabled_bg = enabled.clone();
            std::thread::Builder::new()
                .name("sunbeam-curtain".to_string())
                .spawn(move || win_impl::run_curtain_thread(rx, enabled_bg))
                .expect("无法启动隐私幕布线程");
            Self { enabled, tx }
        }
        #[cfg(not(windows))]
        {
            Self { enabled }
        }
    }

    pub fn is_enabled(&self) -> bool {
        self.enabled.load(Ordering::Relaxed)
    }

    pub fn set_enabled(&self, enabled: bool) {
        self.enabled.store(enabled, Ordering::Relaxed);
        #[cfg(windows)]
        {
            let cmd = if enabled {
                CurtainCmd::Show
            } else {
                CurtainCmd::Hide
            };
            let _ = self.tx.send(cmd);
        }
    }
}

#[cfg(windows)]
impl Drop for CurtainState {
    fn drop(&mut self) {
        let _ = self.tx.send(CurtainCmd::Shutdown);
    }
}

#[cfg(windows)]
mod win_impl {
    use super::CurtainCmd;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::mpsc::Receiver;
    use std::sync::Arc;
    use std::time::Duration;
    use windows::core::w;
    use windows::Win32::Foundation::{COLORREF, HINSTANCE, HWND, LPARAM, LRESULT, RECT, WPARAM};
    use windows::Win32::Graphics::Gdi::{
        BeginPaint, DrawTextW, EndPaint, FillRect, GetStockObject, InvalidateRect, SetBkMode,
        SetTextColor, BLACK_BRUSH, DT_CENTER, DT_SINGLELINE, DT_VCENTER, HBRUSH, PAINTSTRUCT,
        TRANSPARENT,
    };
    use windows::Win32::System::LibraryLoader::GetModuleHandleW;
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        GetAsyncKeyState, VK_CONTROL, VK_ESCAPE, VK_MENU,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, GetClientRect,
        GetSystemMetrics, PeekMessageW, RegisterClassW, SetLayeredWindowAttributes,
        SetWindowDisplayAffinity, SetWindowPos, ShowWindow, TranslateMessage, HWND_TOPMOST,
        LWA_ALPHA, MSG, PM_REMOVE, SM_CXVIRTUALSCREEN, SM_CYVIRTUALSCREEN, SM_XVIRTUALSCREEN,
        SM_YVIRTUALSCREEN, SWP_NOACTIVATE, SWP_SHOWWINDOW, SW_HIDE, SW_SHOWNOACTIVATE,
        WDA_EXCLUDEFROMCAPTURE, WDA_NONE, WM_PAINT, WNDCLASSW, WS_EX_LAYERED, WS_EX_NOACTIVATE,
        WS_EX_TOOLWINDOW, WS_EX_TOPMOST, WS_EX_TRANSPARENT, WS_POPUP,
    };

    unsafe extern "system" fn curtain_wnd_proc(
        hwnd: HWND,
        msg: u32,
        wparam: WPARAM,
        lparam: LPARAM,
    ) -> LRESULT {
        if msg == WM_PAINT {
            let mut ps = PAINTSTRUCT::default();
            let hdc = BeginPaint(hwnd, &mut ps);
            if !hdc.0.is_null() {
                let mut rc = RECT::default();
                let _ = GetClientRect(hwnd, &mut rc);
                let brush = HBRUSH(GetStockObject(BLACK_BRUSH).0);
                let _ = FillRect(hdc, &rc, brush);
                SetBkMode(hdc, TRANSPARENT);
                SetTextColor(hdc, COLORREF(0x00444444));
                let mut hint: Vec<u16> =
                    "Sunbeam 隐私幕布已开启 · 按 Ctrl+Alt+Esc 可随时关闭"
                        .encode_utf16()
                        .collect();
                let _ = DrawTextW(
                    hdc,
                    &mut hint,
                    &mut rc,
                    DT_CENTER | DT_VCENTER | DT_SINGLELINE,
                );
            }
            let _ = EndPaint(hwnd, &ps);
            return LRESULT(0);
        }
        DefWindowProcW(hwnd, msg, wparam, lparam)
    }

    fn ensure_class_registered() -> Option<HINSTANCE> {
        unsafe {
            let hmodule = GetModuleHandleW(None).ok()?;
            let hinstance: HINSTANCE = hmodule.into();
            let brush = HBRUSH(GetStockObject(BLACK_BRUSH).0);
            let wc = WNDCLASSW {
                lpfnWndProc: Some(curtain_wnd_proc),
                hInstance: hinstance,
                hbrBackground: brush,
                lpszClassName: w!("SunbeamPrivacyCurtain"),
                ..Default::default()
            };
            let _ = RegisterClassW(&wc);
            Some(hinstance)
        }
    }

    unsafe fn pump_pending_messages() {
        let mut msg = MSG::default();
        while PeekMessageW(&mut msg, HWND::default(), 0, 0, PM_REMOVE).as_bool() {
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }

    unsafe fn create_curtain_window(hinstance: HINSTANCE) -> Option<HWND> {
        let x = GetSystemMetrics(SM_XVIRTUALSCREEN);
        let y = GetSystemMetrics(SM_YVIRTUALSCREEN);
        let w = GetSystemMetrics(SM_CXVIRTUALSCREEN).max(1);
        let h = GetSystemMetrics(SM_CYVIRTUALSCREEN).max(1);

        let ex_style = WS_EX_TOPMOST
            | WS_EX_LAYERED
            | WS_EX_TRANSPARENT
            | WS_EX_TOOLWINDOW
            | WS_EX_NOACTIVATE;

        let hwnd = CreateWindowExW(
            ex_style,
            w!("SunbeamPrivacyCurtain"),
            w!("Sunbeam Privacy Curtain"),
            WS_POPUP,
            x,
            y,
            w,
            h,
            HWND::default(),
            None,
            hinstance,
            None,
        )
        .ok()?;

        let _ = SetLayeredWindowAttributes(hwnd, COLORREF(0), 255, LWA_ALPHA);
        if SetWindowDisplayAffinity(hwnd, WDA_EXCLUDEFROMCAPTURE).is_err() {
            tracing::warn!(
                "SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE) 失败，取消显示隐私幕布以免手机黑屏"
            );
            close_curtain_window(hwnd);
            return None;
        }
        let _ = SetWindowPos(
            hwnd,
            HWND_TOPMOST,
            x,
            y,
            w,
            h,
            SWP_NOACTIVATE | SWP_SHOWWINDOW,
        );
        let _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE);
        let _ = InvalidateRect(hwnd, None, true);
        pump_pending_messages();
        Some(hwnd)
    }

    unsafe fn close_curtain_window(hwnd: HWND) {
        let _ = SetWindowDisplayAffinity(hwnd, WDA_NONE);
        let _ = ShowWindow(hwnd, SW_HIDE);
        let _ = DestroyWindow(hwnd);
        pump_pending_messages();
        let _ = InvalidateRect(HWND::default(), None, true);
    }

    fn is_escape_hotkey_pressed() -> bool {
        unsafe {
            let ctrl = (GetAsyncKeyState(VK_CONTROL.0 as i32) as u16 & 0x8000) != 0;
            let alt = (GetAsyncKeyState(VK_MENU.0 as i32) as u16 & 0x8000) != 0;
            let esc = (GetAsyncKeyState(VK_ESCAPE.0 as i32) as u16 & 0x8000) != 0;
            ctrl && alt && esc
        }
    }

    pub fn run_curtain_thread(rx: Receiver<CurtainCmd>, enabled: Arc<AtomicBool>) {
        let hinstance = ensure_class_registered();
        let mut active_hwnd: Option<HWND> = None;

        loop {
            let mut should_quit = false;
            loop {
                match rx.try_recv() {
                    Ok(CurtainCmd::Show) => {
                        if active_hwnd.is_none() {
                            if let Some(hinst) = hinstance {
                                active_hwnd = unsafe { create_curtain_window(hinst) };
                            }
                            if active_hwnd.is_none() {
                                enabled.store(false, Ordering::Relaxed);
                            } else {
                                tracing::info!("隐私幕布已开启（本机可按 Ctrl+Alt+Esc 随时关闭）");
                            }
                        }
                    }
                    Ok(CurtainCmd::Hide) => {
                        if let Some(hwnd) = active_hwnd.take() {
                            unsafe {
                                close_curtain_window(hwnd);
                            }
                            tracing::info!("隐私幕布已销毁并刷新桌面");
                        }
                        enabled.store(false, Ordering::Relaxed);
                    }
                    Ok(CurtainCmd::Shutdown) | Err(std::sync::mpsc::TryRecvError::Disconnected) => {
                        should_quit = true;
                        break;
                    }
                    Err(std::sync::mpsc::TryRecvError::Empty) => break,
                }
            }

            if should_quit {
                if let Some(hwnd) = active_hwnd.take() {
                    unsafe {
                        close_curtain_window(hwnd);
                    }
                }
                break;
            }

            // 本机物理逃生快捷键：Ctrl+Alt+Esc 一键解除黑幕
            if active_hwnd.is_some() && is_escape_hotkey_pressed() {
                if let Some(hwnd) = active_hwnd.take() {
                    unsafe {
                        close_curtain_window(hwnd);
                    }
                }
                enabled.store(false, Ordering::Relaxed);
                tracing::info!("检测到 Ctrl+Alt+Esc，已强制关闭隐私幕布");
            }

            // 无论窗口是否存在，始终持续泵消息队列，避免 DWM 销毁阻塞
            unsafe {
                pump_pending_messages();
            }
            std::thread::sleep(Duration::from_millis(if active_hwnd.is_some() {
                16
            } else {
                32
            }));
        }
    }
}
