import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import '../models/network_connection.dart';
import 'ftp_service.dart';
import 'smb_service.dart';

class LocalProxyServer {
  static const int _defaultChunkSize = 4 * 1024 * 1024;
  static const int _mobileChunkSize = 2 * 1024 * 1024;

  HttpServer? _server;
  int _port = 0;
  final Map<String, _ProxySession> _sessions = {};
  final Random _random = Random.secure();

  FTPService? _ftpService;
  SMBService? _smbService;

  bool get isRunning => _server != null;
  int get port => _port;

  Future<void> start({int port = 0}) async {
    if (_server != null) {
      return;
    }

    try {
      final router = Router();
      router.get('/proxy/<sessionId>', _handleProxyRequest);
      router.head('/proxy/<sessionId>', _handleProxyRequest);
      router.get('/health', (Request request) => Response.ok('OK'));

      final handler =
          const Pipeline().addMiddleware(logRequests()).addHandler(router);

      _server = await shelf_io.serve(
        handler,
        InternetAddress.loopbackIPv4,
        port,
      );
      _port = _server!.port;
      print('[ProxyServer] 代理服务器启动成功: http://127.0.0.1:$_port');
    } catch (e) {
      print('[ProxyServer] 启动失败: $e');
      rethrow;
    }
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _port = 0;

    for (final session in _sessions.values) {
      await session.dispose();
    }
    _sessions.clear();
    await _smbService?.disconnect();
    await _ftpService?.disconnect();
    _smbService = null;
    _ftpService = null;
  }

  String _generateToken() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  String createProxyUrl(NetworkConnection connection, String remotePath) {
    final sessionId = _generateToken();

    _sessions[sessionId] = _ProxySession(
      connection: connection,
      remotePath: remotePath,
    );

    return 'http://127.0.0.1:$_port/proxy/$sessionId';
  }

  bool _sameConnection(NetworkConnection? a, NetworkConnection b) {
    if (a == null) return false;
    return a.protocol == b.protocol &&
        a.host == b.host &&
        a.port == b.port &&
        a.username == b.username &&
        a.shareName == b.shareName;
  }

  Future<Response> _handleProxyRequest(
      Request request, String sessionId) async {
    final session = _sessions[sessionId];
    if (session == null) {
      return Response.notFound('Session not found');
    }

    try {
      final range = _parseRangeHeader(request.headers['range']);
      final isHeadRequest = request.method.toUpperCase() == 'HEAD';

      if (session.connection.protocol == NetworkProtocol.smb) {
        return await _handleSmbRequest(
          request: request,
          session: session,
          range: range,
          isHeadRequest: isHeadRequest,
        );
      }

      if (session.connection.protocol == NetworkProtocol.ftp) {
        return await _handleFtpRequest(
          session: session,
          range: range,
          isHeadRequest: isHeadRequest,
        );
      }

      return Response.internalServerError(body: 'Unsupported protocol');
    } catch (e) {
      print('[ProxyServer] 处理请求失败: $e');
      return Response.internalServerError(body: 'Error: $e');
    }
  }

  Future<Response> _handleSmbRequest({
    required Request request,
    required _ProxySession session,
    required _ByteRange? range,
    required bool isHeadRequest,
  }) async {
    _smbService ??= SMBService();
    if (!_smbService!.isConnected ||
        !_sameConnection(_smbService!.currentConnection, session.connection)) {
      await _smbService!.disconnect();
      final connected = await _smbService!.connect(session.connection);
      if (!connected) {
        return Response.internalServerError(body: 'SMB connect failed');
      }
    }

    if (_smbService!.supportsNativeStreaming) {
      final file = _smbService!.getNativeFile(session.remotePath);
      if (file == null || !await file.exists()) {
        return Response.notFound('File not found');
      }

      final totalSize = await file.length();
      if (totalSize <= 0) {
        return Response.ok(const <int>[], headers: {
          'Content-Type': _getMimeType(session.remotePath),
          'Content-Length': '0',
        });
      }
      final start = (range?.start ?? 0).clamp(0, totalSize - 1);
      final end =
          range?.resolveEnd(totalSize, _defaultChunkSize) ?? (totalSize - 1);
      final contentLength = end >= start ? end - start + 1 : 0;

      final headers = _buildHeaders(
        path: session.remotePath,
        totalSize: totalSize,
        start: start,
        end: end,
        contentLength: contentLength,
        isPartial: range != null,
      );

      if (isHeadRequest) {
        return Response(range == null ? 200 : 206, headers: headers);
      }

      return Response(
        range == null ? 200 : 206,
        body: file.openRead(start, end + 1),
        headers: headers,
      );
    }

    // Android SMB：强制对开放区间 Range: bytes=0- 进行 2MB 分片截断，防止 >2GB Int 溢出与 OOM
    final start = range?.start ?? 0;
    final cappedEnd = range?.end != null
        ? min(range!.end!, start + _mobileChunkSize - 1)
        : (start + _mobileChunkSize - 1);

    if (isHeadRequest) {
      final headProbe = await _readSMBFile(session.remotePath, 0, 0);
      final totalSize = headProbe['totalSize'] as int;
      final end = totalSize > 0 ? min(cappedEnd, totalSize - 1) : 0;
      final contentLength =
          range == null ? totalSize : max(0, end - start + 1);
      final headers = _buildHeaders(
        path: session.remotePath,
        totalSize: totalSize,
        start: start,
        end: totalSize > 0 ? (range == null ? totalSize - 1 : end) : 0,
        contentLength: contentLength,
        isPartial: range != null,
      );
      return Response(range == null ? 200 : 206, headers: headers);
    }

    final dataResult = await _readSMBFile(
      session.remotePath,
      start,
      cappedEnd,
    );
    final data = dataResult['data'] as List<int>;
    final totalSize = dataResult['totalSize'] as int;
    final actualEnd = data.isEmpty ? start : (start + data.length - 1);
    final isPartial = range != null || actualEnd < totalSize - 1;
    final headers = _buildHeaders(
      path: session.remotePath,
      totalSize: totalSize,
      start: start,
      end: actualEnd,
      contentLength: data.length,
      isPartial: isPartial,
    );

    return Response(
      isPartial ? 206 : 200,
      body: Stream.value(data),
      headers: headers,
    );
  }

