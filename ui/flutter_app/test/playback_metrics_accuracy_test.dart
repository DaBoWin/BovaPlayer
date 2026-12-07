import 'package:flutter_test/flutter_test.dart';
import 'package:bova_player_flutter/player/playback_metrics.dart';

void main() {
  void add(PlaybackMetrics metrics,
      {int frames = 60,
      int dropped = 0,
      double elapsed = 1000,
      double cpu = 10,
      double gpu = 40}) {
    metrics.addSample(
        frames: frames,
        dropped: dropped,
        cpuPercent: cpu,
        gpuPercent: gpu,
        elapsedMs: elapsed);
  }

  void warmup(PlaybackMetrics metrics) {
    add(metrics);
    add(metrics);
  }

  test('drop ratio divides counts, not normalized FPS', () {
    final metrics = PlaybackMetrics();
    warmup(metrics);
    for (var i = 0; i < 3; i++) {
      add(metrics, frames: 120, dropped: 12, elapsed: 2000);
    }
    final report = metrics.report();
    expect(report.avgFps, 60);
    expect(report.avgDropRate, closeTo(12 / 132, 1e-10));
  });

  test('FPS and CPU averages are weighted by actual interval', () {
    final metrics = PlaybackMetrics();
    warmup(metrics);
    add(metrics, frames: 10, elapsed: 500, cpu: 10);
    add(metrics, frames: 90, elapsed: 1500, cpu: 30);
    add(metrics, frames: 20, elapsed: 1000, cpu: 10);
    final report = metrics.report();
    expect(report.avgFps, 40);
    expect(report.avgCpu, 20);
  });

  test('ring rotation never discards fresh samples as startup', () {
    final metrics = PlaybackMetrics(capacity: 3);
    warmup(metrics);
    add(metrics, frames: 30);
    add(metrics, frames: 60);
    add(metrics, frames: 90);
    expect(metrics.sampleCount, 3);
    final report = metrics.report();
    expect(report.avgFps, 60);
    expect(report.minFps, 30);
    expect(report.fpsVerdict.isPass, isTrue);
  });

  test('unknown CPU is excluded and never passes a budget', () {
    final metrics = PlaybackMetrics();
    warmup(metrics);
    add(metrics, cpu: -1);
    add(metrics, cpu: 20);
    add(metrics, cpu: 20);
    final report = metrics.report();
    expect(report.avgCpu, 20);
    expect(report.cpuVerdict.isInsufficient, isTrue);
    expect(report.isAllPass, isFalse);
  });

  test('unknown dropped/GPU measurements remain unavailable', () {
    final metrics = PlaybackMetrics();
    for (var i = 0; i < 6; i++) {
      add(metrics, dropped: -1, gpu: -1);
    }
    final report = metrics.report(budget: PerformanceBudget.for4kHevc);
    expect(report.avgDropRate.isNaN, isTrue);
    expect(report.avgGpu.isNaN, isTrue);
    expect(report.dropVerdict.isInsufficient, isTrue);
    expect(report.gpuVerdict.isInsufficient, isTrue);
    expect(report.isAllPass, isFalse);
    expect(report.summary(), contains('数据不足'));
    expect(report.summary(), isNot(contains('NaN')));
  });

  test('all-pass requires every measured metric and explicit budgets', () {
    final metrics = PlaybackMetrics();
    for (var i = 0; i < 6; i++) {
      add(metrics);
    }
    expect(
        metrics.report(budget: PerformanceBudget.for4kHevc).isAllPass, isTrue);
    expect(metrics.report().isAllPass, isFalse); // No standard GPU budget.
  });

  test('invalid time intervals are rejected without inventing samples', () {
    final metrics = PlaybackMetrics();
    add(metrics, elapsed: 0);
    add(metrics, elapsed: double.nan);
    add(metrics, elapsed: -5);
    expect(metrics.sampleCount, 0);
    expect(() => PlaybackMetrics(capacity: 0), throwsArgumentError);
  });

  test('unknown bandwidth delegates buffering to AVPlayer', () {
    const policy = BufferPolicy();
    expect(policy.preferredDuration(0), 0);
    expect(policy.preferredDurationWithBitrate(0, 20000000), 0);
    expect(PerformanceBudget.forResolution(), PerformanceBudget.standard);
  });
}
