#[cfg(not(windows))]
use crate::server::AppState;

/// 构造开机自启动命令行（带引号与 --minimized 静默进托盘）
#[allow(dead_code)]
pub fn format_autostart_command(exe_path: &str) -> String {
    format!("\"{exe_path}\" --minimized")
}

/// 将 6 位配对 PIN 格式化为更易读的 "123 456"
#[allow(dead_code)]
pub fn format_pin_display(pin: &str) -> String {
    let clean: String = pin.chars().filter(|c| !c.is_whitespace()).collect();
    if clean.len() == 6 {
        format!("{} {}", &clean[..3], &clean[3..])
    } else {
        clean
    }
}

#[cfg(windows)]
mod win_tray {
    use super::{format_autostart_command, format_pin_display};
    use crate::auth::build_pair_uri;
    use crate::input::is_process_elevated;
    use crate::open_pair_qr_in_browser;
    use crate::server::AppState;
    use qrcode::{Color as QrColor, QrCode};
    use std::cell::RefCell;
    use std::ffi::OsStr;
    use std::os::windows::ffi::OsStrExt;
    use std::sync::atomic::Ordering;
    use windows::core::{w, PCWSTR};
    use windows::Win32::Foundation::{COLORREF, HANDLE, HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
    use windows::Win32::Graphics::Dwm::{
        DwmSetWindowAttribute, DWMWCP_ROUND, DWMWA_USE_IMMERSIVE_DARK_MODE,
        DWMWA_WINDOW_CORNER_PREFERENCE,
    };
    use windows::Win32::Graphics::Gdi::{
        BeginPaint, BitBlt, CreateCompatibleBitmap, CreateCompatibleDC, CreateFontW, CreatePen,
        CreateSolidBrush, DeleteDC, DeleteObject, DrawTextW, EndPaint, FillRect, GetDC,
        InvalidateRect, ReleaseDC, RoundRect, SelectObject, SetBkMode, SetTextColor,
        CLEARTYPE_QUALITY, DT_CENTER, DT_END_ELLIPSIS, DT_LEFT, DT_SINGLELINE, DT_VCENTER,
        FW_BOLD, FW_MEDIUM, FW_NORMAL, FW_SEMIBOLD, HBRUSH, HGDIOBJ, PAINTSTRUCT, PS_SOLID,
        SRCCOPY, TRANSPARENT,
    };
    use windows::Win32::System::LibraryLoader::GetModuleHandleW;
    use windows::Win32::System::Registry::{
        RegCloseKey, RegDeleteValueW, RegOpenKeyExW, RegQueryValueExW, RegSetValueExW, HKEY,
        HKEY_CURRENT_USER, KEY_READ, KEY_WRITE, REG_SZ,
    };
    use windows::Win32::System::Threading::{CreateMutexW, ReleaseMutex};
    use windows::Win32::UI::HiDpi::GetDpiForWindow;
    use windows::Win32::UI::Shell::{
        ShellExecuteW, Shell_NotifyIconW, NIF_ICON, NIF_MESSAGE, NIF_TIP, NIM_ADD, NIM_DELETE,
        NOTIFYICONDATAW,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        AdjustWindowRectEx, AppendMenuW, CreatePopupMenu, CreateWindowExW, DefWindowProcW,
        DestroyMenu, DestroyWindow, DispatchMessageW, FindWindowW, GetClientRect, GetCursorPos,
        GetMessageW, GetSystemMetrics, KillTimer, LoadCursorW, LoadImageW, PostMessageW,
        PostQuitMessage, RegisterClassW, SetForegroundWindow, SetTimer, ShowWindow, TrackPopupMenu,
        TranslateMessage, CREATESTRUCTW, CS_HREDRAW, CS_VREDRAW, GWLP_USERDATA, HICON, IDC_ARROW,
        IMAGE_ICON, LR_DEFAULTSIZE, LR_SHARED, MF_CHECKED, MF_GRAYED, MF_SEPARATOR, MF_STRING,
        MF_UNCHECKED, MSG, SM_CXSCREEN, SM_CYSCREEN, SW_HIDE, SW_RESTORE, SW_SHOW, SW_SHOWNORMAL,
        TPM_BOTTOMALIGN, TPM_LEFTALIGN, TPM_RIGHTBUTTON, WM_APP, WM_CLOSE, WM_COMMAND, WM_CREATE,
        WM_DESTROY, WM_ERASEBKGND, WM_LBUTTONDOWN, WM_LBUTTONUP, WM_MOUSEMOVE, WM_PAINT,
        WM_RBUTTONUP, WM_TIMER, WNDCLASSW, WS_CAPTION, WS_MINIMIZEBOX, WS_OVERLAPPED, WS_SYSMENU,
        SetWindowLongPtrW, GetWindowLongPtrW,
    };

    const WINDOW_CLASS: PCWSTR = w!("SunbeamTrayWindowClass");
    const WINDOW_TITLE: PCWSTR = w!("Sunbeam");
    const MUTEX_NAME: PCWSTR = w!("Local\\SunbeamHostSingleInstance");
    const RUN_KEY_PATH: PCWSTR = w!("Software\\Microsoft\\Windows\\CurrentVersion\\Run");
    const RUN_VALUE_NAME: PCWSTR = w!("SunbeamHost");

    const WM_TRAYICON: u32 = WM_APP + 1;
    const WM_SHOW_PANEL: u32 = WM_APP + 2;
    const TRAY_ICON_UID: u32 = 1001;
    const TIMER_REFRESH: usize = 2001;

    const CMD_OPEN_PANEL: usize = 3001;
    const CMD_OPEN_BROWSER_QR: usize = 3002;
    const CMD_REFRESH_PIN: usize = 3003;
    const CMD_TOGGLE_PAUSE: usize = 3004;
    const CMD_TOGGLE_CURTAIN: usize = 3005;
    const CMD_TOGGLE_AUTOSTART: usize = 3006;
    const CMD_RELAUNCH_ADMIN: usize = 3007;
    const CMD_REVOKE_ALL: usize = 3008;
    const CMD_EXIT: usize = 3009;

    const LOGICAL_W: i32 = 400;
    const LOGICAL_H: i32 = 556;

    fn rgb(r: u8, g: u8, b: u8) -> COLORREF {
        COLORREF((r as u32) | ((g as u32) << 8) | ((b as u32) << 16))
    }

    fn to_wide_null(s: &str) -> Vec<u16> {
        OsStr::new(s).encode_wide().chain(std::iter::once(0)).collect()
    }

    fn is_autostart_enabled() -> bool {
        unsafe {
            let mut key = HKEY::default();
            if RegOpenKeyExW(HKEY_CURRENT_USER, RUN_KEY_PATH, 0, KEY_READ, &mut key).is_err() {
                return false;
            }
            let mut data_len: u32 = 0;
            let exists = RegQueryValueExW(
                key,
                RUN_VALUE_NAME,
                None,
                None,
                None,
                Some(&mut data_len),
            )
            .is_ok()
                && data_len > 2;
            let _ = RegCloseKey(key);
            exists
        }
    }

    fn set_autostart_enabled(enable: bool) {
        unsafe {
            let mut key = HKEY::default();
            if RegOpenKeyExW(HKEY_CURRENT_USER, RUN_KEY_PATH, 0, KEY_WRITE, &mut key).is_err() {
                return;
            }
            if enable {
                if let Ok(exe) = std::env::current_exe() {
                    let cmd = format_autostart_command(&exe.to_string_lossy());
                    let wide = to_wide_null(&cmd);
                    let bytes =
                        std::slice::from_raw_parts(wide.as_ptr() as *const u8, wide.len() * 2);
                    let _ = RegSetValueExW(key, RUN_VALUE_NAME, 0, REG_SZ, Some(bytes));
                }
            } else {
                let _ = RegDeleteValueW(key, RUN_VALUE_NAME);
            }
            let _ = RegCloseKey(key);
        }
    }

    fn relaunch_as_admin() -> bool {
        let Ok(exe) = std::env::current_exe() else {
            return false;
        };
        let exe_w = to_wide_null(&exe.to_string_lossy());
        let args_w = to_wide_null("--elevated-restart");
        let ret = unsafe {
            ShellExecuteW(
                None,
                w!("runas"),
                PCWSTR(exe_w.as_ptr()),
                PCWSTR(args_w.as_ptr()),
                None,
                SW_SHOWNORMAL,
            )
        };
        (ret.0 as isize) > 32
    }

    pub struct SingleInstanceGuard {
        handle: HANDLE,
    }

    impl Drop for SingleInstanceGuard {
        fn drop(&mut self) {
            unsafe {
                let _ = ReleaseMutex(self.handle);
                let _ = windows::Win32::Foundation::CloseHandle(self.handle);
            }
        }
    }

    /// 获取单实例互斥锁；若已有实例运行，则唤醒旧窗口并返回 None
    pub fn acquire_single_instance_or_activate() -> Option<SingleInstanceGuard> {
        unsafe {
            let Ok(handle) = CreateMutexW(None, true, MUTEX_NAME) else {
                return None;
            };
            let err = windows::Win32::Foundation::GetLastError();
            if err == windows::Win32::Foundation::ERROR_ALREADY_EXISTS {
                let _ = windows::Win32::Foundation::CloseHandle(handle);
                if let Ok(hwnd) = FindWindowW(WINDOW_CLASS, None) {
                    if hwnd.0 != std::ptr::null_mut() {
                        let _ = PostMessageW(hwnd, WM_SHOW_PANEL, WPARAM(0), LPARAM(0));
                    }
                }
                return None;
            }
            Some(SingleInstanceGuard { handle })
        }
    }

    #[derive(Clone, Copy)]
    struct ButtonDef {
        rect: RECT,
        cmd: usize,
    }

    struct UiData {
        state: AppState,
        elevated: bool,
        start_minimized: bool,
        guard: Option<SingleInstanceGuard>,
        hover_cmd: Option<usize>,
        buttons: Vec<ButtonDef>,
    }

    thread_local! {
        static FALLBACK_ICON: RefCell<isize> = const { RefCell::new(0) };
    }

    fn scale(val: i32, dpi: u32) -> i32 {
        (val as f32 * (dpi as f32 / 96.0)).round() as i32
    }

    fn load_app_icon() -> HICON {
        unsafe {
            let hinst = GetModuleHandleW(None).unwrap_or_default();
            if let Ok(h) = LoadImageW(
                hinst,
                PCWSTR(1 as *const u16),
                IMAGE_ICON,
                0,
                0,
                LR_DEFAULTSIZE | LR_SHARED,
            ) {
                return HICON(h.0);
            }
            HICON::default()
        }
    }

    fn add_tray_icon(hwnd: HWND) {
        unsafe {
            let icon = load_app_icon();
            FALLBACK_ICON.with(|c| *c.borrow_mut() = icon.0 as isize);
            let mut nid = NOTIFYICONDATAW::default();
            nid.cbSize = std::mem::size_of::<NOTIFYICONDATAW>() as u32;
            nid.hWnd = hwnd;
            nid.uID = TRAY_ICON_UID;
            nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
            nid.uCallbackMessage = WM_TRAYICON;
            nid.hIcon = icon;
            let tip = to_wide_null("Sunbeam");
            let copy_len = tip.len().min(nid.szTip.len());
            nid.szTip[..copy_len].copy_from_slice(&tip[..copy_len]);
            let _ = Shell_NotifyIconW(NIM_ADD, &nid);
        }
    }

    fn remove_tray_icon(hwnd: HWND) {
        unsafe {
            let mut nid = NOTIFYICONDATAW::default();
            nid.cbSize = std::mem::size_of::<NOTIFYICONDATAW>() as u32;
            nid.hWnd = hwnd;
            nid.uID = TRAY_ICON_UID;
            let _ = Shell_NotifyIconW(NIM_DELETE, &nid);
        }
    }

    fn show_panel_window(hwnd: HWND) {
        unsafe {
            let _ = ShowWindow(hwnd, SW_SHOW);
            let _ = ShowWindow(hwnd, SW_RESTORE);
            let _ = SetForegroundWindow(hwnd);
            let _ = InvalidateRect(hwnd, None, false);
        }
    }

    fn execute_action(hwnd: HWND, data: &mut UiData, cmd: usize) {
        match cmd {
            CMD_OPEN_PANEL => show_panel_window(hwnd),
            CMD_OPEN_BROWSER_QR => {
                let cfg = data.state.config.lock().unwrap().clone();
                let addrs = data.state.addresses.lock().unwrap().clone();
                let pin = data.state.pairing.lock().unwrap().pin().to_string();
                open_pair_qr_in_browser(
                    &cfg.host_id,
                    &cfg.host_name,
                    &addrs.all_ips(),
                    cfg.port,
                    &pin,
                    &cfg.cert_fingerprint,
                );
            }
            CMD_REFRESH_PIN => {
                data.state.pairing.lock().unwrap().rotate(600);
                unsafe {
                    let _ = InvalidateRect(hwnd, None, false);
                }
            }
            CMD_TOGGLE_PAUSE => {
                let prev = data.state.paused.load(Ordering::Relaxed);
                data.state.paused.store(!prev, Ordering::Relaxed);
                unsafe {
                    let _ = InvalidateRect(hwnd, None, false);
                }
            }
            CMD_TOGGLE_CURTAIN => {
                let next = !data.state.curtain.is_enabled();
                data.state.curtain.set_enabled(next);
                unsafe {
                    let _ = InvalidateRect(hwnd, None, false);
                }
            }
            CMD_TOGGLE_AUTOSTART => {
                let enabled = is_autostart_enabled();
                set_autostart_enabled(!enabled);
            }
            CMD_RELAUNCH_ADMIN => {
                if !data.elevated && relaunch_as_admin() {
                    remove_tray_icon(hwnd);
                    // 提前释放单实例互斥锁，确保新提权进程顺利接管
                    data.guard.take();
                    unsafe {
                        let _ = DestroyWindow(hwnd);
                        PostQuitMessage(0);
                    }
                }
            }
            CMD_REVOKE_ALL => {
                {
                    let mut cfg = data.state.config.lock().unwrap();
                    cfg.paired_devices.clear();
                    let _ = cfg.save();
                }
                let next = *data.state.revoke_tx.borrow() + 1;
                let _ = data.state.revoke_tx.send(next);
                unsafe {
                    let _ = InvalidateRect(hwnd, None, false);
                }
            }
            CMD_EXIT => {
                remove_tray_icon(hwnd);
                unsafe {
                    let _ = DestroyWindow(hwnd);
                    PostQuitMessage(0);
                }
            }
            _ => {}
        }
    }

    fn show_tray_menu(hwnd: HWND, data: &UiData) {
        unsafe {
            let Ok(menu) = CreatePopupMenu() else {
                return;
            };
            let paused = data.state.paused.load(Ordering::Relaxed);
            let curtain = data.state.curtain.is_enabled();
            let autostart = is_autostart_enabled();

            let _ = AppendMenuW(menu, MF_STRING, CMD_OPEN_PANEL, w!("打开 Sunbeam 面板"));
            let _ = AppendMenuW(menu, MF_STRING, CMD_OPEN_BROWSER_QR, w!("在浏览器打开高清二维码"));
            let _ = AppendMenuW(menu, MF_STRING, CMD_REFRESH_PIN, w!("刷新配对码"));
            let _ = AppendMenuW(menu, MF_SEPARATOR, 0, PCWSTR::null());

            let pause_flag = MF_STRING | if paused { MF_CHECKED } else { MF_UNCHECKED };
            let pause_label = if paused {
                w!("恢复远程操控（已暂停）")
            } else {
                w!("暂停远程操控")
            };
            let _ = AppendMenuW(menu, pause_flag, CMD_TOGGLE_PAUSE, pause_label);

            let curtain_flag = MF_STRING | if curtain { MF_CHECKED } else { MF_UNCHECKED };
            let _ = AppendMenuW(menu, curtain_flag, CMD_TOGGLE_CURTAIN, w!("隐私幕布"));

            let auto_flag = MF_STRING | if autostart { MF_CHECKED } else { MF_UNCHECKED };
            let _ = AppendMenuW(menu, auto_flag, CMD_TOGGLE_AUTOSTART, w!("开机自动启动"));

            let _ = AppendMenuW(menu, MF_SEPARATOR, 0, PCWSTR::null());

            if data.elevated {
                let _ = AppendMenuW(
                    menu,
                    MF_STRING | MF_GRAYED,
                    CMD_RELAUNCH_ADMIN,
                    w!("当前已是管理员权限 ✓"),
                );
            } else {
                let _ = AppendMenuW(menu, MF_STRING, CMD_RELAUNCH_ADMIN, w!("以管理员身份重启"));
            }
            let _ = AppendMenuW(menu, MF_STRING, CMD_REVOKE_ALL, w!("吊销所有已配对设备"));
            let _ = AppendMenuW(menu, MF_SEPARATOR, 0, PCWSTR::null());
            let _ = AppendMenuW(menu, MF_STRING, CMD_EXIT, w!("退出 Sunbeam"));

            let mut pt = POINT::default();
            let _ = GetCursorPos(&mut pt);
            let _ = SetForegroundWindow(hwnd);
            let _ = TrackPopupMenu(
                menu,
                TPM_LEFTALIGN | TPM_BOTTOMALIGN | TPM_RIGHTBUTTON,
                pt.x,
                pt.y,
                0,
                hwnd,
                None,
            );
            let _ = DestroyMenu(menu);
        }
    }

    fn draw_round_card(
        hdc: windows::Win32::Graphics::Gdi::HDC,
        rect: RECT,
        radius: i32,
        fill: COLORREF,
        border: COLORREF,
    ) {
        unsafe {
            let brush = CreateSolidBrush(fill);
            let pen = CreatePen(PS_SOLID, 1, border);
            let old_brush = SelectObject(hdc, HGDIOBJ(brush.0));
            let old_pen = SelectObject(hdc, HGDIOBJ(pen.0));
            let _ = RoundRect(hdc, rect.left, rect.top, rect.right, rect.bottom, radius, radius);
            SelectObject(hdc, old_brush);
            SelectObject(hdc, old_pen);
            let _ = DeleteObject(HGDIOBJ(brush.0));
            let _ = DeleteObject(HGDIOBJ(pen.0));
        }
    }

    fn make_font(height: i32, weight: i32, face: &str) -> windows::Win32::Graphics::Gdi::HFONT {
        let wide = to_wide_null(face);
        unsafe {
            CreateFontW(
                height,
                0,
                0,
                0,
                weight,
                0,
                0,
                0,
                1,
                0,
                0,
                CLEARTYPE_QUALITY.0 as u32,
                0,
                PCWSTR(wide.as_ptr()),
            )
        }
    }

    fn draw_text(
        hdc: windows::Win32::Graphics::Gdi::HDC,
        text: &str,
        mut rect: RECT,
        color: COLORREF,
        format: u32,
    ) {
        let mut wide = to_wide_null(text);
        if !wide.is_empty() {
            wide.pop(); // DrawTextW 指定长度不含结尾 null
        }
        unsafe {
            SetBkMode(hdc, TRANSPARENT);
            SetTextColor(hdc, color);
            let _ = DrawTextW(
                hdc,
                &mut wide,
                &mut rect,
                windows::Win32::Graphics::Gdi::DRAW_TEXT_FORMAT(format),
            );
        }
    }

    fn draw_qr(
        hdc: windows::Win32::Graphics::Gdi::HDC,
        uri: &str,
        x: i32,
        y: i32,
        box_size: i32,
    ) {
        let Ok(code) = QrCode::new(uri.as_bytes()) else {
            return;
        };
        let width = code.width() as i32;
        let quiet = 2;
        let total = width + quiet * 2;
        let cell = (box_size / total).max(2);
        let draw_size = cell * total;
        let ox = x + (box_size - draw_size) / 2;
        let oy = y + (box_size - draw_size) / 2;

        unsafe {
            let bg = CreateSolidBrush(rgb(255, 255, 255));
            let fg = CreateSolidBrush(rgb(17, 19, 21));
            let bg_rect = RECT {
                left: ox,
                top: oy,
                right: ox + draw_size,
                bottom: oy + draw_size,
            };
            FillRect(hdc, &bg_rect, bg);

            for r in 0..width {
                for c in 0..width {
                    if code[(c as usize, r as usize)] == QrColor::Dark {
                        let px = ox + (c + quiet) * cell;
                        let py = oy + (r + quiet) * cell;
                        let mod_rect = RECT {
                            left: px,
                            top: py,
                            right: px + cell,
                            bottom: py + cell,
                        };
                        FillRect(hdc, &mod_rect, fg);
                    }
                }
            }
            let _ = DeleteObject(HGDIOBJ(bg.0));
            let _ = DeleteObject(HGDIOBJ(fg.0));
        }
    }

    fn paint_panel(hwnd: HWND, data: &mut UiData) {
        unsafe {
            let dpi = GetDpiForWindow(hwnd).max(96);
            let s = |v: i32| scale(v, dpi);

            let mut client = RECT::default();
            let _ = GetClientRect(hwnd, &mut client);
            let w = client.right - client.left;
            let h = client.bottom - client.top;
            if w <= 0 || h <= 0 {
                return;
            }

            let mut ps = PAINTSTRUCT::default();
            let hdc_win = BeginPaint(hwnd, &mut ps);
            let hdc = CreateCompatibleDC(hdc_win);
            let bmp = CreateCompatibleBitmap(hdc_win, w, h);
            let old_bmp = SelectObject(hdc, HGDIOBJ(bmp.0));

            // 色彩系统（与 iOS Sunbeam 宣雪白 × 石墨黑一致）
            let col_canvas = rgb(245, 246, 247);
            let col_surface = rgb(255, 255, 255);
            let col_hairline = rgb(224, 226, 230);
            let col_ink = rgb(17, 19, 21);
            let col_graphite = rgb(24, 26, 29);
            let col_graphite_hover = rgb(44, 48, 54);
            let col_subtle = rgb(238, 240, 243);
            let col_subtle_hover = rgb(228, 231, 235);
            let col_secondary = rgb(107, 114, 128);
            let col_online = rgb(34, 197, 94);
            let col_warn = rgb(217, 119, 6);

            // 背景
            let bg_brush: HBRUSH = CreateSolidBrush(col_canvas);
            FillRect(hdc, &client, bg_brush);
            let _ = DeleteObject(HGDIOBJ(bg_brush.0));

            // 拉取最新快照
            let cfg = data.state.config.lock().unwrap().clone();
            let addrs = data.state.addresses.lock().unwrap().clone();
            let ts = data.state.tailscale_status.lock().unwrap().clone();
            let pin = data.state.pairing.lock().unwrap().pin().to_string();
            let active_clients = data.state.active_clients.load(Ordering::Relaxed);
            let paused = data.state.paused.load(Ordering::Relaxed);
            let curtain = data.state.curtain.is_enabled();
            let all_ips = addrs.all_ips();
            let pair_uri = build_pair_uri(
                &cfg.host_id,
                &cfg.host_name,
                &all_ips,
                cfg.port,
                &pin,
                &cfg.cert_fingerprint,
            );

            let pad = s(20);

            // 字体
            let f_title = make_font(-s(22), FW_SEMIBOLD.0 as i32, "Microsoft YaHei UI");
            let f_badge = make_font(-s(11), FW_MEDIUM.0 as i32, "Microsoft YaHei UI");
            let f_pin = make_font(-s(26), FW_BOLD.0 as i32, "Consolas");
            let f_meta = make_font(-s(12), FW_NORMAL.0 as i32, "Consolas");
            let f_btn = make_font(-s(13), FW_MEDIUM.0 as i32, "Microsoft YaHei UI");

            // 顶部品牌与状态区（只保留 Sunbeam，不显示英文主机名）
            let old_font = SelectObject(hdc, HGDIOBJ(f_title.0));
            draw_text(
                hdc,
                "Sunbeam",
                RECT { left: pad, top: s(16), right: w - s(160), bottom: s(52) },
                col_ink,
                (DT_LEFT | DT_VCENTER | DT_SINGLELINE).0,
            );

            // 顶部右侧状态胶囊
            let status_text = if paused {
                "已暂停"
            } else if active_clients > 0 {
                "已连接"
            } else {
                "待连接"
            };
            let status_color = if paused {
                col_warn
            } else if active_clients > 0 {
                col_online
            } else {
                col_secondary
            };
            let status_rect = RECT {
                left: w - pad - s(70),
                top: s(22),
                right: w - pad,
                bottom: s(46),
            };
            draw_round_card(hdc, status_rect, s(12), col_surface, col_hairline);
            SelectObject(hdc, HGDIOBJ(f_badge.0));
            draw_text(
                hdc,
                status_text,
                status_rect,
                status_color,
                (DT_CENTER | DT_VCENTER | DT_SINGLELINE).0,
            );

            let perm_text = if data.elevated { "管理员" } else { "普通权限" };
            let perm_rect = RECT {
                left: w - pad - s(142),
                top: s(22),
                right: w - pad - s(76),
                bottom: s(46),
            };
            draw_round_card(hdc, perm_rect, s(12), col_subtle, col_hairline);
            draw_text(
                hdc,
                perm_text,
                perm_rect,
                col_secondary,
                (DT_CENTER | DT_VCENTER | DT_SINGLELINE).0,
            );

            // 中央纯白二维码卡片
            let card_rect = RECT {
                left: pad,
                top: s(64),
                right: w - pad,
                bottom: s(426),
            };
            draw_round_card(hdc, card_rect, s(22), col_surface, col_hairline);

            let qr_box = s(220);
            let qr_x = (w - qr_box) / 2;
            let qr_y = s(84);
            draw_qr(hdc, &pair_uri, qr_x, qr_y, qr_box);

            // 6 位配对码
            SelectObject(hdc, HGDIOBJ(f_pin.0));
            draw_text(
                hdc,
                &format_pin_display(&pin),
                RECT { left: pad, top: s(308), right: w - pad, bottom: s(344) },
                col_ink,
                (DT_CENTER | DT_VCENTER | DT_SINGLELINE).0,
            );

            // 网络信息摘要（全中文）
            let lan_str = if addrs.lan_ips.is_empty() {
                "无".to_string()
            } else {
                addrs.lan_ips[0].clone()
            };
            let ts_str = match (&addrs.tailscale_ip, ts.running) {
                (Some(ip), true) => format!("{ip}（在线）"),
                (Some(ip), false) => format!("{ip}（未启动）"),
                (None, _) => "未检测到".to_string(),
            };
            SelectObject(hdc, HGDIOBJ(f_meta.0));
            draw_text(
                hdc,
                &format!("局域网：{lan_str}   端口：{}", cfg.port),
                RECT { left: pad + s(12), top: s(350), right: w - pad - s(12), bottom: s(374) },
                col_secondary,
                (DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS).0,
            );
            draw_text(
                hdc,
                &format!("跨网地址：{ts_str}"),
                RECT { left: pad + s(12), top: s(374), right: w - pad - s(12), bottom: s(398) },
                col_secondary,
                (DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS).0,
            );
            draw_text(
                hdc,
                &format!("已配对设备：{} · 在线：{active_clients}", cfg.paired_devices.len()),
                RECT { left: pad + s(12), top: s(398), right: w - pad - s(12), bottom: s(420) },
                col_secondary,
                (DT_CENTER | DT_VCENTER | DT_SINGLELINE).0,
            );

            // 底部 2×2 操作按钮
            let gap = s(10);
            let btn_w = (w - pad * 2 - gap) / 2;
            let btn_h = s(44);
            let row1_y = s(442);
            let row2_y = row1_y + btn_h + gap;

            let fourth_cmd = if data.elevated {
                CMD_OPEN_BROWSER_QR
            } else {
                CMD_RELAUNCH_ADMIN
            };
            let fourth_label = if data.elevated {
                "浏览器扫码"
            } else {
                "以管理员重启"
            };
            let pause_label = if paused { "恢复操控" } else { "暂停操控" };
            let curtain_label = if curtain { "关闭幕布" } else { "隐私幕布" };

            let btn_specs = [
                (
                    RECT { left: pad, top: row1_y, right: pad + btn_w, bottom: row1_y + btn_h },
                    CMD_REFRESH_PIN,
                    "刷新配对码",
                    true,
                ),
                (
                    RECT {
                        left: pad + btn_w + gap,
                        top: row1_y,
                        right: pad + btn_w * 2 + gap,
                        bottom: row1_y + btn_h,
                    },
                    CMD_TOGGLE_PAUSE,
                    pause_label,
                    false,
                ),
                (
                    RECT { left: pad, top: row2_y, right: pad + btn_w, bottom: row2_y + btn_h },
                    CMD_TOGGLE_CURTAIN,
                    curtain_label,
                    false,
                ),
                (
                    RECT {
                        left: pad + btn_w + gap,
                        top: row2_y,
                        right: pad + btn_w * 2 + gap,
                        bottom: row2_y + btn_h,
                    },
                    fourth_cmd,
                    fourth_label,
                    false,
                ),
            ];

            data.buttons.clear();
            SelectObject(hdc, HGDIOBJ(f_btn.0));
            for (rect, cmd, label, primary) in btn_specs {
                let hovered = data.hover_cmd == Some(cmd);
                let fill = if primary {
                    if hovered { col_graphite_hover } else { col_graphite }
                } else if hovered {
                    col_subtle_hover
                } else {
                    col_surface
                };
                let border = if primary { fill } else { col_hairline };
                let text_col = if primary { rgb(255, 255, 255) } else { col_ink };
                draw_round_card(hdc, rect, s(12), fill, border);
                draw_text(hdc, label, rect, text_col, (DT_CENTER | DT_VCENTER | DT_SINGLELINE).0);
                data.buttons.push(ButtonDef { rect, cmd });
            }

            // 清理并提交双缓冲
            SelectObject(hdc, old_font);
            let _ = DeleteObject(HGDIOBJ(f_title.0));
            let _ = DeleteObject(HGDIOBJ(f_badge.0));
            let _ = DeleteObject(HGDIOBJ(f_pin.0));
            let _ = DeleteObject(HGDIOBJ(f_meta.0));
            let _ = DeleteObject(HGDIOBJ(f_btn.0));

            let _ = BitBlt(hdc_win, 0, 0, w, h, hdc, 0, 0, SRCCOPY);
            SelectObject(hdc, old_bmp);
            let _ = DeleteObject(HGDIOBJ(bmp.0));
            let _ = DeleteDC(hdc);
            let _ = EndPaint(hwnd, &ps);
        }
    }

    fn hit_test_button(data: &UiData, x: i32, y: i32) -> Option<usize> {
        for b in &data.buttons {
            if x >= b.rect.left && x <= b.rect.right && y >= b.rect.top && y <= b.rect.bottom {
                return Some(b.cmd);
            }
        }
        None
    }

    unsafe extern "system" fn wnd_proc(
        hwnd: HWND,
        msg: u32,
        wparam: WPARAM,
        lparam: LPARAM,
    ) -> LRESULT {
        if msg == WM_CREATE {
            let cs = lparam.0 as *const CREATESTRUCTW;
            let ptr = (*cs).lpCreateParams as *mut UiData;
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, ptr as isize);
            // Windows 11 原生圆角 & 浅色标题栏
            let corner = DWMWCP_ROUND.0 as u32;
            let _ = DwmSetWindowAttribute(
                hwnd,
                DWMWA_WINDOW_CORNER_PREFERENCE,
                &corner as *const _ as *const _,
                std::mem::size_of::<u32>() as u32,
            );
            let dark: i32 = 0;
            let _ = DwmSetWindowAttribute(
                hwnd,
                DWMWA_USE_IMMERSIVE_DARK_MODE,
                &dark as *const _ as *const _,
                std::mem::size_of::<i32>() as u32,
            );
            add_tray_icon(hwnd);
            let _ = SetTimer(hwnd, TIMER_REFRESH, 2000, None);
            return LRESULT(0);
        }

        let ptr = GetWindowLongPtrW(hwnd, GWLP_USERDATA) as *mut UiData;
        if ptr.is_null() {
            return DefWindowProcW(hwnd, msg, wparam, lparam);
        }
        let data = &mut *ptr;

        match msg {
            WM_ERASEBKGND => LRESULT(1),
            WM_PAINT => {
                paint_panel(hwnd, data);
                LRESULT(0)
            }
            WM_TIMER => {
                if wparam.0 == TIMER_REFRESH {
                    let _ = InvalidateRect(hwnd, None, false);
                }
                LRESULT(0)
            }
            WM_MOUSEMOVE => {
                let x = (lparam.0 & 0xffff) as i16 as i32;
                let y = ((lparam.0 >> 16) & 0xffff) as i16 as i32;
                let hit = hit_test_button(data, x, y);
                if hit != data.hover_cmd {
                    data.hover_cmd = hit;
                    let _ = InvalidateRect(hwnd, None, false);
                }
                LRESULT(0)
            }
            WM_LBUTTONUP => {
                let x = (lparam.0 & 0xffff) as i16 as i32;
                let y = ((lparam.0 >> 16) & 0xffff) as i16 as i32;
                if let Some(cmd) = hit_test_button(data, x, y) {
                    execute_action(hwnd, data, cmd);
                }
                LRESULT(0)
            }
            WM_SHOW_PANEL => {
                show_panel_window(hwnd);
                LRESULT(0)
            }
            WM_TRAYICON => {
                let ev = (lparam.0 & 0xffff) as u32;
                match ev {
                    WM_LBUTTONDOWN | WM_LBUTTONUP => show_panel_window(hwnd),
                    WM_RBUTTONUP => show_tray_menu(hwnd, data),
                    _ => {}
                }
                LRESULT(0)
            }
            WM_COMMAND => {
                let cmd = wparam.0 & 0xffff;
                execute_action(hwnd, data, cmd);
                LRESULT(0)
            }
            WM_CLOSE => {
                // 点关闭按钮隐藏到系统托盘，不退出后台服务
                let _ = ShowWindow(hwnd, SW_HIDE);
                LRESULT(0)
            }
            WM_DESTROY => {
                let _ = KillTimer(hwnd, TIMER_REFRESH);
                remove_tray_icon(hwnd);
                LRESULT(0)
            }
            _ => DefWindowProcW(hwnd, msg, wparam, lparam),
        }
    }