  Future<Response> _handleFtpRequest({
    required _ProxySession session,
    required _ByteRange? range,
    required bool isHeadRequest,
  }) async {
    _ftpService ??= FTPService();
    if (!_ftpService!.isConnected ||
        !_sameConnection(_ftpService!.currentConnection, session.connection)) {
      await _ftpService!.disconnect();
      final connected = await _ftpService!.connect(session.connection);
      if (!connected) {
        return Response.internalServerError(body: 'FTP connect failed');
      }
    }

    final cachedFile = await session.ensureFtpCacheFile(_ftpService!);
    final totalSize = await cachedFile.length();
    if (totalSize <= 0) {
      return Response.ok(const <int>[], headers: {
        'Content-Type': _getMimeType(session.remotePath),
        'Content-Length': '0',
      });
    }

    final start = (range?.start ?? 0).clamp(0, totalSize - 1);
    final end =
        range?.resolveEnd(totalSize, _defaultChunkSize) ?? (totalSize - 1);
    final contentLength = end >= start ? end - start + 1 : 0;
    final headers = _buildHeaders(
      path: session.remotePath,
      totalSize: totalSize,
      start: start,
      end: end,
      contentLength: contentLength,
      isPartial: range != null,
    );

    if (isHeadRequest) {
      return Response(range == null ? 200 : 206, headers: headers);
    }

    return Response(
      range == null ? 200 : 206,
      body: cachedFile.openRead(start, end + 1),
      headers: headers,
    );
  }

  Map<String, String> _buildHeaders({
    required String path,
    required int totalSize,
    required int start,
    required int end,
    required int contentLength,
    required bool isPartial,
  }) {
    final headers = <String, String>{
      'Content-Type': _getMimeType(path),
      'Accept-Ranges': 'bytes',
      'Content-Length': contentLength.toString(),
      'Cache-Control': 'no-store',
      'Connection': 'keep-alive',
    };

    if (isPartial && totalSize > 0) {
      headers['Content-Range'] = 'bytes $start-$end/$totalSize';
    }

    return headers;
  }

  _ByteRange? _parseRangeHeader(String? rangeHeader) {
    if (rangeHeader == null || rangeHeader.isEmpty) return null;
    final match = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(rangeHeader);
    if (match == null) return null;
    final start = int.tryParse(match.group(1) ?? '');
    final endText = match.group(2);
    final end =
        endText == null || endText.isEmpty ? null : int.tryParse(endText);
    if (start == null) return null;
    return _ByteRange(start: start, end: end);
  }

  Future<Map<String, dynamic>> _readSMBFile(
    String remotePath,
    int? start,
    int? end,
  ) async {
    final result = await _smbService!.readFileBytes(
      remotePath,
      start: start,
      end: end,
    );
    return {
      'data': result['data'],
      'totalSize': result['totalSize'],
    };
  }

  String _getMimeType(String path) {
    final ext = path.toLowerCase().split('.').last;
    switch (ext) {
      case 'mp4':
      case 'm4v':
        return 'video/mp4';
      case 'mkv':
        return 'video/x-matroska';
      case 'avi':
        return 'video/x-msvideo';
      case 'mov':
        return 'video/quicktime';
      case 'wmv':
        return 'video/x-ms-wmv';
      case 'flv':
        return 'video/x-flv';
      case 'webm':
        return 'video/webm';
      case 'mp3':
        return 'audio/mpeg';
      case 'flac':
        return 'audio/flac';
      case 'wav':
        return 'audio/wav';
      case 'aac':
        return 'audio/aac';
      default:
        return 'application/octet-stream';
    }
  }
}

class _ProxySession {
  _ProxySession({
    required this.connection,
    required this.remotePath,
  });

  final NetworkConnection connection;
  final String remotePath;
  File? _ftpCacheFile;
  Future<File>? _ftpDownloadFuture;

  Future<File> ensureFtpCacheFile(FTPService ftpService) {
    if (_ftpCacheFile != null && _ftpCacheFile!.existsSync()) {
      return Future.value(_ftpCacheFile!);
    }
    return _ftpDownloadFuture ??= () async {
      final safeName = remotePath
          .split('/')
          .last
          .replaceAll(RegExp(r'[^a-zA-Z0-9._\u4e00-\u9fa5-]'), '_');
      final tempFile = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}bova_ftp_${DateTime.now().microsecondsSinceEpoch}_$safeName',
      );
      await ftpService.downloadFile(remotePath, tempFile.path);
      _ftpCacheFile = tempFile;
      return tempFile;
    }();
  }

  Future<void> dispose() async {
    final f = _ftpCacheFile;
    _ftpCacheFile = null;
    _ftpDownloadFuture = null;
    if (f != null && await f.exists()) {
      try {
        await f.delete();
      } catch (_) {}
    }
  }
}

class _ByteRange {
  const _ByteRange({required this.start, this.end});

  final int start;
  final int? end;

  int resolveEnd(int totalSize, int fallbackChunkSize) {
    if (end != null) {
      return end!.clamp(start, totalSize - 1);
    }
    final target = start + fallbackChunkSize - 1;
    return target.clamp(start, totalSize - 1);
  }
}
