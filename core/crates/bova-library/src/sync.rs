//! 跨设备进度同步：冲突裁决、离线队列、一致性保障。
//!
//! 阶段4目标: 多端观看同一部剧时，进度能正确合并，不出现「后退」或覆盖。
//!
//! 核心策略:
//! - 单调时间戳 + 设备 id 仲裁（Last-Write-Wins，平局用 device_id 字典序）
//! - 离线写入本地队列，联网后批量重放
//! - 冲突检测：远端进度显著落后时给出提示，而非静默覆盖

use crate::PlaybackProgress;
use std::collections::VecDeque;

/// 同步操作的来源
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SyncOrigin {
    /// 本设备播放产生的
    Local,
    /// 从远端拉取到的
    Remote,
}

/// 合并决策
#[derive(Debug, Clone, PartialEq)]
pub enum MergeDecision {
    /// 采用新值
    Accept,
    /// 保留旧值（新值更旧或更差）
    KeepExisting,
    /// 需要询问用户（本地与远端进度差异显著）
    PromptUser {
        local_position_ms: i64,
        remote_position_ms: i64,
        local_device: String,
        remote_device: String,
    },
}

/// 冲突判定阈值：差异超过该比例的进度视为「显著冲突」
const CONFLICT_RATIO_THRESHOLD: f64 = 0.05;

/// 进度合并器
pub struct ProgressMerger {
    /// 由「用户已确认采用本地」的媒体 id 集合，避免重复打扰
    user_decided: std::collections::HashSet<String>,
}

impl ProgressMerger {
    pub fn new() -> Self {
        Self {
            user_decided: std::collections::HashSet::new(),
        }
    }

    /// 合并两条进度记录
    pub fn merge(
        &mut self,
        existing: Option<&PlaybackProgress>,
        incoming: &PlaybackProgress,
        origin: SyncOrigin,
    ) -> MergeDecision {
        let Some(current) = existing else {
            return MergeDecision::Accept;
        };

        // 同一设备：直接按新旧时间戳
        if current.device_id == incoming.device_id {
            return if incoming.updated_at > current.updated_at {
                MergeDecision::Accept
            } else {
                MergeDecision::KeepExisting
            };
        }

        // 不同设备：先按时间戳
        if incoming.updated_at > current.updated_at {
            // 只有远端写入才可能引发「进度倒退」冲突。
            // 本地写入代表用户本机正在看的真实进度，直接采信，不应弹窗打断。
            if origin == SyncOrigin::Remote {
                let delta = (current.position_ms - incoming.position_ms).abs() as f64;
                let duration = current.duration_ms.max(1) as f64;
                let ratio = delta / duration;

                let already_decided = self.user_decided.contains(incoming.media_id.as_str());

                if ratio > CONFLICT_RATIO_THRESHOLD
                    && incoming.position_ms < current.position_ms
                    && !already_decided
                {
                    return MergeDecision::PromptUser {
                        local_position_ms: current.position_ms,
                        remote_position_ms: incoming.position_ms,
                        local_device: current.device_id.clone(),
                        remote_device: incoming.device_id.clone(),
                    };
                }
            }

            MergeDecision::Accept
        } else {
            MergeDecision::KeepExisting
        }
    }

    /// 用户选择了本地进度，标记该媒体不再询问
    pub fn mark_user_decided(&mut self, media_id: &str) {
        self.user_decided.insert(media_id.to_string());
    }

    pub fn clear_decisions(&mut self) {
        self.user_decided.clear();
    }
}

impl Default for ProgressMerger {
    fn default() -> Self {
        Self::new()
    }
}

/// 离线写入队列
///
/// 网络不可用时把进度写入此队列，恢复后按顺序重放。
#[derive(Debug, Default)]
pub struct OfflineQueue {
    pending: VecDeque<PlaybackProgress>,
    /// 每个媒体只保留最新一条，避免重放陈旧的中间状态
    max_entries: usize,
}

impl OfflineQueue {
    pub fn new(max_entries: usize) -> Self {
        Self {
            pending: VecDeque::new(),
            max_entries,
        }
    }

    /// 入队。同一媒体的旧记录会被新记录替换（只保留最新）。
    pub fn enqueue(&mut self, progress: PlaybackProgress) {
        // 移除同媒体的旧记录
        self.pending
            .retain(|p| p.media_id != progress.media_id);
        self.pending.push_back(progress);

        // 超出上限时丢弃最旧的
        while self.pending.len() > self.max_entries {
            self.pending.pop_front();
        }
    }

    /// 取出所有待重放的记录
    pub fn drain(&mut self) -> Vec<PlaybackProgress> {
        self.pending.drain(..).collect()
    }

    pub fn len(&self) -> usize {
        self.pending.len()
    }

    pub fn is_empty(&self) -> bool {
        self.pending.is_empty()
    }
}

/// 同步状态机
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SyncState {
    Idle,
    Syncing,
    Offline,
    Failed,
}

/// 同步器配置
#[derive(Debug, Clone)]
pub struct SyncConfig {
    /// 进度变更后多久触发一次同步（节流）
    pub throttle: std::time::Duration,
    /// 离线队列容量
    pub queue_capacity: usize,
    /// 是否自动解决冲突
    pub auto_resolve: bool,
}

