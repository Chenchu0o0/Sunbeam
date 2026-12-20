use std::sync::atomic::{AtomicBool, Ordering};

/// 远程隐私幕布控制器（记录隐私遮罩状态，支持移动端切换）
pub struct CurtainState {
    enabled: AtomicBool,
}

impl Default for CurtainState {
    fn default() -> Self {
        Self::new()
    }
}

impl CurtainState {
    pub fn new() -> Self {
        Self {
            enabled: AtomicBool::new(false),
        }
    }

    #[allow(dead_code)]
    pub fn is_enabled(&self) -> bool {
        self.enabled.load(Ordering::Relaxed)
    }

    pub fn set_enabled(&self, enabled: bool) {
        self.enabled.store(enabled, Ordering::Relaxed);
    }
}
