use std::collections::{HashMap, VecDeque};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::sync::broadcast;

use crate::protocol::PtySessionInfo;

const RING_BUFFER_LIMIT: usize = 64 * 1024;

#[derive(Debug, Clone)]
pub struct PtyOutputChunk {
    pub session_id: u32,
    pub bytes: Vec<u8>,
}

struct PtyRingBuffer {
    data: VecDeque<u8>,
}

impl PtyRingBuffer {
    fn new() -> Self {
        Self {
            data: VecDeque::with_capacity(8192),
        }
    }

    fn push(&mut self, bytes: &[u8]) {
        if bytes.len() >= RING_BUFFER_LIMIT {
            self.data.clear();
            let start = bytes.len() - RING_BUFFER_LIMIT;
            self.data.extend(&bytes[start..]);
            return;
        }
        while self.data.len() + bytes.len() > RING_BUFFER_LIMIT {
            self.data.pop_front();
        }
        self.data.extend(bytes);
    }

    fn snapshot(&self) -> Vec<u8> {
        self.data.iter().copied().collect()
    }
}

struct PtyActivityState {
    had_burst: bool,
    last_output_at: Instant,
    notified_idle: bool,
}

pub struct PtyHandle {
    pub info: PtySessionInfo,
    ring: Arc<Mutex<PtyRingBuffer>>,
    activity: Arc<Mutex<PtyActivityState>>,
    #[cfg(windows)]
    inner: win_pty::WinPtyInner,
}

pub struct PtyManager {
    next_id: Mutex<u32>,
    sessions: Mutex<HashMap<u32, PtyHandle>>,
    tx: broadcast::Sender<PtyOutputChunk>,
}

impl PtyManager {
    pub fn new() -> Arc<Self> {
        let (tx, _) = broadcast::channel(512);
        Arc::new(Self {
            next_id: Mutex::new(1),
            sessions: Mutex::new(HashMap::new()),
            tx,
        })
    }

    pub fn subscribe(&self) -> broadcast::Receiver<PtyOutputChunk> {
        self.tx.subscribe()
    }

    pub fn list(&self) -> Vec<PtySessionInfo> {
        let guard = self.sessions.lock().unwrap();
        let mut out: Vec<PtySessionInfo> = guard.values().map(|h| h.info.clone()).collect();
        out.sort_by_key(|s| s.id);
        out
    }

    pub fn snapshot(&self, id: u32) -> Option<Vec<u8>> {
        let guard = self.sessions.lock().unwrap();
        let handle = guard.get(&id)?;
        let buf = handle.ring.lock().unwrap();
        Some(buf.snapshot())
    }

    pub fn create(
        self: &Arc<Self>,
        shell: Option<String>,
        title: Option<String>,
        cols: u16,
        rows: u16,
    ) -> Result<PtySessionInfo, String> {
        let id = {
            let mut next = self.next_id.lock().unwrap();
            let cur = *next;
            *next += 1;
            cur
        };
        let shell_cmd = shell
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| "powershell.exe".to_string());
        let label = title
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| format!("终端 #{id}"));
        let cols = cols.max(20);
        let rows = rows.max(6);

        let ring = Arc::new(Mutex::new(PtyRingBuffer::new()));
        let activity = Arc::new(Mutex::new(PtyActivityState {
            had_burst: false,
            last_output_at: Instant::now(),
            notified_idle: false,
        }));

        #[cfg(windows)]
        let inner = win_pty::WinPtyInner::spawn(
            id,
            &shell_cmd,
            cols,
            rows,
            self.tx.clone(),
            ring.clone(),
            activity.clone(),
        )?;

        let info = PtySessionInfo {
            id,
            title: label,
            shell: shell_cmd,
            cols,
            rows,
        };
        self.sessions.lock().unwrap().insert(
            id,
            PtyHandle {
                info: info.clone(),
                ring,
                activity,
                #[cfg(windows)]
                inner,
            },
        );
        Ok(info)
    }

    pub fn write_input(&self, id: u32, bytes: &[u8]) -> Result<(), String> {
        let guard = self.sessions.lock().unwrap();
        let handle = guard.get(&id).ok_or_else(|| format!("PTY {id} 不存在"))?;
        #[cfg(windows)]
        {
            handle.inner.write_bytes(bytes)?;
            let mut act = handle.activity.lock().unwrap();
            act.notified_idle = false;
            act.last_output_at = Instant::now();
        }
        #[cfg(not(windows))]
        let _ = bytes;
        Ok(())
    }

    pub fn resize(&self, id: u32, cols: u16, rows: u16) -> Result<(), String> {
        let mut guard = self.sessions.lock().unwrap();
        let handle = guard.get_mut(&id).ok_or_else(|| format!("PTY {id} 不存在"))?;
        let cols = cols.max(20);
        let rows = rows.max(6);
        #[cfg(windows)]
        handle.inner.resize(cols, rows)?;
        handle.info.cols = cols;
        handle.info.rows = rows;
        Ok(())
    }

    pub fn close(&self, id: u32) -> bool {
        self.sessions.lock().unwrap().remove(&id).is_some()
    }

    /// 检查是否有活跃输出后进入静默的终端会话，用于触发 Bark/ntfy 提醒
    pub fn drain_idle_notifications(&self, idle_threshold: Duration) -> Vec<PtySessionInfo> {
        let mut triggered = Vec::new();
        let guard = self.sessions.lock().unwrap();
        let now = Instant::now();
        for handle in guard.values() {
            let mut act = handle.activity.lock().unwrap();
            if act.had_burst
                && !act.notified_idle
                && now.duration_since(act.last_output_at) >= idle_threshold
            {
                act.had_burst = false;
                act.notified_idle = true;
                triggered.push(handle.info.clone());
            }
        }
        triggered
    }
}

