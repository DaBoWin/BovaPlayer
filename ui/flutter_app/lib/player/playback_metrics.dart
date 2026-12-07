import 'dart:math' as math;

/// Bounded, time-weighted measurements of frames consumed by Flutter's texture
/// API. They do not prove physical display presentation or hardware decoding.
/// Only the first two samples of a playback session are warm-up samples.
class PlaybackMetrics {
  final int capacity;
  final List<FrameSample> _samples = [];
  int _received = 0;
  double? _startupMs;

  PlaybackMetrics({this.capacity = 120}) {
    if (capacity < 1)
      throw ArgumentError.value(capacity, 'capacity', 'must be positive');
  }

  double? get startupMs => _startupMs;
  int get sampleCount => _samples.length;

  void markStartup() => _startupMs = null;

  void recordStartup(double ms) {
    if (ms.isFinite && ms >= 0) _startupMs = ms;
  }

  void addSample({
    required int frames,
    required int dropped,
    required double cpuPercent,
    required double gpuPercent,
    required double elapsedMs,
  }) {
    // A missing/invalid interval cannot be interpreted as one second.
    if (!elapsedMs.isFinite || elapsedMs <= 0 || frames < 0) return;
    if (_samples.length == capacity) _samples.removeAt(0);
    _samples.add(FrameSample(
      frames: frames,
      dropped: dropped < 0 ? -1 : dropped,
      cpuPercent: _measurement(cpuPercent),
      gpuPercent: _measurement(gpuPercent),
      elapsedMs: elapsedMs,
      isWarmup: _received++ < 2,
    ));
  }

  static double _measurement(double value) =>
      value.isFinite && value >= 0 ? value : double.nan;

  void clear() {
    _samples.clear();
    _received = 0;
    _startupMs = null;
  }

  PerformanceReport report(
      {PerformanceBudget budget = PerformanceBudget.standard}) {
    if (_samples.isEmpty) return const PerformanceReport.empty();
    final steady = _samples.where((sample) => !sample.isWarmup).toList();
    final enough = steady.length >= 3;
    final elapsed =
        steady.fold<double>(0, (sum, sample) => sum + sample.elapsedMs);
    final frames = steady.fold<int>(0, (sum, sample) => sum + sample.frames);
    final avgFps = elapsed > 0 ? frames * 1000 / elapsed : double.nan;
    final minFps = steady.isEmpty
        ? double.nan
        : steady.map((sample) => sample.fps).reduce(math.min);

    final dropsKnown =
        steady.isNotEmpty && steady.every((sample) => sample.dropped >= 0);
    final dropped = dropsKnown
        ? steady.fold<int>(0, (sum, sample) => sum + sample.dropped)
        : 0;
    // Counts divided by counts, not by an already normalized FPS value.
    final avgDropRate = dropsKnown && frames + dropped > 0
        ? dropped / (frames + dropped)
        : double.nan;

    final cpu = steady.where((sample) => sample.cpuPercent.isFinite).toList();
    final gpu = steady.where((sample) => sample.gpuPercent.isFinite).toList();
    double weighted(
        List<FrameSample> samples, double Function(FrameSample) value) {
      final time =
          samples.fold<double>(0, (sum, sample) => sum + sample.elapsedMs);
      return time > 0
          ? samples.fold<double>(
                  0, (sum, sample) => sum + value(sample) * sample.elapsedMs) /
              time
          : double.nan;
    }

    double peak(
            List<FrameSample> samples, double Function(FrameSample) value) =>
        samples.isEmpty ? double.nan : samples.map(value).reduce(math.max);
    final avgCpu = weighted(cpu, (sample) => sample.cpuPercent);
    final avgGpu = weighted(gpu, (sample) => sample.gpuPercent);

    MetricVerdict judge(bool known, bool violated, String message) =>
        !enough || !known
            ? MetricVerdict.insufficient
            : violated
                ? MetricVerdict.violated(message)
                : MetricVerdict.pass;

    return PerformanceReport(
      sampleCount: sampleCount,
      avgFps: avgFps,
      minFps: minFps,
      avgDropRate: avgDropRate,
      avgCpu: avgCpu,
      peakCpu: peak(cpu, (sample) => sample.cpuPercent),
      avgGpu: avgGpu,
      peakGpu: peak(gpu, (sample) => sample.gpuPercent),
      fpsVerdict: judge(avgFps.isFinite, avgFps < budget.minFps,
          '平均 ${_number(avgFps)} fps 低于下限 ${budget.minFps}'),
      dropVerdict: judge(avgDropRate.isFinite, avgDropRate > budget.maxDropRate,
          '丢帧率 ${_number(avgDropRate * 100)}% 超过上限 ${budget.maxDropRate * 100}%'),
      cpuVerdict: judge(
          cpu.length == steady.length && avgCpu.isFinite,
          avgCpu > budget.maxCpuPercent,
          'CPU 平均 ${_number(avgCpu)}% 超过预算 ${budget.maxCpuPercent}%'),
      gpuVerdict: judge(
          budget.maxGpuPercent > 0 &&
              gpu.length == steady.length &&
              avgGpu.isFinite,
          avgGpu > budget.maxGpuPercent,
          'GPU 平均 ${_number(avgGpu)}% 超过预算 ${budget.maxGpuPercent}%'),
    );
  }
}

String _number(double value, [int digits = 1]) =>
    value.isFinite && value >= 0 ? value.toStringAsFixed(digits) : '--';

class FrameSample {
  final int frames;

  /// -1 means unavailable, not zero dropped frames.
  final int dropped;
  final double cpuPercent;
  final double gpuPercent;
  final double elapsedMs;
  final bool isWarmup;

