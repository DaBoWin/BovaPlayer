//! Time-weighted playback measurements. Platform code supplies real samples;
//! this module does not infer GPU load, dropped frames or hardware decoding.

use std::collections::VecDeque;

#[derive(Debug, Clone, Copy, Default)]
pub struct FrameSample {
    /// Actual duration of this sampling window, not time since playback began.
    pub elapsed_ms: u64,
    /// Distinct video frames consumed by the texture API in this window.
    pub frames: u32,
    /// Dropped frames; -1 means the platform cannot measure this value.
    pub dropped: i64,
    /// Process CPU, where 100% is one logical core; negative means unavailable.
    pub cpu_percent: f32,
    /// GPU utilization; negative means unavailable.
    pub gpu_percent: f32,
}

impl FrameSample {
    pub fn fps(&self) -> f32 {
        if self.elapsed_ms == 0 {
            f32::NAN
        } else {
            (self.frames as f64 * 1000.0 / self.elapsed_ms as f64) as f32
        }
    }

    pub fn drop_rate(&self) -> f32 {
        if self.dropped < 0 {
            return f32::NAN;
        }
        let total = self.frames as f64 + self.dropped as f64;
        if total > 0.0 {
            (self.dropped as f64 / total) as f32
        } else {
            f32::NAN
        }
    }
}

/// Engineering budgets, not a claim that a particular device met them.
#[derive(Debug, Clone, Copy)]
pub struct PerformanceBudget {
    pub min_fps: f32,
    pub max_drop_rate: f32,
    pub max_cpu_percent: f32,
    /// <= 0 leaves the GPU verdict unassessed, never automatically passed.
    pub max_gpu_percent: f32,
}

impl Default for PerformanceBudget {
    fn default() -> Self {
        Self {
            min_fps: 23.0,
            max_drop_rate: 0.02,
            max_cpu_percent: 35.0,
            max_gpu_percent: 0.0,
        }
    }
}

