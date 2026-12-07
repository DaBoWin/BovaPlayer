import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

class QuarkStreamTarget {
  String url;
  Map<String, String> headers;
  final String fileName;
  final bool isGuestProfile;
  final int? preferredChunkSizeBytes;
  final int? preferredConcurrency;
  final Future<QuarkStreamTarget?> Function()? onRefresh;

  QuarkStreamTarget({
    required this.url,
    required this.headers,
    required this.fileName,
    this.isGuestProfile = false,
    this.preferredChunkSizeBytes,
    this.preferredConcurrency,
    this.onRefresh,
  });
}

/// Multi-threaded HTTP Range prefetching proxy for Quark Drive CDN streams.
/// Splits upstream downloads into parallel 2 MB Range chunks with a sliding
/// lookahead window so 4K DV/HDR streams feed AVPlayer and MDK smoothly.
class QuarkProxyServer {
  QuarkProxyServer._();

  static final QuarkProxyServer instance = QuarkProxyServer._();

  static bool get isMobilePlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static int get maxActiveStreams => isMobilePlatform ? 3 : 6;
  static int get defaultGuestChunkSizeKb => isMobilePlatform ? 512 : 256;
  static int get defaultGuestConcurrency => isMobilePlatform ? 32 : 112;
  static int get maxCacheBudgetBytes =>
      isMobilePlatform ? (48 * 1024 * 1024) : (128 * 1024 * 1024);

  int _chunkSizeBytes = 1024 * 1024; // 会员默认 1024 KB (1 MB)
  int _maxConcurrentChunks = 10; // 会员默认 10 线程
  int _guestChunkSizeBytes = defaultGuestChunkSizeKb * 1024;
  int _guestMaxConcurrentChunks = defaultGuestConcurrency;

  int get chunkSizeKb => _chunkSizeBytes ~/ 1024;
  int get concurrency => _maxConcurrentChunks;
  int get guestChunkSizeKb => _guestChunkSizeBytes ~/ 1024;
  int get guestConcurrency => _guestMaxConcurrentChunks;

  /// 更新会员与免登两套配置，并立即热更新所有正在播放中的活跃流会话！
  void configure({
    int? chunkSizeKb,
    int? concurrency,
    int? guestChunkSizeKb,
    int? guestConcurrency,
  }) {
    if (chunkSizeKb != null) {
      _chunkSizeBytes = chunkSizeKb.clamp(128, 8192) * 1024;
    }
    if (concurrency != null) {
      _maxConcurrentChunks = concurrency.clamp(1, 160);
    }
    if (guestChunkSizeKb != null) {
      _guestChunkSizeBytes = guestChunkSizeKb.clamp(128, 8192) * 1024;
    }
    if (guestConcurrency != null) {
      _guestMaxConcurrentChunks = guestConcurrency.clamp(1, 160);
    }

    // 实时同步到所有正在播放的视频流会话，无需重新打开视频立即生效！
    for (final session in _sessions.values) {
      if (session.target.isGuestProfile) {
        session.updateLiveConfig(
          newChunkSize: _guestChunkSizeBytes,
          newConcurrency: _guestMaxConcurrentChunks,
        );
      } else {
        session.updateLiveConfig(
          newChunkSize: _chunkSizeBytes,
          newConcurrency: _maxConcurrentChunks,
        );
      }
    }
  }

  HttpServer? _server;
  int? _port;
  Future<int>? _startFuture;
  final LinkedHashMap<String, _QuarkStreamSession> _sessions = LinkedHashMap();
  final LinkedHashMap<String, _LazyEpisodeDescriptor> _lazyEpisodes =
      LinkedHashMap();

  int? get port => _port;

  Future<int> ensureStarted() async {
    if (_port != null && _server != null) return _port!;
    return _startFuture ??= _startInternal();
  }

