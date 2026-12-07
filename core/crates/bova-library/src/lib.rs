//! 媒体库核心数据模型与索引。
//!
//! 阶段2目标: 把「每次打开应用都重新扫描」变成「一次索引，长期复用」。
//!
//! 设计要点:
//! - `MediaId` 由内容路径 + 大小 + mtime 派生，稳定且可跨设备对齐
//! - `LibraryIndex` 是纯内存索引，可序列化落盘（JSON 或后续换 SQLite）
//! - 索引与扫描解耦: 扫描器产出 `MediaItem`，索引负责合并与失效判定

pub mod capability;
pub mod lib_index;
pub mod metrics;
pub mod name_parser;
pub mod scraper;
pub mod source;
pub mod sync;

use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::time::SystemTime;

/// 媒体内容的稳定标识。
///
/// 由规范化路径 + 文件大小 + 修改时间派生，保证：
/// - 同一文件移动目录后仍可识别（路径部分归一化）
/// - 文件被替换（大小/mtime 变化）时自动失效
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct MediaId(pub String);

impl MediaId {
    /// 从文件元信息构造
    pub fn from_path(path: &Path, size: u64, mtime: Option<SystemTime>) -> Self {
        let norm_path = normalize_path(path);
        let mtime_secs = mtime
            .and_then(|t| t.duration_since(SystemTime::UNIX_EPOCH).ok())
            .map(|d| d.as_secs())
            .unwrap_or(0);

        // FNV-1a 64bit：无依赖、稳定、够用
        let mut hash: u64 = 0xcbf29ce484222325;
        for byte in norm_path.as_bytes() {
            hash ^= *byte as u64;
            hash = hash.wrapping_mul(0x100000001b3);
        }
        for byte in size.to_le_bytes().iter().chain(mtime_secs.to_le_bytes().iter()) {
            hash ^= *byte as u64;
            hash = hash.wrapping_mul(0x100000001b3);
        }
        Self(format!("m{:016x}", hash))
    }

