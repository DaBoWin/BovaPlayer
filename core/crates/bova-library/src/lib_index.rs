//! 索引扫描：把「某个媒体源的文件列表」合并进 `LibraryIndex`。
//!
//! 阶段2/3 的接线点。此前索引只有类型定义、没有从来源到条目的实现，
//! Flutter 侧只好用一份 Dart 复制品自己算 id；两边的路径与编码处理
//! 一旦分叉，同一条目就会在两边得到不同的 `MediaId`。
//!
//! 这里把「来源 → 条目 → id」全部放在 Rust 内，Dart 只负责列出目录并渲染结果：
//! - `MediaId` 由完整来源 URI（协议 + 主机 + 端口 + 路径）派生，不同 NAS 的同名文件不会合并
//! - 路径按 UTF-8 字节计算，中文/日文等文件名的结果与 Dart 的 `codeUnits` 版本不同
//! - 目录、字幕、音频等非视频条目直接跳过，不占索引
//! - 已存在且 id 未变的条目保留刮削状态与元数据；文件被替换时生成新 id

use crate::name_parser::parse_filename;
use crate::source::SourceUri;
use crate::{LibraryIndex, MediaId, MediaItem, MediaKind, MediaMetadata, ScrapeState};
use serde::{Deserialize, Serialize};
use std::path::PathBuf;

/// 一个媒体源。`root` 是本地路径或 `scheme://host[:port]/path`。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SourceDescriptor {
    pub kind: String,
    pub id: String,
    pub root: String,
}

/// 来源返回的一个文件条目。`path` 是相对源根的路径。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScanEntry {
    pub path: String,
    #[serde(default)]
    pub size: u64,
    /// Unix 秒；远程源可能为 0
    #[serde(default)]
    pub modified: u64,
}

/// 上一轮已入库的条目，用于保留刮削结果。
///
/// Dart 写回的是它自己的 JSON 形态（`scrape: "matched"`、`metadata.tmdbId`），
/// 所以这里显式接受两种命名：`scrape_state`（Rust 名）与 `scrape`（Dart 名）。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ExistingEntry {
    pub id: String,
    #[serde(default)]
    pub source_id: String,
    #[serde(default, rename = "scrape", alias = "scrape_state")]
    pub scrape_state: Option<String>,
    #[serde(default)]
    pub metadata: Option<MediaMetadata>,
    #[serde(default)]
    pub duration_ms: Option<i64>,
}

/// 一次扫描的输入。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LibraryScanRequest {
    pub source: SourceDescriptor,
    #[serde(default)]
    pub entries: Vec<ScanEntry>,
    #[serde(default)]
    pub existing: Vec<ExistingEntry>,
}

/// 写回索引的条目。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct IndexedItem {
    pub id: String,
    pub source_id: String,
    pub source_kind: String,
    pub identity: String,
    pub path: String,
    pub relative_path: String,
    pub title: String,
    pub year: Option<u16>,
    pub season: Option<u16>,
    pub episode: Option<u16>,
    pub kind: MediaKind,
    pub size_bytes: u64,
    pub modified: u64,
    pub scrape: ScrapeState,
    pub metadata: Option<MediaMetadata>,
    /// 可直接交给播放请求的 URL（本地为 `file://`，网络源保留原 scheme）
    pub playback_url: String,
    pub added_at: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScanCounts {
    pub scanned: usize,
    pub added: usize,
    pub skipped: usize,
    pub total: usize,
    /// 目录、字幕、音频等被跳过的非视频条目
    pub ignored: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LibraryScanResult {
    pub source: SourceDescriptor,
    #[serde(rename = "sourceIdentity")]
    pub source_identity: String,
    pub items: Vec<IndexedItem>,
    pub summary: ScanCounts,
}

fn scrape_from_str(value: Option<&str>) -> ScrapeState {
    match value {
        Some("matched") => ScrapeState::Matched,
        Some("inFlight") => ScrapeState::InFlight,
        Some("failed") => ScrapeState::Failed,
        Some("notFound") => ScrapeState::NotFound,
        _ => ScrapeState::Pending,
    }
}

/// 索引扫描器，绑定到一个来源 URI。
pub struct LibraryScanner<'a> {
    uri: &'a SourceUri,
}