  Future<int> _startInternal() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    _port = server.port;
    server.listen(_handleHttpRequest, onError: (_) {});
    return _port!;
  }

  Future<String> registerStream(QuarkStreamTarget target) async {
    final port = await ensureStarted();
    while (_sessions.length >= maxActiveStreams) {
      final oldestKey = _sessions.keys.first;
      final removed = _sessions.remove(oldestKey);
      removed?.dispose();
    }
    final id =
        '${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(99999)}';
    final defaultChunk =
        target.isGuestProfile ? _guestChunkSizeBytes : _chunkSizeBytes;
    final defaultConc = target.isGuestProfile
        ? _guestMaxConcurrentChunks
        : _maxConcurrentChunks;
    final session = _QuarkStreamSession(
      id: id,
      target: target,
      chunkSize: target.preferredChunkSizeBytes ?? defaultChunk,
      concurrency: target.preferredConcurrency ?? defaultConc,
    );
    await session.probeTotalSize();
    session.warmInitialWindow();
    _sessions[id] = session;

    final safeName = Uri.encodeComponent(
      target.fileName.isEmpty ? 'video.mp4' : target.fileName,
    );
    return 'http://127.0.0.1:$port/quark/$id/$safeName';
  }

  /// 向已启动的代理流会话动态挂载额外的独立游客会话镜像节点（多会话条带化并发提速至 10MB/s+）。
  void addStreamMirror(
    String proxyUrl, {
    required String url,
    required Map<String, String> headers,
  }) {
    final parsed = Uri.tryParse(proxyUrl);
    if (parsed == null ||
        parsed.pathSegments.length < 2 ||
        parsed.pathSegments[0] != 'quark') {
      return;
    }
    final session = _sessions[parsed.pathSegments[1]];
    session?.addMirrorEndpoint(url: url, headers: headers);
  }

  /// 注册单连接直传代理（不启用多线程分片，仅负责注入防盗链 Cookie/UA、跟随跨域重定向并在 403 时自动重签）。
  Future<String> registerSingleStream({
    required String url,
    required Map<String, String> headers,
    required String fileName,
    Future<({String url, Map<String, String> headers})> Function()? onRefresh,
  }) async {
    final port = await ensureStarted();
    while (_lazyEpisodes.length >= 500) {
      _lazyEpisodes.remove(_lazyEpisodes.keys.first);
    }
    final id =
        '${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(999999)}';
    final desc = _LazyEpisodeDescriptor(
      id: id,
      fileName: fileName,
      resolve: onRefresh ?? () async => (url: url, headers: headers),
      multiThread: false,
      initialResolved: (url: url, headers: headers),
    );
    _lazyEpisodes[id] = desc;
    final safeName = Uri.encodeComponent(
      fileName.trim().isEmpty ? 'video.mp4' : fileName.trim(),
    );
    return 'http://127.0.0.1:$port/lazy/$id/$safeName';
  }
  /// [multiThread] 为 false 时（如 UC / 123 免配置直连源），使用单连接透传而非多线程分片。
  Future<String> registerLazyEpisode({
    required String fileName,
    required Future<({String url, Map<String, String> headers})> Function()
        resolve,
    bool multiThread = true,
  }) async {
    final port = await ensureStarted();
    while (_lazyEpisodes.length >= 500) {
      _lazyEpisodes.remove(_lazyEpisodes.keys.first);
    }
    final id =
        '${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(999999)}';
    _lazyEpisodes[id] = _LazyEpisodeDescriptor(
      id: id,
      fileName: fileName,
      resolve: resolve,
      multiThread: multiThread,
    );
    final safeName = Uri.encodeComponent(
      fileName.trim().isEmpty ? 'video.mp4' : fileName.trim(),
    );
    return 'http://127.0.0.1:$port/lazy/$id/$safeName';
  }

  Future<void> stop() async {
    for (final s in _sessions.values) {
      s.dispose();
    }
    _sessions.clear();
    _lazyEpisodes.clear();
    await _server?.close(force: true);
    _server = null;
    _port = null;
    _startFuture = null;
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    final segments = request.uri.pathSegments;
    if (segments.length >= 2 && segments[0] == 'lazy') {
      await _handleLazyRequest(request, segments[1]);
      return;
    }
    if (segments.length < 2 || segments[0] != 'quark') {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final session = _sessions[segments[1]];
    if (session == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    try {
      await session.serve(request);
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _handleLazyRequest(HttpRequest request, String lazyId) async {
    final descriptor = _lazyEpisodes[lazyId];
    if (descriptor == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    try {
      var resolved = await descriptor.ensureResolved();
      // 若底层已注册到本服务的 /quark/<streamId>/... 或 /lazy/<otherId>/...，直接内存转发
      final parsedUri = Uri.tryParse(resolved.url);
      if (parsedUri != null &&
          parsedUri.host == '127.0.0.1' &&
          parsedUri.port == _port &&
          parsedUri.pathSegments.length >= 2) {
        if (parsedUri.pathSegments[0] == 'lazy' &&
            parsedUri.pathSegments[1] != lazyId) {
          await _handleLazyRequest(request, parsedUri.pathSegments[1]);
          return;
        }
        if (parsedUri.pathSegments[0] == 'quark') {
          var targetSession = _sessions[parsedUri.pathSegments[1]];
          if (targetSession == null) {
            descriptor.invalidate();
            resolved = await descriptor.ensureResolved();
            final retryUri = Uri.tryParse(resolved.url);
            if (retryUri != null &&
                retryUri.pathSegments.length >= 2 &&
                retryUri.pathSegments[0] == 'quark') {
              targetSession = _sessions[retryUri.pathSegments[1]];
            }
          }
          if (targetSession != null) {
            await targetSession.serve(request);
            return;
          }
        }
      }

      // 若是无鉴权头的 m3u8 流，或标记为无需多线程且无自定义 Header 的直链，直接 302 跳转
      if (resolved.headers.isEmpty &&
          (!descriptor.multiThread ||
              resolved.url.toLowerCase().contains('.m3u8'))) {
        request.response.statusCode = HttpStatus.found;
        request.response.headers.set(HttpHeaders.locationHeader, resolved.url);
        await request.response.close();
        return;
      }

      // UC / 123 等免配置网盘：使用轻量单连接 HTTP Range 透传（附带游客 __pugs Cookie / UA，不启用多线程分片）
      if (!descriptor.multiThread) {
        await _serveSingleStreamPassthrough(request, descriptor, resolved);
        return;
      }

      // 夸克等需要多线程分片加速的源：挂载进多线程分片会话池
      var directSession = descriptor.directSessionId != null
          ? _sessions[descriptor.directSessionId!]
          : null;
      if (directSession == null) {
        final proxyUrl = await registerStream(
          QuarkStreamTarget(
            url: resolved.url,
            headers: resolved.headers,
            fileName: descriptor.fileName,
            onRefresh: () async {
              descriptor.invalidate();
              final next = await descriptor.ensureResolved();
              return QuarkStreamTarget(
                url: next.url,
                headers: next.headers,
                fileName: descriptor.fileName,
              );
            },
          ),
        );
        final u = Uri.parse(proxyUrl);
        descriptor.directSessionId = u.pathSegments[1];
        directSession = _sessions[descriptor.directSessionId!];
      }
      if (directSession != null) {
        await directSession.serve(request);
        return;
      }

      request.response.statusCode = HttpStatus.found;
      request.response.headers.set(HttpHeaders.locationHeader, resolved.url);
      await request.response.close();
    } catch (e) {
      descriptor.invalidate();
      try {
        request.response.statusCode = HttpStatus.badGateway;
        request.response.write('Lazy episode resolution failed: $e');
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _serveSingleStreamPassthrough(
    HttpRequest request,
    _LazyEpisodeDescriptor descriptor,
    ({String url, Map<String, String> headers}) resolved,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 30);
    try {
      var current = resolved;
      for (var attempt = 0; attempt < 2; attempt++) {
        final upReq = await client.openUrl(
          request.method,
          Uri.parse(current.url),
        );
        current.headers.forEach((k, v) => upReq.headers.set(k, v));
        final range = request.headers.value(HttpHeaders.rangeHeader);
        if (range != null) {
          upReq.headers.set(HttpHeaders.rangeHeader, range);
        }
        final upResp = await upReq.close();
        if ((upResp.statusCode == 403 || upResp.statusCode == 412) &&
            attempt == 0) {
          await upResp.drain<void>();
          descriptor.invalidate();
          current = await descriptor.ensureResolved();
          continue;
        }
        final resp = request.response;
        resp.statusCode = upResp.statusCode;
        final ct = upResp.headers.value(HttpHeaders.contentTypeHeader);
        if (ct != null) resp.headers.set(HttpHeaders.contentTypeHeader, ct);
        final cr = upResp.headers.value(HttpHeaders.contentRangeHeader);
        if (cr != null) resp.headers.set(HttpHeaders.contentRangeHeader, cr);
        resp.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        if (upResp.contentLength > 0) {
          resp.contentLength = upResp.contentLength;
        }
        if (request.method.toUpperCase() == 'HEAD') {
          await upResp.drain<void>();
          await resp.close();
        } else {
          await upResp.pipe(resp);
        }
        return;
      }
    } finally {
      client.close(force: false);
    }
  }
}

class _LazyEpisodeDescriptor {
  _LazyEpisodeDescriptor({
    required this.id,
    required this.fileName,
    required this.resolve,
    this.multiThread = true,
    ({String url, Map<String, String> headers})? initialResolved,
  }) : _future =
            initialResolved != null ? Future.value(initialResolved) : null;

  final String id;
  final String fileName;
  final Future<({String url, Map<String, String> headers})> Function() resolve;
  final bool multiThread;
  Future<({String url, Map<String, String> headers})>? _future;
  String? directSessionId;

  Future<({String url, Map<String, String> headers})> ensureResolved() {
    return _future ??= resolve();
  }

  void invalidate() {
    _future = null;
    directSessionId = null;
  }
}

class _QuarkStreamSession {
  static int _computePrefetchAhead(int concurrency) {
    if (QuarkProxyServer.isMobilePlatform) {
      return max(concurrency * 2, min(concurrency + 24, 64));
    }
    return max(concurrency * 4, max(concurrency + 48, 32));
  }

  static int _computeMaxCachedChunks(int concurrency, int chunkSize) {
    final safeChunk = max(1, chunkSize);
    final budgetChunks = QuarkProxyServer.maxCacheBudgetBytes ~/ safeChunk;
    if (QuarkProxyServer.isMobilePlatform) {
      return max(16, min(concurrency + 24, max(budgetChunks, 32)));
    }
    return max(concurrency + 72, budgetChunks);
  }

  _QuarkStreamSession({
    required this.id,
    required this.target,
    required int chunkSize,
    required int concurrency,
  })  : _chunkSize = chunkSize,
        _concurrency = concurrency,
        _prefetchAhead = _computePrefetchAhead(concurrency),
        _maxCachedChunks = _computeMaxCachedChunks(concurrency, chunkSize) {
    _endpoints.add((url: target.url, headers: target.headers));
    _clients.add(_createConfiguredHttpClient());
  }

  int get chunkSize => _chunkSize;
  int get concurrency => _concurrency;
  int get prefetchAhead => _prefetchAhead;
  int get maxCachedChunks => _maxCachedChunks;

  HttpClient _createConfiguredHttpClient() {
    final maxConns = QuarkProxyServer.isMobilePlatform
        ? min(64, max(16, _concurrency + 8))
        : max(36, _concurrency + 8);
    return HttpClient()
      ..autoUncompress = false
      ..maxConnectionsPerHost = maxConns
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 45);
  }

  /// 热更新正在播放会话的并发线程数与预取窗口（分片大小在下次新 Range 请求空闲时无损切换）。
  void updateLiveConfig({
    required int newChunkSize,
    required int newConcurrency,
  }) {
    if (_disposed) return;
    _pendingChunkSize = newChunkSize;
    if (_waiters.isEmpty && _inFlight.isEmpty && newChunkSize != _chunkSize) {
      final prevByteOffset = _latestReadChunk * _chunkSize;
      _chunkSize = newChunkSize;
      _chunkCache.clear();
      _pendingQueue.clear();
      _latestReadChunk = prevByteOffset ~/ _chunkSize;
    }
    _concurrency = newConcurrency;
    _prefetchAhead = _computePrefetchAhead(newConcurrency);
    _maxCachedChunks = _computeMaxCachedChunks(newConcurrency, _chunkSize);
    final maxConns = QuarkProxyServer.isMobilePlatform
        ? min(64, max(16, _concurrency + 8))
        : max(36, _concurrency + 8);
    for (final c in _clients) {
      c.maxConnectionsPerHost = maxConns;
    }
    final total = _totalSize;
    if (total != null && total > 0) {
      _pruneStalePendingChunks(_latestReadChunk, total);
      _schedulePrefetch(_latestReadChunk, total);
    }
  }

  void addMirrorEndpoint({
    required String url,
    required Map<String, String> headers,
  }) {
    if (_disposed || url.isEmpty) return;
    _endpoints.add((url: url, headers: headers));
    _clients.add(_createConfiguredHttpClient());
    final total = _totalSize;
    if (total != null && total > 0) {
      _schedulePrefetch(_latestReadChunk, total);
    }
  }

  void warmInitialWindow() {
    final total = _totalSize;
    if (total == null || total <= 0 || _disposed) return;
    final maxChunk = (total - 1) ~/ chunkSize;
    final warmCount = min(maxChunk + 1, max(concurrency * 3, 28));
    for (var i = 0; i < warmCount; i++) {
      if (!_chunkCache.containsKey(i) &&
          !_inFlight.containsKey(i) &&
          !_pendingQueue.contains(i)) {
        _pendingQueue.addLast(i);
      }
    }
    _pumpWorkers(total);
  }

  final String id;
  final QuarkStreamTarget target;
  int _chunkSize;
  int? _pendingChunkSize;
  int _concurrency;
  int _prefetchAhead;
  int _maxCachedChunks;
  final List<({String url, Map<String, String> headers})> _endpoints = [];
  final List<HttpClient> _clients = [];
  HttpClient get _httpClient => _clients.first;

  int? _totalSize;
  bool _disposed = false;
  Future<void>? _refreshFuture;

  final Map<int, Uint8List> _chunkCache = {};
  final Map<int, Future<Uint8List>> _inFlight = {};
  final Queue<int> _pendingQueue = Queue<int>();
  int _activeWorkers = 0;
  final Map<int, Completer<Uint8List>> _waiters = {};
  int _latestReadChunk = 0;

  String get _contentType {
    final lower = target.fileName.toLowerCase();
    if (lower.endsWith('.mkv')) return 'video/x-matroska';
    if (lower.endsWith('.mov')) return 'video/quicktime';
    if (lower.endsWith('.ts') || lower.endsWith('.m2ts')) return 'video/mp2t';
    if (lower.endsWith('.webm')) return 'video/webm';
    if (lower.endsWith('.flv')) return 'video/x-flv';
    if (lower.endsWith('.avi')) return 'video/x-msvideo';
    if (lower.endsWith('.m3u8')) return 'application/vnd.apple.mpegurl';
    return 'video/mp4';
  }

  Future<void> probeTotalSize() async {
    if (_totalSize != null) return;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final req = await _httpClient.openUrl('GET', Uri.parse(target.url));
        target.headers.forEach((k, v) => req.headers.set(k, v));
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
        final resp = await req.close().timeout(const Duration(seconds: 10));
        await resp.drain<void>();
        if ((resp.statusCode == 403 || resp.statusCode == 412) &&
            target.onRefresh != null &&
            attempt == 0) {
          await _refreshUpstream();
          continue;
        }
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          return;
        }
        final contentRange = resp.headers.value(HttpHeaders.contentRangeHeader);
        if (contentRange != null) {
          final slash = contentRange.lastIndexOf('/');
          if (slash != -1) {
            final parsed =
                int.tryParse(contentRange.substring(slash + 1).trim());
            if (parsed != null && parsed > 0) {
              _totalSize = parsed;
              return;
            }
          }
        }
        if (resp.contentLength > 1) {
          _totalSize = resp.contentLength;
        }
        return;
      } catch (_) {
        return;
      }
    }
  }

  Future<void> serve(HttpRequest request) async {
    if (_totalSize == null) {
      await probeTotalSize();
    }
    final total = _totalSize;
    final response = request.response;
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    response.headers.set(HttpHeaders.contentTypeHeader, _contentType);

    if (total == null || total <= 0) {
      // Fallback straight pass-through when size unknown
      await _passthrough(request);
      return;
    }

    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    var start = 0;
    var end = total - 1;
    var isPartial = false;

    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      isPartial = true;
      final spec = rangeHeader.substring('bytes='.length).split(',').first.trim();
      final dash = spec.indexOf('-');
      if (dash != -1) {
        final sStr = spec.substring(0, dash).trim();
        final eStr = spec.substring(dash + 1).trim();
        if (sStr.isEmpty && eStr.isNotEmpty) {
          final suffix = int.tryParse(eStr) ?? 0;
          start = max(0, total - suffix);
          end = total - 1;
        } else {
          start = int.tryParse(sStr) ?? 0;
          end = eStr.isEmpty ? total - 1 : min(total - 1, int.tryParse(eStr) ?? (total - 1));
        }
      }
    }

    if (start < 0 || start >= total || end < start) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
      await response.close();
      return;
    }

    final length = end - start + 1;
    response.statusCode =
        isPartial ? HttpStatus.partialContent : HttpStatus.ok;
    response.contentLength = length;
    if (isPartial) {
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$total',
      );
    }

    if (request.method.toUpperCase() == 'HEAD') {
      await response.close();
      return;
    }

    if (_pendingChunkSize != null &&
        _pendingChunkSize != _chunkSize &&
        _waiters.isEmpty &&
        _inFlight.isEmpty) {
      _chunkSize = _pendingChunkSize!;
      _pendingChunkSize = null;
      _chunkCache.clear();
      _pendingQueue.clear();
      _latestReadChunk = start ~/ _chunkSize;
    }

    // 识别 FFmpeg 在起播阶段对文件末尾索引表（MKV Cues / MP4 moov）的探测请求：
    // 仅高优拉取尾部块，不清空主播放头正在并发下载的预取队列！
    final isTailMetadataProbe = start > total - 8 * 1024 * 1024 &&
        (end - start) < 4 * 1024 * 1024 &&
        _latestReadChunk * chunkSize < total ~/ 2;

    var cursor = start;
    var writtenChunks = 0;
    while (cursor <= end && !_disposed) {
      final chunkIndex = cursor ~/ chunkSize;
      if (!isTailMetadataProbe) {
        final jumped = (chunkIndex - _latestReadChunk).abs() > 3;
        _latestReadChunk = chunkIndex;
        if (jumped) {
          _pruneStalePendingChunks(chunkIndex, total);
        }
        _schedulePrefetch(chunkIndex, total);
      }

      final chunkData = await _getChunk(chunkIndex, total);
      final offsetInChunk = cursor - (chunkIndex * chunkSize);
      final available = chunkData.length - offsetInChunk;
      if (available <= 0) break;
      final toWrite = min(available, end - cursor + 1);
      try {
        response.add(
          Uint8List.sublistView(chunkData, offsetInChunk, offsetInChunk + toWrite),
        );
        writtenChunks++;
        if (writtenChunks % 4 == 0) {
          await response.flush();
        }
      } catch (_) {
        // Downstream player closed socket (e.g. seek)
        break;
      }
      cursor += toWrite;
    }

    try {
      await response.flush();
      await response.close();
    } catch (_) {}
  }

  Future<void> _passthrough(HttpRequest request) async {
    final upReq = await _httpClient.openUrl(
      request.method,
      Uri.parse(target.url),
    );
    target.headers.forEach((k, v) => upReq.headers.set(k, v));
    final range = request.headers.value(HttpHeaders.rangeHeader);
    if (range != null) upReq.headers.set(HttpHeaders.rangeHeader, range);

    final upResp = await upReq.close();
    request.response.statusCode = upResp.statusCode;
    final cr = upResp.headers.value(HttpHeaders.contentRangeHeader);
    if (cr != null) request.response.headers.set(HttpHeaders.contentRangeHeader, cr);
    if (upResp.contentLength > 0) {
      request.response.contentLength = upResp.contentLength;
    }
    await upResp.pipe(request.response);
  }

  void _pruneStalePendingChunks(int currentChunk, int total) {
    if (_pendingQueue.isEmpty) return;
    final maxAllowed =
        min((total - 1) ~/ chunkSize, currentChunk + prefetchAhead + 2);
    final minAllowed = max(0, currentChunk - 1);
    _pendingQueue.removeWhere((idx) {
      if (_waiters.containsKey(idx)) return false;
      return idx < minAllowed || idx > maxAllowed;
    });
  }

  void _schedulePrefetch(int currentChunk, int total) {
    final maxChunk = (total - 1) ~/ chunkSize;
    for (var i = 1; i <= prefetchAhead; i++) {
      final targetIdx = currentChunk + i;
      if (targetIdx > maxChunk) break;
      if (_chunkCache.containsKey(targetIdx) ||
          _inFlight.containsKey(targetIdx) ||
          _pendingQueue.contains(targetIdx)) {
        continue;
      }
      _pendingQueue.addLast(targetIdx);
    }
    _pumpWorkers(total);
  }

  Future<Uint8List> _getChunk(int chunkIndex, int total) {
    final cached = _chunkCache[chunkIndex];
    if (cached != null) return Future.value(cached);
    final inflight = _inFlight[chunkIndex];
    if (inflight != null) {
      return _raceSlowDemandedChunk(chunkIndex, total, inflight);
    }

    final completer = Completer<Uint8List>();
    _waiters[chunkIndex] = completer;
    _inFlight[chunkIndex] = completer.future;

    // Prioritize demanded chunk at front of queue
    _pendingQueue.remove(chunkIndex);
    _pendingQueue.addFirst(chunkIndex);
    _pumpWorkers(total);
    return _raceSlowDemandedChunk(chunkIndex, total, completer.future);
  }

  Future<Uint8List> _raceSlowDemandedChunk(
    int chunkIndex,
    int total,
    Future<Uint8List> primary,
  ) {
    var settled = false;
    final raceCompleter = Completer<Uint8List>();
    Timer? hedgeTimer;

    primary.then((bytes) {
      if (!settled) {
        settled = true;
        hedgeTimer?.cancel();
        raceCompleter.complete(bytes);
      }
    }).catchError((Object err, StackTrace st) {
      if (!settled) {
        settled = true;
        hedgeTimer?.cancel();
        raceCompleter.completeError(err, st);
      }
    });

    final hedgeDelayMs = concurrency >= 16 ? 8000 : 2500;
    hedgeTimer = Timer(Duration(milliseconds: hedgeDelayMs), () {
      if (settled || _disposed) return;
      _downloadChunk(chunkIndex, total).then((bytes) {
        if (!settled && !_disposed) {
          settled = true;
          _storeChunk(chunkIndex, bytes);
          _completeChunk(chunkIndex, bytes);
          raceCompleter.complete(bytes);
        }
      }).catchError((_) {});
    });

    return raceCompleter.future;
  }

  void _pumpWorkers(int total) {
    while (_activeWorkers < concurrency &&
        _pendingQueue.isNotEmpty &&
        !_disposed) {
      final chunkIdx = _pendingQueue.removeFirst();
      if (_chunkCache.containsKey(chunkIdx)) {
        _completeChunk(chunkIdx, _chunkCache[chunkIdx]!);
        continue;
      }
      _activeWorkers++;
      _downloadChunk(chunkIdx, total).then((bytes) {
        _activeWorkers--;
        _storeChunk(chunkIdx, bytes);
        _completeChunk(chunkIdx, bytes);
        _pumpWorkers(total);
      }).catchError((Object err, StackTrace st) {
        _activeWorkers--;
        _failChunk(chunkIdx, err, st);
        _pumpWorkers(total);
      });
    }
  }

  void _completeChunk(int idx, Uint8List bytes) {
    _inFlight.remove(idx);
    final c = _waiters.remove(idx);
    if (c != null && !c.isCompleted) {
      c.complete(bytes);
    }
  }

  void _failChunk(int idx, Object err, StackTrace st) {
    _inFlight.remove(idx);
    final c = _waiters.remove(idx);
    if (c != null && !c.isCompleted) {
      c.completeError(err, st);
    }
  }

  void _storeChunk(int idx, Uint8List bytes) {
    _chunkCache[idx] = bytes;
    while (_chunkCache.length > maxCachedChunks) {
      // Evict chunk furthest from _latestReadChunk
      int? victim;
      var maxDist = -1;
      for (final k in _chunkCache.keys) {
        if (k == idx) continue;
        final dist = (k - _latestReadChunk).abs();
        if (dist > maxDist) {
          maxDist = dist;
          victim = k;
        }
      }
      if (victim == null) break;
      _chunkCache.remove(victim);
    }
  }

  Future<Uint8List> _downloadChunk(int chunkIndex, int total) async {
    final start = chunkIndex * chunkSize;
    final end = min(total - 1, start + chunkSize - 1);
    final expectedLen = end - start + 1;

    for (var attempt = 0; attempt < 3; attempt++) {
      if (_disposed) throw StateError('Stream disposed');
      try {
        final slotCount = _endpoints.length;
        final slot = (chunkIndex + attempt) % slotCount;
        final ep = _endpoints[slot];
        final client = _clients[slot];
        final req = await client.openUrl('GET', Uri.parse(ep.url));
        ep.headers.forEach((k, v) => req.headers.set(k, v));
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-$end');
        final resp = await req.close().timeout(const Duration(seconds: 20));
        if ((resp.statusCode == 403 || resp.statusCode == 412) &&
            target.onRefresh != null &&
            attempt == 0) {
          await resp.drain<void>();
          await _refreshUpstream();
          continue;
        }
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          await resp.drain<void>();
          throw HttpException('Upstream HTTP ${resp.statusCode}');
        }
        final result = await consolidateHttpClientResponseBytes(
          resp,
          autoUncompress: false,
        ).timeout(const Duration(seconds: 35));
        if (result.length >= expectedLen || resp.statusCode == 200) {
          return result;
        }
        if (attempt == 2) return result;
      } catch (e) {
        if (attempt == 2) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 250 * (attempt + 1)));
      }
    }
    throw StateError('Failed to download chunk $chunkIndex');
  }

  Future<void> _refreshUpstream() async {
    if (_refreshFuture != null) {
      return _refreshFuture!;
    }
    final completer = Completer<void>();
    _refreshFuture = completer.future;
    try {
      final refreshed = await target.onRefresh?.call();
      if (refreshed != null) {
        target.url = refreshed.url;
        target.headers = refreshed.headers;
        if (_endpoints.isNotEmpty) {
          _endpoints[0] = (url: refreshed.url, headers: refreshed.headers);
        }
      }
      completer.complete();
    } catch (e, st) {
      completer.completeError(e, st);
    } finally {
      _refreshFuture = null;
    }
  }

  void dispose() {
    _disposed = true;
    _pendingQueue.clear();
    _chunkCache.clear();
    for (final c in _waiters.values) {
      if (!c.isCompleted) {
        c.completeError(StateError('Stream disposed'));
      }
    }
    _waiters.clear();
    _inFlight.clear();
    for (final c in _clients) {
      c.close(force: true);
    }
  }
}
