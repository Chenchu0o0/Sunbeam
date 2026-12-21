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
    use std::sync::mpsc::Receiver;
    use std::time::Duration;
    use windows::core::w;
    use windows::Win32::Foundation::{COLORREF, HINSTANCE, HWND, LPARAM, LRESULT, WPARAM};
    use windows::Win32::Graphics::Gdi::{GetStockObject, BLACK_BRUSH, HBRUSH};
    use windows::Win32::System::LibraryLoader::GetModuleHandleW;
    use windows::Win32::UI::WindowsAndMessaging::{
        CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, GetSystemMetrics,
        PeekMessageW, RegisterClassW, SetLayeredWindowAttributes, SetWindowDisplayAffinity,
        SetWindowPos, ShowWindow, TranslateMessage, HWND_TOPMOST, LWA_ALPHA, MSG, PM_REMOVE,
        SM_CXVIRTUALSCREEN, SM_CYVIRTUALSCREEN, SM_XVIRTUALSCREEN, SM_YVIRTUALSCREEN,
        SWP_NOACTIVATE, SWP_SHOWWINDOW, SW_SHOWNOACTIVATE, WDA_EXCLUDEFROMCAPTURE, WNDCLASSW,
        WS_EX_LAYERED, WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_EX_TOPMOST, WS_EX_TRANSPARENT,
        WS_POPUP,
    };

    unsafe extern "system" fn curtain_wnd_proc(
        hwnd: HWND,
        msg: u32,
        wparam: WPARAM,
        lparam: LPARAM,
    ) -> LRESULT {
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
            tracing::warn!("SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE) 失败，取消显示隐私幕布以免手机黑屏");
            let _ = DestroyWindow(hwnd);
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
        Some(hwnd)
    }

    pub fn run_curtain_thread(rx: Receiver<CurtainCmd>, enabled: std::sync::Arc<std::sync::atomic::AtomicBool>) {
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
                                enabled.store(false, std::sync::atomic::Ordering::Relaxed);
                            }
                        }
                    }
                    Ok(CurtainCmd::Hide) => {
                        if let Some(hwnd) = active_hwnd.take() {
                            unsafe {
                                let _ = DestroyWindow(hwnd);
                            }
                        }
                        enabled.store(false, std::sync::atomic::Ordering::Relaxed);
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
                        let _ = DestroyWindow(hwnd);
                    }
                }
                break;
            }

            if active_hwnd.is_some() {
                unsafe {
                    let mut msg = MSG::default();
                    while PeekMessageW(&mut msg, HWND::default(), 0, 0, PM_REMOVE).as_bool() {
                        let _ = TranslateMessage(&msg);
                        DispatchMessageW(&msg);
                    }
                }
                std::thread::sleep(Duration::from_millis(16));
            } else {
                std::thread::sleep(Duration::from_millis(40));
            }
        }
    }
}
