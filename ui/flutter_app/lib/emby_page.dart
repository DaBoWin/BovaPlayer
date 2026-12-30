import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';
import 'dart:io' show HandshakeException, Platform, SocketException;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'player/playback_request.dart';
import 'player/playback_router.dart';
import 'player_window/desktop_player_window.dart';
import 'core/providers/theme_provider.dart';
import 'core/widgets/shell_top_bar.dart';
import 'core/theme/app_theme.dart' as global_theme;
import 'l10n/generated/app_localizations.dart';
import 'features/media_library/services/media_library_source_service.dart';
import 'features/media_library/services/emby_connection_service.dart';
import 'features/media_library/widgets/emby_connection_status.dart';

// ============== 运行时主题颜色 ==============

/// Theme-aware color helper. Usage: `final c = EmbyColors.of(context);`
class EmbyColors {
  EmbyColors._({
    required this.background,
    required this.cardBackground,
    required this.darkBackground,
    required this.primary,
    required this.primaryLight,
    required this.primaryDark,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.success,
    required this.warning,
    required this.error,
    required this.cardShadow,
    required this.cardShadowHover,
    required this.workspaceCanvas,
    required this.workspaceSurface,
  });

  final Color background;
  final Color cardBackground;
  final Color darkBackground;
  final Color primary;
  final Color primaryLight;
  final Color primaryDark;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color success;
  final Color warning;
  final Color error;
  final List<BoxShadow> cardShadow;
  final List<BoxShadow> cardShadowHover;
  final Color workspaceCanvas;
  final Color workspaceSurface;

  static const double radiusSmall = 8.0;
  static const double radiusMedium = 12.0;
  static const double radiusLarge = 16.0;

  factory EmbyColors.of(BuildContext context) {
    final mode = context.read<ThemeProvider>().themeMode;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isCyber = mode == AppThemeMode.cyberpunk;
    final isSweetie = mode == AppThemeMode.sweetiePro;

    if (isSweetie) {
      return EmbyColors._(
        background: global_theme.AppTheme.sweetieBg,
        cardBackground: global_theme.AppTheme.sweetieCard,
        darkBackground: const Color(0xFFFFE0EE),
        primary: global_theme.AppTheme.sweetieHotPink,
        primaryLight:
            global_theme.AppTheme.sweetieHotPink.withValues(alpha: 0.10),
        primaryDark: global_theme.AppTheme.sweetieHotPink,
        textPrimary: const Color(0xFF3D1A2E),
        textSecondary: const Color(0xFF9B4D72),
        textTertiary: const Color(0xFFCC88AA),
        success: const Color(0xFF10B981),
        warning: const Color(0xFFF59E0B),
        error: const Color(0xFFEF4444),
        cardShadow: [
          BoxShadow(
              color: const Color(0xFFFFB3D1).withValues(alpha: 0.25),
              blurRadius: 10,
              offset: const Offset(0, 2))
        ],
        cardShadowHover: [
          BoxShadow(
              color:
                  global_theme.AppTheme.sweetieHotPink.withValues(alpha: 0.15),
              blurRadius: 16,
              offset: const Offset(0, 4))
        ],
        workspaceCanvas: const Color(0xFFFFF0F5),
        workspaceSurface: Colors.white,
      );
    }

    if (isCyber) {
      return EmbyColors._(
        background: global_theme.AppTheme.cyberBg,
        cardBackground: global_theme.AppTheme.cyberCard,
        darkBackground: const Color(0xFF0A0A12),
        primary: global_theme.AppTheme.cyberNeon,
        primaryLight: global_theme.AppTheme.cyberNeon.withValues(alpha: 0.12),
        primaryDark: global_theme.AppTheme.cyberNeon,
        textPrimary: const Color(0xFFE0E0E8),
        textSecondary: const Color(0xFF9090A8),
        textTertiary: const Color(0xFF60607A),
        success: const Color(0xFF10B981),
        warning: const Color(0xFFF59E0B),
        error: const Color(0xFFEF4444),
        cardShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.20),
              blurRadius: 10,
              offset: const Offset(0, 2))
        ],
        cardShadowHover: [
          BoxShadow(
              color: global_theme.AppTheme.cyberNeon.withValues(alpha: 0.15),
              blurRadius: 16,
              offset: const Offset(0, 4))
        ],
        workspaceCanvas: const Color(0xFF0D0D18),
        workspaceSurface: const Color(0xFF16162A),
      );
    }

    if (isDark) {
      return EmbyColors._(
        background: scheme.surface,
        cardBackground: scheme.surfaceContainerHighest,
        darkBackground: const Color(0xFF0F0F1A),
        primary: scheme.primary,
        primaryLight: scheme.primary.withValues(alpha: 0.12),
        primaryDark: scheme.primary,
        textPrimary: scheme.onSurface,
        textSecondary: scheme.onSurface.withValues(alpha: 0.6),
        textTertiary: scheme.onSurface.withValues(alpha: 0.38),
        success: const Color(0xFF10B981),
        warning: const Color(0xFFF59E0B),
        error: const Color(0xFFEF4444),
        cardShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.20),
              blurRadius: 10,
              offset: const Offset(0, 2))
        ],
        cardShadowHover: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.30),
              blurRadius: 16,
              offset: const Offset(0, 4))
        ],
        workspaceCanvas: scheme.surface,
        workspaceSurface: scheme.surfaceContainerHighest,
      );
    }

    // Light theme (original values)
    return EmbyColors._(
      background: const Color(0xFFF5F5F5),
      cardBackground: Colors.white,
      darkBackground: const Color(0xFF1A1A2E),
      primary: const Color(0xFF1F2937),
      primaryLight: const Color(0xFFF3F4F6),
      primaryDark: const Color(0xFF111827),
      textPrimary: const Color(0xFF1F2937),
      textSecondary: const Color(0xFF6B7280),
      textTertiary: const Color(0xFF9CA3AF),
      success: const Color(0xFF10B981),
      warning: const Color(0xFFF59E0B),
      error: const Color(0xFFEF4444),
      cardShadow: [
        BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 2))
      ],
      cardShadowHover: [
        BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 16,
            offset: const Offset(0, 4))
      ],
      workspaceCanvas: const Color(0xFFF1F3F6),
      workspaceSurface: Colors.white,
    );
  }
}

/// Backward-compat shim – keeps `AppTheme.radiusXxx` compiling.
/// For colors, use [EmbyColors.of(context)] instead.
class AppTheme {
  static const double radiusSmall = EmbyColors.radiusSmall;
  static const double radiusMedium = EmbyColors.radiusMedium;
  static const double radiusLarge = EmbyColors.radiusLarge;
}

// ============== 数据模型 ==============

class EmbyServer {
  String? id;
  String name;
  String url;
  String username;
  String password;
  String? accessToken;
  String? userId;

  EmbyServer(
      {this.id,
      required this.name,
      required this.url,
      required this.username,
      this.password = '',
      this.accessToken,
      this.userId});
  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'name': name,
        'url': url,
        'username': username,
        'password': password,
        'accessToken': accessToken,
        'userId': userId,
      };
  factory EmbyServer.fromJson(Map<String, dynamic> j) => EmbyServer(
        id: j['id']?.toString(),
        name: j['name'] ?? '',
        url: j['url'] ?? '',
        username: j['username'] ?? '',
        password: j['password'] ?? '',
        accessToken: j['accessToken']?.toString(),
        userId: j['userId']?.toString(),
      );
}

/// 视图模式 (和 egui 完全一致)
enum EmbyViewMode { serverList, dashboard, browser, itemDetail }

// ============== Emby 主页面 ==============

class EmbyPage extends StatefulWidget {
  final EmbyServer? initialServer; // 可选的初始服务器
  final bool embedded;
  final String? initialItemId;
  final String? initialItemName;
  final bool initialAutoplay;
  final http.Client? httpClient;
  final Duration connectionTimeout;
  final Duration requestTimeout;

  const EmbyPage({
    super.key,
    this.initialServer,
    this.embedded = false,
    this.initialItemId,
    this.initialItemName,
    this.initialAutoplay = false,
    this.httpClient,
    this.connectionTimeout = const Duration(seconds: 12),
    this.requestTimeout = const Duration(seconds: 12),
  });

  @override
  State<EmbyPage> createState() => _EmbyPageState();
}

class _CarouselLogoTitle extends StatefulWidget {
  final List<String> urls;
  final Widget fallback;

  const _CarouselLogoTitle({
    super.key,
    required this.urls,
    required this.fallback,
  });

  @override
  State<_CarouselLogoTitle> createState() => _CarouselLogoTitleState();
}

class _CarouselLogoTitleState extends State<_CarouselLogoTitle> {
  int _urlIndex = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.urls.isEmpty || _urlIndex >= widget.urls.length) {
      return widget.fallback;
    }

    final imageUrl = widget.urls[_urlIndex];
    return Image.network(
      imageUrl,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, __, ___) {
        if (_urlIndex >= widget.urls.length - 1) {
          return widget.fallback;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() => _urlIndex += 1);
        });
        return const SizedBox.shrink();
      },
    );
  }
}

class _EmbyPageState extends State<EmbyPage> {
  // 服务器
  List<EmbyServer> _servers = [];
  EmbyServer? _activeServer;
  bool _isLoading = false;
  String? _errorMsg;
  Timer? _searchTimer;
  bool _handledInitialItemTarget = false;
  late final http.Client _httpClient;
  late final EmbyConnectionService _connectionService;
  int _connectionGeneration = 0;
  bool _connecting = false;
  bool _loadingLibrary = false;
  bool _connected = false;
  String? _dashboardWarning;

  bool _isCurrentConnection(int generation) =>
      mounted && generation == _connectionGeneration;

  Future<http.Response> _get(Uri uri, {Map<String, String>? headers}) =>
      _httpClient.get(uri, headers: headers).timeout(widget.requestTimeout);

