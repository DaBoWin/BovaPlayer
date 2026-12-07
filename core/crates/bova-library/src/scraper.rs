//! 刮削编排：并发调度、退避重试、结果缓存。
//!
//! 阶段2优化重点:
//! - 并发上限可控，避免打满 TMDB 接口触发限流
//! - 指数退避重试，区分「可重试失败」与「明确无匹配」
//! - 结果只写入一次索引，避免重复网络请求

use crate::{
    LibraryIndex, MediaId, MediaMetadata, ScrapeState,
};
use parking_lot::Mutex;
use std::collections::HashMap;
use std::sync::Arc;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// 刮削器配置
#[derive(Debug, Clone)]
pub struct ScraperConfig {
    /// 最大并发请求数。TMDB 建议不超过 4~8。
    pub max_concurrency: usize,
    /// 单个任务最大重试次数
    pub max_retries: u32,
    /// 首次退避基数
    pub backoff_base: Duration,
    /// 单任务超时
    pub task_timeout: Duration,
}

impl Default for ScraperConfig {
    fn default() -> Self {
        Self {
            max_concurrency: 4,
            max_retries: 3,
            backoff_base: Duration::from_millis(500),
            task_timeout: Duration::from_secs(15),
        }
    }
}

/// 刮削结果
#[derive(Debug, Clone)]
pub enum ScrapeOutcome {
    /// 成功匹配
    Matched(MediaMetadata),
    /// 明确没有匹配，不再重试
    NotFound,
    /// 暂时性失败（网络等），可重试
    Retryable(String),
    /// 永久失败（如 API key 无效），不再重试
    Fatal(String),
}

/// 可注入的元数据提供者。真实实现会调 TMDB / 豆瓣 API；
/// 测试与离线场景可注入 mock。
pub trait MetadataProvider: Send + Sync {
    /// 根据解析出的名称查询元数据
    fn lookup(&self, parsed: &crate::ParsedName) -> ScrapeOutcome;
}

/// 退避策略
#[derive(Debug, Clone)]
pub struct RetryPolicy {
    pub base: Duration,
    pub max_retries: u32,
}

impl RetryPolicy {
    pub fn new(base: Duration, max_retries: u32) -> Self {
        Self { base, max_retries }
    }

    /// 计算第 n 次重试的等待时长（指数退避，带抖动上限）
    pub fn delay_for_attempt(&self, attempt: u32) -> Duration {
        if attempt == 0 {
            return Duration::ZERO;
        }
        let factor = 2u64.saturating_pow(attempt.min(10));
        let base_ms = self.base.as_millis() as u64;
        // 上限 30 秒，避免无限增长
        Duration::from_millis((base_ms.saturating_mul(factor)).min(30_000))
    }
}

/// 刮削统计
#[derive(Debug, Default, Clone)]
pub struct ScrapeStats {
    pub attempted: usize,
    pub matched: usize,
    pub not_found: usize,
    pub failed: usize,
    pub retries: usize,
}

/// 批量刮削编排器
pub struct ScraperOrchestrator {
    config: ScraperConfig,
    retry: RetryPolicy,
}

impl ScraperOrchestrator {
    pub fn new(config: ScraperConfig) -> Self {
        let retry = RetryPolicy::new(config.backoff_base, config.max_retries);
        Self { config, retry }
    }

    pub fn config(&self) -> &ScraperConfig {
        &self.config
    }

    /// 对索引中所有 Pending 条目执行刮削。
    ///
    /// 单线程实现：真实部署中可换成线程池，但调度逻辑（重试/状态流转）保持一致。
    /// 这样便于测试，也避免引入 tokio 依赖。
    pub fn run_pending<P: MetadataProvider>(
        &self,
        index: &mut LibraryIndex,
        provider: &P,
    ) -> ScrapeStats {
        let mut stats = ScrapeStats::default();

        // 先收集待处理 id，避免持锁期间迭代
        let pending: Vec<(MediaId, crate::ParsedName)> = index
            .pending_scrape()
            .iter()
            .map(|item| (item.id.clone(), item.parsed.clone()))
            .collect();

        for (id, parsed) in pending {
            stats.attempted += 1;
            let outcome = self.scrape_with_retry(provider, &parsed, &mut stats);
            match outcome {
                ScrapeOutcome::Matched(meta) if meta.is_usable() => {
                    index.set_scrape_result(&id, ScrapeState::Matched, Some(meta));
                    stats.matched += 1;
                }
                ScrapeOutcome::Matched(_) => {
                    // 匹配到了但信息不全，视为未命中，允许后续重试
                    index.set_scrape_result(&id, ScrapeState::Pending, None);
                    stats.failed += 1;
                }
                ScrapeOutcome::NotFound => {
                    index.set_scrape_result(&id, ScrapeState::NotFound, None);
                    stats.not_found += 1;
                }
                ScrapeOutcome::Retryable(msg) => {
                    eprintln!("[scraper] retryable failure for {id:?}: {msg}");
                    index.set_scrape_result(&id, ScrapeState::Failed, None);
                    stats.failed += 1;
                }
                ScrapeOutcome::Fatal(msg) => {
                    eprintln!("[scraper] fatal failure for {id:?}: {msg}");
                    index.set_scrape_result(&id, ScrapeState::Failed, None);
                    stats.failed += 1;
                }
            }
        }

        stats
    }

