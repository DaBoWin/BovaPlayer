import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../models/network_file.dart';
import '../../../services/ftp_service.dart';
import '../../../services/local_proxy_server.dart';
import '../../../services/smb_service.dart';
import '../../auth/presentation/providers/auth_provider.dart';
import '../models/media_source.dart';
import '../services/media_library_index.dart';
import '../services/media_library_scanner.dart';
import '../services/media_library_source_service.dart';
import '../services/rust_library_bridge.dart';

class MediaLibraryController extends ChangeNotifier {
  final MediaLibrarySourceService _sourceService;
  final LocalProxyServer _proxyServer;

  MediaLibraryController({
    MediaLibrarySourceService? sourceService,
    LocalProxyServer? proxyServer,
  })  : _sourceService = sourceService ?? MediaLibrarySourceService(),
        _proxyServer = proxyServer ?? LocalProxyServer();

  List<MediaSource> _sources = [];
  MediaSource? _activeSource;
  List<NetworkFile> _currentItems = [];
  String _currentPath = '/';
  bool _isLoading = false;
  String? _errorMessage;

  FTPService? _ftpService;
  SMBService? _smbService;

  /// 媒体索引：持久化的元数据与进度缓存
  final MediaLibraryIndex index = MediaLibraryIndex();
  late final MediaLibraryScanner _scanner = MediaLibraryScanner(index: index);

  /// 最近一次扫描结果（计数由 Rust 返回）
  ScanCounts? _lastScanSummary;
  ScanCounts? get lastScanSummary => _lastScanSummary;

  /// 最近一次扫描的来源身份（Rust `SourceUri::identity`）
  String? get lastSourceIdentity => _scanner.lastSourceIdentity;

  /// 正在扫描中
  bool _isScanning = false;
  bool get isScanning => _isScanning;

  List<MediaSource> get sources => _sources;
  MediaSource? get activeSource => _activeSource;
  List<NetworkFile> get currentItems => _currentItems;
  String get currentPath => _currentPath;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  Future<void> initialize() async {
    await _proxyServer.start();
    // 先从磁盘恢复索引，界面可立即显示上次的库内容
    await index.load();
    notifyListeners();
    await loadSources();
  }

  /// 扫描当前源并写入索引。
  ///
  /// 递归遍历当前源；**来源根固定为源本身**（`protocol://host[:port]/share`），
  /// 不随浏览位置变化，否则同一个文件在不同目录下会被算成不同条目。
  Future<ScanCounts?> scanActiveSource() async {
    final source = _activeSource;
    if (source == null) return null;

    _isScanning = true;
    notifyListeners();

    try {
      final allFiles = <NetworkFile>[];
      await _collectRecursive(_currentPath, allFiles, maxDepth: 6);

      final outcome = await _scanner.ingestRecursive(
        allFiles: allFiles,
        rootPath: MediaLibraryScanner.rootFor(source),
        source: source,
      );
      if (outcome == null) {
        _errorMessage = 'scan_failed:${index.lastError ?? 'rust_unavailable'}';
        return null;
      }
      _lastScanSummary = outcome.summary;
      debugPrint('[MediaLibrary] 扫描完成: ${outcome.summary}');
      return outcome.summary;
    } catch (e) {
      debugPrint('[MediaLibrary] 扫描失败: $e');
      _errorMessage = 'scan_failed:$e';
      return null;
    } finally {
      _isScanning = false;
      notifyListeners();
    }
  }

  /// 递归收集目录下的全部文件
  Future<void> _collectRecursive(
    String path,
    List<NetworkFile> out, {
    required int maxDepth,
  }) async {
    if (maxDepth <= 0) return;
    final files = await _fetchDirectory(path);
    for (final f in files) {
      if (f.isDirectory) {
        final childPath = f.path.isNotEmpty
            ? f.path
            : (path.endsWith('/') ? '$path${f.name}' : '$path/${f.name}');
        await _collectRecursive(childPath, out, maxDepth: maxDepth - 1);
      } else {
        out.add(f);
      }
    }
  }

  Future<void> disposeController() async {
    await _proxyServer.stop();
    await _disconnectClients();
  }

