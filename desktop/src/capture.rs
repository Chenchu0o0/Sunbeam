use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};

use crate::protocol::{QualityPreset, WindowInfo, TARGET_PRIMARY_DESKTOP};

fn is_ignored_system_window(title: &str, process_name: &str) -> bool {
    let t = title.trim();
    if matches!(
        t,
        "" | "Program Manager"
            | "Settings"
            | "Windows 输入体验"
            | "NVIDIA GeForce Overlay"
            | "Sunbeam Privacy Curtain"
    ) {
        return true;
    }
    let proc_lower = process_name.to_ascii_lowercase();
    if matches!(
        proc_lower.as_str(),
        "textinputhost.exe"
            | "nvidia overlay.exe"
            | "searchhost.exe"
            | "shellexperiencehost.exe"
            | "startmenuexperiencehost.exe"
            | "lockapp.exe"
    ) {
        return true;
    }
    if proc_lower == "applicationframehost.exe" && t == "设置" {
        return true;
    }
    false
}

/// 快速采样帧哈希防抖：画面无变化时不重复推送 JPEG
pub fn frame_fingerprint(bgra_bytes: &[u8]) -> u64 {
    let mut hasher = DefaultHasher::new();
    let len = bgra_bytes.len();
    len.hash(&mut hasher);
    if len > 0 {
        let step = (len / 2048).max(4);
        let mut idx = 0usize;
        while idx < len {
            bgra_bytes[idx].hash(&mut hasher);
            idx += step;
        }
    }
    hasher.finish()
}

/// 直接使用 SIMD 加速的 jpeg-encoder 编码 BGRA 像素（零 RGB 拷贝）
#[allow(dead_code)]
pub fn encode_bgra_to_jpeg(
    bgra: &[u8],
    width: u32,
    height: u32,
    quality: QualityPreset,
) -> Option<Vec<u8>> {
    encode_bgra_to_jpeg_with_quality(bgra, width, height, quality.jpeg_quality())
}

/// 按指定 JPEG 质量（1..=100）编码 BGRA 像素，供跨网自适应降档复用
pub fn encode_bgra_to_jpeg_with_quality(
    bgra: &[u8],
    width: u32,
    height: u32,
    jpeg_quality: u8,
) -> Option<Vec<u8>> {
    if width == 0
        || height == 0
        || width > u16::MAX as u32
        || height > u16::MAX as u32
    {
        return None;
    }
    let expected = (width as usize).checked_mul(height as usize)?.checked_mul(4)?;
    if bgra.len() < expected {
        return None;
    }
    let mut out = Vec::with_capacity(expected / 12);
    let encoder = jpeg_encoder::Encoder::new(&mut out, jpeg_quality.clamp(10, 100));
    encoder
        .encode(
            &bgra[..expected],
            width as u16,
            height as u16,
            jpeg_encoder::ColorType::Bgra,
        )
        .ok()?;
    Some(out)
}

#[cfg(windows)]
mod win_impl {
    use super::*;
    use std::ffi::OsString;
    use std::os::windows::ffi::OsStringExt;
    use std::path::Path;
    use windows::core::PWSTR;
    use windows::Win32::Foundation::{BOOL, CloseHandle, HWND, LPARAM, RECT};
    use windows::Win32::Graphics::Dwm::{DwmGetWindowAttribute, DWMWA_CLOAKED};
    use windows::Win32::Graphics::Gdi::{
        BitBlt, CreateCompatibleBitmap, CreateCompatibleDC, DeleteDC, DeleteObject, GetDC,
        GetDIBits, ReleaseDC, SelectObject, SetBrushOrgEx, SetStretchBltMode, StretchBlt,
        BITMAPINFO, BITMAPINFOHEADER, BI_RGB, DIB_RGB_COLORS, HALFTONE, SRCCOPY,
    };
    use windows::Win32::Storage::Xps::{PrintWindow, PRINT_WINDOW_FLAGS};
    use windows::Win32::System::Threading::{
        OpenProcess, QueryFullProcessImageNameW, PROCESS_NAME_WIN32,
        PROCESS_QUERY_LIMITED_INFORMATION,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        EnumWindows, GetSystemMetrics, GetWindowRect, GetWindowTextLengthW, GetWindowTextW,
        GetWindowThreadProcessId, IsIconic, IsWindow, IsWindowVisible, SM_CXSCREEN, SM_CYSCREEN,
    };