    pub fn run_tray_and_window(
        state: AppState,
        start_minimized: bool,
        guard: Option<SingleInstanceGuard>,
    ) {
        unsafe {
            let hinst = GetModuleHandleW(None).unwrap_or_default();
            let icon = load_app_icon();
            let wc = WNDCLASSW {
                style: CS_HREDRAW | CS_VREDRAW,
                lpfnWndProc: Some(wnd_proc),
                hInstance: hinst.into(),
                hIcon: icon,
                hCursor: LoadCursorW(None, IDC_ARROW).unwrap_or_default(),
                lpszClassName: WINDOW_CLASS,
                ..Default::default()
            };
            let _ = RegisterClassW(&wc);

            let hdc_scr = GetDC(None);
            let sys_dpi = windows::Win32::Graphics::Gdi::GetDeviceCaps(
                hdc_scr,
                windows::Win32::Graphics::Gdi::LOGPIXELSX,
            )
            .max(96) as u32;
            let _ = ReleaseDC(None, hdc_scr);

            let style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX;
            let mut wr = RECT {
                left: 0,
                top: 0,
                right: scale(LOGICAL_W, sys_dpi),
                bottom: scale(LOGICAL_H, sys_dpi),
            };
            let _ = AdjustWindowRectEx(&mut wr, style, false, Default::default());
            let win_w = wr.right - wr.left;
            let win_h = wr.bottom - wr.top;
            let scr_w = GetSystemMetrics(SM_CXSCREEN);
            let scr_h = GetSystemMetrics(SM_CYSCREEN);
            let x = (scr_w - win_w) / 2;
            let y = (scr_h - win_h) / 2;

            let boxed = Box::new(UiData {
                state,
                elevated: is_process_elevated(),
                start_minimized,
                guard,
                hover_cmd: None,
                buttons: Vec::new(),
            });
            let data_ptr = Box::into_raw(boxed);

            let Ok(hwnd) = CreateWindowExW(
                Default::default(),
                WINDOW_CLASS,
                WINDOW_TITLE,
                style,
                x,
                y,
                win_w,
                win_h,
                None,
                None,
                hinst,
                Some(data_ptr as *const _),
            ) else {
                let _ = Box::from_raw(data_ptr);
                return;
            };

            if !(*data_ptr).start_minimized {
                show_panel_window(hwnd);
            }

            let mut msg = MSG::default();
            while GetMessageW(&mut msg, None, 0, 0).as_bool() {
                let _ = TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }

            let _ = Box::from_raw(data_ptr);
        }
    }
}

#[cfg(windows)]
pub use win_tray::{acquire_single_instance_or_activate, run_tray_and_window};

#[cfg(not(windows))]
pub struct SingleInstanceGuard;

#[cfg(not(windows))]
pub fn acquire_single_instance_or_activate() -> Option<SingleInstanceGuard> {
    Some(SingleInstanceGuard)
}

#[cfg(not(windows))]
pub fn run_tray_and_window(
    _state: AppState,
    _start_minimized: bool,
    _guard: Option<SingleInstanceGuard>,
) {
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn autostart_command_quotes_path_and_minimizes() {
        assert_eq!(
            format_autostart_command(r"C:\Users\晴\AppData\Local\Sunbeam\Sunbeam.exe"),
            r#""C:\Users\晴\AppData\Local\Sunbeam\Sunbeam.exe" --minimized"#
        );
    }

    #[test]
    fn pin_display_groups_digits() {
        assert_eq!(format_pin_display("677812"), "677 812");
        assert_eq!(format_pin_display("123 456"), "123 456");
        assert_eq!(format_pin_display("1234"), "1234");
    }
}
