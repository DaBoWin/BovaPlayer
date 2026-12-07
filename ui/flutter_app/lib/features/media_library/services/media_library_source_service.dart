import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../models/network_connection.dart';
import '../../../services/connection_manager.dart';
import '../models/media_source.dart';
import 'emby_connection_service.dart';

class MediaLibrarySourceService {
  final ConnectionManager _connectionManager;
  final EmbyConnectionService _connectionService;

  /// 最近一次 Emby 登录失败的原因（`invalid_credentials` / `server_error:502` 等），
  /// 供连接测试界面给出可读提示。
  String? lastLoginError;

  MediaLibrarySourceService({
    ConnectionManager? connectionManager,
    http.Client? httpClient,
  })  : _connectionManager = connectionManager ?? ConnectionManager(),
        _connectionService = EmbyConnectionService(client: httpClient);

  Future<List<MediaSource>> loadSources() async {
    final embySources = await _loadEmbySourcesFromPrefs();
    final connections = await _connectionManager.getConnections();
    final networkSources = connections
        .map(MediaSource.fromNetworkConnection)
        .toList(growable: false);
    return [...embySources, ...networkSources];
  }

  Future<MediaSource> saveEmbySource({
    MediaSource? existingSource,
    required String name,
    required String url,
    required String username,
    required String password,
  }) async {
    final normalizedUrl = normalizeServerUrl(url);
    if (normalizedUrl == null) {
      throw Exception('invalid_url');
    }

    // 保存是本地操作，不强制依赖服务器在线。令牌只在连接信息未改变时复用；
    // 用户之后可通过“测试连接”验证新地址/账号。
    final connectionUnchanged = existingSource != null &&
        normalizeServerUrl(existingSource.url) == normalizedUrl &&
        existingSource.username == username &&
        existingSource.password == password;
    final updatedSource = MediaSource(
      id: existingSource?.id ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      type: SourceType.emby,
      url: normalizedUrl,
      username: username,
      password: password,
      accessToken: connectionUnchanged ? existingSource.accessToken : null,
      userId: connectionUnchanged ? existingSource.userId : null,
    );

    final embySources = await _loadEmbySourcesFromPrefs();
    final index = embySources.indexWhere((item) => item.id == updatedSource.id);
    if (index >= 0) {
      embySources[index] = updatedSource;
    } else {
      embySources.add(updatedSource);
    }
    await _persistEmbySources(embySources);
    return updatedSource;
  }

  /// 单独验证 Emby 地址与账号。返回 null 表示认证成功，否则返回稳定错误码。
  /// 此方法不会保存或修改媒体源。
  Future<String?> testEmbyConnection({
    required String url,
    required String username,
    required String password,
  }) async {
    final result = await _loginToEmby(url, username, password);
    return result == null ? (lastLoginError ?? 'unknown') : null;
  }

  Future<MediaSource> refreshEmbySession(MediaSource source) async {
    if (source.type != SourceType.emby) {
      return source;
    }

    final loginResult = await _loginToEmby(
      source.url,
      source.username,
      source.password,
      accessToken: source.accessToken,
      userId: source.userId,
    );
    if (loginResult == null) {
      throw Exception('login_failed:${lastLoginError ?? 'unknown'}');
    }

    final updatedSource = MediaSource(
      id: source.id,
      name: source.name,
      type: source.type,
      url: loginResult.baseUrl,
      username: source.username,
      password: source.password,
      accessToken: loginResult.accessToken,
      userId: loginResult.userId,
    );

    final embySources = await _loadEmbySourcesFromPrefs();
    final index = embySources.indexWhere((item) => item.id == updatedSource.id);
    if (index >= 0) {
      embySources[index] = updatedSource;
      await _persistEmbySources(embySources);
    }

    return updatedSource;
  }

  Future<MediaSource> saveNetworkSource({
    MediaSource? existingSource,
    required SourceType type,
    required String name,
    required String host,
    required int port,
    required String username,
    required String password,
    required String shareName,
    required String workgroup,
    required bool savePassword,
  }) async {
    final connection = NetworkConnection(
      id: existingSource?.id ?? _connectionManager.generateId(),
      protocol:
          type == SourceType.smb ? NetworkProtocol.smb : NetworkProtocol.ftp,
      name: name,
      host: host,
      port: port,
      username: username,
      password: savePassword ? password : '',
      shareName: type == SourceType.smb ? shareName : null,
      workgroup: type == SourceType.smb ? workgroup : null,
      lastConnected: DateTime.now(),
      savePassword: savePassword,
    );

    await _connectionManager.saveConnection(connection);
    return MediaSource.fromNetworkConnection(connection);
  }

  Future<void> deleteSource(MediaSource source) async {
    if (source.type == SourceType.emby) {
      final embySources = await _loadEmbySourcesFromPrefs();
      embySources.removeWhere((item) => item.id == source.id);
      await _persistEmbySources(embySources);
      return;
    }

    await _connectionManager.deleteConnection(source.id);
  }

  Future<void> updateLastConnected(String id) async {
    await _connectionManager.updateLastConnected(id);
  }

  Future<List<MediaSource>> _loadEmbySourcesFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final embyJson = prefs.getString('emby_servers');
    if (embyJson == null) {
      return [];
    }

    final List<dynamic> rawList = jsonDecode(embyJson);
    return rawList
        .whereType<Map>()
        .map(
          (item) => MediaSource.fromJson({
            ...item.cast<String, dynamic>(),
            'id': item['id'] ?? item['name'],
            'type': SourceType.emby.toString(),
          }),
        )
        .toList(growable: true);
  }

  Future<void> _persistEmbySources(List<MediaSource> sources) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'emby_servers',
      jsonEncode(
        sources
            .map(
              (source) => {
                'id': source.id,
                'name': source.name,
                'url': source.url,
                'username': source.username,
                'password': source.password,
                'accessToken': source.accessToken,
                'userId': source.userId,
              },
            )
            .toList(),
      ),
    );
  }

  /// 统一委托连接服务，并保留旧界面使用的稳定字符串错误码。
  Future<EmbyConnectionSession?> _loginToEmby(
    String url,
    String username,
    String password, {
    String? accessToken,
    String? userId,
  }) async {
    lastLoginError = null;
    try {
      return await _connectionService.connect(
        url: url,
        username: username,
        password: password,
        accessToken: accessToken,
        userId: userId,
      );
    } on EmbyConnectionException catch (error) {
      lastLoginError = error.statusCode != null &&
              (error.code == 'server_error' || error.code == 'http')
          ? '${error.code}:${error.statusCode}'
          : error.code;
      return null;
    }
  }

  static String? normalizeServerUrl(String raw) =>
      EmbyConnectionService.normalizeServerUrl(raw);

  void dispose() => _connectionService.dispose();
}
