import 'package:flutter_test/flutter_test.dart';

import 'package:bova_player_flutter/player/playback_router.dart';
import 'package:bova_player_flutter/player/playback_metrics.dart';

void main() {
  group('MediaContainer 推断', () {
    test('从扩展名识别容器', () {
      expect(MediaContainer.fromUrl('https://a/b.mkv'), MediaContainer.mkv);
      expect(MediaContainer.fromUrl('https://a/b.MP4'), MediaContainer.mp4);
      expect(MediaContainer.fromUrl('https://a/b.mov'), MediaContainer.mov);
      expect(MediaContainer.fromUrl('https://a/b.m3u8'), MediaContainer.hls);
      expect(MediaContainer.fromUrl('https://a/b.avi'), MediaContainer.avi);
    });

    test('忽略查询串', () {
      // Emby 常见形式
      const url = 'https://nas/emby/videos/1/stream.mp4?Static=true&api_key=x';
      expect(MediaContainer.fromUrl(url), MediaContainer.mp4);
    });

    test('无名扩展返回 unknown', () {
      expect(MediaContainer.fromUrl('https://a/noext'), MediaContainer.unknown);
    });
  });

  group('AVFoundation 支持判定', () {
    test('MP4/MOV/M4V/HLS 受支持', () {
      expect(MediaContainer.mp4.avFoundationSupported, isTrue);
      expect(MediaContainer.mov.avFoundationSupported, isTrue);
      expect(MediaContainer.m4v.avFoundationSupported, isTrue);
      expect(MediaContainer.hls.avFoundationSupported, isTrue);
    });

    test('MKV/AVI/TS/RMVB 不受支持', () {
      expect(MediaContainer.mkv.avFoundationSupported, isFalse);
      expect(MediaContainer.avi.avFoundationSupported, isFalse);
      expect(MediaContainer.ts.avFoundationSupported, isFalse);
      expect(MediaContainer.rmvb.avFoundationSupported, isFalse);
    });
  });

  group('PlaybackRouter 路由决策', () {
    test('MKV 在本机路由到 fallback', () {
      // 测试环境非 macOS 时必然 fallback；macOS 上因容器不受支持也是 fallback
      final d = PlaybackRouter.decide('https://a/b.mkv');
      expect(d.route, PlaybackRoute.fallback);
      expect(d.container, MediaContainer.mkv);
    });

    test('SMB 协议路由到 fallback', () {
      final d = PlaybackRouter.decide('smb://nas/a.mp4');
      expect(d.route, PlaybackRoute.fallback);
    });

    test('FTP 协议路由到 fallback', () {
      final d = PlaybackRouter.decide('ftp://host/a.mp4');
      expect(d.route, PlaybackRoute.fallback);
    });

    test('decision 带可读原因', () {
      final d = PlaybackRouter.decide('https://a/b.mkv');
      expect(d.reason, isNotEmpty);
      expect(d.toString(), contains('MDK'));
    });

    test('engineName 映射正确', () {
      expect(PlaybackRoute.native.engineName, 'AVPlayer');
      expect(PlaybackRoute.fallback.engineName, 'MDK');
    });
  });

  group('PlaybackMetrics 指标采集', () {
    test('空采集返回 insufficient', () {
      final m = PlaybackMetrics();
      final r = m.report();
      expect(r.sampleCount, 0);
      expect(r.fpsVerdict.isPass, isFalse);
      expect(r.isAllPass, isFalse);
    });

    test('已知 FPS 与 CPU 达标不掩盖未知 GPU', () {
      final m = PlaybackMetrics();
      for (var i = 0; i < 10; i++) {
        m.addSample(
          frames: 60,
          dropped: 0,
          cpuPercent: 10,
          gpuPercent: -1,
          elapsedMs: 1000,
        );
      }
      final r = m.report();
      expect(r.avgFps, closeTo(60, 0.5));
      expect(r.fpsVerdict.isPass, isTrue);
      expect(r.cpuVerdict.isPass, isTrue);
      expect(r.gpuVerdict.isInsufficient, isTrue);
      expect(r.isAllPass, isFalse, reason: r.summary());
      expect(r.summary(), contains('数据不足'));
    });

    test('低帧率不达标', () {
      final m = PlaybackMetrics();
      for (var i = 0; i < 10; i++) {
        m.addSample(
          frames: 12,
          dropped: 0,
          cpuPercent: 10,
          gpuPercent: -1,
          elapsedMs: 1000,
        );
      }
      final r = m.report();
      expect(r.fpsVerdict.isViolated, isTrue);
      expect(r.violations(), isNotEmpty);
    });

    test('高 CPU 不达标', () {
      final m = PlaybackMetrics();
      for (var i = 0; i < 10; i++) {
        m.addSample(
          frames: 60,
          dropped: 0,
          cpuPercent: 90,
          gpuPercent: -1,
          elapsedMs: 1000,
        );
      }
      final r = m.report();
      expect(r.cpuVerdict.isViolated, isTrue);
    });

    test('环形缓冲有上限', () {
      final m = PlaybackMetrics(capacity: 5);
      for (var i = 0; i < 100; i++) {
        m.addSample(
          frames: 60,
          dropped: 0,
          cpuPercent: 10,
          gpuPercent: -1,
          elapsedMs: 1000,
        );
      }
      expect(m.sampleCount, 5);
    });

    test('样本不足时判 insufficient', () {
      final m = PlaybackMetrics();
      m.addSample(
        frames: 60,
        dropped: 0,
        cpuPercent: 10,
        gpuPercent: -1,
        elapsedMs: 1000,
      );
      final r = m.report();
      expect(r.fpsVerdict, isA<MetricVerdict>());
      expect(r.fpsVerdict.isPass, isFalse);
    });

    test('summary 含关键指标', () {
      final m = PlaybackMetrics();
      m.recordStartup(900);
      for (var i = 0; i < 5; i++) {
        m.addSample(
          frames: 60,
          dropped: 0,
          cpuPercent: 9,
          gpuPercent: -1,
          elapsedMs: 1000,
        );
      }
      final r = m.report();
      final s = r.summary();
      expect(s, contains('FPS'));
      expect(s, contains('CPU'));
      expect(m.startupMs, 900);
    });
  });

  group('BufferPolicy 动态缓冲', () {
    const policy = BufferPolicy();

    test('本地文件不预缓冲', () {
      expect(policy.preferredDuration(1000000, isLocal: true), 0);
    });

    test('弱网加大缓冲', () {
      expect(policy.preferredDuration(2000000), 10.0);
    });

    test('中等带宽', () {
      expect(policy.preferredDuration(15000000), 4.0);
    });

    test('强网缩短缓冲', () {
      expect(policy.preferredDuration(50000000), 1.5);
    });

    test('带宽余量不足时缓冲翻倍', () {
      final d = policy.preferredDurationWithBitrate(20000000, 18000000);
      expect(d, greaterThan(4.0));
    });

    test('余量充足时不翻倍', () {
      final d = policy.preferredDurationWithBitrate(50000000, 10000000);
      expect(d, 1.5);
    });
  });

  group('PerformanceBudget', () {
    test('按分辨率选择预算', () {
      expect(PerformanceBudget.forResolution(width: 3840, height: 2160),
          PerformanceBudget.for4kHevc);
      expect(PerformanceBudget.forResolution(width: 1920, height: 1080),
          PerformanceBudget.for1080p);
    });

    test('4K 丢帧预算更严格但 CPU 预算独立', () {
      expect(PerformanceBudget.for4kHevc.maxDropRate,
          lessThan(PerformanceBudget.for1080p.maxDropRate));
      expect(PerformanceBudget.for4kHevc.maxCpuPercent, 20);
      expect(PerformanceBudget.for1080p.maxCpuPercent, 12);
    });
  });
}