  const FrameSample({
    required this.frames,
    required this.dropped,
    required this.cpuPercent,
    required this.gpuPercent,
    required this.elapsedMs,
    this.isWarmup = false,
  });

  double get fps => frames * 1000 / elapsedMs;
}

sealed class MetricVerdict {
  const MetricVerdict();
  static const pass = _Pass();
  static const insufficient = _Insufficient();
  factory MetricVerdict.violated(String message) => _Violated(message);
  bool get isPass => this is _Pass;
  bool get isViolated => this is _Violated;
  bool get isInsufficient => this is _Insufficient;
  String? get message => this is _Violated ? (this as _Violated).msg : null;
}

class _Pass extends MetricVerdict {
  const _Pass();
}

class _Insufficient extends MetricVerdict {
  const _Insufficient();
}

class _Violated extends MetricVerdict {
  final String msg;
  const _Violated(this.msg);
}

class PerformanceReport {
  final int sampleCount;
  final double avgFps;
  final double minFps;
  final double avgDropRate;
  final double avgCpu;
  final double peakCpu;
  final double avgGpu;
  final double peakGpu;
  final MetricVerdict fpsVerdict;
  final MetricVerdict dropVerdict;
  final MetricVerdict cpuVerdict;
  final MetricVerdict gpuVerdict;

  const PerformanceReport({
    required this.sampleCount,
    required this.avgFps,
    required this.minFps,
    required this.avgDropRate,
    required this.avgCpu,
    required this.peakCpu,
    required this.avgGpu,
    required this.peakGpu,
    required this.fpsVerdict,
    required this.dropVerdict,
    required this.cpuVerdict,
    required this.gpuVerdict,
  });

  const PerformanceReport.empty()
      : sampleCount = 0,
        avgFps = double.nan,
        minFps = double.nan,
        avgDropRate = double.nan,
        avgCpu = double.nan,
        peakCpu = double.nan,
        avgGpu = double.nan,
        peakGpu = double.nan,
        fpsVerdict = MetricVerdict.insufficient,
        dropVerdict = MetricVerdict.insufficient,
        cpuVerdict = MetricVerdict.insufficient,
        gpuVerdict = MetricVerdict.insufficient;

  List<MetricVerdict> get _verdicts =>
      [fpsVerdict, dropVerdict, cpuVerdict, gpuVerdict];
  bool get isAllPass => _verdicts.every((verdict) => verdict.isPass);
  bool get hasInsufficient =>
      _verdicts.any((verdict) => verdict.isInsufficient);
  bool get hasViolation => _verdicts.any((verdict) => verdict.isViolated);

  String summary() {
    final status = hasViolation
        ? '未达标'
        : isAllPass
            ? '达标'
            : '数据不足';
    return '样本 $sampleCount | FPS 均 ${_number(avgFps)}/最低 ${_number(minFps)} '
        '| 丢帧 ${_number(avgDropRate * 100, 2)}% '
        '| CPU 均 ${_number(avgCpu)}%/峰 ${_number(peakCpu)}% '
        '| GPU ${_number(avgGpu)}% | $status';
  }

  List<String> violations() =>
      _verdicts.map((verdict) => verdict.message).whereType<String>().toList();
}

/// Engineering targets, not measurements or achieved performance claims.
/// CPU uses process CPU time: 100% means one fully utilized logical core.
class PerformanceBudget {
  final double minFps;
  final double maxDropRate;
  final double maxCpuPercent;
  final double maxGpuPercent;
  const PerformanceBudget({
    required this.minFps,
    required this.maxDropRate,
    required this.maxCpuPercent,
    required this.maxGpuPercent,
  });
  static const standard = PerformanceBudget(
    minFps: 23,
    maxDropRate: 0.02,
    maxCpuPercent: 35,
    maxGpuPercent: 0,
  );
  static const for4kHevc = PerformanceBudget(
    minFps: 23,
    maxDropRate: 0.01,
    maxCpuPercent: 20,
    maxGpuPercent: 60,
  );
  static const for1080p = PerformanceBudget(
    minFps: 23,
    maxDropRate: 0.02,
    maxCpuPercent: 12,
    maxGpuPercent: 0,
  );
  static PerformanceBudget forResolution({int? width, int? height}) {
    if (width == null && height == null) return standard;
    return (width ?? 0) >= 3840 || (height ?? 0) >= 2160 ? for4kHevc : for1080p;
  }
}

/// AVPlayer preferredForwardBufferDuration. Zero delegates to the system,
/// including when no real bandwidth measurement exists.
class BufferPolicy {
  final int lowBandwidthBps;
  final int highBandwidthBps;
  final double lowBufferSecs;
  final double midBufferSecs;
  final double highBufferSecs;
  const BufferPolicy({
    this.lowBandwidthBps = 5000000,
    this.highBandwidthBps = 25000000,
    this.lowBufferSecs = 10,
    this.midBufferSecs = 4,
    this.highBufferSecs = 1.5,
  });
  double preferredDuration(int bandwidthBps, {bool isLocal = false}) {
    if (isLocal || bandwidthBps <= 0) return 0;
    if (bandwidthBps < lowBandwidthBps) return lowBufferSecs;
    if (bandwidthBps < highBandwidthBps) return midBufferSecs;
    return highBufferSecs;
  }

  double preferredDurationWithBitrate(int bandwidthBps, int videoBitrateBps,
      {bool isLocal = false}) {
    final base = preferredDuration(bandwidthBps, isLocal: isLocal);
    if (isLocal || bandwidthBps <= 0 || videoBitrateBps <= 0) return base;
    return bandwidthBps / videoBitrateBps < 1.5 ? math.min(base * 2, 30) : base;
  }
}