    const PW_RENDERFULLCONTENT: u32 = 2;

    fn process_name_for_pid(pid: u32) -> String {
        unsafe {
            let Ok(handle) = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) else {
                return String::new();
            };
            let mut buf = [0u16; 260];
            let mut size = buf.len() as u32;
            let ok = QueryFullProcessImageNameW(
                handle,
                PROCESS_NAME_WIN32,
                PWSTR(buf.as_mut_ptr()),
                &mut size,
            )
            .is_ok();
            let _ = CloseHandle(handle);
            if !ok {
                return String::new();
            }
            let full = OsString::from_wide(&buf[..size as usize]);
            Path::new(&full)
                .file_name()
                .map(|n| n.to_string_lossy().to_string())
                .unwrap_or_default()
        }
    }

    unsafe fn is_window_cloaked(hwnd: HWND) -> bool {
        let mut cloaked: u32 = 0;
        let ok = DwmGetWindowAttribute(
            hwnd,
            DWMWA_CLOAKED,
            &mut cloaked as *mut _ as *mut _,
            std::mem::size_of::<u32>() as u32,
        )
        .is_ok();
        ok && cloaked != 0
    }

    unsafe extern "system" fn enum_windows_proc(hwnd: HWND, lparam: LPARAM) -> BOOL {
        let out = &mut *(lparam.0 as *mut Vec<WindowInfo>);
        if !IsWindowVisible(hwnd).as_bool() || IsIconic(hwnd).as_bool() || is_window_cloaked(hwnd) {
            return BOOL(1);
        }
        let title_len = GetWindowTextLengthW(hwnd);
        if title_len <= 0 {
            return BOOL(1);
        }
        let mut rect = RECT::default();
        if GetWindowRect(hwnd, &mut rect).is_err() {
            return BOOL(1);
        }
        let width = rect.right - rect.left;
        let height = rect.bottom - rect.top;
        if width < 120 || height < 80 {
            return BOOL(1);
        }
        let mut title_buf = vec![0u16; (title_len + 1) as usize];
        let copied = GetWindowTextW(hwnd, &mut title_buf);
        let title = String::from_utf16_lossy(&title_buf[..copied as usize]).trim().to_string();
        if title.is_empty() {
            return BOOL(1);
        }
        let mut pid = 0u32;
        GetWindowThreadProcessId(hwnd, Some(&mut pid));
        let process_name = process_name_for_pid(pid);
        if is_ignored_system_window(&title, &process_name) {
            return BOOL(1);
        }
        out.push(WindowInfo {
            id: (hwnd.0 as isize).to_string(),
            title,
            process_name,
            width,
            height,
            is_desktop: false,
        });
        BOOL(1)
    }

    pub fn list_windows() -> Vec<WindowInfo> {
        let (sw, sh) = unsafe { (GetSystemMetrics(SM_CXSCREEN), GetSystemMetrics(SM_CYSCREEN)) };
        let mut windows = vec![WindowInfo {
            id: TARGET_PRIMARY_DESKTOP.to_string(),
            title: "全桌面（主显示器）".to_string(),
            process_name: "Desktop".to_string(),
            width: sw,
            height: sh,
            is_desktop: true,
        }];
        let mut app_windows: Vec<WindowInfo> = Vec::new();
        unsafe {
            let _ = EnumWindows(
                Some(enum_windows_proc),
                LPARAM(&mut app_windows as *mut _ as isize),
            );
        }
        windows.extend(app_windows);
        windows
    }

    fn scaled_dims(src_w: i32, src_h: i32, max_width: u32) -> (i32, i32) {
        if max_width > 0 && src_w > 0 && src_h > 0 && (src_w as u32) > max_width {
            let dst_w = max_width as i32;
            let dst_h = ((src_h as f64) * (dst_w as f64 / src_w as f64))
                .round()
                .max(1.0) as i32;
            (dst_w, dst_h)
        } else {
            (src_w, src_h)
        }
    }

    pub fn capture_target_bgra(target: &str, max_width: u32) -> Option<(Vec<u8>, u32, u32)> {
        if target == TARGET_PRIMARY_DESKTOP {
            return capture_primary_desktop(max_width);
        }
        let raw = target.parse::<isize>().ok()?;
        let hwnd = HWND(raw as *mut _);
        capture_window_bgra(hwnd, max_width)
    }

    fn capture_primary_desktop(max_width: u32) -> Option<(Vec<u8>, u32, u32)> {
        unsafe {
            let src_w = GetSystemMetrics(SM_CXSCREEN);
            let src_h = GetSystemMetrics(SM_CYSCREEN);
            if src_w <= 0 || src_h <= 0 {
                return None;
            }
            let (dst_w, dst_h) = scaled_dims(src_w, src_h, max_width);
            let hdc_screen = GetDC(HWND::default());
            if hdc_screen.0.is_null() {
                return None;
            }
            let hdc_mem = CreateCompatibleDC(hdc_screen);
            let hbm = CreateCompatibleBitmap(hdc_screen, dst_w, dst_h);
            let old = SelectObject(hdc_mem, hbm);
            let ok = if dst_w != src_w || dst_h != src_h {
                SetStretchBltMode(hdc_mem, HALFTONE);
                let _ = SetBrushOrgEx(hdc_mem, 0, 0, None);
                StretchBlt(
                    hdc_mem,
                    0,
                    0,
                    dst_w,
                    dst_h,
                    hdc_screen,
                    0,
                    0,
                    src_w,
                    src_h,
                    SRCCOPY,
                )
                .as_bool()
            } else {
                BitBlt(hdc_mem, 0, 0, src_w, src_h, hdc_screen, 0, 0, SRCCOPY).is_ok()
            };
            let result = if ok {
                read_dib_bgra(hdc_mem, hbm, dst_w, dst_h)
            } else {
                None
            };
            SelectObject(hdc_mem, old);
            let _ = DeleteObject(hbm);
            let _ = DeleteDC(hdc_mem);
            ReleaseDC(HWND::default(), hdc_screen);
            result
        }
    }

    fn capture_window_bgra(hwnd: HWND, max_width: u32) -> Option<(Vec<u8>, u32, u32)> {
        unsafe {
            if !IsWindow(hwnd).as_bool() || IsIconic(hwnd).as_bool() {
                return None;
            }
            let mut rect = RECT::default();
            GetWindowRect(hwnd, &mut rect).ok()?;
            let src_w = rect.right - rect.left;
            let src_h = rect.bottom - rect.top;
            if src_w <= 0 || src_h <= 0 {
                return None;
            }
            let hdc_win = GetDC(hwnd);
            if hdc_win.0.is_null() {
                return None;
            }
            let hdc_src = CreateCompatibleDC(hdc_win);
            let hbm_src = CreateCompatibleBitmap(hdc_win, src_w, src_h);
            let old_src = SelectObject(hdc_src, hbm_src);
            let ok = PrintWindow(hwnd, hdc_src, PRINT_WINDOW_FLAGS(PW_RENDERFULLCONTENT)).as_bool()
                || BitBlt(hdc_src, 0, 0, src_w, src_h, hdc_win, 0, 0, SRCCOPY).is_ok();

            let (dst_w, dst_h) = scaled_dims(src_w, src_h, max_width);
            let result = if !ok {
                None
            } else if dst_w != src_w || dst_h != src_h {
                let hdc_dst = CreateCompatibleDC(hdc_win);
                let hbm_dst = CreateCompatibleBitmap(hdc_win, dst_w, dst_h);
                let old_dst = SelectObject(hdc_dst, hbm_dst);
                SetStretchBltMode(hdc_dst, HALFTONE);
                let _ = SetBrushOrgEx(hdc_dst, 0, 0, None);
                let stretched = StretchBlt(
                    hdc_dst,
                    0,
                    0,
                    dst_w,
                    dst_h,
                    hdc_src,
                    0,
                    0,
                    src_w,
                    src_h,
                    SRCCOPY,
                )
                .as_bool();
                let res = if stretched {
                    read_dib_bgra(hdc_dst, hbm_dst, dst_w, dst_h)
                } else {
                    None
                };
                SelectObject(hdc_dst, old_dst);
                let _ = DeleteObject(hbm_dst);
                let _ = DeleteDC(hdc_dst);
                res
            } else {
                read_dib_bgra(hdc_src, hbm_src, src_w, src_h)
            };
            SelectObject(hdc_src, old_src);
            let _ = DeleteObject(hbm_src);
            let _ = DeleteDC(hdc_src);
            ReleaseDC(hwnd, hdc_win);
            result
        }
    }

    unsafe fn read_dib_bgra(
        hdc: windows::Win32::Graphics::Gdi::HDC,
        hbm: windows::Win32::Graphics::Gdi::HBITMAP,
        width: i32,
        height: i32,
    ) -> Option<(Vec<u8>, u32, u32)> {
        let mut bi = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: width,
                biHeight: -height, // top-down
                biPlanes: 1,
                biBitCount: 32,
                biCompression: BI_RGB.0,
                ..Default::default()
            },
            ..Default::default()
        };
        let mut buf = vec![0u8; (width * height * 4) as usize];
        let lines = GetDIBits(
            hdc,
            hbm,
            0,
            height as u32,
            Some(buf.as_mut_ptr() as *mut _),
            &mut bi,
            DIB_RGB_COLORS,
        );
        if lines == 0 {
            return None;
        }
        Some((buf, width as u32, height as u32))
    }
}

