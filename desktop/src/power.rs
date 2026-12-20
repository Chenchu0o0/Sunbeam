use std::sync::atomic::{AtomicBool, Ordering};

/// Windows 防自动息屏控制器（SetThreadExecutionState）
pub struct KeepAwakeGuard {
    enabled: AtomicBool,
}

impl KeepAwakeGuard {
    pub fn new(initial: bool) -> Self {
        let guard = Self {
            enabled: AtomicBool::new(false),
        };
        guard.set_enabled(initial);
        guard
    }

    pub fn is_enabled(&self) -> bool {
        self.enabled.load(Ordering::Relaxed)
    }

    pub fn set_enabled(&self, enabled: bool) {
        self.enabled.store(enabled, Ordering::Relaxed);
        apply_execution_state(enabled);
    }
}

impl Drop for KeepAwakeGuard {
    fn drop(&mut self) {
        apply_execution_state(false);
    }
}

#[cfg(windows)]
fn apply_execution_state(keep_awake: bool) {
    use windows::Win32::System::Power::{
        SetThreadExecutionState, ES_CONTINUOUS, ES_DISPLAY_REQUIRED, ES_SYSTEM_REQUIRED,
    };
    unsafe {
        if keep_awake {
            let _ = SetThreadExecutionState(
                ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED,
            );
        } else {
            let _ = SetThreadExecutionState(ES_CONTINUOUS);
        }
    }
}

#[cfg(not(windows))]
fn apply_execution_state(_keep_awake: bool) {}
