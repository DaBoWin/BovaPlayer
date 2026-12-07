import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../core/providers/locale_provider.dart';
import '../core/theme/app_theme.dart';
import '../features/auth/data/repositories/auth_repository_impl.dart';
import '../features/auth/domain/services/auth_service.dart';
import '../features/auth/presentation/providers/auth_provider.dart'
    as auth_provider;
import '../l10n/generated/app_localizations.dart';
import '../player/playback_coordinator.dart';
import '../player/playback_request.dart';
import '../player/playback_router.dart';
import '../unified_player_page.dart';

const String kMainAppWindowType = 'main';
const String kPlayerAppWindowType = 'player';
const String kPlayerWindowChannelName = 'bovaplayer/player_window';

bool get supportsDetachedPlayerWindow =>
    !kIsWeb && (Platform.isMacOS || Platform.isWindows);

class AppWindowArguments {
  const AppWindowArguments({required this.type, this.payload});

  final String type;
  final Map<String, dynamic>? payload;

  factory AppWindowArguments.main() =>
      const AppWindowArguments(type: kMainAppWindowType);

  factory AppWindowArguments.player(DesktopPlayerPayload payload) =>
      AppWindowArguments(type: kPlayerAppWindowType, payload: payload.toJson());

  Map<String, dynamic> toJson() => {
        'type': type,
        if (payload != null) 'payload': payload,
      };

  static AppWindowArguments? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return AppWindowArguments.main();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return AppWindowArguments.main();
      final type = decoded['type'] as String? ?? kMainAppWindowType;
      final payload = decoded['payload'];
      return AppWindowArguments(
        type: type,
        payload: payload is Map<String, dynamic>
            ? payload
            : payload is Map
                ? payload.cast<String, dynamic>()
                : null,
      );
    } catch (_) {
      return AppWindowArguments.main();
    }
  }
}

class DesktopPlayerPayload {
  const DesktopPlayerPayload({
    required this.url,
    required this.title,
    this.httpHeaders,
    this.subtitles,
    this.itemId,
    this.serverUrl,
    this.accessToken,
    this.userId,
    this.startPositionMs,
    this.startTimeTicks,
    this.resumePositionMs,
    this.streamOffsetMs,
    this.bandwidthBps,
    this.profile = const PlaybackProfile(),
    this.autoplay = true,
    this.volume = 1,
    this.playbackRate = 1,
    this.playlist,
    this.playlistIndex,
    this.showMetrics = false,
  });

  final String url;
  final String title;
  final Map<String, String>? httpHeaders;
  final List<Map<String, String>>? subtitles;
  final String? itemId;
  final String? serverUrl;
  final String? accessToken;
  final String? userId;
  final int? startPositionMs;
  final int? startTimeTicks;
  final int? resumePositionMs;
  final int? streamOffsetMs;
  final int? bandwidthBps;
  final PlaybackProfile profile;
  final bool autoplay;
  final double volume;
  final double playbackRate;
  final List<PlaybackPlaylistItem>? playlist;
  final int? playlistIndex;
  final bool showMetrics;

  Duration? get startPosition =>
      startPositionMs == null ? null : Duration(milliseconds: startPositionMs!);

  Map<String, dynamic> toJson() => {
        'url': url,
        'title': title,
        if (httpHeaders != null) 'httpHeaders': httpHeaders,
        if (subtitles != null) 'subtitles': subtitles,
        if (itemId != null) 'itemId': itemId,
        if (serverUrl != null) 'serverUrl': serverUrl,
        if (accessToken != null) 'accessToken': accessToken,
        if (userId != null) 'userId': userId,
        if (startPositionMs != null) 'startPositionMs': startPositionMs,
        if (startTimeTicks != null) 'startTimeTicks': startTimeTicks,
        if (resumePositionMs != null) 'resumePositionMs': resumePositionMs,
        if (streamOffsetMs != null) 'streamOffsetMs': streamOffsetMs,
        if (bandwidthBps != null) 'bandwidthBps': bandwidthBps,
        'profile': profile.toJson(),
        'autoplay': autoplay,
        'volume': volume,
        'playbackRate': playbackRate,
        if (playlist != null && playlist!.isNotEmpty)
          'playlist': playlist!.map((e) => e.toJson()).toList(),
        if (playlistIndex != null) 'playlistIndex': playlistIndex,
        if (showMetrics) 'showMetrics': showMetrics,
      };