#[cfg(windows)]
mod win_pty {
    use super::*;
    use std::ffi::OsStr;
    use std::mem::size_of;
    use std::os::windows::ffi::OsStrExt;
    use std::ptr::null_mut;
    use std::thread;
    use windows::core::PWSTR;
    use windows::Win32::Foundation::{CloseHandle, HANDLE};
    use windows::Win32::Security::SECURITY_ATTRIBUTES;
    use windows::Win32::Storage::FileSystem::{ReadFile, WriteFile};
    use windows::Win32::System::Console::{
        ClosePseudoConsole, CreatePseudoConsole, ResizePseudoConsole, COORD, HPCON,
    };
    use windows::Win32::System::Pipes::CreatePipe;
    use windows::Win32::System::Threading::{
        CreateProcessW, DeleteProcThreadAttributeList, InitializeProcThreadAttributeList,
        TerminateProcess, UpdateProcThreadAttribute, EXTENDED_STARTUPINFO_PRESENT,
        LPPROC_THREAD_ATTRIBUTE_LIST, PROCESS_INFORMATION, PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE,
        STARTUPINFOEXW,
    };

    #[derive(Clone, Copy)]
    struct SendHandle(HANDLE);
    unsafe impl Send for SendHandle {}

    pub struct WinPtyInner {
        hpc: HPCON,
        input_write: HANDLE,
        process: HANDLE,
        thread: HANDLE,
    }

    // Win32 handles protected by Mutex inside PtyManager
    unsafe impl Send for WinPtyInner {}
    unsafe impl Sync for WinPtyInner {}

