import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../models/danmaku.dart';

/// 高性能弹幕渲染视图（CustomPainter 单画布 + 视频虚拟时钟驱动 + 缓存 TextPainter）
/// - 暂停时弹幕原地静止，恢复播放无缝衔接，不会因暂停超 15 秒集体消失；
/// - 跟随倍速（playbackRate）同步加速/减速；
/// - 60fps 仅触发画布重绘（repaint Listenable），零 Widget 树重建与零 Opacity saveLayer 开销。
class DanmakuView extends StatefulWidget {
  final List<Danmaku> danmakuList;
  final Duration currentPosition;
  final bool isPlaying;
  final double playbackRate;
  final DanmakuConfig config;

  const DanmakuView({
    super.key,
    required this.danmakuList,
    required this.currentPosition,
    required this.isPlaying,
    this.playbackRate = 1.0,
    this.config = const DanmakuConfig(),
  });

  @override
  State<DanmakuView> createState() => _DanmakuViewState();
}

class _DanmakuRepaintNotifier extends ChangeNotifier {
  void markNeedsPaint() => notifyListeners();
}

class _DanmakuViewState extends State<DanmakuView>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _DanmakuRepaintNotifier _repaint = _DanmakuRepaintNotifier();
  final math.Random _random = math.Random();

  final List<_DanmakuItem> _activeItems = [];
  final List<_DanmakuTrack> _scrollTracks = [];
  final List<_DanmakuTrack> _topTracks = [];
  final List<_DanmakuTrack> _bottomTracks = [];

  int _lastProcessedIndex = 0;
  double _virtualTimeSec = 0.0;
  Duration? _lastTickerElapsed;
  Size _canvasSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _virtualTimeSec = widget.currentPosition.inMilliseconds / 1000.0;
    _seekProcessedIndex(_virtualTimeSec);
    _ticker = createTicker(_onTick);
    _syncTicker();
  }

  bool get _shouldAnimate =>
      widget.isPlaying &&
      widget.config.enabled &&
      (widget.danmakuList.isNotEmpty || _activeItems.isNotEmpty);

  void _syncTicker() {
    if (_shouldAnimate) {
      if (!_ticker.isActive) {
        _lastTickerElapsed = null;
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
      _lastTickerElapsed = null;
    }
  }

  void _seekProcessedIndex(double targetSec) {
    // 二分定位到当前时间附近的弹幕索引
    var low = 0;
    var high = widget.danmakuList.length;
    final minSec = targetSec - 0.3;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (widget.danmakuList[mid].time < minSec) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    _lastProcessedIndex = low;
  }

  @override
  void didUpdateWidget(DanmakuView oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!identical(widget.danmakuList, oldWidget.danmakuList) &&
        widget.danmakuList.length != oldWidget.danmakuList.length) {
      _reset(widget.currentPosition.inMilliseconds / 1000.0);
    } else if ((widget.currentPosition - oldWidget.currentPosition).abs() >
        const Duration(milliseconds: 1200)) {
      _reset(widget.currentPosition.inMilliseconds / 1000.0);
    } else {
      final reportedSec = widget.currentPosition.inMilliseconds / 1000.0;
      // 温和校准视频时钟，避免控制器低频刷新导致抖动
      if ((reportedSec - _virtualTimeSec).abs() > 0.45) {
        _virtualTimeSec = reportedSec;
      }
    }

    if (oldWidget.config.fontSize != widget.config.fontSize ||
        oldWidget.config.opacity != widget.config.opacity) {
      for (final item in _activeItems) {
        item.invalidatePainter();
      }
      _repaint.markNeedsPaint();
    }

    _syncTicker();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _reset(double newTimeSec) {
    _activeItems.clear();
    _scrollTracks.clear();
    _topTracks.clear();
    _bottomTracks.clear();
    _virtualTimeSec = newTimeSec;
    _seekProcessedIndex(newTimeSec);
    _repaint.markNeedsPaint();
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final prev = _lastTickerElapsed;
    _lastTickerElapsed = elapsed;
    final dtSec = prev == null
        ? 0.0
        : ((elapsed - prev).inMicroseconds / 1000000.0).clamp(0.0, 0.1);

    final rate = widget.playbackRate > 0 ? widget.playbackRate : 1.0;
    _virtualTimeSec += dtSec * rate;

    if (_canvasSize.width > 0 && _canvasSize.height > 0) {
      _addNewDanmaku(_virtualTimeSec);
      _updateDanmaku();
      _removeExpiredDanmaku();
      _repaint.markNeedsPaint();
    }

    if (!_shouldAnimate && _ticker.isActive) {
      _ticker.stop();
      _lastTickerElapsed = null;
    }
  }

  void _addNewDanmaku(double currentTime) {
    for (int i = _lastProcessedIndex; i < widget.danmakuList.length; i++) {
      final danmaku = widget.danmakuList[i];
      if (danmaku.time > currentTime + 0.08) break;
      if (danmaku.time < currentTime - 0.5) {
        _lastProcessedIndex = i + 1;
        continue;
      }
      _addDanmakuItem(danmaku, currentTime);
      _lastProcessedIndex = i + 1;
    }
  }

  void _addDanmakuItem(Danmaku danmaku, double spawnSec) {
    if (!widget.config.enabled || _canvasSize.isEmpty) return;

    final tempItem = _DanmakuItem(
      danmaku: danmaku,
      spawnTimeSec: spawnSec,
    )..ensurePainter(widget.config.fontSize, widget.config.opacity);

    _DanmakuTrack? track;
    switch (danmaku.type) {
      case DanmakuType.scroll:
        track = _findAvailableScrollTrack();
        break;
      case DanmakuType.top:
        track = _findAvailableTopTrack();
        break;
      case DanmakuType.bottom:
        track = _findAvailableBottomTrack();
        break;
    }

    if (track != null) {
      tempItem.track = track;
      tempItem.update(
        _canvasSize.width,
        widget.config.speed,
        _virtualTimeSec,
        widget.config.fontSize,
        widget.config.opacity,
      );
      _activeItems.add(tempItem);
      track.lastItem = tempItem;
    }
  }

  _DanmakuTrack? _findAvailableScrollTrack() {
    final screenHeight = _canvasSize.height;
    final displayHeight = screenHeight * widget.config.displayArea;
    final trackHeight = widget.config.fontSize + 6;
    int maxTracks = (displayHeight / trackHeight).floor();

    if (maxTracks <= 0) return null;
    if (maxTracks > 50) maxTracks = 50;

    final availableIndices = List<int>.generate(maxTracks, (i) => i);

    for (final track in _scrollTracks) {
      if (track.index < maxTracks) {
        if (!track.isAvailable(_canvasSize.width)) {
          availableIndices.remove(track.index);
        } else {
          track.y = track.index * trackHeight + 4;
        }
      }
    }

    if (availableIndices.isEmpty) return null;

    // 优先选择靠上的空闲轨道，同时保留轻微散列感
    final candidateWindow = math.min(availableIndices.length, 4);
    final targetIndex = availableIndices[_random.nextInt(candidateWindow)];

    for (final track in _scrollTracks) {
      if (track.index == targetIndex) return track;
    }

    final created = _DanmakuTrack(
      index: targetIndex,
      y: targetIndex * trackHeight + 4,
    );
    _scrollTracks.add(created);
    return created;
  }

  _DanmakuTrack? _findAvailableTopTrack() {
    final trackHeight = widget.config.fontSize + 10;
    const maxTracks = 4;

    final validAndFree = <_DanmakuTrack>[];
    int maxExistingIndex = -1;

    for (final track in _topTracks) {
      if (track.index < maxTracks) {
        if (track.index > maxExistingIndex) maxExistingIndex = track.index;
        if (track.isAvailableFixed(_virtualTimeSec)) {
          track.y = track.index * trackHeight + 8;
          validAndFree.add(track);
        }
      }
    }

    if (validAndFree.isNotEmpty) {
      validAndFree.sort((a, b) => a.index.compareTo(b.index));
      return validAndFree.first;
    }

    if (maxExistingIndex + 1 < maxTracks) {
      final nextIndex = maxExistingIndex + 1;
      final track = _DanmakuTrack(
        index: nextIndex,
        y: nextIndex * trackHeight + 8,
      );
      _topTracks.add(track);
      return track;
    }

    return null;
  }

  _DanmakuTrack? _findAvailableBottomTrack() {
    final trackHeight = widget.config.fontSize + 10;
    const maxTracks = 4;

    final validAndFree = <_DanmakuTrack>[];
    int maxExistingIndex = -1;

    for (final track in _bottomTracks) {
      if (track.index < maxTracks) {
        if (track.index > maxExistingIndex) maxExistingIndex = track.index;
        if (track.isAvailableFixed(_virtualTimeSec)) {
          track.y = _canvasSize.height - ((track.index + 1) * trackHeight) - 8;
          validAndFree.add(track);
        }
      }
    }

    if (validAndFree.isNotEmpty) {
      validAndFree.sort((a, b) => a.index.compareTo(b.index));
      return validAndFree.first;
    }

    if (maxExistingIndex + 1 < maxTracks) {
      final nextIndex = maxExistingIndex + 1;
      final track = _DanmakuTrack(
        index: nextIndex,
        y: _canvasSize.height - ((nextIndex + 1) * trackHeight) - 8,
      );
      _bottomTracks.add(track);
      return track;
    }

    return null;
  }

  void _updateDanmaku() {
    final w = _canvasSize.width;
    final speed = widget.config.speed;
    final fs = widget.config.fontSize;
    final op = widget.config.opacity;
    for (final item in _activeItems) {
      item.update(w, speed, _virtualTimeSec, fs, op);
    }
  }

  void _removeExpiredDanmaku() {
    _activeItems.removeWhere((item) => item.isExpired(_virtualTimeSec));
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.config.enabled) {
      return const SizedBox.shrink();
    }

    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          _canvasSize = Size(constraints.maxWidth, constraints.maxHeight);
          return RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              painter: _DanmakuCanvasPainter(
                items: _activeItems,
                repaint: _repaint,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DanmakuCanvasPainter extends CustomPainter {
  final List<_DanmakuItem> items;

  _DanmakuCanvasPainter({
    required this.items,
    required Listenable repaint,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    if (items.isEmpty) return;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final painter = item.painter;
      final track = item.track;
      if (painter == null || track == null) continue;
      painter.paint(canvas, Offset(item.x, track.y));
    }
  }

  @override
  bool shouldRepaint(covariant _DanmakuCanvasPainter oldDelegate) => false;
}

/// 弹幕配置
class DanmakuConfig {
  final bool enabled;
  final double opacity;
  final double fontSize;
  final double speed;
  final double displayArea; // 显示区域（0.0-1.0）

  const DanmakuConfig({
    this.enabled = true,
    this.opacity = 0.8,
    this.fontSize = 25.0,
    this.speed = 1.0,
    this.displayArea = 1.0,
  });

  DanmakuConfig copyWith({
    bool? enabled,
    double? opacity,
    double? fontSize,
    double? speed,
    double? displayArea,
  }) {
    return DanmakuConfig(
      enabled: enabled ?? this.enabled,
      opacity: opacity ?? this.opacity,
      fontSize: fontSize ?? this.fontSize,
      speed: speed ?? this.speed,
      displayArea: displayArea ?? this.displayArea,
    );
  }
}

/// 弹幕渲染项（基于视频时钟与精确 TextPainter 宽度测量）
class _DanmakuItem {
  final Danmaku danmaku;
  final double spawnTimeSec;
  _DanmakuTrack? track;

  double x = 0;
  double width = 0;
  TextPainter? painter;
  double? _cachedFontSize;
  double? _cachedOpacity;

  _DanmakuItem({
    required this.danmaku,
    required this.spawnTimeSec,
  });

  void invalidatePainter() {
    painter = null;
  }

  void ensurePainter(double fontSize, double opacity) {
    if (painter != null &&
        _cachedFontSize == fontSize &&
        _cachedOpacity == opacity) {
      return;
    }
    _cachedFontSize = fontSize;
    _cachedOpacity = opacity;
    final clampedAlpha = opacity.clamp(0.0, 1.0);
    final rgb = danmaku.color & 0x00FFFFFF;
    final fgColor = Color(rgb | 0xFF000000).withValues(alpha: clampedAlpha);
    final shadowColor = Colors.black.withValues(alpha: clampedAlpha * 0.9);

    final tp = TextPainter(
      text: TextSpan(
        text: danmaku.content,
        style: TextStyle(
          color: fgColor,
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          shadows: [
            Shadow(
              offset: const Offset(1, 1),
              blurRadius: 2,
              color: shadowColor,
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    painter = tp;
    width = tp.width;
  }

  void update(
    double screenWidth,
    double speed,
    double currentVirtualSec,
    double fontSize,
    double opacity,
  ) {
    ensurePainter(fontSize, opacity);
    final elapsed = (currentVirtualSec - spawnTimeSec).clamp(0.0, 3600.0);
    if (danmaku.type == DanmakuType.scroll) {
      final duration = 12.0 / (speed > 0 ? speed : 1.0);
      final progress = elapsed / duration;
      x = screenWidth - (screenWidth + width) * progress;
    } else {
      x = (screenWidth - width) / 2;
    }
  }

  bool isExpired(double currentVirtualSec) {
    if (danmaku.type == DanmakuType.scroll) {
      return x + width < 0;
    } else {
      return (currentVirtualSec - spawnTimeSec) > 5.0;
    }
  }
}

/// 弹幕轨道
class _DanmakuTrack {
  final int index;
  double y;
  _DanmakuItem? lastItem;

  _DanmakuTrack({
    required this.index,
    required this.y,
  });

  bool isAvailable(double screenWidth) {
    final prev = lastItem;
    if (prev == null) return true;
    return prev.x + prev.width < screenWidth - 48;
  }

  bool isAvailableFixed(double currentVirtualSec) {
    final prev = lastItem;
    if (prev == null) return true;
    return (currentVirtualSec - prev.spawnTimeSec) >= 5.0;
  }
}
