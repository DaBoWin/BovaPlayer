import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// The API root and credentials accepted by an Emby / Jellyfin server.
class EmbyConnectionSession {
  final String baseUrl;
  final String accessToken;
  final String userId;

  const EmbyConnectionSession({
    required this.baseUrl,
    required this.accessToken,
    required this.userId,
  });
}

/// A stable diagnostic that never includes URLs, response bodies or credentials.
class EmbyConnectionException implements Exception {
  final String code;
  final int? statusCode;

  const EmbyConnectionException(this.code, {this.statusCode});

  @override
  String toString() => statusCode == null
      ? 'EmbyConnectionException($code)'
      : 'EmbyConnectionException($code, statusCode: $statusCode)';
}

/// Authenticates without persisting credentials or probing public endpoints.
///
/// Only an origin-root URL can fall back to `/emby`. An explicitly configured
/// API path is preserved. Each [connect] has one timeout budget, including token
/// validation, password authentication and any path fallback.
class EmbyConnectionService {
  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;
  bool _disposed = false;

  EmbyConnectionService({
    http.Client? client,
    this.timeout = const Duration(seconds: 12),
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null;

  Future<EmbyConnectionSession> connect({
    required String url,
    required String username,
    required String password,
    String? accessToken,
    String? userId,
  }) async {
    final baseUrl = normalizeServerUrl(url);
    if (baseUrl == null) {
      throw const EmbyConnectionException('invalid_url');
    }
    if (_disposed) {
      throw const EmbyConnectionException('network');
    }
    if (timeout <= Duration.zero) {
      throw const EmbyConnectionException('timeout');
    }

    final attempt = _ConnectionAttempt();
    try {
      return await _connect(
        baseUrl: baseUrl,
        username: username,
        password: password,
        accessToken: accessToken,
        userId: userId,
        attempt: attempt,
      ).timeout(timeout, onTimeout: () {
        // Future.timeout does not cancel HTTP. A late response must not start
        // another request, and closing a shared client would break other users.
        attempt.expired = true;
        throw const EmbyConnectionException('timeout');
      });
    } on EmbyConnectionException {
      rethrow;
    } on TimeoutException {
      throw const EmbyConnectionException('timeout');
    } on TlsException {
      throw const EmbyConnectionException('tls');
    } on SocketException {
      throw const EmbyConnectionException('network');
    } on http.ClientException {
      throw const EmbyConnectionException('network');
    } catch (_) {
      throw const EmbyConnectionException('network');
    }
  }

  Future<EmbyConnectionSession> _connect({
    required String baseUrl,
    required String username,
    required String password,
    required String? accessToken,
    required String? userId,
    required _ConnectionAttempt attempt,
  }) async {
    final token = _nonEmptyString(accessToken);
    final id = _nonEmptyString(userId);
    var validateToken = token != null && id != null;
    final bases = [
      baseUrl,
      if (Uri.parse(baseUrl).path.isEmpty) '$baseUrl/emby',
    ];

    for (var index = 0; index < bases.length; index++) {
      final base = bases[index];
      http.Response response;
      if (validateToken) {
        response = await _request(
          'GET',
          '$base/Users/${Uri.encodeComponent(id!)}',
          attempt,
          token: token,
        );
        if (response.statusCode == 401) {
          // Only a rejected token permits password authentication. In
          // particular, forbidden and server/transport failures are final.
          validateToken = false;
        } else {
          if (_isMissingApi(response) && index + 1 < bases.length) {
            continue;
          }
          _requireSuccess(response);
          final data = _decodeMap(response);
          final returnedId = _nonEmptyString(data['Id']);
          if (returnedId == null || returnedId != id) {
            throw EmbyConnectionException(
              'bad_response',
              statusCode: response.statusCode,
            );
          }
          return EmbyConnectionSession(
            baseUrl: base,
            accessToken: token!,
            userId: returnedId,
          );
        }
      }

      response = await _request(
        'POST',
        '$base/Users/AuthenticateByName',
        attempt,
        body: jsonEncode({'Username': username, 'Pw': password}),
      );
      if (_isMissingApi(response) && index + 1 < bases.length) {
        continue;
      }
      _requireSuccess(response);
      final data = _decodeMap(response);
      final authenticatedToken = _nonEmptyString(data['AccessToken']);
      final user = data['User'];
      final authenticatedId = user is Map ? _nonEmptyString(user['Id']) : null;
      if (authenticatedToken == null || authenticatedId == null) {
        throw EmbyConnectionException(
          'bad_response',
          statusCode: response.statusCode,
        );
      }
      return EmbyConnectionSession(
        baseUrl: base,
        accessToken: authenticatedToken,
        userId: authenticatedId,
      );
    }
    // Every final response either returns a session or throws above.
    throw const EmbyConnectionException('not_found');
  }

  Future<http.Response> _request(
    String method,
    String url,
    _ConnectionAttempt attempt, {
    String? token,
    String? body,
  }) async {
    attempt.check();
    if (_disposed) {
      throw const EmbyConnectionException('network');
    }
    final request = http.Request(method, Uri.parse(url))
      // Never forward authentication to a redirect destination.
      ..followRedirects = false
      ..headers.addAll({
        'Accept': 'application/json',
        'X-Emby-Authorization':
            'MediaBrowser Client="BovaPlayer", Device="Flutter", '
                'DeviceId="flutter-app", Version="1.0.0"',
        if (token != null) 'X-Emby-Token': token,
        if (body != null) 'Content-Type': 'application/json',
      });
    if (body != null) request.body = body;
    final streamed = await _client.send(request);
    if (attempt.expired) {
      // Release a late response stream without closing the shared client.
      await streamed.stream.listen(null, onError: (Object _) {}).cancel();
      attempt.check();
    }
    final response = await http.Response.fromStream(streamed);
    attempt.check();
    return response;
  }

  static bool _isHtml(http.Response response) {
    final contentType = response.headers['content-type']?.toLowerCase() ?? '';
    if (contentType.contains('text/html') ||
        contentType.contains('application/xhtml+xml')) {
      return true;
    }
    return RegExp(
      r'^\s*\uFEFF?\s*(?:<!--[\s\S]*?-->\s*)*(?:<!doctype\s+html|<html\b|<head\b|<body\b)',
      caseSensitive: false,
    ).hasMatch(response.body);
  }

  static bool _isMissingApi(http.Response response) =>
      response.statusCode == 404 ||
      response.statusCode == 405 ||
      (response.statusCode == 200 && _isHtml(response));

  static void _requireSuccess(http.Response response) {
    final status = response.statusCode;
    if (status == 200) {
      if (_isHtml(response)) {
        throw EmbyConnectionException('bad_response', statusCode: status);
      }
      return;
    }
    final String code;
    if (status == 400 || status == 401) {
      code = 'invalid_credentials';
    } else if (status == 403) {
      code = 'forbidden';
    } else if (status == 404 || status == 405) {
      code = 'not_found';
    } else if (status >= 500 && status <= 599) {
      code = 'server_error';
    } else {
      code = 'http';
    }
    throw EmbyConnectionException(code, statusCode: status);
  }

  static Map<String, dynamic> _decodeMap(http.Response response) {
    try {
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic>) return data;
    } on FormatException {
      // Parser messages can contain the response body, so never expose them.
    }
    throw EmbyConnectionException(
      'bad_response',
      statusCode: response.statusCode,
    );
  }

  static String? _nonEmptyString(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  /// HTTP(S) only; omitted scheme means HTTPS. Preserve any configured API path.
  /// User information, query strings, fragments and ambiguous whitespace are
  /// rejected instead of silently dropping input. Uri retains IPv6 brackets and
  /// omits default ports while preserving non-default ports and encoded paths.
  static String? normalizeServerUrl(String raw) {
    var value = raw.trim();
    if (value.isEmpty || RegExp(r'[\s\x00-\x1f\x7f\\]').hasMatch(value)) {
      return null;
    }
    if (!value.contains('://')) value = 'https://$value';
    // Uri canonicalization removes an empty user-info marker, so reject it
    // before parsing as well as checking the parsed components below.
    if (RegExp(r'^[^:]+://[^/?#]*@').hasMatch(value)) return null;
    try {
      final uri = Uri.parse(value);
      final scheme = uri.scheme.toLowerCase();
      if ((scheme != 'http' && scheme != 'https') ||
          !uri.hasAuthority ||
          uri.host.isEmpty ||
          uri.authority.contains('@') ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          uri.hasFragment ||
          uri.port < 1 ||
          uri.port > 65535) {
        return null;
      }
      return Uri(
        scheme: scheme,
        host: uri.host,
        port: uri.port,
        path: uri.path.replaceAll(RegExp(r'/+$'), ''),
      ).toString();
    } on FormatException {
      return null;
    }
  }

  /// Close only the client this service created; safe to call more than once.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_ownsClient) _client.close();
  }
}

class _ConnectionAttempt {
  bool expired = false;

  void check() {
    if (expired) throw const EmbyConnectionException('timeout');
  }
}
