use crate::protocol::TARGET_PRIMARY_DESKTOP;
use std::sync::{Mutex, OnceLock};

#[derive(Default)]
struct SubpixelAccum {
    rem_x: f64,
    rem_y: f64,
}

impl SubpixelAccum {
    fn accumulate(&mut self, dx: f64, dy: f64) -> (i32, i32) {
        let tx = self.rem_x + dx;
        let ty = self.rem_y + dy;
        let ix = tx.trunc() as i32;
        let iy = ty.trunc() as i32;
        self.rem_x = tx - ix as f64;
        self.rem_y = ty - iy as f64;
        (ix, iy)
    }
}

fn subpixel_accum() -> &'static Mutex<SubpixelAccum> {
    static ACCUM: OnceLock<Mutex<SubpixelAccum>> = OnceLock::new();
    ACCUM.get_or_init(|| Mutex::new(SubpixelAccum::default()))
}

fn accumulate_move_rel(dx: f64, dy: f64) -> (i32, i32) {
    subpixel_accum().lock().unwrap().accumulate(dx, dy)
}

/// 将 RGBA 像素编码为标准 Windows 剪贴板 `CF_DIB`（40 字节 BITMAPINFOHEADER + bottom-up BGRA）
pub fn encode_rgba_to_dib(width: u32, height: u32, rgba: &[u8]) -> Option<Vec<u8>> {
    if width == 0 || height == 0 {
        return None;
    }
    let pixel_bytes = (width as usize)
        .checked_mul(height as usize)?
        .checked_mul(4)?;
    if rgba.len() < pixel_bytes {
        return None;
    }
    let header_len = 40usize;
    let mut out = Vec::with_capacity(header_len + pixel_bytes);
    out.extend_from_slice(&40u32.to_le_bytes()); // biSize
    out.extend_from_slice(&(width as i32).to_le_bytes()); // biWidth
    out.extend_from_slice(&(height as i32).to_le_bytes()); // biHeight (>0 = bottom-up)
    out.extend_from_slice(&1u16.to_le_bytes()); // biPlanes
    out.extend_from_slice(&32u16.to_le_bytes()); // biBitCount
    out.extend_from_slice(&0u32.to_le_bytes()); // biCompression = BI_RGB
    out.extend_from_slice(&(pixel_bytes as u32).to_le_bytes()); // biSizeImage
    out.extend_from_slice(&0i32.to_le_bytes()); // biXPelsPerMeter
    out.extend_from_slice(&0i32.to_le_bytes()); // biYPelsPerMeter
    out.extend_from_slice(&0u32.to_le_bytes()); // biClrUsed
    out.extend_from_slice(&0u32.to_le_bytes()); // biClrImportant

    let row_len = (width as usize) * 4;
    for y in (0..height as usize).rev() {
        let row = &rgba[y * row_len..(y + 1) * row_len];
        for px in row.chunks_exact(4) {
            out.push(px[2]); // B
            out.push(px[1]); // G
            out.push(px[0]); // R
            out.push(px[3]); // A
        }
    }
    Some(out)
}

fn is_extended_vk(vk: u16) -> bool {
    matches!(
        vk,
        0x21..=0x28 // PageUp, PageDown, End, Home, Left, Up, Right, Down
            | 0x2D  // Insert
            | 0x2E  // Delete
            | 0x5B  // LWin
            | 0x5C  // RWin
            | 0xA3  // RControl
            | 0xA5  // RMenu
    )
}

fn encode_utf16_nul(text: &str) -> Vec<u16> {
    text.encode_utf16().chain(std::iter::once(0)).collect()
}

fn save_upload_backup(image_bytes: &[u8]) {
    let dir = std::env::temp_dir().join("SunbeamUploads");
    if std::fs::create_dir_all(&dir).is_err() {
        return;
    }
    let ms = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0);
    let path = dir.join(format!("sunbeam_{ms}.png"));
    let _ = std::fs::write(path, image_bytes);
}

/// 将窗口内归一化坐标 (0.0..=1.0) 映射到虚拟桌面绝对 SendInput 坐标 (0..=65535)
pub fn map_normalized_to_virtual_desktop(
    nx: f64,
    ny: f64,
    rect_left: i32,
    rect_top: i32,
    rect_width: i32,
    rect_height: i32,
    vdesk_left: i32,
    vdesk_top: i32,
    vdesk_width: i32,
    vdesk_height: i32,
) -> (i32, i32) {
    let clamped_x = nx.clamp(0.0, 1.0);
    let clamped_y = ny.clamp(0.0, 1.0);
    let px = rect_left as f64 + clamped_x * (rect_width.max(1) - 1) as f64;
    let py = rect_top as f64 + clamped_y * (rect_height.max(1) - 1) as f64;

    let vw = vdesk_width.max(2) as f64;
    let vh = vdesk_height.max(2) as f64;
    let abs_x = (((px - vdesk_left as f64) * 65535.0) / (vw - 1.0)).round() as i32;
    let abs_y = (((py - vdesk_top as f64) * 65535.0) / (vh - 1.0)).round() as i32;
    (abs_x.clamp(0, 65535), abs_y.clamp(0, 65535))
}