  PreferredSizeWidget _buildDesktopAppBar({
    required Widget title,
    List<Widget>? actions,
    bool showBackButton = false,
    bool transparent = false,
  }) {
    final bool isDesktop =
        !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

    final bgColor = transparent
        ? Colors.transparent
        : EmbyColors.of(context).cardBackground;
    final fgColor =
        transparent ? Colors.white : EmbyColors.of(context).textPrimary;

    if (!isDesktop) {
      return AppBar(
        title: title,
        backgroundColor: bgColor,
        foregroundColor: fgColor,
        elevation: 0,
        actions: actions,
      );
    }

    return PreferredSize(
      preferredSize: const Size.fromHeight(42.0),
      child: DragToMoveArea(
        child: AppBar(
          backgroundColor: bgColor,
          foregroundColor: fgColor,
          elevation: 0,
          toolbarHeight: 42.0,
          centerTitle: true,
          // Reserve space on macOS for traffic lights if no back button
          leading: showBackButton
              ? BackButton(color: fgColor)
              : (Platform.isMacOS ? const SizedBox(width: 80) : null),
          leadingWidth: showBackButton ? 56 : (Platform.isMacOS ? 80 : 56),
          title: Padding(
            padding: EdgeInsets.only(
                top: Platform.isMacOS ? 4.0 : 0.0), // Bump title down slightly
            child: DefaultTextStyle(
              style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  letterSpacing: 0.5,
                  color: fgColor),
              child: title,
            ),
          ),
          actions: actions
              ?.map((action) => Padding(
                    padding: EdgeInsets.only(
                        top: Platform.isMacOS
                            ? 4.0
                            : 0.0), // Bump actions down slightly to match title
                    child: action,
                  ))
              .toList(),
        ),
      ),
    );
  }

  Widget _buildPageScaffold({
    required Widget body,
    Color? backgroundColor,
    PreferredSizeWidget? appBar,
    bool extendBodyBehindAppBar = false,
  }) {
    final bg = backgroundColor ?? EmbyColors.of(context).background;
    if (widget.embedded) {
      return _buildWorkspacePage(
        title: _selectedItem?['Name']?.toString() ?? 'Emby',
        body: body,
        backgroundColor: bg,
        onBack: _goBack,
        actions: [
          WorkspaceIconButton(
            icon: Icons.home_outlined,
            tooltip: S.of(context).embyHome,
            onPressed: _goToDashboard,
          ),
        ],
      );
    }

    return Scaffold(
      backgroundColor: bg,
      extendBodyBehindAppBar: extendBodyBehindAppBar,
      appBar: appBar,
      body: body,
    );
  }

  Widget _buildWorkspacePage({
    required String title,
    required Widget body,
    Widget? titleWidget,
    String? metadata,
    VoidCallback? onBack,
    List<Widget> actions = const [],
    Color? backgroundColor,
    Key? toolbarKey,
  }) {
    return ColoredBox(
      color: backgroundColor ?? EmbyColors.of(context).workspaceCanvas,
      child: Column(
        children: [
          ShellTopBar(
            key: toolbarKey,
            title: title,
            titleWidget: titleWidget,
            sectionIcon: Icons.video_library_outlined,
            subtitle: metadata,
            onBack: onBack,
            actions: actions,
          ),
          Expanded(child: body),
        ],
      ),
    );
  }

  void _showWorkspaceSnackBar(
    String message, {
    bool isError = false,
  }) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(color: Colors.white),
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            isError ? EmbyColors.of(context).error : const Color(0xFF047857),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
        ),
      ),
    );
  }

  Widget _buildEmbeddedEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.fromLTRB(28, 28, 28, 24),
          decoration: BoxDecoration(
            color: EmbyColors.of(context).workspaceSurface,
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            border: Border.all(
              color: EmbyColors.of(context).textPrimary.withValues(alpha: 0.06),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 24,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: EmbyColors.of(context).primaryLight,
                ),
                child:
                    Icon(icon, size: 40, color: EmbyColors.of(context).primary),
              ),
              const SizedBox(height: 20),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: EmbyColors.of(context).textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: EmbyColors.of(context).textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 视图模式
  late EmbyViewMode _viewMode;

  // 仪表板
  List<Map<String, dynamic>> _libraries = [];
  Map<String, List<Map<String, dynamic>>> _viewItems = {};
  List<Map<String, dynamic>> _continueWatching = []; // 继续观看
  List<Map<String, dynamic>> _latestItems = []; // 最新添加
  int _carouselIndex = 0; // 轮播图当前索引
  final Color _carouselTitleColor = const Color(0xFFF7E6BF);
  final Color _carouselBodyColor = const Color(0xFFF5EFE3);

  // 浏览器
  List<List<String>> _navigationStack = []; // [[id, name], ...]
  List<Map<String, dynamic>> _browseItems = [];
  bool _isLoadingBrowse = false;
  bool _isGridView = true; // Grid/List 布局切换
  String _sortBy = 'DateCreated'; // 排序方式

  // 详情页
  Map<String, dynamic>? _selectedItem;
  List<Map<String, dynamic>> _seriesSeasons = [];
  Map<String, List<Map<String, dynamic>>> _seasonEpisodes = {};
  int _selectedSeasonIndex = 0;

  // 详情页 - 流格式选择
  List<Map<String, dynamic>> _itemMediaSources = [];
  String? _selectedMediaSourceId;
  int? _selectedAudioStreamIndex;

  // 详情页 - 动态头部文字颜色
  Color? _heroTextColor;
  Color? _heroTextSecondary;

  void _updateHeroTextColor(String imageUrl) async {
    try {
      final scheme = await ColorScheme.fromImageProvider(
        provider: NetworkImage(imageUrl),
      );
      if (!mounted) return;

      final isLight = scheme.surface.computeLuminance() > 0.5;
      setState(() {
        if (isLight) {
          _heroTextColor = Colors.black87;
          _heroTextSecondary = Colors.black54;
        } else {
          _heroTextColor = Colors.white;
          _heroTextSecondary = Colors.white70;
        }
      });
    } catch (e) {
      debugPrint('Error extracting color scheme for hero text: $e');
    }
  }

  bool _isCjkTitle(String text) {
    return RegExp(r'[\u3400-\u9FFF]').hasMatch(text);
  }

  TextStyle _carouselDisplayTitleStyle(String title) {
    final isCjk = _isCjkTitle(title);
    return TextStyle(
      color: _carouselTitleColor,
      fontSize: isCjk ? 42 : 38,
      height: isCjk ? 1.02 : 0.94,
      fontWeight: isCjk ? FontWeight.w700 : FontWeight.w800,
      letterSpacing: isCjk ? 1.6 : -1.1,
      fontFamily: isCjk ? 'Songti SC' : null,
      fontFamilyFallback: isCjk
          ? const ['STKaiti', 'Kaiti SC', 'Noto Serif CJK SC', 'PingFang SC']
          : const ['Georgia', 'Times New Roman'],
      shadows: const [
        Shadow(
          color: Color.fromRGBO(20, 12, 6, 0.50),
          blurRadius: 18,
          offset: Offset(0, 6),
        ),
      ],
    );
  }

  final ScrollController _browserScrollController = ScrollController();
  final ScrollController _dashboardScrollController = ScrollController();
  final ScrollController _episodeScrollController = ScrollController();
  final PageController _carouselController =
      PageController(viewportFraction: 1.0);

  @override
  void initState() {
    super.initState();
    _httpClient = widget.httpClient ?? http.Client();
    _connectionService = EmbyConnectionService(
      client: _httpClient,
      timeout: widget.connectionTimeout,
    );
    final initial = widget.initialServer;
    _viewMode =
        initial == null ? EmbyViewMode.serverList : EmbyViewMode.dashboard;
    _activeServer = initial;
    _isLoading = initial != null;
    _connecting = initial != null;
    unawaited(_initializeServers());
  }

  Future<void> _initializeServers() async {
    try {
      await _loadServers();
    } catch (_) {
      // A malformed legacy list must not prevent an explicitly selected source
      // from connecting. Preserve it on disk and keep the failure visible.
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _isLoading = false;
        _errorMsg = S.of(context).embyConnectUnexpected;
      });
      return;
    }
    if (!mounted) return;
    final initial = widget.initialServer;
    if (initial != null) {
      // The clicked source is authoritative, including its username/password.
      // Never substitute another saved account just because the URL matches.
      await _connectServer(initial);
    }
  }

  @override
  void dispose() {
    _connectionGeneration++;
    _connectionService.dispose();
    if (widget.httpClient == null) _httpClient.close();
    _searchTimer?.cancel();
    _browserScrollController.dispose();
    _dashboardScrollController.dispose();
    _episodeScrollController.dispose();
    _carouselController.dispose();
    super.dispose();
  }

  // ============== 服务器持久化 ==============

  Future<void> _loadServers() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('emby_servers');
    if (data == null) return;
    final decoded = jsonDecode(data);
    if (decoded is! List) throw const FormatException('invalid source list');
    final servers = decoded
        .whereType<Map>()
        .map((item) => EmbyServer.fromJson(Map<String, dynamic>.from(item)))
        .toList();
    if (!mounted) return;
    setState(() => _servers = servers);
  }

  Future<void> _saveServers() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'emby_servers', jsonEncode(_servers.map((s) => s.toJson()).toList()));
  }

  void _addServer(EmbyServer server) {
    setState(() => _servers.add(server));
    _saveServers();
  }

  void _removeServer(int index) {
    setState(() => _servers.removeAt(index));
    _saveServers();
  }

  // ============== Emby API ==============

  Map<String, String> _headers() => {
        'X-Emby-Authorization':
            'MediaBrowser Client="BovaPlayer", Device="Flutter", DeviceId="bova-flutter", Version="1.0.0", Token="${_activeServer?.accessToken ?? ""}"',
        'Content-Type': 'application/json',
      };

  String _imageUrl(String itemId,
      {String type = 'Primary', int maxWidth = 300}) {
    return '${_activeServer!.url}/Items/$itemId/Images/$type?maxWidth=$maxWidth&api_key=${_activeServer!.accessToken}';
  }

  List<String> _carouselLogoUrls(Map<String, dynamic> item) {
    final urls = <String>[];
    final seen = <String>{};

    void addCandidates(String? itemId) {
      final normalizedId = itemId?.toString() ?? '';
      if (normalizedId.isEmpty) return;
      for (final type in const ['LogoLightColor', 'Logo', 'LogoLight']) {
        final url = _imageUrl(normalizedId, type: type, maxWidth: 1000);
        if (seen.add(url)) {
          urls.add(url);
        }
      }
    }

    final imageTags = item['ImageTags'];
    final hasDirectLogo = imageTags is Map && imageTags['Logo'] != null;

    if (hasDirectLogo) {
      addCandidates(item['Id']?.toString());
    }

    final parentLogoItemId = item['ParentLogoItemId']?.toString();
    if (parentLogoItemId != null && parentLogoItemId.isNotEmpty) {
      addCandidates(parentLogoItemId);
    }

    final seriesId = item['SeriesId']?.toString();
    if (seriesId != null && seriesId.isNotEmpty) {
      addCandidates(seriesId);
    }

    return urls;
  }

  Widget _buildCarouselTitle(Map<String, dynamic> item, String title) {
    final logoUrls = _carouselLogoUrls(item);
    final fallback = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: Text(
        title,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: _carouselDisplayTitleStyle(title),
      ),
    );

    if (logoUrls.isEmpty) {
      return fallback;
    }

    return SizedBox(
      height: 110,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: _CarouselLogoTitle(
          key: ValueKey('${item['Id']}-logo'),
          urls: logoUrls,
          fallback: fallback,
        ),
      ),
    );
  }

  String _streamUrl(String itemId) {
    // 使用直接播放 URL（Direct Play）
    // 移除显式的端口 443，让 HTTPS 使用默认端口
    final server = _activeServer!;
    var baseUrl = server.url;

    // 如果 URL 包含 :443，移除它（HTTPS 默认端口）
    if (baseUrl.contains(':443')) {
      baseUrl = baseUrl.replaceAll(':443', '');
    }

    return '$baseUrl/Videos/$itemId/stream?static=true&api_key=${server.accessToken}';
  }

  Future<void> _connectServer(EmbyServer server) async {
    final previousUrl = server.url;
    final generation = ++_connectionGeneration;
    setState(() {
      _isLoading = true;
      _connecting = true;
      _loadingLibrary = false;
      _connected = false;
      _errorMsg = null;
      _dashboardWarning = null;
      _activeServer = server;
      _libraries = [];
      _continueWatching = [];
      _latestItems = [];
      _viewItems = {};
      _viewMode = EmbyViewMode.dashboard;
    });
    try {
      final session = await _connectionService.connect(
        url: server.url,
        username: server.username,
        password: server.password,
        accessToken: server.accessToken,
        userId: server.userId,
      );
      if (!_isCurrentConnection(generation)) return;
      server.url = session.baseUrl;
      server.accessToken = session.accessToken;
      server.userId = session.userId;
      await _addOrUpdateServer(server, previousUrl: previousUrl);
      if (!_isCurrentConnection(generation)) return;
      await _loadDashboard(generation: generation);
      if (!_isCurrentConnection(generation) || !_connected) return;
      await _openInitialItemIfNeeded();
    } catch (error) {
      if (!_isCurrentConnection(generation)) return;
      setState(() {
        _isLoading = false;
        _connecting = false;
        _errorMsg = describeEmbyConnectionError(S.of(context), error);
      });
    }
  }

  Future<void> _addOrUpdateServer(EmbyServer server,
      {required String previousUrl}) async {
    final index = _servers.indexWhere((item) =>
        identical(item, server) ||
        (server.id != null && item.id == server.id) ||
        (item.username == server.username &&
            MediaLibrarySourceService.normalizeServerUrl(item.url) ==
                MediaLibrarySourceService.normalizeServerUrl(previousUrl)));
    if (index >= 0) {
      _servers[index] = server;
    } else {
      _servers.add(server);
    }
    await _saveServers();
  }

  /// Authentication plus the required library request must both succeed before
  /// rendering the dashboard. Optional rows load independently and are bounded.
  Future<void> _loadDashboard({int? generation}) async {
    final server = _activeServer;
    if (server == null || (_connecting && generation == null)) return;
    final attempt = generation ?? _connectionGeneration;
    if (!_isCurrentConnection(attempt)) return;
    setState(() {
      _connecting = true;
      _loadingLibrary = true;
      _isLoading = true;
      _errorMsg = null;
      _dashboardWarning = null;
    });
    try {
      final result = await _fetchItemList(
        Uri.parse(
            '${server.url}/Users/${Uri.encodeComponent(server.userId!)}/Views'),
        _headers(),
      );
      if (!_isCurrentConnection(attempt)) return;
      setState(() {
        _libraries = result;
        _connected = true;
        _connecting = false;
        _isLoading = false;
        _viewMode = EmbyViewMode.dashboard;
      });
      // Optional endpoints cannot leave the whole source on a blank screen.
      unawaited(_loadOptionalDashboardRows(server, attempt));
      for (final library in result) {
        final viewId = library['Id']?.toString();
        if (viewId != null && viewId.isNotEmpty) {
          unawaited(_loadViewItems(viewId, limit: 12));
        }
      }
    } catch (error) {
      if (!_isCurrentConnection(attempt)) return;
      setState(() {
        _isLoading = false;
        _connecting = false;
        _connected = false;
        _errorMsg = describeEmbyConnectionError(S.of(context), error);
      });
    }
  }

  Future<List<Map<String, dynamic>>> _fetchItemList(
    Uri uri,
    Map<String, String> headers, {
    bool bareList = false,
  }) async {
    try {
      final response = await _get(uri, headers: headers);
      if (response.statusCode != 200) {
        final status = response.statusCode;
        throw EmbyConnectionException(
          status == 401
              ? 'invalid_credentials'
              : status == 403
                  ? 'forbidden'
                  : status == 404
                      ? 'not_found'
                      : status >= 500
                          ? 'server_error'
                          : 'http',
          statusCode: status,
        );
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final Object? items = bareList
          ? decoded
          : decoded is Map<String, dynamic>
              ? decoded['Items']
              : null;
      if (items is! List ||
          items.any((item) => item is! Map<String, dynamic>)) {
        throw const EmbyConnectionException('bad_response');
      }
      return items.cast<Map<String, dynamic>>();
    } on TimeoutException {
      throw const EmbyConnectionException('timeout');
    } on HandshakeException {
      throw const EmbyConnectionException('tls');
    } on SocketException {
      throw const EmbyConnectionException('network');
    } on http.ClientException {
      throw const EmbyConnectionException('network');
    } on FormatException {
      throw const EmbyConnectionException('bad_response');
    }
  }

  Future<void> _loadOptionalDashboardRows(
      EmbyServer server, int generation) async {
    final headers = _headers();
    final user = Uri.encodeComponent(server.userId!);
    Future<void> load({required bool latest}) async {
      try {
        final uri = Uri.parse(latest
            ? '${server.url}/Users/$user/Items/Latest?Limit=10&Fields=Overview,PrimaryImageAspectRatio,ProductionYear,CommunityRating,ImageTags,ParentLogoItemId,ParentLogoImageTag,SeriesId'
            : '${server.url}/Users/$user/Items/Resume?Limit=10&Fields=Overview,PrimaryImageAspectRatio,ProductionYear,UserData&SortBy=DatePlayed&SortOrder=Descending');
        final items = await _fetchItemList(uri, headers, bareList: latest);
        if (!_isCurrentConnection(generation)) return;
        setState(() {
          if (latest) {
            _latestItems = items;
          } else {
            _continueWatching = items;
          }
        });
      } catch (error) {
        if (!_isCurrentConnection(generation)) return;
        setState(() => _dashboardWarning =
            describeEmbyConnectionError(S.of(context), error));
      }
    }

    await Future.wait([load(latest: true), load(latest: false)]);
  }

  Future<void> _openInitialItemIfNeeded() async {
    final itemId = widget.initialItemId;
    if (_handledInitialItemTarget ||
        itemId == null ||
        itemId.isEmpty ||
        _activeServer == null) {
      return;
    }

    _handledInitialItemTarget = true;

    try {
      final server = _activeServer!;
      final response = await _httpClient
          .get(
            Uri.parse('${server.url}/Users/${server.userId}/Items/$itemId'
                '?Fields=Overview,PrimaryImageAspectRatio,ProductionYear,'
                'CommunityRating,OfficialRating,ChildCount,RecursiveItemCount,'
                'DateCreated,MediaSources,ImageTags,ParentLogoItemId,'
                'ParentLogoImageTag,SeriesId,MediaStreams'),
            headers: _headers(),
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode != 200) {
        return;
      }

      final item = Map<String, dynamic>.from(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      );

      if (!mounted) return;
      if (widget.initialAutoplay) {
        await _playItem(
          item['Id']?.toString() ?? itemId,
          widget.initialItemName ?? item['Name']?.toString() ?? 'Unknown',
          item: item,
        );
        return;
      }
      _handleItemClick(item);
    } catch (e) {
      print('[EmbyPage] 打开初始项目失败: $e');
    }
  }

  /// 递归加载 View 的所有内容
  Future<void> _loadViewItems(String viewId, {int limit = 12}) async {
    final server = _activeServer;
    if (server == null) return;
    final generation = _connectionGeneration;
    try {
      final items = await _fetchItemList(
        Uri.parse('${server.url}/Users/${server.userId}/Items').replace(
          queryParameters: {
            'ParentId': viewId,
            'Recursive': 'true',
            'IncludeItemTypes': 'Movie,Series,Audio,Photo,MusicAlbum',
            'Limit': '$limit',
            'Fields':
                'Overview,PrimaryImageAspectRatio,ProductionYear,CommunityRating,OfficialRating,ChildCount,RecursiveItemCount',
            'SortBy': 'DateCreated,SortName',
            'SortOrder': 'Descending',
          },
        ),
        _headers(),
      );
      if (!_isCurrentConnection(generation)) return;
      setState(() => _viewItems[viewId] = items);
    } catch (error) {
      if (!_isCurrentConnection(generation)) return;
      setState(() => _dashboardWarning =
          describeEmbyConnectionError(S.of(context), error));
    }
  }

  /// 加载浏览页项目 (和 egui get_items 一致)
  Future<void> _loadBrowserItems(String parentId, String name,
      {bool recursive = false}) async {
    setState(() {
      _isLoadingBrowse = true;
    });
    try {
      final s = _activeServer!;
      final fields =
          'Fields=Overview,PrimaryImageAspectRatio,ProductionYear,CommunityRating,OfficialRating,ChildCount,RecursiveItemCount,DateCreated';

      // 根据 _sortBy 确定 API 排序参数
      String sortBy;
      String sortOrder;
      switch (_sortBy) {
        case 'SortName':
          sortBy = 'SortName';
          sortOrder = 'Ascending';
          break;
        case 'ProductionYear':
          sortBy = 'ProductionYear';
          sortOrder = 'Descending';
          break;
        case 'CommunityRating':
          sortBy = 'CommunityRating';
          sortOrder = 'Descending';
          break;
        case 'DateCreated':
        default:
          sortBy = 'DateCreated';
          sortOrder = 'Descending';
          break;
      }

      String url;
      if (recursive) {
        // 递归模式：穿透子目录，只显示 Movie 和 Series
        url = '${s.url}/Users/${s.userId}/Items'
            '?ParentId=$parentId'
            '&Recursive=true'
            '&IncludeItemTypes=Movie,Series'
            '&SortBy=$sortBy'
            '&SortOrder=$sortOrder'
            '&$fields';
      } else {
        // 非递归模式：Series → Season 或 Season → Episode
        url = '${s.url}/Users/${s.userId}/Items'
            '?ParentId=$parentId'
            '&SortBy=$sortBy'
            '&SortOrder=$sortOrder'
            '&$fields';
      }

      print('[EmbyPage] 加载项目，排序: $sortBy $sortOrder');
      final r = await _get(Uri.parse(url), headers: _headers());
      if (r.statusCode == 200) {
        setState(() {
          _browseItems = List<Map<String, dynamic>>.from(
              jsonDecode(r.body)['Items'] ?? []);
          _isLoadingBrowse = false;
        });
        print('[EmbyPage] 加载完成，共 ${_browseItems.length} 项');
      }
    } catch (e) {
      print('[EmbyPage] 加载失败: $e');
      setState(() => _isLoadingBrowse = false);
    }
  }

  /// 加载 Series 的 Seasons
  Future<void> _loadSeriesSeasons(String seriesId) async {
    try {
      final s = _activeServer!;
      final r = await _get(
        Uri.parse(
            '${s.url}/Users/${s.userId}/Items?ParentId=$seriesId&Fields=Overview'),
        headers: _headers(),
      );
      if (r.statusCode == 200) {
        final seasons =
            List<Map<String, dynamic>>.from(jsonDecode(r.body)['Items'] ?? []);
        setState(() {
          _seriesSeasons = seasons;
          _selectedSeasonIndex = 0;
          _seasonEpisodes = {};
        });
        // 加载第一季的剧集
        if (seasons.isNotEmpty) {
          _loadSeasonEpisodes(seasons[0]['Id']);
        }
      }
    } catch (_) {}
  }

  /// 加载某季的剧集
  Future<void> _loadSeasonEpisodes(String seasonId) async {
    if (_seasonEpisodes.containsKey(seasonId)) return; // 已缓存
    try {
      final s = _activeServer!;
      final r = await _get(
        Uri.parse(
            '${s.url}/Users/${s.userId}/Items?ParentId=$seasonId&Fields=Overview,MediaSources&SortBy=IndexNumber&SortOrder=Ascending'),
        headers: _headers(),
      );
      if (r.statusCode == 200) {
        final eps =
            List<Map<String, dynamic>>.from(jsonDecode(r.body)['Items'] ?? []);
        setState(() => _seasonEpisodes[seasonId] = eps);
      }
    } catch (_) {}
  }

  // ============== 点击项目路由 (和 egui handle_emby_item_click 一致) ==============

  void _handleItemClick(Map<String, dynamic> item) {
    final type = item['Type'] as String?;

    switch (type) {
      case 'Series':
        // Series → 详情页，加载 Seasons
        setState(() {
          _selectedItem = item;
          _viewMode = EmbyViewMode.itemDetail;
          _seriesSeasons = [];
          _seasonEpisodes = {};
          _selectedSeasonIndex = 0;
          _heroTextColor = null;
          _heroTextSecondary = null;
        });
        _loadSeriesSeasons(item['Id']);
        _updateHeroTextColor(
            _imageUrl(item['Id'], type: 'Backdrop', maxWidth: 400));
        break;

      case 'Folder':
      case 'CollectionFolder':
      case 'UserView':
      case 'BoxSet':
        // 文件夹 → Browser 模式
        setState(() {
          _navigationStack.add([item['Id'], item['Name'] ?? '']);
          _viewMode = EmbyViewMode.browser;
        });
        _loadBrowserItems(item['Id'], item['Name'] ?? '', recursive: true);
        break;

      case 'Season':
        // Season → Browser 模式 (显示 Episodes)
        setState(() {
          _navigationStack.add([item['Id'], item['Name'] ?? '']);
          _viewMode = EmbyViewMode.browser;
        });
        _loadBrowserItems(item['Id'], item['Name'] ?? '', recursive: false);
        break;

      default:
        // Movie / Episode → 详情页
        setState(() {
          _selectedItem = item;
          _viewMode = EmbyViewMode.itemDetail;
          _itemMediaSources = [];
          _selectedMediaSourceId = null;
          _selectedAudioStreamIndex = null;
          _heroTextColor = null;
          _heroTextSecondary = null;
        });
        _loadItemPlaybackInfo(item['Id']);
        final backdropItemId = (type == 'Episode' && item['SeriesId'] != null)
            ? item['SeriesId']
            : item['Id'];
        _updateHeroTextColor(
            _imageUrl(backdropItemId, type: 'Backdrop', maxWidth: 400));
        break;
    }
  }

  // ============== 获取多版本与流信息 ==============
  Future<void> _loadItemPlaybackInfo(String itemId) async {
    try {
      final s = _activeServer!;
      var baseUrl = s.url;
      if (baseUrl.contains(':443')) baseUrl = baseUrl.replaceAll(':443', '');

      final playbackInfoUrl =
          '$baseUrl/Items/$itemId/PlaybackInfo?UserId=${s.userId}&api_key=${s.accessToken}';
      final response = await _httpClient
          .post(
            Uri.parse(playbackInfoUrl),
            headers: {'Content-Type': 'application/json', ..._headers()},
            body: jsonEncode({
              'DeviceProfile': {
                'MaxStreamingBitrate': 120000000,
                'MaxStaticBitrate': 100000000,
                'DirectPlayProfiles': [
                  {
                    'Container': 'mp4,m4v,mkv,avi,mov,wmv,asf,webm,flv,ts',
                    'Type': 'Video',
                    'VideoCodec': 'h264,hevc,vp8,vp9,av1,mpeg4,mpeg2video',
                    'AudioCodec': 'aac,mp3,ac3,eac3,dts,flac,opus,vorbis,pcm'
                  }
                ],
              }
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['MediaSources'] != null) {
          final sources = List<Map<String, dynamic>>.from(data['MediaSources']);
          setState(() {
            _itemMediaSources = sources;
            if (sources.isNotEmpty) {
              _selectedMediaSourceId = sources[0]['Id'];
              // 寻找第一条默认音频轨
              final streams = sources[0]['MediaStreams'] as List?;
              if (streams != null) {
                final audioStream = streams.firstWhere(
                  (s) => s['Type'] == 'Audio' && s['IsDefault'] == true,
                  orElse: () => streams.firstWhere((s) => s['Type'] == 'Audio',
                      orElse: () => null),
                );
                if (audioStream != null) {
                  _selectedAudioStreamIndex = audioStream['Index'];
                }
              }
            }
          });
        }
      }
    } catch (e) {
      print('[EmbyPage] 获取 PlaybackInfo 失败: $e');
    }
  }

  // ============== 播放 ==============

  Future<void> _playItem(String itemId, String name,
      {Map<String, dynamic>? item}) async {
    print('[EmbyPage] 准备播放: $name');
    print('[EmbyPage] Item ID: $itemId');

    // 构建完整标题（包含季集信息）
    String fullTitle = name;
    if (item != null) {
      final type = item['Type'];
      if (type == 'Episode') {
        // 电视剧集：使用剧集名称（SeriesName）而不是单集标题
        final seriesName = item['SeriesName'] ?? name; // 剧集名称
        final season = item['ParentIndexNumber'];
        final episode = item['IndexNumber'];

        if (season != null && episode != null) {
          final seasonStr = season.toString().padLeft(2, '0');
          final episodeStr = episode.toString().padLeft(2, '0');
          fullTitle = '$seriesName S${seasonStr}E$episodeStr';
          print('[EmbyPage] 电视剧集，剧集名: $seriesName, 完整标题: $fullTitle');
        }
      } else if (type == 'Movie') {
        // 电影：如果存在发行年份，则追加年份以提高弹幕和字幕匹配的准确率
        final year = item['ProductionYear'];
        if (year != null) {
          fullTitle = '$name ($year)';
          print('[EmbyPage] 电影，原名: $name, 增加年份后标题: $fullTitle');
        }
      }
    }

    // 读取保存的播放位置
    Duration? savedPosition;
    int? startTimeTicks;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'play_position_$itemId';
      final savedSeconds = prefs.getInt(key);
      if (savedSeconds != null && savedSeconds > 5) {
        savedPosition = Duration(seconds: savedSeconds);
        // Emby 使用 Ticks (1 tick = 100 nanoseconds)
        startTimeTicks = savedSeconds * 10000000; // 秒 * 10,000,000 = ticks
        print('[EmbyPage] 找到保存的播放位置: ${savedSeconds}秒 ($startTimeTicks ticks)');
      }
    } catch (e) {
      print('[EmbyPage] 读取播放位置失败: $e');
    }

    final server = _activeServer!;
    var baseUrl = server.url;
    if (baseUrl.contains(':443')) {
      baseUrl = baseUrl.replaceAll(':443', '');
    }

    // 方法1: 使用 PlaybackInfo API 获取正确的播放地址
    String? playbackUrl;
    String? mediaSourceId;
    String? mediaSourceContainer;
    List<dynamic>? playbackMediaStreams;

    try {
      final playbackInfoUrl =
          '$baseUrl/Items/$itemId/PlaybackInfo?UserId=${server.userId}&api_key=${server.accessToken}';
      print('[EmbyPage] 获取 PlaybackInfo: $playbackInfoUrl');

      final response = await _httpClient
          .post(
            Uri.parse(playbackInfoUrl),
            headers: {
              'Content-Type': 'application/json',
              ..._headers(),
            },
            body: jsonEncode({
              if (_selectedMediaSourceId != null)
                'MediaSourceId': _selectedMediaSourceId,
              if (_selectedAudioStreamIndex != null)
                'AudioStreamIndex': _selectedAudioStreamIndex,
              'DeviceProfile': {
                'MaxStreamingBitrate': 120000000,
                'MaxStaticBitrate': 100000000,
                'MusicStreamingTranscodingBitrate': 384000,
                'DirectPlayProfiles': [
                  {
                    'Container': 'mp4,m4v,mkv,avi,mov,wmv,asf,webm,flv,ts',
                    'Type': 'Video',
                    'VideoCodec': 'h264,hevc,vp8,vp9,av1,mpeg4,mpeg2video',
                    // 移除 eac3, dts, truehd 等需要专利授权或不被支持的音轨编码，迫使 Emby 服务端触发音频降级转码
                    'AudioCodec': 'aac,mp3,ac3,flac,opus,vorbis,pcm'
                  }
                ],
                'TranscodingProfiles': [
                  {
                    'Container': 'ts',
                    'Type': 'Audio',
                    'AudioCodec': 'aac',
                    'Protocol': 'hls',
                    'Context': 'Streaming'
                  },
                  {
                    'Container': 'ts',
                    'Type': 'Video',
                    'AudioCodec': 'aac',
                    'VideoCodec': 'h264,hevc',
                    'Protocol': 'hls',
                    'Context': 'Streaming'
                  }
                ],
                'ContainerProfiles': [],
                'CodecProfiles': [],
                'SubtitleProfiles': [
                  {'Format': 'srt', 'Method': 'External'},
                  {'Format': 'ass', 'Method': 'External'},
                  {'Format': 'vtt', 'Method': 'External'}
                ]
              }
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        print('[EmbyPage] PlaybackInfo 响应状态码: ${response.statusCode}');

        // 打印完整的 PlaybackInfo 响应（查找可能的播放域名）
        print('[EmbyPage] ===== PlaybackInfo 完整响应 =====');
        final playbackInfoKeys = data.keys.toList();
        print('[EmbyPage] PlaybackInfo 顶层字段: $playbackInfoKeys');

        // 检查是否有播放 URL 相关的字段
        if (data['PlaybackUrl'] != null) {
          print('[EmbyPage] PlaybackUrl: ${data['PlaybackUrl']}');
        }
        if (data['StreamUrl'] != null) {
          print('[EmbyPage] StreamUrl: ${data['StreamUrl']}');
        }
        if (data['PlaybackBaseUrl'] != null) {
          print('[EmbyPage] PlaybackBaseUrl: ${data['PlaybackBaseUrl']}');
        }
        print('[EmbyPage] =====================================');

        // 获取 MediaSources
        if (data['MediaSources'] != null &&
            (data['MediaSources'] as List).isNotEmpty) {
          final mediaSources = data['MediaSources'] as List;
          final mediaSource = _selectedMediaSourceId != null
              ? mediaSources.firstWhere(
                  (s) => s is Map && s['Id'] == _selectedMediaSourceId,
                  orElse: () => mediaSources[0],
                )
              : mediaSources[0];
          mediaSourceId = mediaSource['Id']?.toString();
          mediaSourceContainer = mediaSource['Container']?.toString();
          playbackMediaStreams = mediaSource['MediaStreams'] as List<dynamic>?;

          // 打印完整的 MediaSource 信息
          print('[EmbyPage] ===== MediaSource 完整信息 =====');
          print('[EmbyPage] MediaSource: ${jsonEncode(mediaSource)}');
          print('[EmbyPage] =====================================');

          print('[EmbyPage] MediaSource ID: $mediaSourceId');
          print('[EmbyPage] Path: ${mediaSource['Path']}');
          print('[EmbyPage] Container: ${mediaSource['Container']}');
          print(
              '[EmbyPage] SupportsDirectPlay: ${mediaSource['SupportsDirectPlay']}');
          print(
              '[EmbyPage] SupportsDirectStream: ${mediaSource['SupportsDirectStream']}');
          print(
              '[EmbyPage] SupportsTranscoding: ${mediaSource['SupportsTranscoding']}');
          print(
              '[EmbyPage] DirectStreamUrl: ${mediaSource['DirectStreamUrl']}');
          print('[EmbyPage] TranscodingUrl: ${mediaSource['TranscodingUrl']}');

          // 优先使用 API 返回的 DirectStreamUrl
          if (mediaSource['DirectStreamUrl'] != null &&
              mediaSource['DirectStreamUrl'].toString().isNotEmpty) {
            final directStreamUrl = mediaSource['DirectStreamUrl'].toString();
            final extAudio = _selectedAudioStreamIndex != null
                ? '&AudioStreamIndex=$_selectedAudioStreamIndex'
                : '';
            playbackUrl = directStreamUrl.startsWith('http')
                ? directStreamUrl
                : '$baseUrl$directStreamUrl';

            // 将 Static=true 改为 Static=false 以支持 HTTP Range 请求
            if (playbackUrl.contains('Static=true')) {
              playbackUrl =
                  playbackUrl.replaceAll('Static=true', 'Static=false');
              print('[EmbyPage] 已将 Static=true 改为 Static=false');
            }

            if (!playbackUrl.contains('AudioStreamIndex') &&
                extAudio.isNotEmpty) {
              playbackUrl += extAudio;
            }
            print('[EmbyPage] 使用 DirectStreamUrl (完整时间轴 Range 定位): $playbackUrl');
          }
          // 其次才使用 API 返回的全局转码串流 URL（万一连 HEVC 也不支持，才会生成 HLS 地址）
          else if (mediaSource['SupportsTranscoding'] == true &&
              mediaSource['TranscodingUrl'] != null &&
              mediaSource['TranscodingUrl'].toString().isNotEmpty) {
            final transcodingUrl = mediaSource['TranscodingUrl'].toString();
            final extAudio = _selectedAudioStreamIndex != null
                ? '&AudioStreamIndex=$_selectedAudioStreamIndex'
                : '';
            playbackUrl = transcodingUrl.startsWith('http')
                ? transcodingUrl
                : '$baseUrl$transcodingUrl';
            if (!playbackUrl.contains('AudioStreamIndex') &&
                extAudio.isNotEmpty) {
              playbackUrl += extAudio;
            }
            print(
                '[EmbyPage] 使用 API 返回的 TranscodingUrl (音视频全局转码): $playbackUrl');
          }
          // 再次使用 Path（如果是完整 URL）
          else if (mediaSource['Path'] != null) {
            final path = mediaSource['Path'].toString();
            if (path.startsWith('http')) {
              playbackUrl = path;
              print('[EmbyPage] 使用 MediaSource Path: $playbackUrl');
            }
          }

          // 如果上面都没有，才尝试自己回退构建 URL
          if (playbackUrl == null || playbackUrl.isEmpty) {
            final extAudio = _selectedAudioStreamIndex != null
                ? '&AudioStreamIndex=$_selectedAudioStreamIndex'
                : '';
            if (mediaSource['SupportsDirectPlay'] == true) {
              // 构建 DirectPlay URL - 使用 Static=false 支持 HTTP Range
              playbackUrl = '$baseUrl/Videos/$itemId/stream?'
                  'MediaSourceId=$mediaSourceId&'
                  'Static=false&'
                  'api_key=${server.accessToken}$extAudio';
              print('[EmbyPage] 构建手动 DirectPlay URL: $playbackUrl');
            } else if (mediaSource['SupportsDirectStream'] == true) {
              final container = mediaSource['Container'] ?? 'mkv';
              playbackUrl = '$baseUrl/Videos/$itemId/stream.'
                  '$container?'
                  'MediaSourceId=$mediaSourceId&'
                  'api_key=${server.accessToken}$extAudio';
              print('[EmbyPage] 构建手动 DirectStream URL: $playbackUrl');
            }
          }
        }
      } else {
        print('[EmbyPage] PlaybackInfo API 返回错误: ${response.statusCode}');
        print('[EmbyPage] 响应内容: ${response.body}');
      }
    } catch (e) {
      print('[EmbyPage] PlaybackInfo API 异常: $e');
    }

    // 方法2: 如果 PlaybackInfo 失败，使用最简单的 stream URL
    if (playbackUrl == null || playbackUrl.isEmpty) {
      playbackUrl =
          '$baseUrl/Videos/$itemId/stream?api_key=${server.accessToken}';
      print('[EmbyPage] 使用备用简单 Stream URL: $playbackUrl');
    }

    print('[EmbyPage] 最终播放 URL: $playbackUrl');

    // 构建播放器需要的 HTTP headers（只包含认证信息，不包含 Content-Type）
    final playbackHeaders = <String, String>{
      'X-Emby-Authorization':
          'MediaBrowser Client="BovaPlayer", Device="Flutter", DeviceId="bova-flutter", Version="1.0.0", Token="${server.accessToken}"',
    };

    // 获取字幕列表（优先使用 PlaybackInfo 中的 MediaStreams 和 DeliveryUrl）
    final subtitles = await _fetchSubtitles(
      itemId,
      mediaSourceId: mediaSourceId,
      mediaStreamsOverride: playbackMediaStreams,
    );

    // 确保有有效的播放 URL
    if (playbackUrl == null || playbackUrl.isEmpty) {
      if (mounted) {
        _showWorkspaceSnackBar(S.of(context).embyPlaybackUrlFailed,
            isError: true);
      }
      return;
    }

    // 构建流画像与同季剧集播放列表
    String? vCodec;
    String? aCodec;
    int? vWidth;
    int? vHeight;
    bool hasEmbeddedSubs = false;
    bool hasAssSubs = false;
    if (playbackMediaStreams != null) {
      for (final rawStream in playbackMediaStreams) {
        if (rawStream is! Map) continue;
        final sType = rawStream['Type']?.toString();
        final sCodec = rawStream['Codec']?.toString().toLowerCase();
        if (sType == 'Video' && vCodec == null) {
          vCodec = sCodec;
          vWidth = (rawStream['Width'] as num?)?.toInt();
          vHeight = (rawStream['Height'] as num?)?.toInt();
        } else if (sType == 'Audio' &&
            (aCodec == null ||
                rawStream['Index'] == _selectedAudioStreamIndex)) {
          aCodec = sCodec;
        } else if (sType == 'Subtitle') {
          if (rawStream['IsExternal'] != true) {
            hasEmbeddedSubs = true;
          }
          if (sCodec == 'ass' || sCodec == 'ssa') {
            hasAssSubs = true;
          }
        }
      }
    }
    final parsedContainer = mediaSourceContainer != null &&
            mediaSourceContainer.isNotEmpty
        ? MediaContainer.fromUrl('file.${mediaSourceContainer.split(',').first}')
        : MediaContainer.fromUrl(playbackUrl!);
    final playbackProfile = PlaybackProfile(
      container:
          parsedContainer == MediaContainer.unknown ? null : parsedContainer,
      videoCodec: vCodec,
      audioCodec: aCodec,
      width: vWidth,
      height: vHeight,
      hasEmbeddedSubtitles: hasEmbeddedSubs,
      hasAssSubtitle: hasAssSubs,
    );

    List<PlaybackPlaylistItem>? seasonPlaylist;
    int? seasonPlaylistIndex;
    for (final epList in _seasonEpisodes.values) {
      final idx = epList.indexWhere((ep) => ep['Id']?.toString() == itemId);
      if (idx >= 0 && epList.length > 1) {
        seasonPlaylistIndex = idx;
        seasonPlaylist = [
          for (var i = 0; i < epList.length; i++)
            () {
              final ep = epList[i];
              final epId = ep['Id']?.toString() ?? '';
              final epSeries = ep['SeriesName']?.toString() ?? '';
              final epSeason = ep['ParentIndexNumber'];
              final epNum = ep['IndexNumber'];
              final epName = ep['Name']?.toString() ?? 'Episode ${i + 1}';
              final epTitle = (epSeries.isNotEmpty &&
                      epSeason != null &&
                      epNum != null)
                  ? '$epSeries S${epSeason.toString().padLeft(2, '0')}E${epNum.toString().padLeft(2, '0')} · $epName'
                  : epName;
              final epUrl = i == idx
                  ? playbackUrl!
                  : '$baseUrl/Videos/$epId/stream?Static=false&api_key=${server.accessToken}';
              return PlaybackPlaylistItem(
                url: epUrl,
                title: epTitle,
                itemId: epId.isEmpty ? null : epId,
                httpHeaders: playbackHeaders,
                subtitles: i == idx ? subtitles : null,
                profile: i == idx ? playbackProfile : const PlaybackProfile(),
              );
            }(),
        ];
        break;
      }
    }

    // 使用页面导航进入播放器
    if (mounted) {
      DesktopPlayerLauncher.openPlayer(
        context: context,
        url: playbackUrl!,
        title: fullTitle,
        httpHeaders: playbackHeaders,
        subtitles: subtitles,
        itemId: itemId,
        serverUrl: server.url,
        accessToken: server.accessToken,
        userId: server.userId,
        startPosition: savedPosition,
        startTimeTicks: startTimeTicks,
        profile: playbackProfile,
        playlist: seasonPlaylist,
        playlistIndex: seasonPlaylistIndex,
      ).then((launchMode) {
        if (launchMode != PlayerLaunchMode.inline) {
          return;
        }
        print('[EmbyPage] 播放器关闭，2秒后刷新继续观看');
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted && identical(_activeServer, server)) {
            unawaited(
                _loadOptionalDashboardRows(server, _connectionGeneration));
          }
        });
      });
    }
  }

  /// 获取字幕列表
  Future<List<Map<String, String>>> _fetchSubtitles(
    String itemId, {
    String? mediaSourceId,
    List<dynamic>? mediaStreamsOverride,
  }) async {
    try {
      final server = _activeServer!;
      var baseUrl = server.url.replaceFirst(RegExp(r'/+$'), '');
      if (baseUrl.contains(':443')) {
        baseUrl = baseUrl.replaceAll(':443', '');
      }

      List<dynamic>? mediaStreams = mediaStreamsOverride;
      if (mediaStreams == null) {
        final embyBase =
            baseUrl.endsWith('/emby') ? baseUrl : '$baseUrl/emby';
        final url =
            '$embyBase/Items/$itemId?Fields=MediaStreams&api_key=${server.accessToken}';
        final response = await _get(Uri.parse(url), headers: _headers());
        if (response.statusCode == 200) {
          final data = json.decode(utf8.decode(response.bodyBytes));
          mediaStreams = data['MediaStreams'] as List<dynamic>?;
        }
      }

      if (mediaStreams != null) {
        final subtitles = <Map<String, String>>[];
        final effectiveSourceId =
            (mediaSourceId != null && mediaSourceId.isNotEmpty)
                ? mediaSourceId
                : itemId;

        for (final stream in mediaStreams) {
          if (stream is! Map || stream['Type'] != 'Subtitle') continue;
          if (stream['IsExternal'] != true) continue;
          final index = stream['Index'] as int?;
          if (index == null) continue;

          final language = stream['Language']?.toString() ??
              stream['DisplayLanguage']?.toString() ??
              'Unknown';
          final title = stream['DisplayTitle']?.toString() ?? language;
          final deliveryUrl = stream['DeliveryUrl']?.toString();

          String subtitleUrl;
          if (deliveryUrl != null && deliveryUrl.isNotEmpty) {
            if (deliveryUrl.startsWith('http')) {
              subtitleUrl = deliveryUrl;
            } else if (baseUrl.endsWith('/emby') &&
                deliveryUrl.startsWith('/emby/')) {
              subtitleUrl =
                  '${baseUrl.substring(0, baseUrl.length - 5)}$deliveryUrl';
            } else {
              subtitleUrl =
                  '$baseUrl${deliveryUrl.startsWith('/') ? '' : '/'}$deliveryUrl';
            }
            if (!subtitleUrl.contains('api_key=')) {
              subtitleUrl +=
                  '${subtitleUrl.contains('?') ? '&' : '?'}api_key=${server.accessToken}';
            }
          } else {
            final embyBase =
                baseUrl.endsWith('/emby') ? baseUrl : '$baseUrl/emby';
            subtitleUrl =
                '$embyBase/Videos/$itemId/$effectiveSourceId/Subtitles/$index/Stream.srt?api_key=${server.accessToken}';
          }

          subtitles.add({
            'title': title,
            'url': subtitleUrl,
            'language': language,
          });
        }

        print('[EmbyPage] 找到 ${subtitles.length} 个字幕');
        return subtitles;
      }
    } catch (e) {
      print('[EmbyPage] 获取字幕失败: $e');
    }

    return [];
  }

  void _goToServerList() {
    _connectionGeneration++;
    // 如果是从媒体库进入的（有 initialServer），直接返回上一页
    if (widget.initialServer != null) {
      Navigator.pop(context);
      return;
    }

    // 否则切换到服务器列表
    setState(() {
      _viewMode = EmbyViewMode.serverList;
      _connecting = false;
      _loadingLibrary = false;
      _isLoading = false;
      _connected = false;
      _errorMsg = null;
      _dashboardWarning = null;
      _activeServer = null;
      _libraries = [];
      _viewItems = {};
      _browseItems = [];
      _navigationStack = [];
      _selectedItem = null;
    });
  }

  void _goToDashboard() {
    setState(() {
      _viewMode = EmbyViewMode.dashboard;
      _browseItems = [];
      _navigationStack = [];
      _selectedItem = null;
    });
    _loadDashboard();
  }

  void _goBack() {
    if (_viewMode == EmbyViewMode.itemDetail) {
      setState(() {
        _selectedItem = null;
        _viewMode = _navigationStack.isEmpty
            ? EmbyViewMode.dashboard
            : EmbyViewMode.browser;
      });
    } else if (_viewMode == EmbyViewMode.browser) {
      if (_navigationStack.isNotEmpty) {
        _navigationStack.removeLast();
        if (_navigationStack.isEmpty) {
          _goToDashboard();
        } else {
          final prev = _navigationStack.last;
          _loadBrowserItems(prev[0], prev[1], recursive: true);
        }
      } else {
        _goToDashboard();
      }
    }
  }

  // ============== 页面路由 ==============

  @override
  Widget build(BuildContext context) {
    print('[EmbyPage] build 被调用，当前模式: $_viewMode');

    try {
      return WillPopScope(
        onWillPop: () async {
          print('[EmbyPage] ========== onWillPop 被调用 ==========');
          print('[EmbyPage] 当前模式: $_viewMode');
          print('[EmbyPage] 导航栈: $_navigationStack');

          // 处理返回逻辑
          switch (_viewMode) {
            case EmbyViewMode.itemDetail:
              print('[EmbyPage] ✓ 从详情页返回');
              _goBack();
              return false;

            case EmbyViewMode.browser:
              print('[EmbyPage] ✓ 从浏览页返回');
              _goBack();
              return false;

            case EmbyViewMode.dashboard:
              print('[EmbyPage] ✓ 从首页返回');
              // 如果是从媒体库进入的，直接返回上一页
              if (widget.initialServer != null) {
                print('[EmbyPage] 返回到媒体库');
                return true;
              }
              // 否则返回到服务器列表
              print('[EmbyPage] 返回到服务器列表');
              _goToServerList();
              return false;

            case EmbyViewMode.serverList:
              if (widget.embedded || widget.initialServer != null) {
                print('[EmbyPage] ✓ 在嵌入式服务器列表页，返回媒体库');
                return true;
              }
              print('[EmbyPage] ✓ 在服务器列表页，显示退出确认');
              final shouldExit = await _showExitConfirmDialog();
              print('[EmbyPage] 用户选择: ${shouldExit ? "退出" : "取消"}');
              return shouldExit;
          }
        },
        child: _buildCurrentView(),
      );
    } catch (e, stackTrace) {
      print('[EmbyPage] 构建页面时出错: $e');
      print('[EmbyPage] 堆栈跟踪: $stackTrace');

      return _buildErrorPage(e);
    }
  }

  Future<bool> _showExitConfirmDialog() async {
    print('[EmbyPage] 显示退出确认对话框');

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false, // 防止点击外部关闭
      builder: (context) => AlertDialog(
        backgroundColor: EmbyColors.of(context).cardBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
        ),
        title: Text(
          S.of(context).embyExitApp,
          style: TextStyle(
              color: EmbyColors.of(context).textPrimary,
              fontWeight: FontWeight.w600),
        ),
        content: Text(
          S.of(context).embyExitAppConfirm,
          style: TextStyle(color: EmbyColors.of(context).textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () {
              print('[EmbyPage] 用户点击取消');
              Navigator.pop(context, false);
            },
            child: Text(S.of(context).cancel,
                style: TextStyle(color: EmbyColors.of(context).textSecondary)),
          ),
          ElevatedButton(
            onPressed: () {
              print('[EmbyPage] 用户点击退出');
              Navigator.pop(context, true);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: EmbyColors.of(context).primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
              ),
            ),
            child: Text(S.of(context).embyExitApp),
          ),
        ],
      ),
    );

    print('[EmbyPage] 对话框返回结果: $result');
    return result ?? false;
  }

  Widget _buildCurrentView() {
    if (_connecting || _errorMsg != null) {
      final server = _activeServer ?? widget.initialServer;
      final body = EmbyConnectionStatus(
        serverName: server?.name ?? S.of(context).embyServers,
        serverUrl: server?.url ?? '',
        connecting: _connecting,
        loadingLibrary: _loadingLibrary,
        error: _errorMsg,
        onBack: _goToServerList,
        onRetry: () {
          if (server != null) {
            unawaited(_connectServer(server));
          } else {
            unawaited(_initializeServers());
          }
        },
      );
      // Embedded media-source routes have no Scaffold of their own. Keep the
      // loading/error panel in the route body instead of a hidden SnackBar.
      if (widget.embedded) {
        return _buildWorkspacePage(
          title: server?.name ?? S.of(context).embyServers,
          body: body,
          onBack: _goToServerList,
        );
      }
      return Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        appBar: AppBar(
          title: Text(server?.name ?? S.of(context).embyServers),
          leading: IconButton(
            tooltip: S.of(context).embyBackToLibrary,
            onPressed: _goToServerList,
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        body: body,
      );
    }
    switch (_viewMode) {
      case EmbyViewMode.serverList:
        return _buildServerListPage();
      case EmbyViewMode.dashboard:
        return _buildDashboard();
      case EmbyViewMode.browser:
        return _buildBrowserPage();
      case EmbyViewMode.itemDetail:
        return _buildItemDetailPage();
    }
  }

  Widget _buildErrorPage(Object error) {
    final body = Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline_rounded,
              color: Colors.red.shade400, size: 64),
          const SizedBox(height: 16),
          Text(
            S.of(context).embyPageLoadFailed,
            style: TextStyle(
              color: EmbyColors.of(context).textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              error.toString(),
              style: TextStyle(
                  color: EmbyColors.of(context).textSecondary, fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: () {
              setState(() {
                _viewMode = EmbyViewMode.serverList;
              });
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: EmbyColors.of(context).primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
              ),
            ),
            child: Text(S.of(context).retry),
          ),
        ],
      ),
    );

    if (widget.embedded) {
      return _buildWorkspacePage(
        title: 'Emby',
        body: body,
        onBack: _goToServerList,
      );
    }

    return Scaffold(
      backgroundColor: EmbyColors.of(context).background,
      appBar: AppBar(
        title: Text('Emby'),
        backgroundColor: EmbyColors.of(context).cardBackground,
        foregroundColor: EmbyColors.of(context).textPrimary,
      ),
      body: body,
    );
  }

  // ===================================
  //  1) 服务器列表页 - 现代化设计
  // ===================================

  Widget _buildServerListPage() {
    final content =
        _servers.isEmpty ? _buildEmptyServerList() : _buildServerList();

    if (widget.embedded) {
      return _buildWorkspacePage(
        title: S.of(context).embyServers,
        body: content,
        onBack: Navigator.of(context).canPop() ? _goToServerList : null,
        actions: [
          WorkspaceIconButton(
            icon: Icons.add_rounded,
            tooltip: S.of(context).embyAddServerTooltip,
            onPressed: _showAddServerDialog,
          ),
        ],
      );
    }

    return Scaffold(
      backgroundColor: EmbyColors.of(context).background,
      appBar: _buildDesktopAppBar(
        title: Text('BovaPlayer'),
        actions: [
          IconButton(
            icon: Icon(Icons.add_rounded,
                color: EmbyColors.of(context).textPrimary),
            onPressed: () => _showAddServerDialog(),
            tooltip: S.of(context).embyAddServerTooltip,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: content,
    );
  }

  Widget _buildEmptyServerList() {
    if (widget.embedded) {
      return _buildEmbeddedEmptyState(
        icon: Icons.dns_outlined,
        title: S.of(context).embyNoServers,
        subtitle: S.of(context).embyNoServersHint,
      );
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: EmbyColors.of(context).primaryLight,
            ),
            child: Icon(
              Icons.dns_outlined,
              size: 40,
              color: EmbyColors.of(context).primary,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            S.of(context).embyNoServers,
            style: TextStyle(
              color: EmbyColors.of(context).textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            S.of(context).embyNoServersHintMobile,
            style: TextStyle(
                color: EmbyColors.of(context).textSecondary, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildServerList() {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: _servers.length,
      itemBuilder: (ctx, i) {
        final s = _servers[i];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: EmbyColors.of(context).cardBackground,
            borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
            boxShadow: EmbyColors.of(context).cardShadow,
          ),
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            leading: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [
                    EmbyColors.of(context).primary,
                    EmbyColors.of(context).primaryDark
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Icon(Icons.dns, color: Colors.white, size: 24),
            ),
            title: Text(
              s.name,
              style: TextStyle(
                color: EmbyColors.of(context).textPrimary,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Text(
                  s.url,
                  style: TextStyle(
                    color: EmbyColors.of(context).textSecondary,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  S.of(context).embyUser(s.username),
                  style: TextStyle(
                    color: EmbyColors.of(context).textTertiary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
            trailing: (_isLoading && _activeServer == s)
                ? SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: EmbyColors.of(context).primary,
                    ),
                  )
                : Icon(Icons.chevron_right,
                    color: EmbyColors.of(context).textTertiary),
            onTap: _isLoading ? null : () => _connectServer(s),
            onLongPress: () => _showServerOptions(i),
          ),
        );
      },
    );
  }

  void _showServerOptions(int index) {
    showModalBottomSheet(
      context: context,
      backgroundColor: EmbyColors.of(context).cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppTheme.radiusLarge)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: EmbyColors.of(context).textTertiary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            ListTile(
              leading: Icon(Icons.edit_rounded,
                  color: EmbyColors.of(context).primary),
              title: Text(S.of(context).edit,
                  style: TextStyle(color: EmbyColors.of(context).textPrimary)),
              onTap: () {
                Navigator.pop(ctx);
                _showAddServerDialog(editIndex: index);
              },
            ),
            ListTile(
              leading: Icon(Icons.delete_rounded,
                  color: EmbyColors.of(context).error),
              title: Text(S.of(context).delete,
                  style: TextStyle(color: EmbyColors.of(context).error)),
              onTap: () {
                Navigator.pop(ctx);
                _removeServer(index);
              },
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  void _showAddServerDialog({int? editIndex}) {
    final isEdit = editIndex != null;
    final nameCtrl =
        TextEditingController(text: isEdit ? _servers[editIndex].name : '');
    final urlCtrl = TextEditingController(
        text: isEdit ? _servers[editIndex].url : 'https://');
    final userCtrl =
        TextEditingController(text: isEdit ? _servers[editIndex].username : '');
    final passCtrl =
        TextEditingController(text: isEdit ? _servers[editIndex].password : '');

    showDialog(
      context: context,
      builder: (ctx) {
        final dialogScheme = Theme.of(ctx).colorScheme;
        final dialogDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: EmbyColors.of(ctx).cardBackground,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: dialogScheme.outlineVariant
                  .withValues(alpha: dialogDark ? 0.55 : 0.7),
              width: 0.5,
            ),
          ),
          title: Text(
            isEdit
                ? S.of(context).embyEditServer
                : S.of(context).embyAddServerTooltip,
            style: TextStyle(
              color: EmbyColors.of(context).textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _dialogField(nameCtrl, S.of(context).embyServerName,
                    S.of(context).embyServerNameHint),
                const SizedBox(height: 12),
                _dialogField(urlCtrl, S.of(context).embyServerAddress,
                    'https://your-server:8096'),
                const SizedBox(height: 12),
                _dialogField(userCtrl, S.of(context).embyUsername, ''),
                const SizedBox(height: 12),
                _dialogField(passCtrl, S.of(context).embyPassword, '',
                    obscure: true),
                if (_errorMsg != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color:
                          EmbyColors.of(context).error.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
                      border: Border.all(
                        color: EmbyColors.of(context)
                            .error
                            .withValues(alpha: 0.18),
                      ),
                    ),
                    child: Text(
                      _errorMsg!,
                      style: TextStyle(
                          color: EmbyColors.of(context).error, fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                S.of(context).cancel,
                style: TextStyle(color: EmbyColors.of(context).textSecondary),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: dialogScheme.primary,
                foregroundColor: dialogScheme.onPrimary,
              ),
              onPressed: () {
                final name = nameCtrl.text.trim();
                final url = urlCtrl.text.trim();
                final user = userCtrl.text.trim();
                if (name.isEmpty || url.isEmpty || user.isEmpty) return;
                final server = EmbyServer(
                  name: name,
                  url: url,
                  username: user,
                  password: passCtrl.text,
                );
                if (isEdit) {
                  setState(() => _servers[editIndex] = server);
                  _saveServers();
                } else {
                  _addServer(server);
                }
                Navigator.pop(ctx);
              },
              child: Text(isEdit ? S.of(context).save : S.of(context).add),
            ),
          ],
        );
      },
    );
  }

  Widget _dialogField(TextEditingController c, String label, String hint,
      {bool obscure = false}) {
    return TextField(
      controller: c,
      obscureText: obscure,
      style: TextStyle(color: EmbyColors.of(context).textPrimary, fontSize: 14),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: TextStyle(
            color: EmbyColors.of(context).textSecondary, fontSize: 13),
        hintStyle:
            TextStyle(color: EmbyColors.of(context).textTertiary, fontSize: 13),
        filled: true,
        fillColor: EmbyColors.of(context).background,
        contentPadding:
            const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          borderSide: BorderSide(
              color: EmbyColors.of(context).textTertiary.withOpacity(0.2)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          borderSide:
              BorderSide(color: EmbyColors.of(context).primary, width: 2),
        ),
      ),
    );
  }

  // ===================================
  //  2) 仪表板 - 现代化设计
  // ===================================
  Widget _buildDashboard() {
    final dashboardBody = ScrollbarTheme(
      data: ScrollbarThemeData(
        thumbColor: MaterialStateProperty.all(
            EmbyColors.of(context).primary.withOpacity(0.4)),
        trackBorderColor: MaterialStateProperty.all(Colors.transparent),
        crossAxisMargin: 2,
        mainAxisMargin: 2,
        minThumbLength: 64,
      ),
      child: Scrollbar(
        thumbVisibility: true,
        trackVisibility: false,
        interactive: true,
        thickness: 8,
        radius: const Radius.circular(4),
        controller: _dashboardScrollController,
        child: CustomScrollView(
          controller: _dashboardScrollController,
          slivers: [
            if (_dashboardWarning != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: MaterialBanner(
                    content: Text(S
                        .of(context)
                        .embyConnectPartialContent(_dashboardWarning!)),
                    leading: const Icon(Icons.info_outline),
                    actions: [
                      TextButton(
                        onPressed: () => unawaited(_loadDashboard()),
                        child: Text(S.of(context).retry),
                      ),
                    ],
                  ),
                ),
              ),
            if (_connected &&
                _libraries.isEmpty &&
                _continueWatching.isEmpty &&
                _latestItems.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.video_library_outlined, size: 44),
                        const SizedBox(height: 16),
                        Text(S.of(context).embyNoContent,
                            style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 8),
                        Text(S.of(context).embyNoContentHint,
                            textAlign: TextAlign.center),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            OutlinedButton(
                              onPressed: _goToServerList,
                              child: Text(S.of(context).embyBackToLibrary),
                            ),
                            FilledButton(
                              onPressed: () => unawaited(_loadDashboard()),
                              child: Text(S.of(context).retry),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            // 1. 全出血轮播横幅 (如果有最新内容)
            if (_latestItems.isNotEmpty)
              SliverToBoxAdapter(
                child: _buildFeaturedCarousel(),
              ),

            // 2. 服务器信息展示 (已移除)

            // 继续观看
            if (_continueWatching.isNotEmpty) ...[
              const SliverToBoxAdapter(child: SizedBox(height: 8)),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Text(
                    S.of(context).embyContinueWatching,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: EmbyColors.of(context).textPrimary,
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: _buildContinueWatchingRow(),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
            ],

            // 媒体库列表
            for (final lib in _libraries) ...[
              SliverToBoxAdapter(
                child: Container(
                  color: EmbyColors.of(context).cardBackground,
                  padding: const EdgeInsets.only(top: 24, bottom: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                lib['Name'] ?? '',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                  color: EmbyColors.of(context).textPrimary,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                setState(() {
                                  _navigationStack = [
                                    [lib['Id'], lib['Name'] ?? '']
                                  ];
                                  _viewMode = EmbyViewMode.browser;
                                });
                                _loadBrowserItems(lib['Id'], lib['Name'] ?? '',
                                    recursive: true);
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: EmbyColors.of(context).primary,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    S.of(context).embyShowAll,
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(Icons.arrow_forward_ios, size: 12),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Container(
                  color: EmbyColors.of(context).cardBackground,
                  child: _buildViewItemsRow(lib['Id'] ?? ''),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      ),
    );

    if (widget.embedded) {
      return _buildWorkspacePage(
        toolbarKey: const ValueKey('emby-dashboard-toolbar'),
        title: _activeServer?.name ?? 'Emby',
        titleWidget: WorkspaceBreadcrumbs(entries: [
          WorkspaceBreadcrumb(
            label: S.of(context).navMediaLibrary,
            onTap: _goToServerList,
          ),
          WorkspaceBreadcrumb(label: _activeServer?.name ?? 'Emby'),
        ]),
        onBack: _goToServerList,
        actions: [
          WorkspaceIconButton(
            icon: Icons.refresh_rounded,
            tooltip: S.of(context).embyRefresh,
            onPressed: () => unawaited(_loadDashboard()),
          ),
        ],
        body: dashboardBody,
      );
    }

    return Scaffold(
      backgroundColor: EmbyColors.of(context).background,
      extendBodyBehindAppBar: true,
      appBar: _buildDesktopAppBar(
        title: const Text('BovaPlayer'),
        transparent: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: () {
              if (_viewMode == EmbyViewMode.dashboard) {
                _loadDashboard();
              } else {
                _loadBrowserItems(
                    _navigationStack.last[0], _navigationStack.last[1],
                    recursive: true);
              }
            },
            tooltip: S.of(context).embyRefresh,
          ),
          IconButton(
            icon: const Icon(Icons.menu_rounded, color: Colors.white),
            onPressed: _goToServerList,
            tooltip: S.of(context).embySwitchServer,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: dashboardBody,
    );
  }

  // ============== 轮播横幅 ==============

  Widget _buildFeaturedCarousel() {
    final featuredItems = _latestItems.take(5).toList();
    if (featuredItems.isEmpty) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      height: 540,
      child: Stack(
        children: [
          PageView.builder(
            itemCount: featuredItems.length,
            controller: _carouselController,
            onPageChanged: (index) {
              setState(() => _carouselIndex = index);
            },
            itemBuilder: (_, i) {
              final item = featuredItems[i];
              final name = item['Name'] ?? '';
              final itemId = item['Id'] ?? '';
              final type = item['Type'] ?? '';
              final overview = (item['Overview'] ?? '').toString().trim();
              final year = item['ProductionYear']?.toString() ?? '';
              final ratingValue = item['CommunityRating'];
              final rating =
                  ratingValue is num ? ratingValue.toStringAsFixed(1) : '';
              final backdropUrl =
                  _imageUrl(itemId, type: 'Backdrop', maxWidth: 1600);

              return GestureDetector(
                onTap: () => _handleItemClick(item),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.network(
                      backdropUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        color: EmbyColors.of(context).primaryLight,
                        child: Icon(
                          _itemIcon(type),
                          color: EmbyColors.of(context).textTertiary,
                          size: 60,
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ShaderMask(
                          shaderCallback: (bounds) => const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.transparent,
                              Color.fromRGBO(255, 255, 255, 0.20),
                              Color.fromRGBO(255, 255, 255, 0.74),
                              Color.fromRGBO(255, 255, 255, 1),
                            ],
                            stops: [0.0, 0.44, 0.64, 0.84, 1.0],
                          ).createShader(bounds),
                          blendMode: BlendMode.dstIn,
                          child: Transform.scale(
                            scale: 1.08,
                            child: ImageFiltered(
                              imageFilter:
                                  ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                              child: Image.network(
                                backdropUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const SizedBox.shrink(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              const Color(0xFF130D08).withValues(alpha: 0.10),
                              Colors.transparent,
                              const Color(0xFF18110B).withValues(alpha: 0.12),
                              EmbyColors.of(context)
                                  .background
                                  .withValues(alpha: 0.18),
                              EmbyColors.of(context)
                                  .background
                                  .withValues(alpha: 0.82),
                              EmbyColors.of(context).background,
                            ],
                            stops: const [0.0, 0.24, 0.52, 0.68, 0.88, 1.0],
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(72, 28, 72, 48),
                        child: Column(
                          children: [
                            const Spacer(flex: 11),
                            if (year.isNotEmpty || rating.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (year.isNotEmpty)
                                      Text(
                                        year,
                                        style: TextStyle(
                                          color: _carouselBodyColor.withValues(
                                              alpha: 0.90),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 1.8,
                                        ),
                                      ),
                                    if (year.isNotEmpty && rating.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10),
                                        child: Container(
                                          width: 4,
                                          height: 4,
                                          decoration: BoxDecoration(
                                            color: _carouselBodyColor
                                                .withValues(alpha: 0.72),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ),
                                    if (rating.isNotEmpty)
                                      Text(
                                        '★ $rating',
                                        style: TextStyle(
                                          color: _carouselBodyColor.withValues(
                                              alpha: 0.90),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 0.4,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            _buildCarouselTitle(item, name),
                            if (overview.isNotEmpty) ...[
                              const SizedBox(height: 18),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 820),
                                child: Text(
                                  overview,
                                  textAlign: TextAlign.center,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: _carouselBodyColor.withValues(
                                        alpha: 0.88),
                                    fontSize: 14,
                                    height: 1.72,
                                    fontWeight: FontWeight.w500,
                                    shadows: const [
                                      Shadow(
                                        color: Color.fromRGBO(20, 12, 6, 0.28),
                                        blurRadius: 12,
                                        offset: Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 22),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: List.generate(
                                featuredItems.length,
                                (dotIndex) => AnimatedContainer(
                                  duration: const Duration(milliseconds: 220),
                                  curve: Curves.easeOutCubic,
                                  width: dotIndex == _carouselIndex ? 18 : 6,
                                  height: 6,
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  decoration: BoxDecoration(
                                    color: dotIndex == _carouselIndex
                                        ? _carouselTitleColor
                                        : _carouselBodyColor.withValues(
                                            alpha: 0.34),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          if (featuredItems.length > 1)
            Positioned(
              left: 16,
              top: 0,
              bottom: 0,
              child: Center(
                child: _buildCarouselArrow(
                  icon: Icons.chevron_left_rounded,
                  onTap: () {
                    final page = _carouselController.page?.round() ?? 0;
                    if (page > 0) {
                      _carouselController.previousPage(
                        duration: const Duration(milliseconds: 320),
                        curve: Curves.easeOutCubic,
                      );
                    } else {
                      _carouselController.animateToPage(
                        featuredItems.length - 1,
                        duration: const Duration(milliseconds: 380),
                        curve: Curves.easeOutCubic,
                      );
                    }
                  },
                ),
              ),
            ),
          if (featuredItems.length > 1)
            Positioned(
              right: 16,
              top: 0,
              bottom: 0,
              child: Center(
                child: _buildCarouselArrow(
                  icon: Icons.chevron_right_rounded,
                  onTap: () {
                    final page = _carouselController.page?.round() ?? 0;
                    if (page < featuredItems.length - 1) {
                      _carouselController.nextPage(
                        duration: const Duration(milliseconds: 320),
                        curve: Curves.easeOutCubic,
                      );
                    } else {
                      _carouselController.animateToPage(
                        0,
                        duration: const Duration(milliseconds: 380),
                        curve: Curves.easeOutCubic,
                      );
                    }
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCarouselArrow({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.24),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: IconButton(
        icon: Icon(icon, color: Colors.white.withValues(alpha: 0.94), size: 30),
        onPressed: onTap,
      ),
    );
  }

  Widget _buildContinueWatchingRow() {
    return SizedBox(
      height: 240,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _continueWatching.length,
        itemBuilder: (_, i) {
          final item = _continueWatching[i];
          final type = item['Type'] ?? '';
          final itemId = item['Id'] ?? '';
          final seriesName = item['SeriesName'];
          final parentIndex = item['ParentIndexNumber'];
          final indexNumber = item['IndexNumber'];
          final userData = item['UserData'] as Map<String, dynamic>?;
          final playedPercentage = userData?['PlayedPercentage'] ?? 0.0;

          String displayName = item['Name'] ?? '';
          String imageId = itemId;

          if (type == 'Episode' && seriesName != null) {
            displayName = seriesName;
            if (parentIndex != null && indexNumber != null) {
              displayName +=
                  ' s${parentIndex.toString().padLeft(2, '0')}-e${indexNumber.toString().padLeft(2, '0')}';
            }
            if (item['SeriesId'] != null) {
              imageId = item['SeriesId'];
            }
          }

          return GestureDetector(
            onTap: () => _handleItemClick(item),
            child: Container(
              width: 160,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
                boxShadow: EmbyColors.of(context).cardShadow,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // 背景图
                    Image.network(
                      _imageUrl(imageId, type: 'Primary', maxWidth: 400),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        color: EmbyColors.of(context).primaryLight,
                        child: Icon(
                          _itemIcon(type),
                          color: EmbyColors.of(context).textTertiary,
                          size: 40,
                        ),
                      ),
                    ),
                    // 渐变遮罩
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withOpacity(0.8),
                            ],
                            stops: const [0.4, 1.0],
                          ),
                        ),
                      ),
                    ),
                    // 播放进度条
                    if (playedPercentage > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: LinearProgressIndicator(
                          value: playedPercentage / 100,
                          backgroundColor: Colors.white.withOpacity(0.3),
                          valueColor: AlwaysStoppedAnimation<Color>(
                              EmbyColors.of(context).primary),
                          minHeight: 4,
                        ),
                      ),
                    // 标题和播放按钮
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 12,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              displayName,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: EmbyColors.of(context).primary,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildViewItemsRow(String viewId) {
    final items = _viewItems[viewId];
    if (items == null) {
      return SizedBox(
        height: 280,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: 6,
          itemBuilder: (_, __) => _buildSkeletonCard(),
        ),
      );
    }
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: EmbyColors.of(context).workspaceSurface,
            borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
            border: Border.all(
              color: EmbyColors.of(context).textPrimary.withValues(alpha: 0.06),
            ),
          ),
          child: Text(
            S.of(context).embyNoContent,
            style: TextStyle(
                color: EmbyColors.of(context).textTertiary, fontSize: 13),
          ),
        ),
      );
    }
    return SizedBox(
      height: 280,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        itemBuilder: (_, i) => _posterCard(items[i]),
      ),
    );
  }

  Widget _posterCard(Map<String, dynamic> item) {
    final name = item['Name'] ?? '';
    final year = item['ProductionYear']?.toString() ?? '';
    final itemId = item['Id'] ?? '';
    final type = item['Type'] ?? '';
    final childCount = type == 'Series'
        ? (item['RecursiveItemCount'] ?? item['ChildCount'])
        : item['ChildCount'];

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _handleItemClick(item),
        child: Container(
          width: 160,
          margin: const EdgeInsets.only(right: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 海报图片 - 现代化设计
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
                    boxShadow: EmbyColors.of(context).cardShadow,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // 背景和图片
                        Container(
                          color: EmbyColors.of(context).primaryLight,
                          child: Image.network(
                            _imageUrl(itemId, maxWidth: 400),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Center(
                              child: Icon(
                                _itemIcon(type),
                                color: EmbyColors.of(context)
                                    .primary
                                    .withOpacity(0.3),
                                size: 40,
                              ),
                            ),
                          ),
                        ),
                        // 渐变遮罩
                        Positioned.fill(
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withOpacity(0.4),
                                ],
                                stops: const [0.6, 1.0],
                              ),
                            ),
                          ),
                        ),
                        // 剧集数标签（如果有）
                        if (type == 'Series' && childCount != null)
                          Positioned(
                            top: 8,
                            right: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: EmbyColors.of(context).primary,
                                borderRadius:
                                    BorderRadius.circular(AppTheme.radiusSmall),
                              ),
                              child: Text(
                                '$childCount',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // 标题
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: EmbyColors.of(context).textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              // 年份
              if (year.isNotEmpty)
                Text(
                  year,
                  style: TextStyle(
                    color: EmbyColors.of(context).textSecondary,
                    fontSize: 11,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _libraryIcon(String type) {
    switch (type) {
      case 'movies':
        return Icons.movie_outlined;
      case 'tvshows':
        return Icons.tv_rounded;
      case 'music':
        return Icons.music_note_rounded;
      default:
        return Icons.folder_outlined;
    }
  }

  IconData _itemIcon(String type) {
    switch (type) {
      case 'Movie':
      case 'Video':
        return Icons.movie_rounded;
      case 'Episode':
        return Icons.tv_rounded;
      case 'Series':
      case 'BoxSet':
        return Icons.tv_rounded;
      case 'Season':
        return Icons.folder_rounded;
      case 'Folder':
      case 'CollectionFolder':
      case 'UserView':
        return Icons.folder_rounded;
      default:
        return Icons.description_rounded;
    }
  }

  // 骨架屏加载卡片
  Widget _buildSkeletonCard() {
    return Container(
      width: 160,
      margin: const EdgeInsets.only(right: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 海报骨架
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: EmbyColors.of(context).primaryLight,
                borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
              ),
              child: Center(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.3, end: 1.0),
                  duration: const Duration(milliseconds: 1000),
                  curve: Curves.easeInOut,
                  builder: (context, value, child) {
                    return Opacity(
                      opacity: value,
                      child: Icon(
                        Icons.image_outlined,
                        size: 40,
                        color: EmbyColors.of(context)
                            .textTertiary
                            .withOpacity(0.3),
                      ),
                    );
                  },
                  onEnd: () {
                    // 循环动画
                    if (mounted) {
                      setState(() {});
                    }
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          // 标题骨架
          Container(
            height: 14,
            width: 100,
            decoration: BoxDecoration(
              color: EmbyColors.of(context).primaryLight,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 6),
          // 副标题骨架
          Container(
            height: 12,
            width: 60,
            decoration: BoxDecoration(
              color: EmbyColors.of(context).primaryLight,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ],
      ),
    );
  }

  // ===================================
  //  3) Browser 浏览页 (面包屑导航 + 网格)
  // ===================================

  Widget _buildBrowserPage() {
    final sortMenu = PopupMenuButton<String>(
      key: const ValueKey('emby-browser-sort'),
      padding: EdgeInsets.zero,
      icon: const Icon(Icons.sort_rounded, size: 18),
      tooltip: S.of(context).embySortTooltip,
      onSelected: (value) {
        setState(() {
          _sortBy = value;
        });
        if (_navigationStack.isNotEmpty) {
          final current = _navigationStack.last;
          _loadBrowserItems(current[0], current[1], recursive: true);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'DateCreated',
          child: Text(S.of(context).embyLatestAdded),
        ),
        PopupMenuItem(
          value: 'SortName',
          child: Text(S.of(context).embyServerName),
        ),
        PopupMenuItem(
          value: 'ProductionYear',
          child: Text(S.of(context).embyYearSort),
        ),
        PopupMenuItem(
          value: 'CommunityRating',
          child: Text(S.of(context).embyRatingSort),
        ),
      ],
    );

    final browserActions = [
      sortMenu,
      IconButton(
        icon: Icon(
            _isGridView ? Icons.view_list_rounded : Icons.grid_view_rounded),
        tooltip: _isGridView
            ? S.of(context).embyListView
            : S.of(context).embyGridView,
        onPressed: () {
          setState(() => _isGridView = !_isGridView);
        },
      ),
      IconButton(
        icon: Icon(Icons.home_rounded),
        tooltip: S.of(context).embyHome,
        onPressed: _goToDashboard,
      ),
    ];

    final embeddedBrowserActions = <Widget>[
      WorkspaceIconButton(
        key: const ValueKey('emby-browser-refresh'),
        icon: Icons.refresh_rounded,
        tooltip: S.of(context).embyRefresh,
        onPressed: () {
          if (_navigationStack.isNotEmpty) {
            final current = _navigationStack.last;
            unawaited(
                _loadBrowserItems(current[0], current[1], recursive: true));
          }
        },
      ),
      SizedBox(width: 32, height: 32, child: sortMenu),
      WorkspaceIconButton(
        key: const ValueKey('emby-browser-view'),
        icon: _isGridView ? Icons.view_list_rounded : Icons.grid_view_rounded,
        tooltip: _isGridView
            ? S.of(context).embyListView
            : S.of(context).embyGridView,
        onPressed: () => setState(() => _isGridView = !_isGridView),
      ),
      WorkspaceIconButton(
        key: const ValueKey('emby-browser-home'),
        icon: Icons.home_outlined,
        tooltip: S.of(context).embyHome,
        onPressed: _goToDashboard,
      ),
    ];

    final browserBody = Column(
      children: [
        if (!widget.embedded && _navigationStack.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: EmbyColors.of(context).cardBackground,
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (int i = 0; i < _navigationStack.length; i++) ...[
                          if (i > 0)
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              child: Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: EmbyColors.of(context).textTertiary,
                              ),
                            ),
                          InkWell(
                            onTap: i < _navigationStack.length - 1
                                ? () {
                                    setState(() => _navigationStack =
                                        _navigationStack.sublist(0, i + 1));
                                    _loadBrowserItems(
                                      _navigationStack.last[0],
                                      _navigationStack.last[1],
                                      recursive: true,
                                    );
                                  }
                                : null,
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: i == _navigationStack.length - 1
                                    ? EmbyColors.of(context).primaryLight
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                _navigationStack[i][1],
                                style: TextStyle(
                                  color: i == _navigationStack.length - 1
                                      ? EmbyColors.of(context).textPrimary
                                      : EmbyColors.of(context).textSecondary,
                                  fontSize: 13,
                                  fontWeight: i == _navigationStack.length - 1
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (!widget.embedded)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            alignment: Alignment.centerLeft,
            child: Text(
              S.of(context).embyItemCount(_browseItems.length),
              style: TextStyle(
                color: EmbyColors.of(context).textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        Expanded(
          child: _isLoadingBrowse
              ? Center(
                  child: CircularProgressIndicator(
                      color: EmbyColors.of(context).primary),
                )
              : _browseItems.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 84,
                            height: 84,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: EmbyColors.of(context).primaryLight,
                            ),
                            child: Icon(
                              Icons.folder_open_rounded,
                              size: 40,
                              color: EmbyColors.of(context)
                                  .textTertiary
                                  .withValues(alpha: 0.72),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            S.of(context).embyNoContent,
                            style: TextStyle(
                              color: EmbyColors.of(context).textSecondary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            S.of(context).embyNoContentHint,
                            style: TextStyle(
                              color: EmbyColors.of(context).textTertiary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    )
                  : _isGridView
                      ? _buildGridView()
                      : _buildListView(),
        ),
      ],
    );

    if (widget.embedded) {
      final currentTitle = _navigationStack.isNotEmpty
          ? _navigationStack.last[1]
          : (_activeServer?.name ?? S.of(context).embyMediaContent);
      return _buildWorkspacePage(
        toolbarKey: const ValueKey('emby-browser-toolbar'),
        title: currentTitle,
        titleWidget: WorkspaceBreadcrumbs(entries: [
          WorkspaceBreadcrumb(
            label: S.of(context).navMediaLibrary,
            onTap: _goToServerList,
          ),
          WorkspaceBreadcrumb(
            label: _activeServer?.name ?? 'Emby',
            onTap: _goToDashboard,
          ),
          for (var i = 0; i < _navigationStack.length; i++)
            WorkspaceBreadcrumb(
              label: _navigationStack[i][1],
              onTap: i < _navigationStack.length - 1
                  ? () {
                      setState(() => _navigationStack =
                          _navigationStack.sublist(0, i + 1));
                      final current = _navigationStack.last;
                      unawaited(_loadBrowserItems(current[0], current[1],
                          recursive: true));
                    }
                  : null,
            ),
        ]),
        metadata: S.of(context).embyItemCount(_browseItems.length),
        onBack: _goBack,
        actions: embeddedBrowserActions,
        body: browserBody,
      );
    }

    return Scaffold(
      backgroundColor: EmbyColors.of(context).background,
      appBar: AppBar(
        backgroundColor: EmbyColors.of(context).cardBackground,
        foregroundColor: EmbyColors.of(context).textPrimary,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded),
          onPressed: _goBack,
        ),
        actions: browserActions,
      ),
      body: browserBody,
    );
  }

  Widget _buildGridView() {
    return ScrollbarTheme(
      data: ScrollbarThemeData(
        thumbColor: MaterialStateProperty.all(
            EmbyColors.of(context).primary.withOpacity(0.4)),
        trackBorderColor: MaterialStateProperty.all(Colors.transparent),
        crossAxisMargin: 2,
        mainAxisMargin: 2,
        minThumbLength: 64,
      ),
      child: Scrollbar(
        thumbVisibility: true, // 强制显示滚动条滑块
        trackVisibility: false, // 隐藏整条灰色背景轨道
        interactive: true,
        thickness: 8,
        radius: const Radius.circular(4),
        controller: _browserScrollController, // 绑定 Controller 才能在桌面端强制显示
        child: GridView.builder(
          controller: _browserScrollController, // 绑定 Controller
          key:
              ValueKey('grid_${_sortBy}_${_browseItems.length}'), // 添加 key 确保重建
          padding: const EdgeInsets.all(16),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 160,
            childAspectRatio: 0.55,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          itemCount: _browseItems.length,
          itemBuilder: (_, i) => _posterCard(_browseItems[i]),
        ),
      ),
    );
  }

  Widget _buildListView() {
    return ScrollbarTheme(
      data: ScrollbarThemeData(
        thumbColor: MaterialStateProperty.all(
            EmbyColors.of(context).primary.withOpacity(0.4)),
        trackBorderColor: MaterialStateProperty.all(Colors.transparent),
        crossAxisMargin: 2,
        mainAxisMargin: 2,
        minThumbLength: 64,
      ),
      child: Scrollbar(
        thumbVisibility: true, // 强制显示滚动条滑块
        trackVisibility: false, // 隐藏整条灰色背景轨道
        interactive: true,
        thickness: 8,
        radius: const Radius.circular(4),
        controller: _browserScrollController, // 绑定 Controller
        child: ListView.builder(
          controller: _browserScrollController, // 绑定 Controller
          key:
              ValueKey('list_${_sortBy}_${_browseItems.length}'), // 添加 key 确保重建
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          itemCount: _browseItems.length,
          itemBuilder: (_, i) {
            final item = _browseItems[i];
            final name = item['Name'] ?? '';
            final year = item['ProductionYear']?.toString() ?? '';
            final itemId = item['Id'] ?? '';
            final type = item['Type'] ?? '';
            final childCount = type == 'Series'
                ? (item['RecursiveItemCount'] ?? item['ChildCount'])
                : item['ChildCount'];

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: EmbyColors.of(context).cardBackground,
                borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
                boxShadow: EmbyColors.of(context).cardShadow,
              ),
              child: InkWell(
                onTap: () => _handleItemClick(item),
                borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      // 缩略图
                      ClipRRect(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSmall),
                        child: SizedBox(
                          width: 60,
                          height: 90,
                          child: Image.network(
                            _imageUrl(itemId),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              color: EmbyColors.of(context).primaryLight,
                              child: Icon(
                                _itemIcon(type),
                                color: EmbyColors.of(context).textTertiary,
                                size: 24,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // 信息
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: TextStyle(
                                color: EmbyColors.of(context).textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            if (year.isNotEmpty)
                              Text(
                                year,
                                style: TextStyle(
                                  color: EmbyColors.of(context).textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            if (childCount != null) ...[
                              const SizedBox(height: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: EmbyColors.of(context).primaryLight,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  S.of(context).embyEpisodeCount(childCount),
                                  style: TextStyle(
                                    color: EmbyColors.of(context).textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: EmbyColors.of(context).textTertiary,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  // ===================================
  //  4) 详情页 (Hero + 海报 + 元数据 + 播放 + 剧集)
  // ===================================

  Widget _buildItemDetailPage() {
    if (_selectedItem == null) return const SizedBox();
    final item = _selectedItem!;
    final name = item['Name'] ?? '';
    final itemId = item['Id'] ?? '';
    final type = item['Type'] ?? '';
    final overview = item['Overview'] as String?;
    final year = item['ProductionYear']?.toString();
    final rating = item['CommunityRating'];
    final runtime = item['RunTimeTicks'] as int?;
    final officialRating = item['OfficialRating'] as String?;

    String? runtimeStr;
    if (runtime != null) {
      final mins = runtime ~/ 10000000 ~/ 60;
      final hours = mins ~/ 60;
      final m = mins % 60;
      runtimeStr = hours > 0
          ? S.of(context).embyDurationHoursMinutes(hours, m)
          : S.of(context).embyDurationMinutes(m);
    }

    final screenHeight = MediaQuery.of(context).size.height;
    final topPadding = MediaQuery.of(context).padding.top;

    // 如果是单集，尝试使用剧集ID来获取背景图（单集通常没有独立的 Backdrop）
    final backdropItemId = (type == 'Episode' && item['SeriesId'] != null)
        ? item['SeriesId']
        : itemId;

    final colors = EmbyColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = colors.background;
    final textColor = colors.textPrimary;
    final heroTitleColor =
        isDark ? colors.textPrimary : (_heroTextColor ?? colors.textPrimary);
    final heroSecondaryColor = isDark
        ? colors.textSecondary
        : (_heroTextSecondary ?? colors.textSecondary);

    return _buildPageScaffold(
      backgroundColor: bgColor,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. 底层：全屏铺开的背景图（结合顶部对齐避免核心内容被裁切）
          Positioned.fill(
            child: Image.network(
              _imageUrl(backdropItemId,
                  type: 'Backdrop', maxWidth: 3840), // 强制获取真4K原图，拒绝服务端压缩
              fit: BoxFit.cover,
              alignment: Alignment.topCenter, // 让海报靠上对齐，展示更多人物头部
              filterQuality: FilterQuality.high, // Flutter 高质量渲染插值
              errorBuilder: (_, __, ___) {
                if (type == 'Episode') {
                  // 单集如果没有Backdrop，退回到它的Primary缩略图
                  return Image.network(
                    _imageUrl(itemId, type: 'Primary', maxWidth: 1920),
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    filterQuality: FilterQuality.high,
                    errorBuilder: (____, _____, ______) =>
                        Container(color: bgColor),
                  );
                }
                return Container(color: bgColor);
              },
            ),
          ),

          // 2. 覆盖层：背景渐变融合
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: isDark
                      ? [
                          Colors.black.withValues(alpha: 0.35),
                          Colors.black.withValues(alpha: 0.12),
                          bgColor.withValues(alpha: 0.58),
                          bgColor,
                          bgColor,
                        ]
                      : [
                          Colors.black.withValues(alpha: 0.20),
                          Colors.black.withValues(alpha: 0.0),
                          bgColor.withValues(alpha: 0.0),
                          bgColor,
                          bgColor,
                        ],
                  stops: const [0.0, 0.15, 0.45, 0.95, 1.0],
                ),
              ),
            ),
          ),

          // 3. 滚动内容层
          CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              // 留出上半部分的空白区域(往下挪到接近中间位置)
              SliverToBoxAdapter(
                child: SizedBox(height: screenHeight * 0.45),
              ),

              // Hero 区域 (响应式布局)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final bool hasPlayButtons = (type == 'Movie' ||
                          type == 'Episode' ||
                          type == 'Video');
                      final bool stackHero = constraints.maxWidth < 540;

                      final actionColumn = Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (year != null && !stackHero)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                year,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: heroSecondaryColor,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          FilledButton.icon(
                            icon: const Icon(Icons.play_arrow_rounded, size: 22),
                            label: Text(
                              S.of(context).embyPlay,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: scheme.primary,
                              foregroundColor: scheme.onPrimary,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () =>
                                _playItem(itemId, name, item: item),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            icon: const Icon(
                              Icons.favorite_border_rounded,
                              size: 19,
                            ),
                            label: Text(
                              S.of(context).embyFavorite,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: colors.cardBackground
                                  .withValues(alpha: isDark ? 0.72 : 0.80),
                              foregroundColor: textColor,
                              side: BorderSide(
                                color: scheme.outlineVariant.withValues(
                                  alpha: isDark ? 0.6 : 0.7,
                                ),
                                width: 0.75,
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () {},
                          ),
                        ],
                      );

                      final infoColumn = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: TextStyle(
                              color: heroTitleColor,
                              fontSize: stackHero ? 26 : 32,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                              letterSpacing: -0.35,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 14),
                          if (overview != null && overview.isNotEmpty)
                            Text(
                              overview,
                              style: TextStyle(
                                color: heroSecondaryColor,
                                fontSize: 15,
                                height: 1.6,
                              ),
                              maxLines: 6,
                              overflow: TextOverflow.ellipsis,
                            ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (officialRating != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: heroSecondaryColor
                                          .withValues(alpha: 0.45),
                                    ),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    officialRating,
                                    style: TextStyle(
                                      color: heroSecondaryColor,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              if (rating != null)
                                Text(
                                  '★ ${(rating as num).toStringAsFixed(1)}',
                                  style: TextStyle(
                                    color: heroSecondaryColor,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              if (runtimeStr != null)
                                Text(
                                  runtimeStr,
                                  style: TextStyle(
                                    color: heroSecondaryColor,
                                    fontSize: 13,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              if ((!hasPlayButtons || stackHero) &&
                                  year != null)
                                Text(
                                  year,
                                  style: TextStyle(
                                    color: heroSecondaryColor,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ],
                      );

                      if (stackHero) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            infoColumn,
                            if (hasPlayButtons) ...[
                              const SizedBox(height: 18),
                              actionColumn,
                            ],
                          ],
                        );
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (hasPlayButtons)
                            Container(
                              width: 200,
                              padding: const EdgeInsets.only(right: 28),
                              child: actionColumn,
                            ),
                          Expanded(child: infoColumn),
                        ],
                      );
                    },
                  ),
                ),
              ),

              // 多版本选项与音轨选择
              if (type == 'Movie' || type == 'Episode' || type == 'Video')
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildMediaSourceSelectors(),
                        const SizedBox(height: 16),
                        _buildStreamInfoCards(),
                      ],
                    ),
                  ),
                ),

              // Series: 季 + 剧集选择器
              if (type == 'Series') ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 32, 24, 0),
                    child: _buildSeasonSelector(),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
                    child: _buildEpisodeList(),
                  ),
                ),
              ],

              // 详细信息
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 40, 24, 40),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        S.of(context).embyDetails,
                        style: TextStyle(
                          color: textColor,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _detailRow(S.of(context).embyType, type),
                      if (year != null)
                        _detailRow(S.of(context).embyYearSort, year),
                      if (officialRating != null)
                        _detailRow(S.of(context).embyRating, officialRating),
                      if (runtimeStr != null)
                        _detailRow(S.of(context).embyRuntime, runtimeStr),
                      if (rating != null)
                        _detailRow(S.of(context).embyRatingSort,
                            '★ ${(rating as num).toStringAsFixed(1)}/10'),
                      if (item['OriginalTitle'] != null)
                        _detailRow(S.of(context).embyOriginalTitle,
                            item['OriginalTitle']),
                    ],
                  ),
                ),
              ),

              // 底部留白
              SliverToBoxAdapter(
                child: SizedBox(
                    height: MediaQuery.of(context).padding.bottom + 40),
              ),
            ],
          ),

          // Standalone/mobile details keep their floating navigation. Embedded
          // desktop details use the shared toolbar, without duplicate buttons.
          if (!widget.embedded)
            Positioned(
              top: topPadding + 16,
              left: 16,
              child: Container(
                decoration: BoxDecoration(
                  color: colors.cardBackground
                      .withValues(alpha: isDark ? 0.72 : 0.78),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.4),
                    width: 0.5,
                  ),
                ),
                child: IconButton(
                  icon: Icon(Icons.arrow_back_ios_new_rounded,
                      color: textColor, size: 18),
                  onPressed: _goBack,
                  padding: const EdgeInsets.all(12),
                  constraints: const BoxConstraints(),
                ),
              ),
            ),
          if (!widget.embedded)
            Positioned(
              top: topPadding + 16,
              right: 16,
              child: Container(
                decoration: BoxDecoration(
                  color: colors.cardBackground
                      .withValues(alpha: isDark ? 0.72 : 0.78),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.4),
                    width: 0.5,
                  ),
                ),
                child: IconButton(
                  icon: Icon(Icons.more_horiz_rounded,
                      color: textColor, size: 24),
                  onPressed: _goToDashboard,
                  padding: const EdgeInsets.all(12),
                  constraints: const BoxConstraints(),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMediaSourceSelectors() {
    if (_itemMediaSources.isEmpty) {
      if (_isLoadingBrowse) {
        return SizedBox(
            height: 48,
            child: Center(
                child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: EmbyColors.of(context).textTertiary))));
      }
      return const SizedBox();
    }

    // 取得当前选中的媒体源信息
    final currentSource = _itemMediaSources.firstWhere(
      (s) => s['Id'] == _selectedMediaSourceId,
      orElse: () => _itemMediaSources.first,
    );

    // 从当前媒体源提取音频流
    final streams = currentSource['MediaStreams'] as List? ?? [];
    final audioStreams = streams.where((s) => s['Type'] == 'Audio').toList();
    final colors = EmbyColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colors.cardBackground.withValues(alpha: isDark ? 0.78 : 0.72),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.65),
          width: 0.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            S.of(context).embyPlaybackOptions,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildDropdownSelector(
                  icon: Icons.movie_creation_outlined,
                  label: S.of(context).embyVideoFormat,
                  value: _selectedMediaSourceId,
                  items: _itemMediaSources,
                  valueKey: 'Id',
                  displayBuilder: (item) {
                    final name = item['Name'] ?? 'Unknown';
                    final container =
                        item['Container']?.toString().toUpperCase() ?? '';
                    final videoCodec =
                        item['VideoType']?.toString().toUpperCase() ??
                            item['VideoCodec']?.toString().toUpperCase() ??
                            '';

                    List<String> tags = [];
                    if (container.isNotEmpty) tags.add(container);
                    if (videoCodec.isNotEmpty && videoCodec != container) {
                      tags.add(videoCodec);
                    }

                    if (tags.isNotEmpty) {
                      return '$name (${tags.join(' / ')})';
                    }
                    return name;
                  },
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _selectedMediaSourceId = val;
                        // 切换 Source 后，尝试重置为其默认的 Audio
                        final newSource =
                            _itemMediaSources.firstWhere((s) => s['Id'] == val);
                        final newStreams =
                            newSource['MediaStreams'] as List? ?? [];
                        final newAudio = newStreams.firstWhere(
                          (s) => s['Type'] == 'Audio' && s['IsDefault'] == true,
                          orElse: () => newStreams.firstWhere(
                              (s) => s['Type'] == 'Audio',
                              orElse: () => null),
                        );
                        _selectedAudioStreamIndex = newAudio?['Index'];
                      });
                    }
                  },
                ),
              ),
              if (audioStreams.isNotEmpty) const SizedBox(width: 12),
              if (audioStreams.isNotEmpty)
                Expanded(
                  child: _buildDropdownSelector(
                    icon: Icons.audiotrack_outlined,
                    label: S.of(context).embyAudioFormat,
                    value: _selectedAudioStreamIndex,
                    items: audioStreams,
                    valueKey: 'Index',
                    displayBuilder: (item) {
                      return item['DisplayTitle']?.toString() ??
                          S.of(context).embyUnknown;
                    },
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => _selectedAudioStreamIndex = val);
                      }
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDropdownSelector({
    required IconData icon,
    required String label,
    required dynamic value,
    required List<dynamic> items,
    required String valueKey,
    String? displayKey,
    String Function(dynamic)? displayBuilder,
    required Function(dynamic) onChanged,
  }) {
    if (items.isEmpty) return const SizedBox();
    final colors = EmbyColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    String getDisplayText(dynamic item) {
      if (displayBuilder != null) return displayBuilder(item);
      if (displayKey != null) {
        return item[displayKey]?.toString() ?? S.of(context).embyUnknown;
      }
      return S.of(context).embyUnknown;
    }

    // 如果只有 1 个选项，展示为文本即可无需下拉交互
    if (items.length == 1) {
      final text = getDisplayText(items[0]);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: colors.textSecondary),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(text,
              style: TextStyle(
                  fontSize: 13,
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w500),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: colors.textSecondary),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.textSecondary),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Container(
          constraints: const BoxConstraints(minHeight: 38),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: colors.background.withValues(alpha: isDark ? 0.75 : 0.85),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.5),
              width: 0.5,
            ),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<dynamic>(
              value: value,
              isExpanded: true,
              dropdownColor: colors.cardBackground,
              icon: Icon(Icons.keyboard_arrow_down,
                  size: 18, color: colors.textSecondary),
              style: TextStyle(color: colors.textPrimary, fontSize: 13),
              items: items.map((item) {
                return DropdownMenuItem<dynamic>(
                  value: item[valueKey],
                  child: Text(
                    getDisplayText(item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStreamInfoCards() {
    if (_itemMediaSources.isEmpty || _selectedMediaSourceId == null) {
      return const SizedBox();
    }

    final currentSource = _itemMediaSources.firstWhere(
      (s) => s['Id'] == _selectedMediaSourceId,
      orElse: () => _itemMediaSources.first,
    );

    final streams = currentSource['MediaStreams'] as List? ?? [];

    // 我们找出 1 个视频流，选中的音频流，以及全部或选中的字幕流
    final videoStream =
        streams.firstWhere((s) => s['Type'] == 'Video', orElse: () => null);
    final audioStream = streams.firstWhere(
        (s) => s['Type'] == 'Audio' && s['Index'] == _selectedAudioStreamIndex,
        orElse: () {
      return streams.firstWhere((s) => s['Type'] == 'Audio',
          orElse: () => null);
    });

    // 字幕可能有很多，取默认或者第一个
    final subtitleStream = streams.firstWhere(
        (s) => s['Type'] == 'Subtitle' && s['IsDefault'] == true, orElse: () {
      return streams.firstWhere((s) => s['Type'] == 'Subtitle',
          orElse: () => null);
    });

    if (videoStream == null && audioStream == null && subtitleStream == null) {
      return const SizedBox();
    }

    final colors = EmbyColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          S.of(context).embyStreamInfo,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (videoStream != null)
                _buildStreamCard(S.of(context).embyVideo,
                    Icons.videocam_rounded, videoStream),
              if (audioStream != null)
                _buildStreamCard(S.of(context).embyAudio,
                    Icons.music_note_rounded, audioStream),
              if (subtitleStream != null)
                _buildStreamCard(S.of(context).embySubtitle,
                    Icons.subtitles_rounded, subtitleStream),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStreamCard(String title, IconData icon, dynamic stream) {
    if (stream == null || stream is! Map<String, dynamic>) {
      return const SizedBox();
    }

    final colors = EmbyColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // 提取通用和特定的流属性
    final type = stream['Type'];
    Map<String, String> properties = {};

    void addProp(String key, String? val) {
      if (val != null && val.isNotEmpty) {
        properties[key] = val;
      }
    }

    addProp(S.of(context).embyStreamTitle,
        stream['DisplayTitle']?.toString() ?? stream['Title']?.toString());
    addProp(S.of(context).embyStreamLanguage, stream['Language']);
    addProp(S.of(context).embyStreamCodec,
        stream['Codec']?.toString().toUpperCase());

    if (type == 'Video') {
      addProp(S.of(context).embyStreamProfile, stream['Profile']);
      addProp(S.of(context).embyStreamLevel, stream['Level']?.toString());
      if (stream['Width'] != null && stream['Height'] != null) {
        addProp(S.of(context).embyStreamResolution,
            '${stream['Width']}x${stream['Height']}');
      }
      addProp(S.of(context).embyStreamAspectRatio, stream['AspectRatio']);
      addProp(
          S.of(context).embyStreamInterlaced,
          stream['IsInterlaced'] == true
              ? S.of(context).embyYes
              : S.of(context).embyNo);
      addProp(
          S.of(context).embyStreamFrameRate,
          stream['RealFrameRate']?.toString() ??
              stream['AverageFrameRate']?.toString());
      if (stream['BitRate'] != null) {
        addProp(S.of(context).embyStreamBitrate,
            '${(stream['BitRate'] / 1000).round()} kbps');
      }
      addProp(S.of(context).embyStreamVideoRange,
          stream['VideoRangeType'] ?? stream['VideoRange']);
      addProp(S.of(context).embyStreamColorPrimaries, stream['ColorPrimaries']);
      addProp(S.of(context).embyStreamColorSpace, stream['ColorSpace']);
      addProp(S.of(context).embyStreamColorTransfer, stream['ColorTransfer']);
      if (stream['BitDepth'] != null) {
        addProp(S.of(context).embyStreamBitDepth, '${stream['BitDepth']} bit');
      }
      addProp(S.of(context).embyStreamPixelFormat, stream['PixelFormat']);
      addProp(
          S.of(context).embyStreamRefFrames, stream['RefFrames']?.toString());
    } else if (type == 'Audio') {
      addProp(S.of(context).embyStreamChannelLayout, stream['ChannelLayout']);
      if (stream['Channels'] != null) {
        addProp(S.of(context).embyStreamChannels, '${stream['Channels']} ch');
      }
      if (stream['SampleRate'] != null) {
        addProp(
            S.of(context).embyStreamSampleRate, '${stream['SampleRate']} Hz');
      }
      addProp(
          S.of(context).embyStreamInterlaced,
          stream['IsInterlaced'] == true
              ? S.of(context).embyYes
              : S.of(context).embyNo);
      if (stream['BitRate'] != null) {
        addProp(S.of(context).embyStreamBitrate,
            '${(stream['BitRate'] / 1000).round()} kbps');
      }
      addProp(
          S.of(context).embyStreamDefault,
          stream['IsDefault'] == true
              ? S.of(context).embyYes
              : S.of(context).embyNo);
    } else if (type == 'Subtitle') {
      addProp(S.of(context).embyStreamEmbeddedTitle, stream['Title']);
      addProp(
          S.of(context).embyStreamInterlaced,
          stream['IsInterlaced'] == true
              ? S.of(context).embyYes
              : S.of(context).embyNo);
      addProp(
          S.of(context).embyStreamDefault,
          stream['IsDefault'] == true
              ? S.of(context).embyYes
              : S.of(context).embyNo);
      addProp(
          S.of(context).embyStreamForced,
          stream['IsForced'] == true
              ? S.of(context).embyYes
              : S.of(context).embyNo);
    }

    return Container(
      width: 256,
      margin: const EdgeInsets.only(right: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.cardBackground.withValues(alpha: isDark ? 0.78 : 0.72),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.65),
          width: 0.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...properties.entries.map((e) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 72,
                      child: Text(
                        '${e.key}:',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        e.value,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 12.5,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    final colors = EmbyColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============== Series: Seasons + Episodes ==============

  Widget _buildSeasonSelector() {
    if (_seriesSeasons.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: CircularProgressIndicator(
            color: EmbyColors.of(context).primary,
            strokeWidth: 2,
          ),
        ),
      );
    }

    final colors = EmbyColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              S.of(context).embySeason,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 12),
            // 季选择下拉
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: colors.cardBackground
                    .withValues(alpha: isDark ? 0.85 : 0.82),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: scheme.outlineVariant
                      .withValues(alpha: isDark ? 0.55 : 0.65),
                  width: 0.5,
                ),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  value: _selectedSeasonIndex < _seriesSeasons.length
                      ? _selectedSeasonIndex
                      : 0,
                  dropdownColor: colors.cardBackground,
                  iconEnabledColor: colors.textSecondary,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                  items: List.generate(
                    _seriesSeasons.length,
                    (i) => DropdownMenuItem(
                      value: i,
                      child: Text(_seriesSeasons[i]['Name'] ??
                          '${S.of(context).embySeason} ${i + 1}'),
                    ),
                  ),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => _selectedSeasonIndex = val);
                      final seasonId = _seriesSeasons[val]['Id'];
                      _loadSeasonEpisodes(seasonId);
                    }
                  },
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEpisodeList() {
    if (_seriesSeasons.isEmpty ||
        _selectedSeasonIndex >= _seriesSeasons.length) {
      return const SizedBox();
    }
    final seasonId = _seriesSeasons[_selectedSeasonIndex]['Id'];
    final episodes = _seasonEpisodes[seasonId];

    if (episodes == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: CircularProgressIndicator(
            color: EmbyColors.of(context).primary,
            strokeWidth: 2,
          ),
        ),
      );
    }

    final bool showScrollButtons = episodes.length > 4;
    final colors = EmbyColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return SizedBox(
      height: 180,
      child: Stack(
        children: [
          ListView.builder(
            controller: _episodeScrollController,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(
              horizontal: showScrollButtons ? 56 : 20,
            ),
            itemCount: episodes.length,
            itemBuilder: (_, i) {
              final ep = episodes[i];
              final epName = ep['Name'] ?? '';
              final epNum = ep['IndexNumber'];
              final epId = ep['Id'] ?? '';
              final label = epNum != null ? 'Episode $epNum' : epName;

              return GestureDetector(
                onTap: () => _handleItemClick(ep),
                child: Container(
                  width: 240,
                  margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                    color: colors.cardBackground,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.45),
                      width: 0.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.network(
                          _imageUrl(epId),
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            color: colors.primaryLight,
                            child: Center(
                              child: Icon(
                                Icons.tv_rounded,
                                color: colors.textTertiary,
                                size: 40,
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.72),
                                ],
                                stops: const [0.5, 1.0],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: 12,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                label,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (epName.isNotEmpty && epNum != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  epName,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.8),
                                    fontSize: 12,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                        Positioned.fill(
                          child: Center(
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: 0.92),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.play_arrow_rounded,
                                color: scheme.onPrimary,
                                size: 28,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          if (showScrollButtons)
            Positioned(
              left: 8,
              top: 0,
              bottom: 0,
              child: _buildEpisodeScrollButton(
                icon: Icons.chevron_left_rounded,
                onTap: () => _scrollEpisodes(-280),
              ),
            ),
          if (showScrollButtons)
            Positioned(
              right: 8,
              top: 0,
              bottom: 0,
              child: _buildEpisodeScrollButton(
                icon: Icons.chevron_right_rounded,
                onTap: () => _scrollEpisodes(280),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _scrollEpisodes(double delta) async {
    if (!_episodeScrollController.hasClients) {
      return;
    }

    final position = _episodeScrollController.position;
    final target = (_episodeScrollController.offset + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );

    if (MediaQuery.disableAnimationsOf(context)) {
      _episodeScrollController.jumpTo(target.toDouble());
      return;
    }

    await _episodeScrollController.animateTo(
      target.toDouble(),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _buildEpisodeScrollButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final colors = EmbyColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Material(
        color: colors.cardBackground,
        elevation: 4,
        shadowColor: Colors.black.withValues(alpha: 0.16),
        shape: CircleBorder(
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.55),
            width: 0.5,
          ),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(
              icon,
              color: colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