    /// 由完整的来源条目 URI 派生。
    ///
    /// 索引必须用这个入口：`protocol://host[:port]/path` 一起参与哈希，
    /// 这样不同 NAS 上的同名文件、以及本地与远程的同一路径不会互相覆盖。
    pub fn from_uri(uri: &str, size: u64, modified_secs: Option<u64>) -> Self {
        let norm = normalize_uri(uri);
        let mtime_secs = modified_secs.unwrap_or(0);
        let mut hash: u64 = 0xcbf29ce484222325;
        for byte in norm.as_bytes() {
            hash ^= *byte as u64;
            hash = hash.wrapping_mul(0x100000001b3);
        }
        for byte in size.to_le_bytes().iter().chain(mtime_secs.to_le_bytes().iter()) {
            hash ^= *byte as u64;
            hash = hash.wrapping_mul(0x100000001b3);
        }
        Self(format!("m{:016x}", hash))
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

/// 路径归一化：统一分隔符、去掉冗余的 `.` 与重复斜杠，保留前导 `/`
fn normalize_path(path: &Path) -> String {
    let s = path.to_string_lossy();
    let absolute = s.starts_with('/');
    let normalized = normalize_segments(&s);
    if absolute && !normalized.is_empty() {
        format!("/{normalized}")
    } else {
        normalized
    }
}

/// URI 归一化：`scheme://host/path` 只规范路径部分，scheme 与主机原样保留。
fn normalize_uri(uri: &str) -> String {
    match uri.split_once("://") {
        Some((scheme, rest)) => {
            let (authority, path) = match rest.find('/') {
                Some(index) => (&rest[..index], &rest[index..]),
                None => (rest, ""),
            };
            let normalized = normalize_segments(path);
            if normalized.is_empty() {
                format!("{}://{authority}/", scheme.to_ascii_lowercase())
            } else {
                format!("{}://{authority}/{normalized}", scheme.to_ascii_lowercase())
            }
        }
        None => normalize_path(Path::new(uri)),
    }
}

/// 去掉空段与 `.`、按 `/` 处理 `..`，不处理前导斜杠。
fn normalize_segments(input: &str) -> String {
    let s = input.replace('\\', "/");
    let mut parts: Vec<&str> = Vec::new();
    for seg in s.split('/') {
        match seg {
            "" | "." => {}
            ".." => {
                parts.pop();
            }
            other => parts.push(other),
        }
    }
    parts.join("/")
}

/// 媒体类型
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum MediaKind {
    Movie,
    Episode,
    Unknown,
}

/// 刮削状态机
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum ScrapeState {
    /// 尚未刮削
    Pending,
    /// 正在刮削
    InFlight,
    /// 刮削成功，已缓存元数据
    Matched,
    /// 刮削失败（网络/未匹配），可重试
    Failed,
    /// 明确无匹配，不再重试
    NotFound,
}

/// 从文件名解析出的候选信息（刮削输入）
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct ParsedName {
    pub title: String,
    pub year: Option<u16>,
    pub season: Option<u16>,
    pub episode: Option<u16>,
}

/// 媒体条目
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MediaItem {
    pub id: MediaId,
    pub path: PathBuf,
    pub kind: MediaKind,
    pub parsed: ParsedName,
    pub size_bytes: u64,
    pub duration_ms: Option<i64>,
    pub scrape: ScrapeState,
    /// 已缓存的元数据（poster 路径、简介等），由刮削器写入
    pub metadata: Option<MediaMetadata>,
    pub added_at: u64,
}

/// 刮削得到的元数据
///
/// 所有字段都有默认值：Dart 写回的 `existing` 往往只带少数几个字段，
/// 缺字段不能导致整次扫描失败。
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct MediaMetadata {
    /// Dart 侧写回的是 camelCase，两种命名都要接受。
    #[serde(alias = "tmdbId")]
    pub tmdb_id: Option<u64>,
    #[serde(alias = "imdbId")]
    pub imdb_id: Option<String>,
    #[serde(alias = "displayTitle")]
    pub display_title: Option<String>,
    pub overview: Option<String>,
    #[serde(alias = "posterUrl")]
    pub poster_url: Option<String>,
    #[serde(alias = "backdropUrl")]
    pub backdrop_url: Option<String>,
    pub rating: Option<f32>,
    pub genres: Vec<String>,
    #[serde(alias = "releaseDate")]
    pub release_date: Option<String>,
    /// 本地缓存的封面图路径（避免重复下载）
    #[serde(alias = "localPoster")]
    pub local_poster: Option<PathBuf>,
}

impl MediaMetadata {
    /// 是否具备足以展示的最小信息集
    pub fn is_usable(&self) -> bool {
        self.display_title.is_some() && (self.poster_url.is_some() || self.local_poster.is_some())
    }
}

/// 播放进度记录
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PlaybackProgress {
    pub media_id: MediaId,
    pub position_ms: i64,
    pub duration_ms: i64,
    /// 更新时间戳（Unix 秒），用于跨设备冲突裁决
    pub updated_at: u64,
    /// 设备标识，便于冲突时给出提示
    pub device_id: String,
}

impl PlaybackProgress {
    /// 完成度 0.0 ~ 1.0
    pub fn ratio(&self) -> f64 {
        if self.duration_ms <= 0 {
            return 0.0;
        }
        (self.position_ms as f64 / self.duration_ms as f64).clamp(0.0, 1.0)
    }

    /// 是否已基本看完（>=95%），用于清理续播点
    pub fn is_finished(&self) -> bool {
        self.ratio() >= 0.95
    }

    /// 是否值得记录（太早的进度不记，避免误触即留痕）
    pub fn is_worth_saving(&self, min_seconds: i64) -> bool {
        self.position_ms >= min_seconds * 1000 && !self.is_finished()
    }
}

/// 内存索引
#[derive(Debug, Default, Serialize, Deserialize)]
pub struct LibraryIndex {
    items: HashMap<MediaId, MediaItem>,
    /// 路径 -> id 反查，加速扫描时的增量比对
    by_path: HashMap<String, MediaId>,
    progress: HashMap<MediaId, PlaybackProgress>,
}

impl LibraryIndex {
    pub fn new() -> Self {
        Self::default()
    }

    /// 插入或更新条目。若已有同路径但 id 变化的旧条目（文件被替换），自动移除。
    pub fn upsert(&mut self, item: MediaItem) {
        let path_key = normalize_path(&item.path);
        if let Some(old_id) = self.by_path.get(&path_key) {
            if old_id != &item.id {
                self.items.remove(old_id);
                self.progress.remove(old_id);
            }
        }
        self.by_path.insert(path_key, item.id.clone());
        self.items.insert(item.id.clone(), item);
    }

    pub fn get(&self, id: &MediaId) -> Option<&MediaItem> {
        self.items.get(id)
    }

    pub fn len(&self) -> usize {
        self.items.len()
    }

    pub fn is_empty(&self) -> bool {
        self.items.is_empty()
    }

    /// 取出所有待刮削条目
    pub fn pending_scrape(&self) -> Vec<&MediaItem> {
        self.items
            .values()
            .filter(|i| i.scrape == ScrapeState::Pending)
            .collect()
    }

    /// 按类型筛选
    pub fn by_kind(&self, kind: MediaKind) -> Vec<&MediaItem> {
        self.items.values().filter(|i| i.kind == kind).collect()
    }

    /// 设置刮削结果
    pub fn set_scrape_result(
        &mut self,
        id: &MediaId,
        state: ScrapeState,
        metadata: Option<MediaMetadata>,
    ) -> bool {
        match self.items.get_mut(id) {
            Some(item) => {
                item.scrape = state;
                if metadata.is_some() {
                    item.metadata = metadata;
                }
                true
            }
            None => false,
        }
    }

    /// 记录播放进度。若新进度更旧（来自延迟同步），不覆盖。
    pub fn record_progress(&mut self, progress: PlaybackProgress) -> ProgressOutcome {
        match self.progress.get(&progress.media_id) {
            Some(existing) if existing.updated_at >= progress.updated_at => {
                ProgressOutcome::RejectedStale {
                    existing_position: existing.position_ms,
                }
            }
            _ => {
                self.progress
                    .insert(progress.media_id.clone(), progress.clone());
                ProgressOutcome::Accepted
            }
        }
    }

    pub fn progress_for(&self, id: &MediaId) -> Option<&PlaybackProgress> {
        self.progress.get(id)
    }

    /// 清除已看完内容的进度记录
    pub fn prune_finished(&mut self) -> usize {
        let before = self.progress.len();
        self.progress.retain(|_, p| !p.is_finished());
        before - self.progress.len()
    }

    /// 序列化为 JSON（供上层落盘）
    pub fn to_json(&self) -> anyhow::Result<String> {
        Ok(serde_json::to_string(self)?)
    }

    pub fn from_json(s: &str) -> anyhow::Result<Self> {
        Ok(serde_json::from_str(s)?)
    }
}

/// 进度写入结果
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProgressOutcome {
    Accepted,
    RejectedStale { existing_position: i64 },
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dummy_item(path: &str, size: u64) -> MediaItem {
        let p = PathBuf::from(path);
        MediaItem {
            id: MediaId::from_path(&p, size, None),
            path: p,
            kind: MediaKind::Movie,
            parsed: ParsedName {
                title: "Test".into(),
                ..Default::default()
            },
            size_bytes: size,
            duration_ms: Some(7_200_000),
            scrape: ScrapeState::Pending,
            metadata: None,
            added_at: 0,
        }
    }

    #[test]
    fn media_id_is_stable_for_same_inputs() {
        let a = MediaId::from_path(Path::new("/movies/a.mkv"), 100, None);
        let b = MediaId::from_path(Path::new("/movies/a.mkv"), 100, None);
        assert_eq!(a, b);
    }

    #[test]
    fn media_id_changes_when_size_changes() {
        let a = MediaId::from_path(Path::new("/movies/a.mkv"), 100, None);
        let b = MediaId::from_path(Path::new("/movies/a.mkv"), 200, None);
        assert_ne!(a, b, "文件被替换时 id 必须变化以触发重新处理");
    }

    #[test]
    fn path_normalization_handles_dot_segments() {
        let a = MediaId::from_path(Path::new("/movies/./sub/../a.mkv"), 1, None);
        let b = MediaId::from_path(Path::new("/movies/a.mkv"), 1, None);
        assert_eq!(a, b);
    }

    #[test]
    fn upsert_replaces_item_when_file_changed() {
        let mut idx = LibraryIndex::new();
        let old = dummy_item("/movies/x.mkv", 100);
        let old_id = old.id.clone();
        idx.upsert(old);

        let new = dummy_item("/movies/x.mkv", 200); // 同路径，不同大小
        idx.upsert(new);

        assert_eq!(idx.len(), 1, "同路径的旧条目应被清理");
        assert!(idx.get(&old_id).is_none());
    }

    #[test]
    fn pending_scrape_filters_correctly() {
        let mut idx = LibraryIndex::new();
        let mut a = dummy_item("/a.mkv", 1);
        a.scrape = ScrapeState::Matched;
        let b = dummy_item("/b.mkv", 1);
        idx.upsert(a);
        idx.upsert(b);

        let pending = idx.pending_scrape();
        assert_eq!(pending.len(), 1);
        assert_eq!(pending[0].path, PathBuf::from("/b.mkv"));
    }

    #[test]
    fn progress_rejects_stale_update() {
        let mut idx = LibraryIndex::new();
        let item = dummy_item("/a.mkv", 1);
        let id = item.id.clone();
        idx.upsert(item);

        let newer = PlaybackProgress {
            media_id: id.clone(),
            position_ms: 600_000,
            duration_ms: 7_200_000,
            updated_at: 2000,
            device_id: "mac".into(),
        };
        assert_eq!(idx.record_progress(newer), ProgressOutcome::Accepted);

        let older = PlaybackProgress {
            media_id: id.clone(),
            position_ms: 100_000,
            duration_ms: 7_200_000,
            updated_at: 1000, // 更旧
            device_id: "phone".into(),
        };
        match idx.record_progress(older) {
            ProgressOutcome::RejectedStale { existing_position } => {
                assert_eq!(existing_position, 600_000);
            }
            other => panic!("应拒绝过期进度，实际: {other:?}"),
        }
    }

    #[test]
    fn finished_progress_is_pruned() {
        let mut idx = LibraryIndex::new();
        let item = dummy_item("/a.mkv", 1);
        let id = item.id.clone();
        idx.upsert(item);

        idx.record_progress(PlaybackProgress {
            media_id: id,
            position_ms: 7_000_000, // 97%
            duration_ms: 7_200_000,
            updated_at: 1,
            device_id: "mac".into(),
        });

        assert_eq!(idx.prune_finished(), 1);
    }

    #[test]
    fn index_roundtrips_through_json() {
        let mut idx = LibraryIndex::new();
        idx.upsert(dummy_item("/a.mkv", 1));
        idx.upsert(dummy_item("/b.mkv", 2));

        let json = idx.to_json().unwrap();
        let restored = LibraryIndex::from_json(&json).unwrap();
        assert_eq!(restored.len(), 2);
    }

    #[test]
    fn worth_saving_thresholds() {
        let early = PlaybackProgress {
            media_id: MediaId("x".into()),
            position_ms: 3_000,
            duration_ms: 7_200_000,
            updated_at: 0,
            device_id: "d".into(),
        };
        assert!(!early.is_worth_saving(5));

        let midway = PlaybackProgress {
            position_ms: 600_000,
            ..early.clone()
        };
        assert!(midway.is_worth_saving(5));
    }
}