#[cfg(windows)]
pub fn is_process_elevated() -> bool {
    use std::mem::size_of;
    use windows::Win32::Foundation::{CloseHandle, HANDLE};
    use windows::Win32::Security::{
        GetTokenInformation, TokenElevation, TOKEN_ELEVATION, TOKEN_QUERY,
    };
    use windows::Win32::System::Threading::{GetCurrentProcess, OpenProcessToken};
    unsafe {
        let mut token = HANDLE::default();
        if OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token).is_err() {
            return false;
        }
        let mut elevation = TOKEN_ELEVATION::default();
        let mut ret_len = 0u32;
        let ok = GetTokenInformation(
            token,
            TokenElevation,
            Some(&mut elevation as *mut _ as *mut _),
            size_of::<TOKEN_ELEVATION>() as u32,
            &mut ret_len,
        )
        .is_ok();
        let _ = CloseHandle(token);
        ok && elevation.TokenIsElevated != 0
    }
}

#[cfg(not(windows))]
pub fn is_process_elevated() -> bool {
    false
}

#[cfg(windows)]
mod win_impl {
    use super::*;
    use std::mem::size_of;
    use windows::Win32::Foundation::{
        CloseHandle, GetLastError, GlobalFree, ERROR_ACCESS_DENIED, HANDLE, HGLOBAL, HWND, POINT,
        RECT,
    };
    use windows::Win32::Security::{
        GetTokenInformation, TokenElevation, TOKEN_ELEVATION, TOKEN_QUERY,
    };
    use windows::Win32::System::DataExchange::{
        CloseClipboard, EmptyClipboard, GetClipboardData, OpenClipboard, SetClipboardData,
    };
    use windows::Win32::System::Memory::{
        GlobalAlloc, GlobalLock, GlobalUnlock, GMEM_MOVEABLE,
    };
    use windows::Win32::System::Shutdown::LockWorkStation;
    use windows::Win32::System::Threading::{
        AttachThreadInput, GetCurrentProcessId, GetCurrentThreadId, OpenProcess, OpenProcessToken,
        PROCESS_QUERY_LIMITED_INFORMATION,
    };
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        MapVirtualKeyW, SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, INPUT_MOUSE, KEYBDINPUT,
        KEYEVENTF_EXTENDEDKEY, KEYEVENTF_KEYUP, KEYEVENTF_UNICODE, MAPVK_VK_TO_VSC,
        MOUSEEVENTF_ABSOLUTE, MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP, MOUSEEVENTF_MIDDLEDOWN,
        MOUSEEVENTF_MIDDLEUP, MOUSEEVENTF_MOVE, MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_RIGHTUP,
        MOUSEEVENTF_VIRTUALDESK, MOUSEEVENTF_WHEEL, MOUSEINPUT, VIRTUAL_KEY, VK_CONTROL, VK_LWIN,
        VK_MENU, VK_RETURN, VK_SHIFT,
    };

    const CF_DIB_ID: u32 = 8;
    const CF_UNICODETEXT_ID: u32 = 13;
    use windows::Win32::UI::WindowsAndMessaging::{
        GetAncestor, GetCursorPos, GetForegroundWindow, GetSystemMetrics, GetWindowRect,
        GetWindowThreadProcessId, IsIconic, SetForegroundWindow, ShowWindow, WindowFromPoint,
        GA_ROOT, SM_CXSCREEN, SM_CXVIRTUALSCREEN, SM_CYSCREEN, SM_CYVIRTUALSCREEN,
        SM_XVIRTUALSCREEN, SM_YVIRTUALSCREEN, SW_RESTORE,
    };

    /// 主动检测目标窗口所属进程是否需要管理员权限（弥补 Windows UIPI 拦截时 SendInput 仍返回成功的盲区）
    fn is_hwnd_uipi_blocked(hwnd: HWND) -> bool {
        if is_process_elevated() || hwnd.0.is_null() {
            return false;
        }
        unsafe {
            let root = GetAncestor(hwnd, GA_ROOT);
            let target_hwnd = if !root.0.is_null() { root } else { hwnd };
            let mut pid: u32 = 0;
            GetWindowThreadProcessId(target_hwnd, Some(&mut pid));
            if pid == 0 || pid == GetCurrentProcessId() {
                return false;
            }
            let proc_handle = match OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) {
                Ok(h) => h,
                Err(_) => {
                    return GetLastError() == ERROR_ACCESS_DENIED;
                }
            };
            let mut token = HANDLE::default();
            let token_res = OpenProcessToken(proc_handle, TOKEN_QUERY, &mut token);
            if token_res.is_err() {
                let denied = GetLastError() == ERROR_ACCESS_DENIED;
                let _ = CloseHandle(proc_handle);
                return denied;
            }
            let mut elevation = TOKEN_ELEVATION::default();
            let mut ret_len: u32 = 0;
            let elevated = GetTokenInformation(
                token,
                TokenElevation,
                Some(&mut elevation as *mut _ as *mut _),
                size_of::<TOKEN_ELEVATION>() as u32,
                &mut ret_len,
            )
            .is_ok()
                && elevation.TokenIsElevated != 0;
            let _ = CloseHandle(token);
            let _ = CloseHandle(proc_handle);
            elevated
        }
    }

    fn check_point_uipi_blocked(x: i32, y: i32) -> bool {
        if is_process_elevated() {
            return false;
        }
        let hwnd = unsafe { WindowFromPoint(POINT { x, y }) };
        is_hwnd_uipi_blocked(hwnd)
    }

    fn parse_hwnd(target: Option<&str>) -> Option<HWND> {
        let t = target?;
        if t == TARGET_PRIMARY_DESKTOP || t.is_empty() {
            return None;
        }
        let raw = t.parse::<isize>().ok()?;
        Some(HWND(raw as *mut _))
    }

    /// 策略一：注入前强制前置激活目标窗口，避免盲点误触遮挡窗口
    pub fn ensure_foreground(target: Option<&str>) -> Option<RECT> {
        let hwnd = parse_hwnd(target)?;
        unsafe {
            if IsIconic(hwnd).as_bool() {
                let _ = ShowWindow(hwnd, SW_RESTORE);
            }
            let fg = GetForegroundWindow();
            if fg != hwnd {
                let cur_tid = GetCurrentThreadId();
                let fg_tid = if !fg.0.is_null() {
                    GetWindowThreadProcessId(fg, None)
                } else {
                    0
                };
                if fg_tid != 0 && fg_tid != cur_tid {
                    let _ = AttachThreadInput(cur_tid, fg_tid, true);
                    let _ = SetForegroundWindow(hwnd);
                    let _ = AttachThreadInput(cur_tid, fg_tid, false);
                } else {
                    let _ = SetForegroundWindow(hwnd);
                }
            }
            let mut rect = RECT::default();
            if GetWindowRect(hwnd, &mut rect).is_ok() {
                Some(rect)
            } else {
                None
            }
        }
    }

    fn target_rect(target: Option<&str>) -> RECT {
        if let Some(rect) = ensure_foreground(target) {
            return rect;
        }
        unsafe {
            RECT {
                left: 0,
                top: 0,
                right: GetSystemMetrics(SM_CXSCREEN).max(1),
                bottom: GetSystemMetrics(SM_CYSCREEN).max(1),
            }
        }
    }

    fn send_inputs(inputs: &[INPUT]) -> bool {
        if inputs.is_empty() {
            return true;
        }
        unsafe {
            let sent = SendInput(inputs, size_of::<INPUT>() as i32);
            if sent != inputs.len() as u32 {
                tracing::warn!(
                    "SendInput 被部分或全部拦截: sent={sent}, expected={} (目标窗口可能为管理员权限，UIPI 拦截)",
                    inputs.len()
                );
                return false;
            }
            true
        }
    }

    fn mouse_input(flags: u32, dx: i32, dy: i32, mouse_data: u32) -> INPUT {
        INPUT {
            r#type: INPUT_MOUSE,
            Anonymous: INPUT_0 {
                mi: MOUSEINPUT {
                    dx,
                    dy,
                    mouseData: mouse_data,
                    dwFlags: windows::Win32::UI::Input::KeyboardAndMouse::MOUSE_EVENT_FLAGS(flags),
                    time: 0,
                    dwExtraInfo: 0,
                },
            },
        }
    }

    fn key_input(vk: u16, scan: u16, flags: u32) -> INPUT {
        INPUT {
            r#type: INPUT_KEYBOARD,
            Anonymous: INPUT_0 {
                ki: KEYBDINPUT {
                    wVk: VIRTUAL_KEY(vk),
                    wScan: scan,
                    dwFlags: windows::Win32::UI::Input::KeyboardAndMouse::KEYBD_EVENT_FLAGS(flags),
                    time: 0,
                    dwExtraInfo: 0,
                },
            },
        }
    }

    pub fn current_cursor_normalized(target: Option<&str>) -> Option<(f64, f64)> {
        unsafe {
            let mut pt = POINT::default();
            if GetCursorPos(&mut pt).is_err() {
                return None;
            }
            let rect = if let Some(hwnd) = parse_hwnd(target) {
                let mut r = RECT::default();
                GetWindowRect(hwnd, &mut r).ok()?;
                r
            } else {
                RECT {
                    left: 0,
                    top: 0,
                    right: GetSystemMetrics(SM_CXSCREEN).max(1),
                    bottom: GetSystemMetrics(SM_CYSCREEN).max(1),
                }
            };
            let w = (rect.right - rect.left).max(1) as f64;
            let h = (rect.bottom - rect.top).max(1) as f64;
            Some((
                ((pt.x - rect.left) as f64 / w).clamp(0.0, 1.0),
                ((pt.y - rect.top) as f64 / h).clamp(0.0, 1.0),
            ))
        }
    }

    pub fn handle_mouse(
        kind: &str,
        target: Option<&str>,
        nx: Option<f64>,
        ny: Option<f64>,
        dx: Option<f64>,
        dy: Option<f64>,
        button: Option<&str>,
        delta: Option<i32>,
    ) -> bool {
        let rect = target_rect(target);
        let (vleft, vtop, vw, vh) = unsafe {
            (
                GetSystemMetrics(SM_XVIRTUALSCREEN),
                GetSystemMetrics(SM_YVIRTUALSCREEN),
                GetSystemMetrics(SM_CXVIRTUALSCREEN).max(1),
                GetSystemMetrics(SM_CYVIRTUALSCREEN).max(1),
            )
        };

        let mut ok = true;
        let has_action = matches!(kind, "down" | "up" | "click" | "dblclick" | "wheel");

        if has_action && !is_process_elevated() {
            let blocked = if let (Some(x), Some(y)) = (nx, ny) {
                let w = (rect.right - rect.left).max(1) as f64;
                let h = (rect.bottom - rect.top).max(1) as f64;
                let px = rect.left + (x.clamp(0.0, 1.0) * w).round() as i32;
                let py = rect.top + (y.clamp(0.0, 1.0) * h).round() as i32;
                check_point_uipi_blocked(px, py)
            } else {
                let mut pt = POINT::default();
                if unsafe { GetCursorPos(&mut pt) }.is_ok() {
                    check_point_uipi_blocked(pt.x, pt.y)
                } else {
                    false
                }
            };
            if blocked {
                tracing::warn!("目标窗口需要管理员权限，已提前拦截并提示用户");
                return false;
            }
        }

        if let (Some(x), Some(y)) = (nx, ny) {
            let (ax, ay) = map_normalized_to_virtual_desktop(
                x,
                y,
                rect.left,
                rect.top,
                rect.right - rect.left,
                rect.bottom - rect.top,
                vleft,
                vtop,
                vw,
                vh,
            );
            ok &= send_inputs(&[mouse_input(
                (MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK).0,
                ax,
                ay,
                0,
            )]);
            if !ok {
                return false;
            }
            if has_action {
                std::thread::sleep(std::time::Duration::from_millis(8));
            }
        } else if kind == "move_rel" {
            let (rdx, rdy) = accumulate_move_rel(dx.unwrap_or(0.0), dy.unwrap_or(0.0));
            if rdx == 0 && rdy == 0 {
                return true;
            }
            return send_inputs(&[mouse_input(MOUSEEVENTF_MOVE.0, rdx, rdy, 0)]);
        }

        let (down_flag, up_flag) = match button.unwrap_or("left") {
            "right" => (MOUSEEVENTF_RIGHTDOWN.0, MOUSEEVENTF_RIGHTUP.0),
            "middle" => (MOUSEEVENTF_MIDDLEDOWN.0, MOUSEEVENTF_MIDDLEUP.0),
            _ => (MOUSEEVENTF_LEFTDOWN.0, MOUSEEVENTF_LEFTUP.0),
        };

        match kind {
            "down" => ok &= send_inputs(&[mouse_input(down_flag, 0, 0, 0)]),
            "up" => ok &= send_inputs(&[mouse_input(up_flag, 0, 0, 0)]),
            "click" => {
                ok &= send_inputs(&[mouse_input(down_flag, 0, 0, 0)]);
                if ok {
                    std::thread::sleep(std::time::Duration::from_millis(12));
                    ok &= send_inputs(&[mouse_input(up_flag, 0, 0, 0)]);
                }
            }
            "dblclick" => {
                ok &= send_inputs(&[mouse_input(down_flag, 0, 0, 0)]);
                if ok {
                    std::thread::sleep(std::time::Duration::from_millis(12));
                    ok &= send_inputs(&[mouse_input(up_flag, 0, 0, 0)]);
                }
                if ok {
                    std::thread::sleep(std::time::Duration::from_millis(40));
                    ok &= send_inputs(&[mouse_input(down_flag, 0, 0, 0)]);
                }
                if ok {
                    std::thread::sleep(std::time::Duration::from_millis(12));
                    ok &= send_inputs(&[mouse_input(up_flag, 0, 0, 0)]);
                }
            }
            "wheel" => {
                if nx.is_none() || ny.is_none() {
                    let mut pt = POINT::default();
                    let inside = unsafe { GetCursorPos(&mut pt).is_ok() }
                        && pt.x >= rect.left
                        && pt.x < rect.right
                        && pt.y >= rect.top
                        && pt.y < rect.bottom;
                    if !inside {
                        let (ax, ay) = map_normalized_to_virtual_desktop(
                            0.5,
                            0.5,
                            rect.left,
                            rect.top,
                            rect.right - rect.left,
                            rect.bottom - rect.top,
                            vleft,
                            vtop,
                            vw,
                            vh,
                        );
                        ok &= send_inputs(&[mouse_input(
                            (MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK).0,
                            ax,
                            ay,
                            0,
                        )]);
                        if ok {
                            std::thread::sleep(std::time::Duration::from_millis(8));
                        }
                    }
                }
                if ok {
                    let d = delta.unwrap_or(0) as u32;
                    ok &= send_inputs(&[mouse_input(MOUSEEVENTF_WHEEL.0, 0, 0, d)]);
                }
            }
            _ => {}
        }

        ok
    }

    fn vk_key_event(vk: u16, up: bool) -> INPUT {
        let scan = unsafe { MapVirtualKeyW(vk as u32, MAPVK_VK_TO_VSC) as u16 };
        let mut flags = 0u32;
        if is_extended_vk(vk) {
            flags |= KEYEVENTF_EXTENDEDKEY.0;
        }
        if up {
            flags |= KEYEVENTF_KEYUP.0;
        }
        key_input(vk, scan, flags)
    }

    pub fn handle_key(target: Option<&str>, vk: u16, modifiers: &[String], down: Option<bool>) -> bool {
        let _ = ensure_foreground(target);
        if !is_process_elevated() {
            let hwnd = parse_hwnd(target).unwrap_or_else(|| unsafe { GetForegroundWindow() });
            if is_hwnd_uipi_blocked(hwnd) {
                tracing::warn!("按键目标窗口需要管理员权限，已提前拦截并提示用户");
                return false;
            }
        }
        let mod_vks: Vec<u16> = modifiers
            .iter()
            .filter_map(|m| match m.to_ascii_lowercase().as_str() {
                "ctrl" => Some(VK_CONTROL.0),
                "alt" => Some(VK_MENU.0),
                "shift" => Some(VK_SHIFT.0),
                "win" => Some(VK_LWIN.0),
                _ => None,
            })
            .collect();

        match down {
            Some(true) => {
                let mut inputs = Vec::with_capacity(mod_vks.len() + 1);
                for &m in &mod_vks {
                    inputs.push(vk_key_event(m, false));
                }
                inputs.push(vk_key_event(vk, false));
                send_inputs(&inputs)
            }
            Some(false) => {
                let mut inputs = Vec::with_capacity(mod_vks.len() + 1);
                inputs.push(vk_key_event(vk, true));
                for &m in mod_vks.iter().rev() {
                    inputs.push(vk_key_event(m, true));
                }
                send_inputs(&inputs)
            }
            None => {
                if mod_vks.is_empty() {
                    let ok_down = send_inputs(&[vk_key_event(vk, false)]);
                    if !ok_down {
                        return false;
                    }
                    std::thread::sleep(std::time::Duration::from_millis(12));
                    return send_inputs(&[vk_key_event(vk, true)]);
                }
                let mut mod_downs = Vec::with_capacity(mod_vks.len());
                for &m in &mod_vks {
                    mod_downs.push(vk_key_event(m, false));
                }
                if !send_inputs(&mod_downs) {
                    return false;
                }
                std::thread::sleep(std::time::Duration::from_millis(10));
                let mut ok = send_inputs(&[vk_key_event(vk, false)]);
                std::thread::sleep(std::time::Duration::from_millis(12));
                ok &= send_inputs(&[vk_key_event(vk, true)]);
                std::thread::sleep(std::time::Duration::from_millis(8));
                let mut mod_ups = Vec::with_capacity(mod_vks.len());
                for &m in mod_vks.iter().rev() {
                    mod_ups.push(vk_key_event(m, true));
                }
                ok &= send_inputs(&mod_ups);
                ok
            }
        }
    }

    fn set_clipboard_dib(dib: &[u8]) -> Result<(), String> {
        unsafe {
            let mut opened = false;
            for _ in 0..5 {
                if OpenClipboard(HWND::default()).is_ok() {
                    opened = true;
                    break;
                }
                std::thread::sleep(std::time::Duration::from_millis(20));
            }
            if !opened {
                return Err("无法打开 Windows 剪贴板（可能正被其他应用占用）".to_string());
            }

            if EmptyClipboard().is_err() {
                let _ = CloseClipboard();
                return Err("清空 Windows 剪贴板失败".to_string());
            }

            let hmem = match GlobalAlloc(GMEM_MOVEABLE, dib.len()) {
                Ok(h) => h,
                Err(_) => {
                    let _ = CloseClipboard();
                    return Err("分配剪贴板内存失败".to_string());
                }
            };

            let ptr = GlobalLock(hmem);
            if ptr.is_null() {
                let _ = GlobalFree(hmem);
                let _ = CloseClipboard();
                return Err("锁定剪贴板内存失败".to_string());
            }
            std::ptr::copy_nonoverlapping(dib.as_ptr(), ptr as *mut u8, dib.len());
            let _ = GlobalUnlock(hmem);

            let res = SetClipboardData(CF_DIB_ID, HANDLE(hmem.0));
            if res.is_err() {
                let _ = GlobalFree(hmem);
                let _ = CloseClipboard();
                return Err("写入图片到 Windows 剪贴板失败".to_string());
            }
            let _ = CloseClipboard();
            Ok(())
        }
    }

    pub fn handle_image_paste(
        target: Option<&str>,
        image_bytes: &[u8],
        caption: Option<&str>,
        submit_enter: bool,
    ) -> Result<String, String> {
        let img = image::load_from_memory(image_bytes)
            .map_err(|e| format!("图片解码失败: {e}"))?
            .to_rgba8();
        save_upload_backup(image_bytes);
        let dib = encode_rgba_to_dib(img.width(), img.height(), img.as_raw())
            .ok_or_else(|| "构造剪贴板位图失败".to_string())?;
        set_clipboard_dib(&dib)?;

        let _ = ensure_foreground(target);
        std::thread::sleep(std::time::Duration::from_millis(40));

        if !handle_key(target, 0x56 /* VK_V */, &["ctrl".to_string()], None) {
            return Err("图片已写入剪贴板，但粘贴被 Windows 拦截：请右键以管理员身份运行 sunbeam-host.exe".to_string());
        }

        if let Some(text) = caption.map(str::trim).filter(|s| !s.is_empty()) {
            std::thread::sleep(std::time::Duration::from_millis(250));
            let _ = handle_text(target, text, false);
        }

        if submit_enter {
            std::thread::sleep(std::time::Duration::from_millis(400));
            let _ = handle_key(target, VK_RETURN.0, &[], None);
            Ok("图片已粘贴并发送".to_string())
        } else {
            Ok("图片已粘贴到对话框".to_string())
        }
    }

    /// Unicode 字符串直接注入（绕过电脑输入法状态，完美支持中文）
    pub fn handle_text(target: Option<&str>, text: &str, submit_enter: bool) -> bool {
        let _ = ensure_foreground(target);
        if !is_process_elevated() {
            let hwnd = parse_hwnd(target).unwrap_or_else(|| unsafe { GetForegroundWindow() });
            if is_hwnd_uipi_blocked(hwnd) {
                tracing::warn!("文本输入目标窗口需要管理员权限，已提前拦截并提示用户");
                return false;
            }
        }
        let mut inputs = Vec::new();
        for ch in text.encode_utf16() {
            if ch == b'\r' as u16 {
                continue;
            }
            if ch == b'\n' as u16 {
                inputs.push(key_input(VK_RETURN.0, 0, 0));
                inputs.push(key_input(VK_RETURN.0, 0, KEYEVENTF_KEYUP.0));
                continue;
            }
            inputs.push(key_input(0, ch, KEYEVENTF_UNICODE.0));
            inputs.push(key_input(0, ch, (KEYEVENTF_UNICODE | KEYEVENTF_KEYUP).0));
        }
        if submit_enter {
            inputs.push(key_input(VK_RETURN.0, 0, 0));
            inputs.push(key_input(VK_RETURN.0, 0, KEYEVENTF_KEYUP.0));
        }
        if inputs.is_empty() {
            return true;
        }
        // 分批发送避免单次输入队列过长
        let mut ok = true;
        for chunk in inputs.chunks(64) {
            if !send_inputs(chunk) {
                ok = false;
                break;
            }
        }
        ok
    }

    pub fn lock_workstation() -> bool {
        unsafe { LockWorkStation().is_ok() }
    }

    pub fn get_clipboard_text() -> Result<String, String> {
        unsafe {
            let mut opened = false;
            for _ in 0..5 {
                if OpenClipboard(HWND::default()).is_ok() {
                    opened = true;
                    break;
                }
                std::thread::sleep(std::time::Duration::from_millis(20));
            }
            if !opened {
                return Err("无法打开 Windows 剪贴板".to_string());
            }

            let res = (|| -> Result<String, String> {
                let handle = GetClipboardData(CF_UNICODETEXT_ID)
                    .map_err(|_| "电脑剪贴板暂无文本内容".to_string())?;
                let hglobal = HGLOBAL(handle.0);
                let ptr = GlobalLock(hglobal) as *const u16;
                if ptr.is_null() {
                    return Err("读取剪贴板内存失败".to_string());
                }
                let mut len = 0usize;
                let max_units = 256 * 1024;
                while len < max_units && *ptr.add(len) != 0 {
                    len += 1;
                }
                let slice = std::slice::from_raw_parts(ptr, len);
                let text = String::from_utf16_lossy(slice);
                let _ = GlobalUnlock(hglobal);
                Ok(text)
            })();

            let _ = CloseClipboard();
            res
        }
    }

    pub fn set_clipboard_text(text: &str) -> Result<(), String> {
        let wide = encode_utf16_nul(text);
        let byte_len = wide.len() * std::mem::size_of::<u16>();
        unsafe {
            let mut opened = false;
            for _ in 0..5 {
                if OpenClipboard(HWND::default()).is_ok() {
                    opened = true;
                    break;
                }
                std::thread::sleep(std::time::Duration::from_millis(20));
            }
            if !opened {
                return Err("无法打开 Windows 剪贴板".to_string());
            }
            if EmptyClipboard().is_err() {
                let _ = CloseClipboard();
                return Err("清空 Windows 剪贴板失败".to_string());
            }
            let hmem = match GlobalAlloc(GMEM_MOVEABLE, byte_len) {
                Ok(h) => h,
                Err(_) => {
                    let _ = CloseClipboard();
                    return Err("分配剪贴板内存失败".to_string());
                }
            };
            let ptr = GlobalLock(hmem);
            if ptr.is_null() {
                let _ = GlobalFree(hmem);
                let _ = CloseClipboard();
                return Err("锁定剪贴板内存失败".to_string());
            }
            std::ptr::copy_nonoverlapping(wide.as_ptr() as *const u8, ptr as *mut u8, byte_len);
            let _ = GlobalUnlock(hmem);
            if SetClipboardData(CF_UNICODETEXT_ID, HANDLE(hmem.0)).is_err() {
                let _ = GlobalFree(hmem);
                let _ = CloseClipboard();
                return Err("写入文本到 Windows 剪贴板失败".to_string());
            }
            let _ = CloseClipboard();
            Ok(())
        }
    }
}