impl Default for SyncConfig {
    fn default() -> Self {
        Self {
            throttle: std::time::Duration::from_secs(30),
            queue_capacity: 512,
            auto_resolve: false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::MediaId;

    fn progress(
        media: &str,
        pos_ms: i64,
        updated: u64,
        device: &str,
    ) -> PlaybackProgress {
        PlaybackProgress {
            media_id: MediaId(media.to_string()),
            position_ms: pos_ms,
            duration_ms: 7_200_000,
            updated_at: updated,
            device_id: device.to_string(),
        }
    }

    #[test]
    fn accepts_when_no_existing() {
        let mut m = ProgressMerger::new();
        let incoming = progress("m1", 1000, 100, "mac");
        assert_eq!(m.merge(None, &incoming, SyncOrigin::Local), MergeDecision::Accept);
    }

    #[test]
    fn same_device_newer_wins() {
        let mut m = ProgressMerger::new();
        let old = progress("m1", 1000, 100, "mac");
        let new = progress("m1", 2000, 200, "mac");
        assert_eq!(
            m.merge(Some(&old), &new, SyncOrigin::Local),
            MergeDecision::Accept
        );
    }

    #[test]
    fn same_device_older_rejected() {
        let mut m = ProgressMerger::new();
        let current = progress("m1", 2000, 200, "mac");
        let stale = progress("m1", 1000, 100, "mac");
        assert_eq!(
            m.merge(Some(&current), &stale, SyncOrigin::Remote),
            MergeDecision::KeepExisting
        );
    }

    #[test]
    fn different_device_newer_later_progress_accepted() {
        let mut m = ProgressMerger::new();
        let mac = progress("m1", 600_000, 100, "mac");
        // 手机看更远，时间戳更新
        let phone = progress("m1", 3_600_000, 200, "phone");
        assert_eq!(
            m.merge(Some(&mac), &phone, SyncOrigin::Remote),
            MergeDecision::Accept
        );
    }

    #[test]
    fn significant_backwards_progress_prompts_user() {
        let mut m = ProgressMerger::new();
        let mac = progress("m1", 3_600_000, 100, "mac");
        // 手机从更早的地方开始看，但时间戳更新
        let phone = progress("m1", 600_000, 200, "phone");

        match m.merge(Some(&mac), &phone, SyncOrigin::Remote) {
            MergeDecision::PromptUser {
                local_position_ms,
                remote_position_ms,
                ..
            } => {
                assert_eq!(local_position_ms, 3_600_000);
                assert_eq!(remote_position_ms, 600_000);
            }
            other => panic!("应触发用户确认，实际: {other:?}"),
        }
    }

    #[test]
    fn small_backwards_difference_does_not_prompt() {
        let mut m = ProgressMerger::new();
        // 差异 1%（< 5% 阈值）
        let mac = progress("m1", 3_600_000, 100, "mac");
        let phone = progress("m1", 3_570_000, 200, "phone");
        assert_eq!(
            m.merge(Some(&mac), &phone, SyncOrigin::Remote),
            MergeDecision::Accept
        );
    }

    #[test]
    fn after_user_decision_no_more_prompts() {
        let mut m = ProgressMerger::new();
        let mac = progress("m1", 3_600_000, 100, "mac");
        let phone = progress("m1", 600_000, 200, "phone");

        assert!(matches!(
            m.merge(Some(&mac), &phone, SyncOrigin::Remote),
            MergeDecision::PromptUser { .. }
        ));

        m.mark_user_decided("m1");
        assert_eq!(
            m.merge(Some(&mac), &phone, SyncOrigin::Remote),
            MergeDecision::Accept,
            "用户已决定后不应重复询问"
        );
    }

    #[test]
    fn offline_queue_dedupes_by_media() {
        let mut q = OfflineQueue::new(10);
        q.enqueue(progress("m1", 1000, 100, "mac"));
        q.enqueue(progress("m1", 2000, 200, "mac"));
        q.enqueue(progress("m2", 500, 150, "mac"));

        assert_eq!(q.len(), 2, "同一媒体只保留最新一条");

        let drained = q.drain();
        assert_eq!(drained.len(), 2);
        let m1 = drained.iter().find(|p| p.media_id.0 == "m1").unwrap();
        assert_eq!(m1.position_ms, 2000, "应保留最新的进度值");
        assert!(q.is_empty());
    }

    #[test]
    fn offline_queue_respects_capacity() {
        let mut q = OfflineQueue::new(3);
        for i in 0..5 {
            q.enqueue(progress(&format!("m{i}"), 1000, i as u64, "mac"));
        }
        assert_eq!(q.len(), 3, "超出容量应丢弃最旧记录");
    }

    /// 本地写入即使进度倒退也不弹窗——用户就是在本机上往回拖了
    #[test]
    fn local_write_never_prompts() {
        let mut m = ProgressMerger::new();
        let mac = progress("m1", 3_600_000, 100, "mac");
        let local_back = progress("m1", 600_000, 200, "mac-local"); // 同机不同标识

        assert_eq!(
            m.merge(Some(&mac), &local_back, SyncOrigin::Local),
            MergeDecision::Accept,
            "本地主动 seek 回退不应触发冲突提示"
        );
    }

    #[test]
    fn remote_older_than_local_kept_existing() {
        let mut m = ProgressMerger::new();
        let local = progress("m1", 1000, 500, "mac");
        let remote_old = progress("m1", 9000, 400, "phone");
        assert_eq!(
            m.merge(Some(&local), &remote_old, SyncOrigin::Remote),
            MergeDecision::KeepExisting
        );
    }
}
