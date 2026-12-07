import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 模拟的是公开 Swift MethodChannel 契约；生产代码没有人为成功/失败开关。
class MockAvHost {
  static int _serial = 0;
  final MethodChannel channel = MethodChannel('bova/avplayer-test-${_serial++}');
  final List<MethodCall> calls = [];
  final Map<int, Map<String, dynamic>> snapshots = {};
  Completer<Map<String, dynamic>>? createGate;
  Completer<Map<String, dynamic>>? prepareGate;
  Completer<void>? seekGate;
  Object? prepareError;
  bool available = true;
  int _nextId = 1;

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      final args = call.arguments is Map ? Map<String, dynamic>.from(call.arguments as Map) : <String, dynamic>{};
      final id = (args['playerId'] as num?)?.toInt();
      switch (call.method) {
        case 'isAvailable': return {'available': available};
        case 'create':
          if (createGate != null) return createGate!.future;
          final next = _nextId++;
          snapshots[next] = {'position': 0.0, 'duration': 600.0, 'width': 1920.0, 'height': 1080.0, 'isPlaying': false, 'isBuffering': false};
          return {'playerId': next, 'textureId': next + 100};
        case 'prepare':
          if (prepareError != null) throw prepareError!;
          if (prepareGate != null) return prepareGate!.future;
          return {'ok': true, 'width': 1920.0, 'height': 1080.0, 'duration': 600.0};
        case 'seek':
          if (seekGate != null) await seekGate!.future;
          snapshots[id]?['position'] = args['seconds'];
          return null;
        case 'play': snapshots[id]?['isPlaying'] = true; return null;
        case 'pause': snapshots[id]?['isPlaying'] = false; return null;
        case 'snapshot': return snapshots[id];
        case 'dispose': return null;
        case 'setVolume':
        case 'setRate': return null;
        case 'selectAudioTrack':
          snapshots[id]?['selectedAudioTrackIndex'] = args['index'];
          return null;
        default: throw MissingPluginException(call.method);
      }
    });
  }

  Future<void> emit(int id, String type, [Map<String, dynamic> extra = const {}]) async {
    final completed = Completer<void>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall('onEvent', {'playerId': id, 'type': type, ...extra})),
      (_) => completed.complete(),
    );
    await completed.future;
  }

  int count(String method, [int? id]) => calls.where((call) => call.method == method && (id == null || (call.arguments as Map?)?['playerId'] == id)).length;

  List<Map<String, dynamic>> arguments(String method) => calls.where((call) => call.method == method).map((call) => Map<String, dynamic>.from(call.arguments as Map)).toList();

  void uninstall() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  }
}