  Future<void> loadSources() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _sources = await _sourceService.loadSources();
      _isLoading = false;
      notifyListeners();
    } catch (error, stackTrace) {
      debugPrint('[MediaLibrary] Load failed: $error');
      debugPrint('[MediaLibrary] Stack: $stackTrace');
      _errorMessage = 'load_failed:$error';
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> connectToSource(MediaSource source) async {
    if (source.type == SourceType.emby) {
      return;
    }

    await _disconnectClients();
    _activeSource = source;
    _currentItems = [];
    _currentPath = '/';
    _errorMessage = null;
    _isLoading = true;
    notifyListeners();

    try {
      if (source.type == SourceType.ftp) {
        _ftpService = FTPService();
        final success = await _ftpService!.connect(
          source.toNetworkConnection(lastConnected: DateTime.now()),
        );
        if (!success) {
          throw Exception('connection_failed');
        }
      } else if (source.type == SourceType.smb) {
        _smbService = SMBService();
        final success = await _smbService!.connect(
          source.toNetworkConnection(lastConnected: DateTime.now()),
        );
        if (!success) {
          throw Exception('connection_failed');
        }
      }

      await _sourceService.updateLastConnected(source.id);
      final files = await _fetchDirectory('/');
      _currentItems = files;
      _currentPath = '/';
      _isLoading = false;
      notifyListeners();
    } catch (error) {
      _activeSource = null;
      _currentItems = [];
      _currentPath = '/';
      _isLoading = false;
      notifyListeners();
      throw Exception('connection_failed:$error');
    }
  }

  void leaveFileBrowser() {
    unawaited(_disconnectClients());
    _activeSource = null;
    _currentItems = [];
    _currentPath = '/';
    _errorMessage = null;
    _isLoading = false;
    notifyListeners();
  }

  Future<void> loadDirectory(String path) async {
    if (_activeSource == null) {
      return;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final files = await _fetchDirectory(path);
      _currentItems = files;
      _currentPath = path;
      _isLoading = false;
      notifyListeners();
    } catch (error) {
      _errorMessage = 'load_dir_failed:$error';
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 测试 Emby 连接，不保存源，也不改变当前浏览状态。
  Future<String?> testEmbyConnection({
    required String url,
    required String username,
    required String password,
  }) {
    return _sourceService.testEmbyConnection(
      url: url,
      username: username,
      password: password,
    );
  }

  Future<String> saveEmbySource({
    MediaSource? existingSource,
    required String name,
    required String url,
    required String username,
    required String password,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final updatedSource = await _sourceService.saveEmbySource(
        existingSource: existingSource,
        name: name,
        url: url,
        username: username,
        password: password,
      );
      _upsertSource(updatedSource);
      _isLoading = false;
      notifyListeners();
      return existingSource == null ? 'add_success' : 'server_update_success';
    } catch (error) {
      _isLoading = false;
      notifyListeners();
      throw Exception('$error');
    }
  }

  Future<String> saveNetworkSource({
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
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final updatedSource = await _sourceService.saveNetworkSource(
        existingSource: existingSource,
        type: type,
        name: name,
        host: host,
        port: port,
        username: username,
        password: password,
        shareName: shareName,
        workgroup: workgroup,
        savePassword: savePassword,
      );
      _upsertSource(updatedSource);
      _isLoading = false;
      notifyListeners();
      return existingSource == null ? 'add_success' : 'update_success';
    } catch (error) {
      _isLoading = false;
      notifyListeners();
      throw Exception('$error');
    }
  }

  Future<String> deleteSource(MediaSource source) async {
    try {
      await _sourceService.deleteSource(source);
      _sources.removeWhere((item) => item.id == source.id);
      notifyListeners();
      return 'delete_success';
    } catch (error) {
      throw Exception('delete_failed:$error');
    }
  }

  Future<String> refreshAndSync(AuthProvider authProvider) async {
    if (!authProvider.isAuthenticated) {
      throw Exception('please_login');
    }
    if (!authProvider.isSyncEnabled) {
      throw Exception('enable_sync');
    }

    await authProvider.triggerSync();
    await loadSources();
    return 'sync_complete';
  }

  String createProxyUrl(NetworkFile file) {
    final activeSource = _activeSource;
    if (activeSource == null) {
      throw Exception('no_active_source');
    }

    final connection = activeSource.toNetworkConnection();
    return _proxyServer.createProxyUrl(connection, file.path);
  }

  /// 将已索引媒体库中的 SMB/FTP 条目转换为本地认证代理流 URL，本地/HTTP 条目原样返回。
  String resolveIndexedPlaybackUrl(IndexedEntry entry) {
    final kind = entry.sourceKind.toLowerCase();
    if (kind == 'smb' || kind == 'ftp') {
      final idx = _sources.indexWhere((s) => s.id == entry.sourceId);
      if (idx >= 0) {
        final source = _sources[idx];
        final remotePath = entry.relativePath.startsWith('/')
            ? entry.relativePath
            : '/${entry.relativePath}';
        return _proxyServer.createProxyUrl(
          source.toNetworkConnection(),
          remotePath,
        );
      }
    }
    return entry.playbackUrl;
  }

  Future<List<NetworkFile>> _fetchDirectory(String path) async {
    final source = _activeSource;
    if (source == null) {
      return const [];
    }

    if (source.type == SourceType.ftp) {
      _ftpService ??= FTPService();
      return _ftpService!.listDirectory(path);
    }
    if (source.type == SourceType.smb) {
      _smbService ??= SMBService();
      return _smbService!.listDirectory(path);
    }
    return const [];
  }

  Future<void> _disconnectClients() async {
    await _ftpService?.disconnect();
    await _smbService?.disconnect();
    _ftpService = null;
    _smbService = null;
  }

  void _upsertSource(MediaSource source) {
    final index = _sources.indexWhere((item) => item.id == source.id);
    if (index >= 0) {
      _sources[index] = source;
    } else {
      _sources.add(source);
    }
  }
}