  factory DesktopPlayerPayload.fromJson(Map<String, dynamic> json) {
    Map<String, String>? parseStringMap(dynamic value) {
      if (value is Map<String, dynamic>) {
        return value.map((key, value) => MapEntry(key, value.toString()));
      }
      if (value is Map) {
        return value.map(
          (key, value) => MapEntry(key.toString(), value.toString()),
        );
      }
      return null;
    }

    List<Map<String, String>>? parseSubtitleList(dynamic value) {
      if (value is! List) return null;
      return value.map<Map<String, String>>((item) {
        if (item is Map<String, dynamic>) {
          return item.map((key, value) => MapEntry(key, value.toString()));
        }
        if (item is Map) {
          return item.map(
            (key, value) => MapEntry(key.toString(), value.toString()),
          );
        }
        return <String, String>{};
      }).toList();
    }

    final rawPlaylist = json['playlist'];
    return DesktopPlayerPayload(
      url: json['url'] as String? ?? '',
      title: json['title'] as String? ?? 'BovaPlayer',
      httpHeaders: parseStringMap(json['httpHeaders']),
      subtitles: parseSubtitleList(json['subtitles']),
      itemId: json['itemId'] as String?,
      serverUrl: json['serverUrl'] as String?,
      accessToken: json['accessToken'] as String?,
      userId: json['userId'] as String?,
      startPositionMs: (json['startPositionMs'] as num?)?.toInt(),
      startTimeTicks: (json['startTimeTicks'] as num?)?.toInt(),
      resumePositionMs: (json['resumePositionMs'] as num?)?.toInt(),
      streamOffsetMs: (json['streamOffsetMs'] as num?)?.toInt(),
      bandwidthBps: (json['bandwidthBps'] as num?)?.toInt(),
      profile: json['profile'] is Map
          ? PlaybackProfile.fromJson(Map<String, dynamic>.from(json['profile'] as Map))
          : const PlaybackProfile(),
      autoplay: json['autoplay'] != false,
      volume: (json['volume'] as num?)?.toDouble() ?? 1,
      playbackRate: (json['playbackRate'] as num?)?.toDouble() ?? 1,
      playlist: rawPlaylist is List
          ? rawPlaylist
              .whereType<Map>()
              .map((e) =>
                  PlaybackPlaylistItem.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : null,
      playlistIndex: (json['playlistIndex'] as num?)?.toInt(),
      showMetrics: json['showMetrics'] == true,
    );
  }
}

enum PlayerLaunchMode {
  inline,
  detachedWindow,
}

class DesktopPlayerLauncher {
  const DesktopPlayerLauncher._();

  static Future<WindowController?> _findExistingPlayerWindow() async {
    final windows = await WindowController.getAll();
    for (final window in windows) {
      final parsed = AppWindowArguments.tryParse(window.arguments);
      if (parsed?.type == kPlayerAppWindowType) {
        return window;
      }
    }
    return null;
  }

  static Future<PlayerLaunchMode> openPlayer({
    required BuildContext context,
    required String url,
    required String title,
    Map<String, String>? httpHeaders,
    List<Map<String, String>>? subtitles,
    String? itemId,
    String? serverUrl,
    String? accessToken,
    String? userId,
    Duration? startPosition,
    int? startTimeTicks,
    Duration? resumePosition,
    Duration? streamOffset,
    int? bandwidthBps,
    PlaybackProfile profile = const PlaybackProfile(),
    bool autoplay = true,
    double volume = 1,
    double playbackRate = 1,
    List<PlaybackPlaylistItem>? playlist,
    int? playlistIndex,
    bool showMetrics = false,
  }) async {
    if (supportsDetachedPlayerWindow) {
      try {
        final payload = DesktopPlayerPayload(
          url: url,
          title: title,
          httpHeaders: httpHeaders,
          subtitles: subtitles,
          itemId: itemId,
          serverUrl: serverUrl,
          accessToken: accessToken,
          userId: userId,
          startPositionMs: startPosition?.inMilliseconds,
          startTimeTicks: startTimeTicks,
          resumePositionMs: resumePosition?.inMilliseconds,
          streamOffsetMs: streamOffset?.inMilliseconds,
          bandwidthBps: bandwidthBps,
          profile: profile,
          autoplay: autoplay,
          volume: volume,
          playbackRate: playbackRate,
          playlist: playlist,
          playlistIndex: playlistIndex,
          showMetrics: showMetrics,
        );
        final existingWindow = await _findExistingPlayerWindow();
        if (existingWindow != null) {
          try {
            await existingWindow.invokeMethod<void>(
                'playPayload', payload.toJson());
            await existingWindow.show();
            return PlayerLaunchMode.detachedWindow;
          } on PlatformException {
            // Fall through to creating a new window if the existing one is stale.
          } on MissingPluginException {
            // Fall through to creating a new window if the existing one is stale.
          }
        }
        final controller = await WindowController.create(
          WindowConfiguration(
            hiddenAtLaunch: true,
            arguments: jsonEncode(AppWindowArguments.player(payload).toJson()),
          ),
        );
        await controller.show();
        return PlayerLaunchMode.detachedWindow;
      } catch (_) {
        // 若独立子窗口在当前桌面环境初始化失败，自动降级为主窗口内页播放
        if (!context.mounted) return PlayerLaunchMode.inline;
      }
    }

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => UnifiedPlayerPage(
          url: url,
          title: title,
          httpHeaders: httpHeaders,
          subtitles: subtitles,
          itemId: itemId,
          serverUrl: serverUrl,
          accessToken: accessToken,
          userId: userId,
          startPosition: startPosition,
          startTimeTicks: startTimeTicks,
          resumePosition: resumePosition,
          streamOffset: streamOffset,
          bandwidthBps: bandwidthBps,
          profile: profile,
          autoplay: autoplay,
          volume: volume,
          playbackRate: playbackRate,
          playlist: playlist,
          playlistIndex: playlistIndex,
          showMetrics: showMetrics,
        ),
      ),
    );
    return PlayerLaunchMode.inline;
  }
}