    impl WinPtyInner {
        pub fn spawn(
            id: u32,
            shell_cmd: &str,
            cols: u16,
            rows: u16,
            tx: broadcast::Sender<PtyOutputChunk>,
            ring: Arc<Mutex<PtyRingBuffer>>,
            activity: Arc<Mutex<PtyActivityState>>,
        ) -> Result<Self, String> {
            unsafe {
                let sa = SECURITY_ATTRIBUTES {
                    nLength: size_of::<SECURITY_ATTRIBUTES>() as u32,
                    bInheritHandle: false.into(),
                    lpSecurityDescriptor: null_mut(),
                };
                let mut input_read = HANDLE::default();
                let mut input_write = HANDLE::default();
                CreatePipe(&mut input_read, &mut input_write, Some(&sa), 0)
                    .map_err(|e| format!("CreatePipe(in) 失败: {e}"))?;

                let mut output_read = HANDLE::default();
                let mut output_write = HANDLE::default();
                CreatePipe(&mut output_read, &mut output_write, Some(&sa), 0)
                    .map_err(|e| {
                        let _ = CloseHandle(input_read);
                        let _ = CloseHandle(input_write);
                        format!("CreatePipe(out) 失败: {e}")
                    })?;

                let size = COORD {
                    X: cols as i16,
                    Y: rows as i16,
                };
                let hpc = CreatePseudoConsole(size, input_read, output_write, 0).map_err(|e| {
                    let _ = CloseHandle(input_read);
                    let _ = CloseHandle(input_write);
                    let _ = CloseHandle(output_read);
                    let _ = CloseHandle(output_write);
                    format!("CreatePseudoConsole 失败: {e}")
                })?;

                // 子进程端句柄已交给 ConPTY
                let _ = CloseHandle(input_read);
                let _ = CloseHandle(output_write);

                let mut attr_size = 0usize;
                let _ = InitializeProcThreadAttributeList(
                    LPPROC_THREAD_ATTRIBUTE_LIST(null_mut()),
                    1,
                    0,
                    &mut attr_size,
                );
                let mut attr_buf = vec![0u8; attr_size];
                let attr_list = LPPROC_THREAD_ATTRIBUTE_LIST(attr_buf.as_mut_ptr() as *mut _);
                InitializeProcThreadAttributeList(attr_list, 1, 0, &mut attr_size)
                    .map_err(|e| format!("InitializeProcThreadAttributeList 失败: {e}"))?;

                UpdateProcThreadAttribute(
                    attr_list,
                    0,
                    PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE as usize,
                    Some(hpc.0 as *const _),
                    size_of::<HPCON>(),
                    None,
                    None,
                )
                .map_err(|e| {
                    DeleteProcThreadAttributeList(attr_list);
                    format!("UpdateProcThreadAttribute 失败: {e}")
                })?;

                let mut si = STARTUPINFOEXW::default();
                si.StartupInfo.cb = size_of::<STARTUPINFOEXW>() as u32;
                si.lpAttributeList = attr_list;

                let mut cmd_wide: Vec<u16> = OsStr::new(shell_cmd)
                    .encode_wide()
                    .chain(std::iter::once(0))
                    .collect();

                let mut pi = PROCESS_INFORMATION::default();
                let res = CreateProcessW(
                    None,
                    PWSTR(cmd_wide.as_mut_ptr()),
                    None,
                    None,
                    false,
                    EXTENDED_STARTUPINFO_PRESENT,
                    None,
                    None,
                    &si.StartupInfo,
                    &mut pi,
                );
                DeleteProcThreadAttributeList(attr_list);

                if let Err(e) = res {
                    ClosePseudoConsole(hpc);
                    let _ = CloseHandle(input_write);
                    let _ = CloseHandle(output_read);
                    return Err(format!("CreateProcessW({shell_cmd}) 失败: {e}"));
                }

                let read_handle = SendHandle(output_read);
                thread::spawn(move || {
                    let rh = read_handle;
                    let h = rh.0;
                    let mut buf = [0u8; 4096];
                    loop {
                        let mut read_bytes = 0u32;
                        let ok = ReadFile(h, Some(&mut buf), Some(&mut read_bytes), None).is_ok();
                        if !ok || read_bytes == 0 {
                            break;
                        }
                        let chunk = buf[..read_bytes as usize].to_vec();
                        {
                            let mut r = ring.lock().unwrap();
                            r.push(&chunk);
                        }
                        {
                            let mut act = activity.lock().unwrap();
                            if chunk.len() > 24 {
                                act.had_burst = true;
                                act.notified_idle = false;
                            }
                            act.last_output_at = Instant::now();
                        }
                        let _ = tx.send(PtyOutputChunk {
                            session_id: id,
                            bytes: chunk,
                        });
                    }
                    let _ = CloseHandle(h);
                });

                Ok(Self {
                    hpc,
                    input_write,
                    process: pi.hProcess,
                    thread: pi.hThread,
                })
            }
        }

        pub fn write_bytes(&self, bytes: &[u8]) -> Result<(), String> {
            unsafe {
                let mut written = 0u32;
                WriteFile(self.input_write, Some(bytes), Some(&mut written), None)
                    .map_err(|e| format!("WriteFile(PTY) 失败: {e}"))
            }
        }

        pub fn resize(&self, cols: u16, rows: u16) -> Result<(), String> {
            unsafe {
                ResizePseudoConsole(
                    self.hpc,
                    COORD {
                        X: cols as i16,
                        Y: rows as i16,
                    },
                )
                .map_err(|e| format!("ResizePseudoConsole 失败: {e}"))
            }
        }
    }

    impl Drop for WinPtyInner {
        fn drop(&mut self) {
            unsafe {
                let _ = TerminateProcess(self.process, 0);
                ClosePseudoConsole(self.hpc);
                let _ = CloseHandle(self.input_write);
                let _ = CloseHandle(self.process);
                let _ = CloseHandle(self.thread);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ring_buffer_truncates_oldest() {
        let mut rb = PtyRingBuffer::new();
        let big = vec![b'a'; RING_BUFFER_LIMIT + 100];
        rb.push(&big);
        let snap = rb.snapshot();
        assert_eq!(snap.len(), RING_BUFFER_LIMIT);
        assert!(snap.iter().all(|&b| b == b'a'));

        rb.push(b"END");
        let snap2 = rb.snapshot();
        assert_eq!(snap2.len(), RING_BUFFER_LIMIT);
        assert!(snap2.ends_with(b"END"));
    }
}