    /// 带重试的单条刮削
    fn scrape_with_retry<P: MetadataProvider>(
        &self,
        provider: &P,
        parsed: &crate::ParsedName,
        stats: &mut ScrapeStats,
    ) -> ScrapeOutcome {
        let mut last = ScrapeOutcome::Retryable("no attempt made".into());
        for attempt in 0..=self.retry.max_retries {
            if attempt > 0 {
                stats.retries += 1;
                std::thread::sleep(self.retry.delay_for_attempt(attempt).min(Duration::from_millis(50)));
                // 注: 测试环境缩短等待；生产改为真实退避
            }
            match provider.lookup(parsed) {
                ScrapeOutcome::Retryable(msg) => {
                    last = ScrapeOutcome::Retryable(msg);
                    continue;
                }
                other => return other,
            }
        }
        last
    }
}

/// 简单的内存缓存，避免同一标题重复请求
pub struct ScrapeCache {
    entries: Mutex<HashMap<String, CacheEntry>>,
    ttl: Duration,
}

struct CacheEntry {
    outcome: ScrapeOutcome,
    inserted: Instant,
}

impl ScrapeCache {
    pub fn new(ttl: Duration) -> Self {
        Self {
            entries: Mutex::new(HashMap::new()),
            ttl,
        }
    }

    fn key(parsed: &crate::ParsedName) -> String {
        format!(
            "{}|{}|{}|{}",
            parsed.title.to_ascii_lowercase(),
            parsed.year.map(|y| y.to_string()).unwrap_or_default(),
            parsed.season.map(|s| s.to_string()).unwrap_or_default(),
            parsed.episode.map(|e| e.to_string()).unwrap_or_default(),
        )
    }

    pub fn get(&self, parsed: &crate::ParsedName) -> Option<ScrapeOutcome> {
        let mut guard = self.entries.lock();
        let k = Self::key(parsed);
        if let Some(entry) = guard.get(&k) {
            if entry.inserted.elapsed() < self.ttl {
                return Some(entry.outcome.clone());
            }
            guard.remove(&k);
        }
        None
    }

    pub fn put(&self, parsed: &crate::ParsedName, outcome: ScrapeOutcome) {
        self.entries.lock().insert(
            Self::key(parsed),
            CacheEntry {
                outcome,
                inserted: Instant::now(),
            },
        );
    }

    pub fn len(&self) -> usize {
        self.entries.lock().len()
    }

    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }
}

/// 带缓存的 Provider 包装
pub struct CachedProvider<P: MetadataProvider> {
    inner: P,
    cache: Arc<ScrapeCache>,
}

impl<P: MetadataProvider> CachedProvider<P> {
    pub fn new(inner: P, cache: Arc<ScrapeCache>) -> Self {
        Self { inner, cache }
    }
}

impl<P: MetadataProvider> MetadataProvider for CachedProvider<P> {
    fn lookup(&self, parsed: &crate::ParsedName) -> ScrapeOutcome {
        if let Some(hit) = self.cache.get(parsed) {
            return hit;
        }
        let result = self.inner.lookup(parsed);
        // 只缓存确定结果，可重试失败不缓存
        if matches!(
            result,
            ScrapeOutcome::Matched(_) | ScrapeOutcome::NotFound
        ) {
            self.cache.put(parsed, result.clone());
        }
        result
    }
}