impl PerformanceBudget {
    pub fn for_4k_hevc() -> Self {
        Self {
            min_fps: 23.0,
            max_drop_rate: 0.01,
            max_cpu_percent: 20.0,
            max_gpu_percent: 60.0,
        }
    }
    pub fn for_1080p() -> Self {
        Self {
            min_fps: 23.0,
            max_drop_rate: 0.02,
            max_cpu_percent: 12.0,
            max_gpu_percent: 0.0,
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
pub enum MetricVerdict {
    Pass,
    Violated(String),
    Insufficient,
}

#[derive(Debug, Clone)]
pub struct PerformanceReport {
    pub sample_count: usize,
    pub avg_fps: f32,
    pub min_fps: f32,
    pub avg_drop_rate: f32,
    pub avg_cpu: f32,
    pub peak_cpu: f32,
    pub avg_gpu: f32,
    pub peak_gpu: f32,
    pub fps_verdict: MetricVerdict,
    pub drop_verdict: MetricVerdict,
    pub cpu_verdict: MetricVerdict,
    pub gpu_verdict: MetricVerdict,
}

impl PerformanceReport {
    fn verdicts(&self) -> [&MetricVerdict; 4] {
        [
            &self.fps_verdict,
            &self.drop_verdict,
            &self.cpu_verdict,
            &self.gpu_verdict,
        ]
    }
    pub fn is_all_pass(&self) -> bool {
        self.verdicts()
            .iter()
            .all(|v| matches!(v, MetricVerdict::Pass))
    }
    pub fn summary(&self) -> String {
        let number = |value: f32| {
            if value.is_finite() && value >= 0.0 {
                format!("{value:.1}")
            } else {
                "--".into()
            }
        };
        let status = if self.is_all_pass() {
            "达标"
        } else if self
            .verdicts()
            .iter()
            .any(|v| matches!(v, MetricVerdict::Violated(_)))
        {
            "未达标"
        } else {
            "数据不足"
        };
        format!(
            "样本 {} | FPS 均 {}/最低 {} | 丢帧 {}% | CPU 均 {}%/峰 {}% | GPU 均 {}%/峰 {}% | {}",
            self.sample_count,
            number(self.avg_fps),
            number(self.min_fps),
            number(self.avg_drop_rate * 100.0),
            number(self.avg_cpu),
            number(self.peak_cpu),
            number(self.avg_gpu),
            number(self.peak_gpu),
            status
        )
    }
}

pub struct MetricsCollector {
    samples: VecDeque<(u64, FrameSample)>,
    capacity: usize,
    budget: PerformanceBudget,
    startup_ms: Option<u64>,
    received: u64,
}

impl MetricsCollector {
    pub fn new(budget: PerformanceBudget, capacity: usize) -> Self {
        Self {
            samples: VecDeque::with_capacity(capacity.max(1)),
            capacity: capacity.max(1),
            budget,
            startup_ms: None,
            received: 0,
        }
    }
    pub fn record_startup(&mut self, ms: u64) {
        self.startup_ms = Some(ms);
    }
    pub fn startup_ms(&self) -> Option<u64> {
        self.startup_ms
    }
    pub fn sample_count(&self) -> usize {
        self.samples.len()
    }
    pub fn clear(&mut self) {
        self.samples.clear();
        self.startup_ms = None;
        self.received = 0;
    }
    pub fn push(&mut self, sample: FrameSample) {
        if sample.elapsed_ms == 0 {
            return;
        }
        if self.samples.len() == self.capacity {
            self.samples.pop_front();
        }
        self.samples.push_back((self.received, sample));
        self.received = self.received.saturating_add(1);
    }
    pub fn report(&self) -> PerformanceReport {
        // Identify warm-up by original sequence, not by the current ring index.
        let steady: Vec<&FrameSample> = self
            .samples
            .iter()
            .filter(|(sequence, _)| *sequence >= 2)
            .map(|(_, sample)| sample)
            .collect();
        let enough = steady.len() >= 3;
        let elapsed: f64 = steady.iter().map(|sample| sample.elapsed_ms as f64).sum();
        let frames: f64 = steady.iter().map(|sample| sample.frames as f64).sum();
        let avg_fps = if elapsed > 0.0 {
            (frames * 1000.0 / elapsed) as f32
        } else {
            f32::NAN
        };
        let min_fps = steady
            .iter()
            .map(|sample| sample.fps())
            .reduce(f32::min)
            .unwrap_or(f32::NAN);
        let drops_known = !steady.is_empty() && steady.iter().all(|sample| sample.dropped >= 0);
        let dropped: f64 = if drops_known {
            steady.iter().map(|sample| sample.dropped as f64).sum()
        } else {
            0.0
        };
        let avg_drop = if drops_known && frames + dropped > 0.0 {
            (dropped / (frames + dropped)) as f32
        } else {
            f32::NAN
        };
        let aggregate = |get: fn(&FrameSample) -> f32| {
            let mut weight = 0.0f64;
            let mut total = 0.0f64;
            let mut peak = f32::NAN;
            let mut count = 0;
            for sample in &steady {
                let value = get(sample);
                if value.is_finite() && value >= 0.0 {
                    weight += sample.elapsed_ms as f64;
                    total += value as f64 * sample.elapsed_ms as f64;
                    peak = if peak.is_nan() {
                        value
                    } else {
                        peak.max(value)
                    };
                    count += 1;
                }
            }
            (
                if weight > 0.0 {
                    (total / weight) as f32
                } else {
                    f32::NAN
                },
                peak,
                count > 0 && count == steady.len(),
            )
        };
        let (avg_cpu, peak_cpu, cpu_known) = aggregate(|sample| sample.cpu_percent);
        let (avg_gpu, peak_gpu, gpu_known) = aggregate(|sample| sample.gpu_percent);
        let judge = |known: bool, violated: bool, message: String| {
            if !enough || !known {
                MetricVerdict::Insufficient
            } else if violated {
                MetricVerdict::Violated(message)
            } else {
                MetricVerdict::Pass
            }
        };
        PerformanceReport {
            sample_count: self.sample_count(),
            avg_fps,
            min_fps,
            avg_drop_rate: avg_drop,
            avg_cpu,
            peak_cpu,
            avg_gpu,
            peak_gpu,
            fps_verdict: judge(
                avg_fps.is_finite(),
                avg_fps < self.budget.min_fps,
                format!("平均 {avg_fps:.1} fps 低于下限 {:.1}", self.budget.min_fps),
            ),
            drop_verdict: judge(
                avg_drop.is_finite(),
                avg_drop > self.budget.max_drop_rate,
                format!(
                    "丢帧率 {:.2}% 超过上限 {:.2}%",
                    avg_drop * 100.0,
                    self.budget.max_drop_rate * 100.0
                ),
            ),
            cpu_verdict: judge(
                cpu_known,
                avg_cpu > self.budget.max_cpu_percent,
                format!(
                    "CPU 平均 {avg_cpu:.1}% 超过预算 {:.1}%",
                    self.budget.max_cpu_percent
                ),
            ),
            gpu_verdict: judge(
                gpu_known && self.budget.max_gpu_percent > 0.0,
                avg_gpu > self.budget.max_gpu_percent,
                format!(
                    "GPU 平均 {avg_gpu:.1}% 超过预算 {:.1}%",
                    self.budget.max_gpu_percent
                ),
            ),
        }
    }
}

#[derive(Debug, Clone, Copy)]
pub struct BufferPolicy {
    pub low_bandwidth_bps: u64,
    pub high_bandwidth_bps: u64,
    pub low_buffer_secs: f64,
    pub mid_buffer_secs: f64,
    pub high_buffer_secs: f64,
}
impl Default for BufferPolicy {
    fn default() -> Self {
        Self {
            low_bandwidth_bps: 5_000_000,
            high_bandwidth_bps: 25_000_000,
            low_buffer_secs: 10.0,
            mid_buffer_secs: 4.0,
            high_buffer_secs: 1.5,
        }
    }
}
impl BufferPolicy {
    pub fn preferred_duration(&self, bandwidth_bps: u64, is_local: bool) -> f64 {
        if is_local || bandwidth_bps == 0 {
            return 0.0;
        }
        if bandwidth_bps < self.low_bandwidth_bps {
            self.low_buffer_secs
        } else if bandwidth_bps < self.high_bandwidth_bps {
            self.mid_buffer_secs
        } else {
            self.high_buffer_secs
        }
    }
    pub fn preferred_duration_with_bitrate(
        &self,
        bandwidth_bps: u64,
        video_bitrate_bps: u64,
        is_local: bool,
    ) -> f64 {
        let base = self.preferred_duration(bandwidth_bps, is_local);
        if is_local || bandwidth_bps == 0 || video_bitrate_bps == 0 {
            return base;
        }
        if (bandwidth_bps as f64 / video_bitrate_bps as f64) < 1.5 {
            (base * 2.0).min(30.0)
        } else {
            base
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn sample(frames: u32, dropped: i64, cpu: f32) -> FrameSample {
        FrameSample {
            elapsed_ms: 1000,
            frames,
            dropped,
            cpu_percent: cpu,
            gpu_percent: -1.0,
        }
    }
    fn stream(frames: u32, dropped: i64, cpu: f32) -> MetricsCollector {
        let mut collector = MetricsCollector::new(PerformanceBudget::default(), 60);
        for _ in 0..10 {
            collector.push(sample(frames, dropped, cpu));
        }
        collector
    }
    #[test]
    fn empty_report_is_insufficient() {
        let report = MetricsCollector::new(PerformanceBudget::default(), 60).report();
        assert_eq!(report.sample_count, 0);
        assert_eq!(report.fps_verdict, MetricVerdict::Insufficient);
        assert!(report.avg_fps.is_nan());
    }
    #[test]
    fn healthy_known_metrics_do_not_hide_unknown_gpu() {
        let report = stream(60, 0, 10.0).report();
        assert_eq!(report.fps_verdict, MetricVerdict::Pass);
        assert_eq!(report.cpu_verdict, MetricVerdict::Pass);
        assert!(!report.is_all_pass());
        assert_eq!(report.avg_fps, 60.0);
    }
    #[test]
    fn low_fps_is_violated() {
        assert!(matches!(
            stream(15, 0, 10.0).report().fps_verdict,
            MetricVerdict::Violated(_)
        ));
    }
    #[test]
    fn high_drop_rate_violated() {
        assert!(matches!(
            stream(60, 6, 10.0).report().drop_verdict,
            MetricVerdict::Violated(_)
        ));
    }
    #[test]
    fn high_cpu_violated() {
        assert!(matches!(
            stream(60, 0, 80.0).report().cpu_verdict,
            MetricVerdict::Violated(_)
        ));
    }
    #[test]
    fn startup_jitter_excluded_from_fps() {
        let mut collector = MetricsCollector::new(PerformanceBudget::default(), 60);
        collector.push(sample(2, 0, 50.0));
        collector.push(sample(5, 0, 50.0));
        for _ in 0..8 {
            collector.push(sample(60, 0, 10.0));
        }
        assert_eq!(collector.report().avg_fps, 60.0);
    }
    #[test]
    fn ring_buffer_bounded_and_warmup_only_once() {
        let mut collector = MetricsCollector::new(PerformanceBudget::default(), 3);
        for _ in 0..100 {
            collector.push(sample(60, 0, 10.0));
        }
        collector.push(sample(30, 0, 10.0));
        collector.push(sample(60, 0, 10.0));
        collector.push(sample(90, 0, 10.0));
        assert_eq!(collector.sample_count(), 3);
        assert_eq!(collector.report().avg_fps, 60.0);
        assert_eq!(collector.report().min_fps, 30.0);
    }
    #[test]
    fn gpu_verdict_insufficient_when_unavailable() {
        let mut collector = MetricsCollector::new(PerformanceBudget::for_4k_hevc(), 60);
        for _ in 0..10 {
            collector.push(sample(24, 0, 15.0));
        }
        let report = collector.report();
        assert_eq!(report.gpu_verdict, MetricVerdict::Insufficient);
        assert!(!report.is_all_pass());
        assert!(report.summary().contains("数据不足"));
    }
    #[test]
    fn gpu_violated_when_over_budget() {
        let mut collector = MetricsCollector::new(PerformanceBudget::for_4k_hevc(), 60);
        for _ in 0..10 {
            collector.push(FrameSample {
                gpu_percent: 95.0,
                ..sample(24, 0, 10.0)
            });
        }
        assert!(matches!(
            collector.report().gpu_verdict,
            MetricVerdict::Violated(_)
        ));
    }
    #[test]
    fn all_pass_requires_all_measurements() {
        let mut collector = MetricsCollector::new(PerformanceBudget::for_4k_hevc(), 60);
        for _ in 0..10 {
            collector.push(FrameSample {
                gpu_percent: 40.0,
                ..sample(24, 0, 10.0)
            });
        }
        assert!(collector.report().is_all_pass());
    }
    #[test]
    fn unknown_cpu_and_drop_never_pass() {
        let report = stream(60, -1, -1.0).report();
        assert!(report.avg_cpu.is_nan() && report.avg_drop_rate.is_nan());
        assert_eq!(report.cpu_verdict, MetricVerdict::Insufficient);
        assert_eq!(report.drop_verdict, MetricVerdict::Insufficient);
    }
    #[test]
    fn variable_intervals_weight_fps_and_cpu() {
        let mut collector = MetricsCollector::new(PerformanceBudget::default(), 60);
        collector.push(sample(60, 0, 10.0));
        collector.push(sample(60, 0, 10.0));
        collector.push(FrameSample {
            elapsed_ms: 500,
            ..sample(10, 1, 10.0)
        });
        collector.push(FrameSample {
            elapsed_ms: 1500,
            ..sample(90, 9, 30.0)
        });
        collector.push(sample(20, 2, 10.0));
        let report = collector.report();
        assert_eq!(report.avg_fps, 40.0);
        assert_eq!(report.avg_cpu, 20.0);
        assert!((report.avg_drop_rate - 12.0 / 132.0).abs() < 1e-6);
    }
    #[test]
    fn invalid_interval_is_not_a_one_second_sample() {
        let mut collector = MetricsCollector::new(PerformanceBudget::default(), 0);
        collector.push(FrameSample {
            elapsed_ms: 0,
            ..sample(60, 0, 10.0)
        });
        assert_eq!(collector.sample_count(), 0);
    }
    #[test]
    fn buffer_policy_tiers() {
        let policy = BufferPolicy::default();
        assert_eq!(policy.preferred_duration(1_000_000, true), 0.0);
        assert_eq!(policy.preferred_duration(0, false), 0.0);
        assert_eq!(policy.preferred_duration(2_000_000, false), 10.0);
        assert_eq!(policy.preferred_duration(15_000_000, false), 4.0);
        assert_eq!(policy.preferred_duration(50_000_000, false), 1.5);
    }
    #[test]
    fn buffer_expands_when_bitrate_close_to_bandwidth() {
        assert!(
            BufferPolicy::default().preferred_duration_with_bitrate(20_000_000, 18_000_000, false)
                > 4.0
        );
    }
    #[test]
    fn buffer_not_expanded_with_headroom() {
        assert_eq!(
            BufferPolicy::default().preferred_duration_with_bitrate(50_000_000, 10_000_000, false),
            1.5
        );
    }
    #[test]
    fn buffer_capped_at_30s() {
        assert!(
            BufferPolicy::default().preferred_duration_with_bitrate(1_000_000, 900_000, false)
                <= 30.0
        );
    }
    #[test]
    fn summary_contains_key_numbers() {
        let mut collector = stream(60, 0, 9.0);
        collector.record_startup(850);
        let summary = collector.report().summary();
        assert!(summary.contains("FPS") && summary.contains("CPU") && !summary.contains("NaN"));
        assert_eq!(collector.startup_ms(), Some(850));
    }
}