#[cfg(windows)]
pub use win_impl::{capture_target_bgra, list_windows};

#[cfg(not(windows))]
pub fn list_windows() -> Vec<WindowInfo> {
    vec![WindowInfo {
        id: TARGET_PRIMARY_DESKTOP.to_string(),
        title: "全桌面（主显示器）".to_string(),
        process_name: "Desktop".to_string(),
        width: 1920,
        height: 1080,
        is_desktop: true,
    }]
}

#[cfg(not(windows))]
pub fn capture_target_bgra(_target: &str, _max_width: u32) -> Option<(Vec<u8>, u32, u32)> {
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn frame_fingerprint_detects_change() {
        let a = vec![10u8; 4096];
        let mut b = a.clone();
        assert_eq!(frame_fingerprint(&a), frame_fingerprint(&b));
        b[128] = 250;
        assert_ne!(frame_fingerprint(&a), frame_fingerprint(&b));
    }

    #[test]
    fn encodes_valid_jpeg() {
        let bgra = vec![200u8; 64 * 64 * 4];
        let jpeg = encode_bgra_to_jpeg(&bgra, 64, 64, QualityPreset::Eco).unwrap();
        assert!(jpeg.starts_with(&[0xFF, 0xD8]));
    }

    #[test]
    fn filters_system_overlay_windows() {
        assert!(is_ignored_system_window("Windows 输入体验", "TextInputHost.exe"));
        assert!(is_ignored_system_window("NVIDIA GeForce Overlay", "NVIDIA Overlay.exe"));
        assert!(is_ignored_system_window("任意标题", "textinputhost.exe"));
        assert!(is_ignored_system_window("设置", "ApplicationFrameHost.exe"));
        assert!(is_ignored_system_window("Program Manager", "explorer.exe"));
        assert!(is_ignored_system_window("Sunbeam Privacy Curtain", "sunbeam-host.exe"));
        assert!(!is_ignored_system_window("Sunbeam", "Antigravity.exe"));
        assert!(!is_ignored_system_window("main.rs - Sunbeam", "Code.exe"));
        assert!(!is_ignored_system_window("计算器", "ApplicationFrameHost.exe"));
    }
}