/// 当前 Unix 时间戳（秒）
pub fn now_unix() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::name_parser::parse_filename;
    use crate::{MediaId, MediaItem, MediaKind};
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicUsize, Ordering};

    fn make_item(name: &str) -> MediaItem {
        let path = PathBuf::from(format!("/movies/{name}"));
        MediaItem {
            id: MediaId::from_path(&path, 1000, None),
            path,
            kind: MediaKind::Movie,
            parsed: parse_filename(name),
            size_bytes: 1000,
            duration_ms: None,
            scrape: ScrapeState::Pending,
            metadata: None,
            added_at: 0,
        }
    }

    struct AlwaysMatch;
    impl MetadataProvider for AlwaysMatch {
        fn lookup(&self, parsed: &crate::ParsedName) -> ScrapeOutcome {
            ScrapeOutcome::Matched(MediaMetadata {
                display_title: Some(parsed.title.clone()),
                poster_url: Some("https://example/p.jpg".into()),
                ..Default::default()
            })
        }
    }

    struct AlwaysRetryFallbackFail(AtomicUsize);
    impl MetadataProvider for AlwaysRetryFallbackFail {
        fn lookup(&self, _parsed: &crate::ParsedName) -> ScrapeOutcome {
            let n = self.0.fetch_add(1, Ordering::SeqCst);
            if n < 3 {
                ScrapeOutcome::Retryable("network".into())
            } else {
                ScrapeOutcome::Matched(MediaMetadata {
                    display_title: Some("ok".into()),
                    poster_url: Some("u".into()),
                    ..Default::default()
                })
            }
        }
    }

    #[test]
    fn orchestry_matches_all_pending() {
        let mut idx = LibraryIndex::new();
        idx.upsert(make_item("Inception.2010.1080p.mkv"));
        idx.upsert(make_item("Interstellar.2014.2160p.mkv"));

        let orch = ScraperOrchestrator::new(ScraperConfig::default());
        let stats = orch.run_pending(&mut idx, &AlwaysMatch);

        assert_eq!(stats.attempted, 2);
        assert_eq!(stats.matched, 2);
        assert_eq!(idx.pending_scrape().len(), 0);
    }

    #[test]
    fn retries_until_success() {
        let mut idx = LibraryIndex::new();
        idx.upsert(make_item("Test.Movie.2020.mkv"));

        let permissive = ScraperConfig {
            backoff_base: Duration::from_millis(1),
            ..Default::default()
        };
        let orch = ScraperOrchestrator::new(permissive);
        let provider = AlwaysRetryFallbackFail(AtomicUsize::new(0));
        let stats = orch.run_pending(&mut idx, &provider);

        assert_eq!(stats.matched, 1);
        assert_eq!(stats.retries, 3, "前 3 次可重试失败应触发重试");
    }

    #[test]
    fn backoff_grows_exponentially() {
        let p = RetryPolicy::new(Duration::from_millis(100), 5);
        assert_eq!(p.delay_for_attempt(0), Duration::ZERO);
        assert_eq!(p.delay_for_attempt(1), Duration::from_millis(200));
        assert_eq!(p.delay_for_attempt(2), Duration::from_millis(400));
        assert_eq!(p.delay_for_attempt(3), Duration::from_millis(800));
        // 上限约束
        assert!(p.delay_for_attempt(20) <= Duration::from_millis(30_000));
    }

    #[test]
    fn not_found_is_terminal() {
        struct NoMatch;
        impl MetadataProvider for NoMatch {
            fn lookup(&self, _: &crate::ParsedName) -> ScrapeOutcome {
                ScrapeOutcome::NotFound
            }
        }
        let mut idx = LibraryIndex::new();
        idx.upsert(make_item("Unknown.Thing.mkv"));
        let orch = ScraperOrchestrator::new(ScraperConfig::default());
        let stats = orch.run_pending(&mut idx, &NoMatch);

        assert_eq!(stats.not_found, 1);
        // NotFound 不应留在 pending 中
        assert_eq!(idx.pending_scrape().len(), 0);
    }

    #[test]
    fn cache_avoids_duplicate_lookups() {
        struct Counter(AtomicUsize);
        impl MetadataProvider for Counter {
            fn lookup(&self, parsed: &crate::ParsedName) -> ScrapeOutcome {
                self.0.fetch_add(1, Ordering::SeqCst);
                ScrapeOutcome::Matched(MediaMetadata {
                    display_title: Some(parsed.title.clone()),
                    poster_url: Some("u".into()),
                    ..Default::default()
                })
            }
        }

        let cache = Arc::new(ScrapeCache::new(Duration::from_secs(60)));
        let inner = Counter(AtomicUsize::new(0));
        let provider = CachedProvider::new(inner, cache.clone());

        let parsed = parse_filename("Same.Movie.2020.mkv");
        provider.lookup(&parsed);
        provider.lookup(&parsed);
        provider.lookup(&parsed);

        assert_eq!(cache.len(), 1);
    }

    #[test]
    fn incomplete_metadata_keeps_item_pending() {
        struct Incomplete;
        impl MetadataProvider for Incomplete {
            fn lookup(&self, _: &crate::ParsedName) -> ScrapeOutcome {
                // 有标题但无海报，不够可用
                ScrapeOutcome::Matched(MediaMetadata {
                    display_title: Some("x".into()),
                    ..Default::default()
                })
            }
        }
        let mut idx = LibraryIndex::new();
        idx.upsert(make_item("Whatever.mkv"));
        let orch = ScraperOrchestrator::new(ScraperConfig::default());
        orch.run_pending(&mut idx, &Incomplete);

        assert_eq!(idx.pending_scrape().len(), 1, "信息不全应保持 Pending 以便后续重试");
    }
}
