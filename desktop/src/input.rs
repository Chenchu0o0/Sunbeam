use crate::protocol::TARGET_PRIMARY_DESKTOP;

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
    use windows::Win32::Foundation::{HWND, POINT, RECT};
    use windows::Win32::System::Threading::{AttachThreadInput, GetCurrentThreadId};
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, INPUT_MOUSE, KEYBDINPUT, KEYEVENTF_KEYUP,
        KEYEVENTF_UNICODE, MOUSEEVENTF_ABSOLUTE, MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP,
        MOUSEEVENTF_MIDDLEDOWN, MOUSEEVENTF_MIDDLEUP, MOUSEEVENTF_MOVE, MOUSEEVENTF_RIGHTDOWN,
        MOUSEEVENTF_RIGHTUP, MOUSEEVENTF_VIRTUALDESK, MOUSEEVENTF_WHEEL, MOUSEINPUT, VIRTUAL_KEY,
        VK_CONTROL, VK_LWIN, VK_MENU, VK_RETURN, VK_SHIFT,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        GetCursorPos, GetForegroundWindow, GetSystemMetrics, GetWindowRect,
        GetWindowThreadProcessId, IsIconic, SetForegroundWindow, ShowWindow, SM_CXSCREEN,
        SM_CXVIRTUALSCREEN, SM_CYSCREEN, SM_CYVIRTUALSCREEN, SM_XVIRTUALSCREEN, SM_YVIRTUALSCREEN,
        SW_RESTORE,
    };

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

    fn send_inputs(inputs: &[INPUT]) {
        if inputs.is_empty() {
            return;
        }
        unsafe {
            let _ = SendInput(inputs, size_of::<INPUT>() as i32);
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
    ) {
        let rect = target_rect(target);
        let (vleft, vtop, vw, vh) = unsafe {
            (
                GetSystemMetrics(SM_XVIRTUALSCREEN),
                GetSystemMetrics(SM_YVIRTUALSCREEN),
                GetSystemMetrics(SM_CXVIRTUALSCREEN).max(1),
                GetSystemMetrics(SM_CYVIRTUALSCREEN).max(1),
            )
        };

        let mut inputs = Vec::new();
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
            inputs.push(mouse_input(
                (MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK).0,
                ax,
                ay,
                0,
            ));
        } else if kind == "move_rel" {
            let rdx = dx.unwrap_or(0.0).round() as i32;
            let rdy = dy.unwrap_or(0.0).round() as i32;
            inputs.push(mouse_input(MOUSEEVENTF_MOVE.0, rdx, rdy, 0));
        }

        let (down_flag, up_flag) = match button.unwrap_or("left") {
            "right" => (MOUSEEVENTF_RIGHTDOWN.0, MOUSEEVENTF_RIGHTUP.0),
            "middle" => (MOUSEEVENTF_MIDDLEDOWN.0, MOUSEEVENTF_MIDDLEUP.0),
            _ => (MOUSEEVENTF_LEFTDOWN.0, MOUSEEVENTF_LEFTUP.0),
        };

        match kind {
            "down" => inputs.push(mouse_input(down_flag, 0, 0, 0)),
            "up" => inputs.push(mouse_input(up_flag, 0, 0, 0)),
            "click" => {
                inputs.push(mouse_input(down_flag, 0, 0, 0));
                inputs.push(mouse_input(up_flag, 0, 0, 0));
            }
            "dblclick" => {
                inputs.push(mouse_input(down_flag, 0, 0, 0));
                inputs.push(mouse_input(up_flag, 0, 0, 0));
                inputs.push(mouse_input(down_flag, 0, 0, 0));
                inputs.push(mouse_input(up_flag, 0, 0, 0));
            }
            "wheel" => {
                let d = delta.unwrap_or(0) as u32;
                inputs.push(mouse_input(MOUSEEVENTF_WHEEL.0, 0, 0, d));
            }
            _ => {}
        }

        send_inputs(&inputs);
    }

    pub fn handle_key(target: Option<&str>, vk: u16, modifiers: &[String], down: Option<bool>) {
        let _ = ensure_foreground(target);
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

        let mut inputs = Vec::new();
        match down {
            Some(true) => {
                for &m in &mod_vks {
                    inputs.push(key_input(m, 0, 0));
                }
                inputs.push(key_input(vk, 0, 0));
            }
            Some(false) => {
                inputs.push(key_input(vk, 0, KEYEVENTF_KEYUP.0));
                for &m in mod_vks.iter().rev() {
                    inputs.push(key_input(m, 0, KEYEVENTF_KEYUP.0));
                }
            }
            None => {
                for &m in &mod_vks {
                    inputs.push(key_input(m, 0, 0));
                }
                inputs.push(key_input(vk, 0, 0));
                inputs.push(key_input(vk, 0, KEYEVENTF_KEYUP.0));
                for &m in mod_vks.iter().rev() {
                    inputs.push(key_input(m, 0, KEYEVENTF_KEYUP.0));
                }
            }
        }
        send_inputs(&inputs);
    }

    /// Unicode 字符串直接注入（绕过电脑输入法状态，完美支持中文）
    pub fn handle_text(target: Option<&str>, text: &str, submit_enter: bool) {
        let _ = ensure_foreground(target);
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
        // 分批发送避免单次输入队列过长
        for chunk in inputs.chunks(64) {
            send_inputs(chunk);
        }
    }
}

#[cfg(windows)]
pub use win_impl::{current_cursor_normalized, handle_key, handle_mouse, handle_text};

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
) {
}
#[cfg(not(windows))]
pub fn handle_key(_target: Option<&str>, _vk: u16, _modifiers: &[String], _down: Option<bool>) {}
#[cfg(not(windows))]
pub fn handle_text(_target: Option<&str>, _text: &str, _submit_enter: bool) {}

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
}