impl<'a> LibraryScanner<'a> {
    pub fn new(uri: &'a SourceUri) -> Self {
        Self { uri }
    }

    /// 合并条目并返回索引视图。`existing` 决定是否保留刮削状态。
    pub fn scan(&self, request: &LibraryScanRequest) -> LibraryScanResult {
        let mut existing: std::collections::HashMap<&str, &ExistingEntry> =
            std::collections::HashMap::new();
        for entry in &request.existing {
            existing.insert(entry.id.as_str(), entry);
        }

        let mut items = Vec::new();
        let mut added = 0usize;
        let mut skipped = 0usize;
        let mut ignored = 0usize;
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);

        for entry in &request.entries {
            let name = entry
                .path
                .rsplit('/')
                .next()
                .unwrap_or(entry.path.as_str())
                .to_string();
            if !crate::name_parser::is_video_file(&name) {
                ignored += 1;
                continue;
            }

            let item_uri = self.uri.item_uri(&entry.path);
            let media_id = MediaId::from_uri(&item_uri, entry.size, Some(entry.modified));
            let prior = existing.get(media_id.as_str());
            let preserved = prior.filter(|_| true);
            if preserved.is_some() {
                skipped += 1;
            } else {
                added += 1;
            }

            let parsed = parse_filename(&name);
            let kind = if parsed.season.is_some() || parsed.episode.is_some() {
                MediaKind::Episode
            } else {
                MediaKind::Movie
            };
            let scrape = scrape_from_str(preserved.and_then(|e| e.scrape_state.as_deref()));
            let metadata = preserved.and_then(|e| e.metadata.clone());

            items.push(IndexedItem {
                id: media_id.as_str().to_string(),
                source_id: request.source.id.clone(),
                source_kind: request.source.kind.clone(),
                identity: self.uri.identity(),
                path: self.uri.entry_path(&entry.path),
                relative_path: entry.path.trim_start_matches('/').to_string(),
                title: parsed.title,
                year: parsed.year,
                season: parsed.season,
                episode: parsed.episode,
                kind,
                size_bytes: entry.size,
                modified: entry.modified,
                scrape,
                metadata,
                playback_url: self.uri.playback_url_for(&entry.path),
                added_at: preserved.map(|_| 0).unwrap_or(now),
            });
        }

        items.sort_by(|a, b| a.relative_path.cmp(&b.relative_path));