WindowOptions mainWindowOptions() => const WindowOptions(
      size: Size(1280, 800),
      minimumSize: Size(800, 600),
      center: true,
      backgroundColor: Color(0xFFF1F3F6),
      skipTaskbar: false,
      titleBarStyle: TitleBarStyle.hidden,
      title: 'BovaPlayer',
    );

WindowOptions playerWindowOptions(DesktopPlayerPayload payload) =>
    WindowOptions(
      size: const Size(1440, 900),
      minimumSize: const Size(960, 540),
      center: true,
      backgroundColor: Colors.black,
      skipTaskbar: false,
      titleBarStyle: TitleBarStyle.hidden,
      windowButtonVisibility: true,
      title: payload.title.isEmpty ? 'BovaPlayer' : payload.title,
    );

class DesktopPlayerWindowApp extends StatefulWidget {
  const DesktopPlayerWindowApp({super.key, required this.payload, this.onCoordinatorCreated});

  final DesktopPlayerPayload payload;
  final ValueChanged<PlaybackCoordinator>? onCoordinatorCreated;

  @override
  State<DesktopPlayerWindowApp> createState() => _DesktopPlayerWindowAppState();
}

class _DesktopPlayerWindowAppState extends State<DesktopPlayerWindowApp> {
  WindowController? _windowController;
  late DesktopPlayerPayload _payload;
  int _payloadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _payload = widget.payload;
    _registerPlayerWindowChannel();
  }

  Future<void> _registerPlayerWindowChannel() async {
    try {
      final controller = await WindowController.fromCurrentEngine();
      if (!mounted) return;
      _windowController = controller;
      await controller.setWindowMethodHandler((call) async {
        switch (call.method) {
          case 'playPayload':
            final arguments = call.arguments;
            if (arguments is! Map) {
              throw ArgumentError('Invalid playPayload arguments: $arguments');
            }
            final nextPayload = DesktopPlayerPayload.fromJson(
              arguments.cast<String, dynamic>(),
            );
            if (!mounted) return null;
            setState(() {
              _payload = nextPayload;
              _payloadGeneration++;
            });
            await windowManager.setTitle(nextPayload.title);
            await windowManager.show();
            await windowManager.focus();
            return null;
          case 'closePlayer':
            // desktop_multi_window 0.3.x 没有 WindowController.close；走宿主的
            // 原有关闭事件，让协调器先停音/释放后再真正关闭窗口。
            await windowManager.close();
            return null;
          default:
            throw MissingPluginException(
              'Not implemented player window method: ${call.method}',
            );
        }
      });
    } catch (_) {
      // Ignore channel registration failures and fall back to standalone window creation.
    }
  }

  @override
  void dispose() {
    unawaited(
        _windowController?.setWindowMethodHandler(null) ?? Future.value());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authRepository = AuthRepositoryImpl();
    final authService = AuthService(authRepository);

    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => auth_provider.AuthProvider(authService),
        ),
        ChangeNotifierProvider(
          create: (_) => LocaleProvider(),
        ),
      ],
      child: Consumer<LocaleProvider>(
        builder: (context, localeProvider, _) => MaterialApp(
          title: _payload.title,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          locale: localeProvider.locale,
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: UnifiedPlayerPage(
            key: ValueKey(_payloadGeneration),
            url: _payload.url,
            title: _payload.title,
            httpHeaders: _payload.httpHeaders,
            subtitles: _payload.subtitles,
            itemId: _payload.itemId,
            serverUrl: _payload.serverUrl,
            accessToken: _payload.accessToken,
            userId: _payload.userId,
            isSubWindow: true,
            startPosition: _payload.startPosition,
            startTimeTicks: _payload.startTimeTicks,
            resumePosition: _payload.resumePositionMs == null ? null : Duration(milliseconds: _payload.resumePositionMs!),
            streamOffset: _payload.streamOffsetMs == null ? null : Duration(milliseconds: _payload.streamOffsetMs!),
            bandwidthBps: _payload.bandwidthBps,
            profile: _payload.profile,
            autoplay: _payload.autoplay,
            volume: _payload.volume,
            playbackRate: _payload.playbackRate,
            playlist: _payload.playlist,
            playlistIndex: _payload.playlistIndex,
            showMetrics: _payload.showMetrics,
            onCoordinatorCreated: widget.onCoordinatorCreated,
          ),
        ),
      ),
    );
  }
}