#[cfg(windows)]
pub use win_impl::{
    current_cursor_normalized, get_clipboard_text, handle_image_paste, handle_key, handle_mouse,
    handle_text, lock_workstation, set_clipboard_text,
};

#[cfg(not(windows))]
pub fn current_cursor_normalized(_target: Option<&str>) -> Option<(f64, f64)> {
    None
}
#[cfg(not(windows))]
pub fn handle_mouse(
    _kind: &str,
    _target: Option<&str>,
    _nx: Option<f64>,
    _ny: Option<f64>,
    _dx: Option<f64>,
    _dy: Option<f64>,
    _button: Option<&str>,
    _delta: Option<i32>,
) -> bool {
    true
}
#[cfg(not(windows))]
pub fn handle_key(_target: Option<&str>, _vk: u16, _modifiers: &[String], _down: Option<bool>) -> bool {
    true
}
#[cfg(not(windows))]
pub fn handle_text(_target: Option<&str>, _text: &str, _submit_enter: bool) -> bool {
    true
}
#[cfg(not(windows))]
pub fn handle_image_paste(
    _target: Option<&str>,
    _image_bytes: &[u8],
    _caption: Option<&str>,
    _submit_enter: bool,
) -> Result<String, String> {
    Err("仅支持 Windows 桌面端粘贴图片".to_string())
}
#[cfg(not(windows))]
pub fn lock_workstation() -> bool {
    false
}
#[cfg(not(windows))]
pub fn get_clipboard_text() -> Result<String, String> {
    Err("仅支持 Windows 桌面端读取剪贴板".to_string())
}
#[cfg(not(windows))]
pub fn set_clipboard_text(_text: &str) -> Result<(), String> {
    Err("仅支持 Windows 桌面端写入剪贴板".to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_normalized_coords_correctly() {
        let (x0, y0) = map_normalized_to_virtual_desktop(0.0, 0.0, 0, 0, 1920, 1080, 0, 0, 1920, 1080);
        assert_eq!((x0, y0), (0, 0));

        let (x1, y1) = map_normalized_to_virtual_desktop(1.0, 1.0, 0, 0, 1920, 1080, 0, 0, 1920, 1080);
        assert_eq!((x1, y1), (65535, 65535));

        let (xm, ym) = map_normalized_to_virtual_desktop(0.5, 0.5, 0, 0, 1920, 1080, 0, 0, 1920, 1080);
        assert!((xm - 32768).abs() <= 1);
        assert!((ym - 32768).abs() <= 1);
    }

    #[test]
    fn clamps_out_of_range_coords() {
        let (x, y) = map_normalized_to_virtual_desktop(-2.0, 5.0, 100, 100, 800, 600, 0, 0, 1920, 1080);
        assert!(x >= 0 && x <= 65535);
        assert!(y >= 0 && y <= 65535);
    }

    #[test]
    fn maps_physical_2560x1440_boundaries() {
        assert_eq!(
            map_normalized_to_virtual_desktop(0.0, 0.0, 0, 0, 2560, 1440, 0, 0, 2560, 1440),
            (0, 0)
        );
        assert_eq!(
            map_normalized_to_virtual_desktop(1.0, 1.0, 0, 0, 2560, 1440, 0, 0, 2560, 1440),
            (65535, 65535)
        );
        let (xm, ym) = map_normalized_to_virtual_desktop(0.5, 0.5, 0, 0, 2560, 1440, 0, 0, 2560, 1440);
        assert!((xm - 32768).abs() <= 1);
        assert!((ym - 32768).abs() <= 1);
    }

    #[test]
    fn subpixel_accumulator_preserves_fraction() {
        let mut acc = SubpixelAccum::default();
        assert_eq!(acc.accumulate(0.4, -0.4), (0, 0));
        assert_eq!(acc.accumulate(0.4, -0.4), (0, 0));
        assert_eq!(acc.accumulate(0.4, -0.4), (1, -1));
        assert!((acc.rem_x - 0.2).abs() < 1e-9);
        assert!((acc.rem_y - (-0.2)).abs() < 1e-9);
    }

    #[test]
    fn encodes_rgba_to_bottom_up_dib() {
        // 2x2 RGBA: top row red/green, bottom row blue/white
        let rgba: [u8; 16] = [
            255, 0, 0, 255,   0, 255, 0, 255,
            0, 0, 255, 255,   255, 255, 255, 128,
        ];
        let dib = encode_rgba_to_dib(2, 2, &rgba).unwrap();
        assert_eq!(dib.len(), 40 + 16);
        assert_eq!(u32::from_le_bytes(dib[0..4].try_into().unwrap()), 40);
        assert_eq!(i32::from_le_bytes(dib[4..8].try_into().unwrap()), 2);
        assert_eq!(i32::from_le_bytes(dib[8..12].try_into().unwrap()), 2);
        // bottom-up first row should be blue (BGRA: 255,0,0,255) then white (255,255,255,128)
        assert_eq!(&dib[40..48], &[255, 0, 0, 255, 255, 255, 255, 128]);
        // second row should be red (BGRA: 0,0,255,255) then green (0,255,0,255)
        assert_eq!(&dib[48..56], &[0, 0, 255, 255, 0, 255, 0, 255]);
    }

    #[test]
    fn detects_extended_virtual_keys() {
        assert!(is_extended_vk(0x25)); // Left
        assert!(is_extended_vk(0x26)); // Up
        assert!(is_extended_vk(0x27)); // Right
        assert!(is_extended_vk(0x28)); // Down
        assert!(is_extended_vk(0x2E)); // Delete
        assert!(is_extended_vk(0x5B)); // LWin
        assert!(!is_extended_vk(0x41)); // A
        assert!(!is_extended_vk(0x0D)); // Enter
    }

    #[test]
    fn encodes_utf16_nul_terminated() {
        let wide = encode_utf16_nul("晴束");
        assert_eq!(wide.last().copied(), Some(0));
        assert_eq!(String::from_utf16_lossy(&wide[..wide.len() - 1]), "晴束");
    }
}