        LibraryScanResult {
            source: request.source.clone(),
            source_identity: self.uri.identity(),
            summary: ScanCounts {
                scanned: request.entries.len(),
                added,
                skipped,
                total: items.len(),
                ignored,
            },
            items,
        }
    }

    /// 把扫描结果写进内存索引（供 Rust 侧或后续单元使用）。
    pub fn apply(
        &self,
        index: &mut LibraryIndex,
        request: &LibraryScanRequest,
    ) -> LibraryScanResult {
        let result = self.scan(request);
        for item in &result.items {
            index.upsert(MediaItem {
                id: MediaId(item.id.clone()),
                path: PathBuf::from(&item.path),
                kind: item.kind,
                parsed: crate::ParsedName {
                    title: item.title.clone(),
                    year: item.year,
                    season: item.season,
                    episode: item.episode,
                },
                size_bytes: item.size_bytes,
                duration_ms: None,
                scrape: item.scrape,
                metadata: item.metadata.clone(),
                added_at: item.added_at,
            });
        }
        result
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn request(root: &str, entries: &[(&str, u64, u64)]) -> LibraryScanRequest {
        LibraryScanRequest {
            source: SourceDescriptor {
                kind: "smb".into(),
                id: "nas-1".into(),
                root: root.into(),
            },
            entries: entries
                .iter()
                .map(|(path, size, modified)| ScanEntry {
                    path: (*path).into(),
                    size: *size,
                    modified: *modified,
                })
                .collect(),
            existing: Vec::new(),
        }
    }

    #[test]
    fn same_file_name_on_different_sources_gets_different_ids() {
        let a = SourceUri::from_root("smb://nas-a/Media").unwrap();
        let b = SourceUri::from_root("smb://nas-b/Media").unwrap();
        let ra = LibraryScanner::new(&a).scan(&request("smb://nas-a/Media", &[("电影.mkv", 10, 5)]));
        let rb = LibraryScanner::new(&b).scan(&request("smb://nas-b/Media", &[("电影.mkv", 10, 5)]));
        assert_ne!(ra.items[0].id, rb.items[0].id);
        assert_eq!(ra.items[0].path, "/Media/电影.mkv");
        assert_eq!(ra.items[0].playback_url, "smb://nas-a/Media/电影.mkv");
    }

    #[test]
    fn non_video_entries_are_ignored_and_counted() {
        let uri = SourceUri::from_root("smb://nas/Media").unwrap();
        let result = LibraryScanner::new(&uri).scan(&request(
            "smb://nas/Media",
            &[("a.mkv", 1, 1), ("a.srt", 1, 1), ("readme.txt", 1, 1), ("b.mp3", 1, 1)],
        ));
        assert_eq!(result.items.len(), 1);
        assert_eq!(result.summary.ignored, 3);
        assert_eq!(result.summary.scanned, 4);
    }

    #[test]
    fn existing_scrape_state_is_preserved_only_while_id_matches() {
        let uri = SourceUri::from_root("smb://nas/Media").unwrap();
        let scanner = LibraryScanner::new(&uri);
        let base = request("smb://nas/Media", &[("Show.S01E02.1080p.mkv", 100, 42)]);
        let first = scanner.scan(&base);
        assert_eq!(first.summary.added, 1);
        assert_eq!(first.items[0].kind, MediaKind::Episode);
        assert_eq!(first.items[0].season, Some(1));
        assert_eq!(first.items[0].episode, Some(2));

        let mut second = base.clone();
        second.existing = vec![ExistingEntry {
            id: first.items[0].id.clone(),
            source_id: "nas-1".into(),
            scrape_state: Some("matched".into()),
            metadata: Some(MediaMetadata {
                tmdb_id: Some(7),
                display_title: Some("Show".into()),
                ..Default::default()
            }),
            duration_ms: None,
        }];
        let kept = scanner.scan(&second);
        assert_eq!(kept.summary.added, 0);
        assert_eq!(kept.summary.skipped, 1);
        assert_eq!(kept.items[0].scrape, ScrapeState::Matched);
        assert_eq!(kept.items[0].metadata.as_ref().unwrap().tmdb_id, Some(7));

        let mut replaced = second.clone();
        replaced.entries[0].size = 101;
        let fresh = scanner.scan(&replaced);
        assert_eq!(fresh.summary.added, 1);
        assert_ne!(fresh.items[0].id, first.items[0].id);
        assert_eq!(fresh.items[0].scrape, ScrapeState::Pending);
        assert!(fresh.items[0].metadata.is_none());
    }

    #[test]
    fn apply_writes_into_memory_index() {
        let uri = SourceUri::from_root("/Volumes/Media").unwrap();
        let mut index = LibraryIndex::new();
        let scanner = LibraryScanner::new(&uri);
        let mut req = request("/Volumes/Media", &[("Inception.2010.1080p.BluRay.mkv", 3, 3)]);
        req.source.kind = "local".into();
        let result = scanner.apply(&mut index, &req);
        assert_eq!(index.len(), 1);
        assert_eq!(result.items[0].title, "Inception");
        assert_eq!(result.items[0].year, Some(2010));
    }

    #[test]
    fn unicode_names_use_utf8_bytes_for_identity() {
        // 4 byte 字符：按 UTF-8 字节算与按 UTF-16 code unit 算会得到不同哈希。
        let uri = SourceUri::from_root("smb://nas/Media").unwrap();
        let emoji = LibraryScanner::new(&uri).scan(&request("smb://nas/Media", &[("🎬.mkv", 1, 1)]));
        let plain = LibraryScanner::new(&uri).scan(&request("smb://nas/Media", &[("abc.mkv", 1, 1)]));
        assert_eq!(emoji.items[0].path, "/Media/🎬.mkv");
        assert_eq!(emoji.items[0].id.len(), 17);
        assert_ne!(emoji.items[0].id, plain.items[0].id);
    }
}
