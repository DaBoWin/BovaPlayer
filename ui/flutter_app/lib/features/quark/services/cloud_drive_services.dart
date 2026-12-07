import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'quark_auth_service.dart';
import 'quark_drive_service.dart';
import 'quark_proxy_server.dart';

// =============================================================================
// UC 网盘 (drive.uc.cn / fast.uc.cn) 认证与流解析服务
// =============================================================================

class UcAuthService extends ChangeNotifier {
  UcAuthService._();

  static final UcAuthService instance = UcAuthService._();

  static const _cookiePrefsKey = 'uc_cookie_v1';
  static const _accountPrefsKey = 'uc_account_v1';
  static const ucUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) uc-cloud-drive/2.5.20 Chrome/100.0.4896.160 Electron/18.3.5.4-b478491100 Safari/537.36 Channel/pckk_other_ch';

  String _cookie = '';
  QuarkAccountInfo? _account;
  bool _loaded = false;

  String get cookie => _cookie;
  QuarkAccountInfo? get account => _account;
  bool get isLoggedIn => _cookie.trim().isNotEmpty;

  Future<void> preload() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _cookie = prefs.getString(_cookiePrefsKey) ?? '';
      final rawAcc = prefs.getString(_accountPrefsKey);
      if (rawAcc != null && rawAcc.isNotEmpty) {
        final decoded = jsonDecode(rawAcc);
        if (decoded is Map) {
          _account = QuarkAccountInfo.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }
      _loaded = true;
      notifyListeners();
    } catch (_) {
      _loaded = true;
    }
  }

  Future<void> logout() async {
    _cookie = '';
    _account = null;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_cookiePrefsKey);
    await prefs.remove(_accountPrefsKey);
  }

  Future<QuarkAccountInfo> validateAndSaveCookie(
    String rawCookie, {
    http.Client? client,
  }) async {
    final normalized = _normalizeCookie(rawCookie);
    if (normalized.isEmpty) {
      throw const FormatException('请输入有效的 UC 网盘 Cookie');
    }

    final httpClient = client ?? http.Client();
    final cookieJar = _parseCookieString(normalized);
    try {
      Map<String, String> buildHeaders() => {
            'Cookie': _formatCookieJar(cookieJar),
            'User-Agent': ucUserAgent,
            'Referer': 'https://drive.uc.cn/',
            'Origin': 'https://drive.uc.cn',
            'Accept': 'application/json, text/plain, */*',
          };

      final memberResp = await httpClient
          .get(
            Uri.parse(
              'https://pc-api.uc.cn/1/clouddrive/member?pr=UCBrowser&fr=pc&fetch_subscribe=true&_ch=home',
            ),
            headers: buildHeaders(),
          )
          .timeout(const Duration(seconds: 15));
      _mergeSetCookies(memberResp.headers['set-cookie'], cookieJar);

      final memberJson = jsonDecode(utf8.decode(memberResp.bodyBytes));
      if (memberResp.statusCode < 200 ||
          memberResp.statusCode >= 300 ||
          memberJson is! Map ||
          (memberJson['code'] != 0 && memberJson['status'] != 200)) {
        final msg = (memberJson is Map ? memberJson['message'] : null)
                ?.toString() ??
            'UC Cookie 无效或已过期';
        throw Exception(msg);
      }

      final memberData = memberJson['data'] is Map
          ? Map<String, dynamic>.from(memberJson['data'] as Map)
          : <String, dynamic>{};

      if (!cookieJar.containsKey('__puus')) {
        try {
          final sortResp = await httpClient
              .get(
                Uri.parse(
                  'https://pc-api.uc.cn/1/clouddrive/file/sort?pr=UCBrowser&fr=pc&uc_param_str='
                  '&pdir_fid=0&_page=1&_size=1&_fetch_total=0&_fetch_sub_dirs=0',
                ),
                headers: buildHeaders(),
              )
              .timeout(const Duration(seconds: 10));
          _mergeSetCookies(sortResp.headers['set-cookie'], cookieJar);
        } catch (_) {}
      }

      var nickname = 'UC网盘用户';
      String? avatarUrl;
      try {
        final infoResp = await httpClient
            .get(
              Uri.parse('https://drive.uc.cn/account/info?fr=pc&platform=pc'),
              headers: buildHeaders(),
            )
            .timeout(const Duration(seconds: 10));
        _mergeSetCookies(infoResp.headers['set-cookie'], cookieJar);
        final infoJson = jsonDecode(utf8.decode(infoResp.bodyBytes));
        if (infoJson is Map && infoJson['data'] is Map) {
          final data = infoJson['data'] as Map;
          final nick = data['nickname']?.toString().trim();
          if (nick != null && nick.isNotEmpty) nickname = nick;
          avatarUrl = data['avatarUri']?.toString();
        }
      } catch (_) {}

      final vipType = memberData['member_type']?.toString() ?? '';
      final isVip = vipType.isNotEmpty && vipType.toUpperCase() != 'NORMAL';
      final account = QuarkAccountInfo(
        nickname: nickname,
        avatarUrl: avatarUrl,
        isVip: isVip,
        vipType: vipType,
        totalCapacity: (memberData['total_capacity'] as num?)?.toInt() ?? 0,
        useCapacity: (memberData['use_capacity'] as num?)?.toInt() ?? 0,
      );

      final mergedCookie = _formatCookieJar(cookieJar);
      final finalCookie = mergedCookie.isNotEmpty ? mergedCookie : normalized;
      _cookie = finalCookie;
      _account = account;
      notifyListeners();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cookiePrefsKey, finalCookie);
      await prefs.setString(_accountPrefsKey, jsonEncode(account.toJson()));
      return account;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  Future<QuarkQrSession> startQrLogin({http.Client? client}) async {
    final httpClient = client ?? http.Client();
    final requestId = '${DateTime.now().millisecondsSinceEpoch}';
    try {
      final resp = await httpClient
          .get(
            Uri.parse(
              'https://api.open.uc.cn/cas/ajax/getTokenForQrcodeLogin'
              '?client_id=381&v=1.2&request_id=$requestId',
            ),
            headers: {'User-Agent': ucUserAgent},
          )
          .timeout(const Duration(seconds: 12));

      final json = jsonDecode(utf8.decode(resp.bodyBytes));
      final rootMap = json is Map ? json : null;
      final dataMap = rootMap?['data'] is Map ? rootMap!['data'] as Map : null;
      final membersMap =
          dataMap?['members'] is Map ? dataMap!['members'] as Map : null;
      final token = membersMap?['token']?.toString();
      if (token == null || token.isEmpty) {
        throw Exception('获取 UC 网盘登录二维码失败');
      }
      final qrUrl =
          'https://su.uc.cn/1_n0ZCv?uc_param_str=dsdnfrpfbivesscpgimibtbmnijblauputogpintnwktprchmt'
          '&token=$token&client_id=381&uc_biz_str=S%3Acustom%7CC%3Atitlebar_fix';
      return QuarkQrSession(
        token: token,
        requestId: requestId,
        qrUrl: qrUrl,
      );
    } finally {
      if (client == null) httpClient.close();
    }
  }

  Future<QuarkQrPollResult> pollQrLogin(
    QuarkQrSession session, {
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    try {
      final resp = await httpClient
          .get(
            Uri.parse(
              'https://api.open.uc.cn/cas/ajax/getServiceTicketByQrcodeToken'
              '?client_id=381&v=1.2&token=${Uri.encodeComponent(session.token)}'
              '&request_id=${session.requestId}',
            ),
            headers: {'User-Agent': ucUserAgent},
          )
          .timeout(const Duration(seconds: 10));

      final json = jsonDecode(utf8.decode(resp.bodyBytes));
      if (json is! Map) {
        return const QuarkQrPollResult(
          status: QuarkQrPollStatus.error,
          message: '扫码状态响应无效',
        );
      }

      final status = (json['status'] as num?)?.toInt();
      if (status == 2000000) {
        final dataMap = json['data'] is Map ? json['data'] as Map : null;
        final membersMap =
            dataMap?['members'] is Map ? dataMap!['members'] as Map : null;
        final serviceTicket = membersMap?['service_ticket']?.toString();
        if (serviceTicket == null || serviceTicket.isEmpty) {
          return const QuarkQrPollResult(
            status: QuarkQrPollStatus.error,
            message: '未获取到 UC 登录凭证',
          );
        }

        final cookieJar = <String, String>{};
        _mergeSetCookies(resp.headers['set-cookie'], cookieJar);

        final infoResp = await httpClient
            .get(
              Uri.parse(
                'https://drive.uc.cn/account/info?st=${Uri.encodeComponent(serviceTicket)}&fr=pc&platform=pc',
              ),
              headers: {
                'User-Agent': ucUserAgent,
                if (cookieJar.isNotEmpty) 'Cookie': _formatCookieJar(cookieJar),
              },
            )
            .timeout(const Duration(seconds: 12));
        _mergeSetCookies(infoResp.headers['set-cookie'], cookieJar);

        final driveResp = await httpClient
            .get(
              Uri.parse(
                'https://pc-api.uc.cn/1/clouddrive/config?pr=UCBrowser&fr=pc&uc_param_str=',
              ),
              headers: {
                'User-Agent': ucUserAgent,
                'Referer': 'https://drive.uc.cn/',
                'Origin': 'https://drive.uc.cn',
                'Cookie': _formatCookieJar(cookieJar),
              },
            )
            .timeout(const Duration(seconds: 10));
        _mergeSetCookies(driveResp.headers['set-cookie'], cookieJar);

        final cookieStr = _formatCookieJar(cookieJar);
        if (cookieStr.isEmpty) {
          return const QuarkQrPollResult(
            status: QuarkQrPollStatus.error,
            message: '扫码确认成功但未能提取 Cookie，请改用 Cookie 登录',
          );
        }
        await validateAndSaveCookie(cookieStr, client: httpClient);
        return const QuarkQrPollResult(status: QuarkQrPollStatus.confirmed);
      }

      if (status == 50004002) {
        return const QuarkQrPollResult(
          status: QuarkQrPollStatus.expired,
          message: '二维码已过期，请刷新',
        );
      }
      if (status == 50004001) {
        return const QuarkQrPollResult(status: QuarkQrPollStatus.waiting);
      }
      return const QuarkQrPollResult(status: QuarkQrPollStatus.scanned);
    } catch (e) {
      return QuarkQrPollResult(
        status: QuarkQrPollStatus.error,
        message: e.toString(),
      );
    } finally {
      if (client == null) httpClient.close();
    }
  }

  Future<void> applySetCookieHeader(String? header) async {
    if (header == null || header.trim().isEmpty || _cookie.trim().isEmpty) {
      return;
    }
    final jar = _parseCookieString(_cookie);
    final before = _formatCookieJar(jar);
    _mergeSetCookies(header, jar);
    final after = _formatCookieJar(jar);
    if (after.isEmpty || after == before) return;

    _cookie = after;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cookiePrefsKey, after);
    } catch (_) {}
  }

  static Map<String, String> _parseCookieString(String raw) {
    final jar = <String, String>{};
    for (final part in raw.split(';')) {
      final trimmed = part.trim();
      final eq = trimmed.indexOf('=');
      if (eq > 0) {
        final name = trimmed.substring(0, eq).trim();
        final value = trimmed.substring(eq + 1).trim();
        if (name.isNotEmpty) jar[name] = value;
      }
    }
    return jar;
  }

  static String _normalizeCookie(String raw) => raw
      .replaceAll(RegExp(r'[\r\n]+'), '; ')
      .split(';')
      .map((s) => s.trim())
      .where((s) => s.contains('='))
      .join('; ');

  static void _mergeSetCookies(String? header, Map<String, String> jar) {
    if (header == null || header.isEmpty) return;
    final parts = header.split(RegExp(r',(?=\s*[^;=,\s]+=)'));
    for (final part in parts) {
      final firstSemi = part.split(';').first.trim();
      final eq = firstSemi.indexOf('=');
      if (eq > 0) {
        final name = firstSemi.substring(0, eq).trim();
        final value = firstSemi.substring(eq + 1).trim();
        if (name.isEmpty) continue;
        // 防止服务端下发空值删除标记意外覆盖已持有的有效会话凭证
        if ((value.isEmpty || value == '""') &&
            (jar[name]?.isNotEmpty ?? false)) {
          continue;
        }
        jar[name] = value;
      }
    }
  }

  static String _formatCookieJar(Map<String, String> jar) =>
      jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
}

int compareNaturalFileName(String a, String b) {
  final reg = RegExp(r'(\d+)|(\D+)');
  final ma = reg.allMatches(a.toLowerCase()).toList();
  final mb = reg.allMatches(b.toLowerCase()).toList();
  final len = ma.length < mb.length ? ma.length : mb.length;
  for (var i = 0; i < len; i++) {
    final sa = ma[i].group(0)!;
    final sb = mb[i].group(0)!;
    final na = int.tryParse(sa);
    final nb = int.tryParse(sb);
    if (na != null && nb != null) {
      if (na != nb) return na.compareTo(nb);
    } else {
      final cmp = sa.compareTo(sb);
      if (cmp != 0) return cmp;
    }
  }
  return ma.length.compareTo(mb.length);
}

class UcDriveService {
  UcDriveService({
    UcAuthService? authService,
    http.Client? client,
    bool? useAcceleratorProxy,
    bool? verifyStreamHeaders,
  })  : _auth = authService ?? UcAuthService.instance,
        _client = client ?? http.Client(),
        _useAcceleratorProxy = useAcceleratorProxy ?? (client == null),
        _verifyStreamHeaders =
            verifyStreamHeaders ?? (useAcceleratorProxy ?? (client == null));

  final UcAuthService _auth;
  final http.Client _client;
  final bool _useAcceleratorProxy;
  final bool _verifyStreamHeaders;

  static const _baseApi = 'https://pc-api.uc.cn/1/clouddrive';
  static const _tempDirName = 'BovaTemp';
  static const _browserUa =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static bool isUcShareUrl(String url) =>
      extractShareRef(url) != null || url.startsWith('ucShare:');

  static QuarkShareRef? extractShareRef(String rawUrl) {
    final trimmed = rawUrl.trim();
    final match = RegExp(
      r'(?:drive|fast)\.uc\.cn/s/([A-Za-z0-9]+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (match == null) return null;
    final pwdId = match.group(1)!;
    final uri = Uri.tryParse(trimmed);
    final passcode = uri?.queryParameters['pwd'] ??
        uri?.queryParameters['passcode'] ??
        RegExp(r'(?:pwd|提取码)[=：:\s]*([A-Za-z0-9]{4})')
            .firstMatch(trimmed)
            ?.group(1) ??
        '';
    return QuarkShareRef(pwdId: pwdId, passcode: passcode);
  }

  static String toUcShareEpisodeToken(QuarkDriveEntry entry) =>
      'ucShare:${entry.pwdId ?? ''}|${Uri.encodeComponent(entry.stoken ?? '')}|${entry.fid}|${Uri.encodeComponent(entry.shareFidToken ?? '')}';

  Map<String, String> _headers({
    bool requireAuth = true,
    String? userAgentOverride,
  }) {
    final cookie = _auth.cookie.trim();
    if (requireAuth && cookie.isEmpty) {
      throw const UcAuthRequiredException('请先在「设置 → 夸克网盘」登录 UC 网盘账号');
    }
    return {
      if (cookie.isNotEmpty) 'Cookie': cookie,
      'User-Agent': userAgentOverride ?? UcAuthService.ucUserAgent,
      'Referer': 'https://drive.uc.cn/',
      'Origin': 'https://drive.uc.cn',
      'Accept': 'application/json, text/plain, */*',
      'Content-Type': 'application/json',
    };
  }

  static bool _isAuthExpiredError(int statusCode, int? code, String message) {
    final lower = message.toLowerCase();
    return statusCode == 401 ||
        code == 31001 ||
        lower.contains('require login') ||
        lower.contains('need login') ||
        lower.contains('not login') ||
        lower.contains('未登录');
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> body, {
    bool requireAuth = true,
    String? userAgentOverride,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('$_baseApi$path'),
          headers: _headers(
            requireAuth: requireAuth,
            userAgentOverride: userAgentOverride,
          ),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));
    await _auth.applySetCookieHeader(resp.headers['set-cookie']);
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    if (decoded is! Map) {
      throw const QuarkDriveException('UC 网盘接口返回格式无效');
    }
    final map = Map<String, dynamic>.from(decoded);
    final code = (map['code'] as num?)?.toInt();
    final status = (map['status'] as num?)?.toInt();
    final msg = map['message']?.toString() ?? 'UC 网盘接口错误 (code=$code)';
    if (requireAuth && _isAuthExpiredError(resp.statusCode, code, msg)) {
      throw const UcAuthRequiredException('UC 网盘登录状态已失效，请重新登录 UC 网盘');
    }
    if ((code != null && code != 0) ||
        (status != null && status >= 400) ||
        resp.statusCode >= 400) {
      throw QuarkDriveException(msg);
    }
    return map;
  }

  Future<Map<String, dynamic>> _getJson(
    String path, {
    bool requireAuth = true,
  }) async {
    final resp = await _client
        .get(
          Uri.parse('$_baseApi$path'),
          headers: _headers(requireAuth: requireAuth),
        )
        .timeout(const Duration(seconds: 15));
    await _auth.applySetCookieHeader(resp.headers['set-cookie']);
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    if (decoded is! Map) {
      throw const QuarkDriveException('UC 网盘接口返回格式无效');
    }
    final map = Map<String, dynamic>.from(decoded);
    final code = (map['code'] as num?)?.toInt();
    final status = (map['status'] as num?)?.toInt();
    final msg = map['message']?.toString() ?? 'UC 网盘接口错误 (code=$code)';
    if (requireAuth && _isAuthExpiredError(resp.statusCode, code, msg)) {
      throw const UcAuthRequiredException('UC 网盘登录状态已失效，请重新登录 UC 网盘');
    }
    if ((code != null && code != 0) ||
        (status != null && status >= 400) ||
        resp.statusCode >= 400) {
      throw QuarkDriveException(msg);
    }
    return map;
  }

  static Map<dynamic, dynamic>? _asMap(dynamic v) => v is Map ? v : null;

  Future<String> getShareToken(String pwdId, {String passcode = ''}) async {
    final json = await _postJson(
      '/share/sharepage/token?pr=UCBrowser&fr=pc',
      {'pwd_id': pwdId, 'passcode': passcode},
      requireAuth: false,
    );
    final stoken = _asMap(json['data'])?['stoken']?.toString() ?? '';
    if (stoken.isEmpty) {
      throw const QuarkDriveException('获取 UC 分享 stoken 失败（链接可能已失效或需提取码）');
    }
    return stoken;
  }

  Future<List<QuarkDriveEntry>> listShareFiles(
    String pwdId,
    String stoken, {
    String pdirFid = '0',
    int page = 1,
  }) async {
    final json = await _getJson(
      '/share/sharepage/detail?pr=UCBrowser&fr=pc'
      '&pwd_id=${Uri.encodeComponent(pwdId)}'
      '&stoken=${Uri.encodeComponent(stoken)}'
      '&pdir_fid=${Uri.encodeComponent(pdirFid)}'
      '&force=0&_page=$page&_size=100&_fetch_banner=0&_fetch_share=0&_fetch_total=1'
      '&_sort=file_type:asc,file_name:asc',
      requireAuth: false,
    );
    final rawList = _asMap(json['data'])?['list'];
    if (rawList is! List) return const [];
    return rawList
        .whereType<Map>()
        .map((m) => QuarkDriveEntry(
              fid: m['fid']?.toString() ?? '',
              fileName: m['file_name']?.toString() ?? '',
              isDir: m['dir'] == true || (m['file_type'] as num?) == 0,
              size: (m['size'] as num?)?.toInt() ?? 0,
              shareFidToken: m['share_fid_token']?.toString(),
              pwdId: pwdId,
              stoken: stoken,
              formatType: m['format_type']?.toString(),
            ))
        .where((e) => e.fid.isNotEmpty && e.fileName.isNotEmpty)
        .toList(growable: false);
  }

  Future<List<QuarkDriveEntry>> listShareVideosRecursive(
    String shareUrl, {
    String passcode = '',
    int maxDepth = 4,
  }) async {
    final ref = extractShareRef(shareUrl);
    if (ref == null) {
      throw const QuarkDriveException('无效的 UC 网盘分享链接');
    }
    final stoken = await getShareToken(
      ref.pwdId,
      passcode: passcode.isNotEmpty ? passcode : ref.passcode,
    );
    final videos = <QuarkDriveEntry>[];

    Future<void> walk(String pdirFid, int depth, String folderPrefix) async {
      final entries = await listShareFiles(ref.pwdId, stoken, pdirFid: pdirFid);
      for (final entry in entries) {
        if (entry.isVideo) {
          final displayName = depth >= 2 && folderPrefix.isNotEmpty
              ? '[$folderPrefix] ${entry.fileName}'
              : entry.fileName;
          videos.add(QuarkDriveEntry(
            fid: entry.fid,
            fileName: displayName,
            isDir: false,
            size: entry.size,
            shareFidToken: '${entry.shareFidToken ?? ''}@@$pdirFid',
            pwdId: entry.pwdId,
            stoken: entry.stoken,
            formatType: entry.formatType,
          ));
        } else if (entry.isDir && depth < maxDepth) {
          await walk(
            entry.fid,
            depth + 1,
            depth == 0 ? '' : entry.fileName,
          );
        }
      }
    }

    await walk('0', 0, '');
    videos.sort((a, b) => compareNaturalFileName(a.fileName, b.fileName));
    return videos;
  }

  Future<List<QuarkDriveEntry>> listMyDriveFiles({
    String pdirFid = '0',
    int page = 1,
  }) async {
    final json = await _getJson(
      '/file/sort?pr=UCBrowser&fr=pc&uc_param_str='
      '&pdir_fid=${Uri.encodeComponent(pdirFid)}'
      '&_page=$page&_size=100&_fetch_total=1&_fetch_sub_dirs=0'
      '&_sort=file_type:asc,file_name:asc',
    );
    final rawList = _asMap(json['data'])?['list'];
    if (rawList is! List) return const [];
    return rawList
        .whereType<Map>()
        .map((m) => QuarkDriveEntry(
              fid: m['fid']?.toString() ?? '',
              fileName: m['file_name']?.toString() ?? '',
              isDir: m['dir'] == true || (m['file_type'] as num?) == 0,
              size: (m['size'] as num?)?.toInt() ?? 0,
              formatType: m['format_type']?.toString(),
            ))
        .where((e) => e.fid.isNotEmpty && e.fileName.isNotEmpty)
        .toList(growable: false);
  }

  Future<String> _ensureTempFolderFid() async {
    final rootItems = await listMyDriveFiles(pdirFid: '0');
    for (final item in rootItems) {
      if (item.isDir && item.fileName == _tempDirName) {
        return item.fid;
      }
    }
    final created = await _postJson(
      '/file?pr=UCBrowser&fr=pc',
      {
        'pdir_fid': '0',
        'file_name': _tempDirName,
        'dir_path': '',
        'dir_init_lock': false,
      },
    );
    final fid = _asMap(created['data'])?['fid']?.toString() ?? '';
    if (fid.isEmpty) {
      throw const QuarkDriveException('创建 UC 临时目录失败');
    }
    return fid;
  }

  static bool _isCapacityLimitError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('capacity limit') ||
        msg.contains('41008') ||
        msg.contains('空间不足') ||
        msg.contains('容量不足') ||
        msg.contains('no space');
  }

  Future<Map<dynamic, dynamic>?> _waitForTask(
    String taskId, {
    String failureFallback = 'UC 任务执行失败',
  }) async {
    for (var retry = 0; retry < 15; retry++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final taskResp = await _getJson(
        '/task?pr=UCBrowser&fr=pc&task_id=${Uri.encodeComponent(taskId)}&retry_index=$retry',
      );
      final taskData = _asMap(taskResp['data']);
      final status = (taskData?['status'] as num?)?.toInt();
      if (status == 2) {
        return taskData;
      }
      if (status == 3) {
        throw QuarkDriveException(
          taskData?['message']?.toString() ?? failureFallback,
        );
      }
    }
    return null;
  }

  Future<void> _purgeRecycleEntriesForFids(Set<String> deletedFids) async {
    if (deletedFids.isEmpty) return;
    try {
      final listResp = await _getJson(
        '/file/recycle/list?pr=UCBrowser&fr=pc&uc_param_str=&_page=1&_size=100',
      );
      final rawList = _asMap(listResp['data'])?['list'];
      if (rawList is! List || rawList.isEmpty) return;
      final recordIds = <String>[];
      for (final entry in rawList.whereType<Map>()) {
        final fid = entry['fid']?.toString() ?? '';
        final recordId = entry['record_id']?.toString() ?? '';
        if (recordId.isNotEmpty && deletedFids.contains(fid)) {
          recordIds.add(recordId);
        }
      }
      if (recordIds.isEmpty) return;
      final removeResp = await _postJson(
        '/file/recycle/remove?pr=UCBrowser&fr=pc&uc_param_str=',
        {
          'select_mode': 2,
          'record_list': recordIds,
        },
      );
      final taskId = _asMap(removeResp['data'])?['task_id']?.toString();
      if (taskId != null && taskId.isNotEmpty) {
        await _waitForTask(taskId, failureFallback: '清理 UC 回收站临时文件失败');
      }
    } catch (_) {}
  }

  Future<int> cleanupTempFiles({
    String? tempFid,
    bool purgeRecycleBin = true,
  }) async {
    var targetTempFid = tempFid;
    if (targetTempFid == null || targetTempFid.isEmpty) {
      final rootItems = await listMyDriveFiles(pdirFid: '0');
      for (final item in rootItems) {
        if (item.isDir && item.fileName == _tempDirName) {
          targetTempFid = item.fid;
          break;
        }
      }
    }
    if (targetTempFid == null || targetTempFid.isEmpty) return 0;

    final allFids = <String>[];
    for (var page = 1; page <= 5; page++) {
      final children = await listMyDriveFiles(pdirFid: targetTempFid, page: page);
      if (children.isEmpty) break;
      allFids.addAll(children.map((c) => c.fid));
      if (children.length < 100) break;
    }
    if (allFids.isEmpty) return 0;

    final delResp = await _postJson('/file/delete?pr=UCBrowser&fr=pc', {
      'action_type': 2,
      'filelist': allFids,
      'exclude_fids': const [],
    });
    final taskId = _asMap(delResp['data'])?['task_id']?.toString();
    if (taskId != null && taskId.isNotEmpty) {
      try {
        await _waitForTask(taskId, failureFallback: '清理 UC 临时文件失败');
      } catch (_) {}
    }
    if (purgeRecycleBin) {
      await _purgeRecycleEntriesForFids(allFids.toSet());
    }
    return allFids.length;
  }

  Future<String> _executeSaveToTemp({
    required String tempFid,
    required String pwdId,
    required String stoken,
    required String fid,
    required String shareFidToken,
    String pdirFid = '0',
  }) async {
    final saveResp = await _postJson(
      '/share/sharepage/save?pr=UCBrowser&fr=pc&uc_param_str=',
      {
        'fid_list': [fid],
        'fid_token_list': [shareFidToken],
        'to_pdir_fid': tempFid,
        'pwd_id': pwdId,
        'stoken': stoken,
        'pdir_fid': pdirFid.isEmpty ? '0' : pdirFid,
        'scene': 'link',
      },
    );

    final saveData = _asMap(saveResp['data']);
    final taskId = saveData?['task_id']?.toString();
    if (taskId == null || taskId.isEmpty) {
      final fids = saveData?['save_as_top_fids'];
      if (fids is List && fids.isNotEmpty) {
        return fids.first.toString();
      }
      throw const QuarkDriveException('转存 UC 文件未返回任务 ID');
    }

    final taskData = await _waitForTask(
      taskId,
      failureFallback: 'UC 转存失败（可能网盘空间不足）',
    );
    final topFids = _asMap(taskData?['save_as'])?['save_as_top_fids'];
    if (topFids is List && topFids.isNotEmpty) {
      return topFids.first.toString();
    }

    final tempItems = await listMyDriveFiles(pdirFid: tempFid);
    if (tempItems.isNotEmpty) {
      return tempItems.last.fid;
    }
    throw const QuarkDriveException('等待 UC 转存超时');
  }

  Future<String> _saveShareFileToTemp({
    required String pwdId,
    required String stoken,
    required String fid,
    required String shareFidToken,
    String pdirFid = '0',
    String? fileName,
  }) async {
    final tempFid = await _ensureTempFolderFid();
    if (fileName != null && fileName.trim().isNotEmpty) {
      try {
        final existing = await listMyDriveFiles(pdirFid: tempFid);
        for (final item in existing) {
          if (!item.isDir &&
              item.size > 0 &&
              item.fileName == fileName.trim()) {
            return item.fid;
          }
        }
      } catch (_) {}
    }

    try {
      return await _executeSaveToTemp(
        tempFid: tempFid,
        pwdId: pwdId,
        stoken: stoken,
        fid: fid,
        shareFidToken: shareFidToken,
        pdirFid: pdirFid,
      );
    } on QuarkDriveException catch (e) {
      if (!_isCapacityLimitError(e)) rethrow;
      var cleaned = 0;
      try {
        cleaned = await cleanupTempFiles(
          tempFid: tempFid,
          purgeRecycleBin: true,
        );
      } catch (_) {}
      if (cleaned > 0) {
        try {
          return await _executeSaveToTemp(
            tempFid: tempFid,
            pwdId: pwdId,
            stoken: stoken,
            fid: fid,
            shareFidToken: shareFidToken,
            pdirFid: pdirFid,
          );
        } on QuarkDriveException catch (retryErr) {
          if (_isCapacityLimitError(retryErr)) {
            throw const QuarkDriveException(
              'UC 网盘空间不足，无法转存该视频（已自动清理 BovaTemp 临时缓存，请清理网盘/回收站空间或换选较小体积剧集）',
            );
          }
          rethrow;
        }
      }
      throw const QuarkDriveException(
        'UC 网盘空间不足，无法转存该视频（请清理 UC 网盘/回收站空间或换选较小体积剧集）',
      );
    }
  }

  Future<({Map<String, String>? headers, int? lastStatus})>
      _probePlayableHeaders(
    String url,
    List<Map<String, String>> candidates,
  ) async {
    int? lastStatus;
    for (final candidate in candidates) {
      try {
        final req = http.Request('GET', Uri.parse(url));
        req.headers.addAll(candidate);
        req.headers['Range'] = 'bytes=0-0';
        final resp = await _client.send(req).timeout(const Duration(seconds: 8));
        lastStatus = resp.statusCode;
        final ct = (resp.headers['content-type'] ?? '').toLowerCase();
        await resp.stream.drain<void>();
        final isBadContent = ct.startsWith('image/') ||
            ct.contains('text/html') ||
            ct.contains('application/json') ||
            ct.contains('application/xml');
        if ((resp.statusCode == 200 || resp.statusCode == 206) &&
            !isBadContent) {
          return (headers: candidate, lastStatus: resp.statusCode);
        }
      } catch (_) {}
    }
    return (headers: null, lastStatus: lastStatus);
  }

  Future<QuarkPlayStream> _fetchDirectPlayStream(
    String fid, {
    bool skipProbe = false,
  }) async {
    String? downloadError;

    // 1. 优先尝试原画下载直链（先用官方 PC 客户端 UA，失败再尝试标准浏览器 UA）
    for (final ua in [UcAuthService.ucUserAgent, _browserUa]) {
      try {
        final dlJson = await _postJson(
          '/file/download?pr=UCBrowser&fr=pc&uc_param_str=',
          {
            'fids': [fid],
          },
          userAgentOverride: ua,
        );
        final list = dlJson['data'];
        if (list is List && list.isNotEmpty && list.first is Map) {
          final dlUrl = list.first['download_url']?.toString().trim() ?? '';
          if (dlUrl.isNotEmpty) {
            final cookie = _auth.cookie.trim();
            final candidates = <Map<String, String>>[
              {
                if (cookie.isNotEmpty) 'Cookie': cookie,
                'User-Agent': ua,
                'Referer': 'https://drive.uc.cn/',
              },
              {
                if (cookie.isNotEmpty) 'Cookie': cookie,
                'User-Agent': ua == UcAuthService.ucUserAgent
                    ? _browserUa
                    : UcAuthService.ucUserAgent,
                'Referer': 'https://drive.uc.cn/',
              },
              {
                'User-Agent': ua,
                'Referer': 'https://drive.uc.cn/',
              },
            ];
            if (!_verifyStreamHeaders || skipProbe) {
              return QuarkPlayStream(url: dlUrl, headers: candidates.first);
            }
            final probe = await _probePlayableHeaders(dlUrl, candidates);
            if (probe.headers != null) {
              return QuarkPlayStream(url: dlUrl, headers: probe.headers!);
            }
            downloadError = '原画直链不可访问 (HTTP ${probe.lastStatus ?? "超时"})';
            continue;
          }
        }
      } on UcAuthRequiredException {
        rethrow;
      } catch (e) {
        downloadError = e.toString();
      }
    }

    // 2. 原画直链受限时自动回退到 UC 在线播放流 (/file/v2/play)
    String? playError;
    for (final supports in const ['fmp4,m3u8', 'm3u8']) {
      try {
        final playJson = await _postJson(
          '/file/v2/play?pr=UCBrowser&fr=pc&uc_param_str=',
          {
            'fid': fid,
            'resolutions': 'normal,low,high,super,2k,4k',
            'supports': supports,
          },
        );
        final videoList = _asMap(playJson['data'])?['video_list'];
        if (videoList is List) {
          final cookie = _auth.cookie.trim();
          final headerCandidates = <Map<String, String>>[
            {
              if (cookie.isNotEmpty) 'Cookie': cookie,
              'User-Agent': UcAuthService.ucUserAgent,
              'Referer': 'https://drive.uc.cn/',
            },
            {
              if (cookie.isNotEmpty) 'Cookie': cookie,
              'User-Agent': _browserUa,
              'Referer': 'https://drive.uc.cn/',
            },
            {
              'User-Agent': _browserUa,
              'Referer': 'https://drive.uc.cn/',
            },
          ];
          for (final item in videoList.reversed) {
            final itemMap = _asMap(item);
            final videoInfo = _asMap(itemMap?['video_info']);
            final url = videoInfo?['url']?.toString().trim() ?? '';
            if (url.isEmpty) continue;
            if (!_verifyStreamHeaders || skipProbe) {
              return QuarkPlayStream(url: url, headers: headerCandidates.first);
            }
            final probe = await _probePlayableHeaders(url, headerCandidates);
            if (probe.headers != null) {
              return QuarkPlayStream(url: url, headers: probe.headers!);
            }
            playError = '在线播放流不可访问 (HTTP ${probe.lastStatus ?? "超时"})';
          }
        }
      } on UcAuthRequiredException {
        rethrow;
      } catch (e) {
        playError = e.toString();
      }
    }

    final detailParts = <String>[
      if (downloadError != null && downloadError.isNotEmpty)
        '原画: $downloadError',
      if (playError != null && playError.isNotEmpty) '转码: $playError',
    ];
    final suffix = detailParts.isEmpty ? '' : '（${detailParts.join('；')}）';
    throw QuarkDriveException('未能从 UC 网盘获取到可播放的视频地址$suffix');
  }

  Future<QuarkPlayStream> resolvePlayUrlForMyFile(
    String fid, {
    String? fileName,
  }) async {
    final direct = await _fetchDirectPlayStream(fid);
    if (!_useAcceleratorProxy ||
        !QuarkAuthService.instance.proxyEnabled ||
        direct.url.toLowerCase().contains('.m3u8')) {
      return direct;
    }

    final resolvedName = (fileName != null && fileName.trim().isNotEmpty)
        ? fileName.trim()
        : 'video.mp4';
    // VIP 走「会员直连档」，非 VIP 走「免登/非会员极速档」(高并发多线程 + 多 CDN 镜像池突破单连接 ~330KB/s 限速)
    final isVip = _auth.account?.isVip == true;
    final useHighConcurrencyProfile = !isVip;
    final proxyUrl = await QuarkProxyServer.instance.registerStream(
      QuarkStreamTarget(
        url: direct.url,
        headers: direct.headers,
        fileName: resolvedName,
        isGuestProfile: useHighConcurrencyProfile,
        onRefresh: () async {
          final refreshed = await _fetchDirectPlayStream(fid);
          return QuarkStreamTarget(
            url: refreshed.url,
            headers: refreshed.headers,
            fileName: resolvedName,
            isGuestProfile: useHighConcurrencyProfile,
          );
        },
      ),
    );
    // 异步挂载额外独立 CDN 镜像节点条带化并发提速（与夸克一致）
    final mirrorCount = isVip ? 2 : 3;
    unawaited(
      Future.wait(
        List.generate(
          mirrorCount,
          (_) => _fetchDirectPlayStream(fid, skipProbe: true),
        ),
      ).then((mirrors) {
        for (final m in mirrors) {
          if (!m.url.toLowerCase().contains('.m3u8')) {
            QuarkProxyServer.instance.addStreamMirror(
              proxyUrl,
              url: m.url,
              headers: m.headers,
            );
          }
        }
      }).catchError((_) {}),
    );
    return QuarkPlayStream(url: proxyUrl, headers: const {});
  }

  /// UC 免登录极速直链解析（基于分享页游客会话 UDRIVE_TRANSFER_SESS + __pugs 签名 Cookie）
  /// 注意：share_fid_token 与其生成时的 stoken 严格加密绑定！绝不可在 stoken 非空时盲目重新生成新 stoken！
  /// 注意：/share/sharepage/video_preview 的 data.preview_url 是 WebP 封面缩略图，绝不可当作视频流返回！
  Future<({QuarkPlayStream? stream, bool loginRequired})>
      _tryResolveGuestShareStream({
    required String pwdId,
    required String stoken,
    required String fid,
    required String shareFidToken,
    required String pdirFid,
  }) async {
    final cookieJar = <String, String>{};
    try {
      final pageResp = await _client.get(
        Uri.parse('https://drive.uc.cn/s/$pwdId?public=1'),
        headers: const {'User-Agent': _browserUa},
      ).timeout(const Duration(seconds: 12));
      UcAuthService._mergeSetCookies(pageResp.headers['set-cookie'], cookieJar);
    } catch (_) {}

    var activeStoken = stoken;
    var activeFidToken = shareFidToken;

    Future<void> refreshStokenAndFidToken() async {
      final tokResp = await _client
          .post(
            Uri.parse('$_baseApi/share/sharepage/token?pr=UCBrowser&fr=pc'),
            headers: {
              'User-Agent': _browserUa,
              'Referer': 'https://drive.uc.cn/',
              'Origin': 'https://drive.uc.cn',
              'Content-Type': 'application/json',
              if (cookieJar.isNotEmpty)
                'Cookie': UcAuthService._formatCookieJar(cookieJar),
            },
            body: jsonEncode({'pwd_id': pwdId, 'passcode': ''}),
          )
          .timeout(const Duration(seconds: 12));
      UcAuthService._mergeSetCookies(tokResp.headers['set-cookie'], cookieJar);
      final tokMap = jsonDecode(utf8.decode(tokResp.bodyBytes));
      if (tokMap is Map && tokMap['data'] is Map) {
        final freshStoken =
            (tokMap['data'] as Map)['stoken']?.toString() ?? '';
        if (freshStoken.isNotEmpty) {
          activeStoken = freshStoken;
          final refreshedList =
              await listShareFiles(pwdId, activeStoken, pdirFid: pdirFid);
          for (final item in refreshedList) {
            if (item.fid == fid &&
                item.shareFidToken != null &&
                item.shareFidToken!.isNotEmpty) {
              activeFidToken = item.shareFidToken!;
              break;
            }
          }
        }
      }
    }

    if (activeStoken.isEmpty || activeFidToken.isEmpty) {
      try {
        await refreshStokenAndFidToken();
      } catch (_) {}
    }

    var loginRequired = false;

    // 尝试免登录原画直链 (/file/download 携带绑定的 pwd_id + stoken + fids_token)
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final dlResp = await _client
            .post(
              Uri.parse('$_baseApi/file/download?pr=UCBrowser&fr=pc'),
              headers: {
                'User-Agent': _browserUa,
                'Referer': 'https://drive.uc.cn/',
                'Origin': 'https://drive.uc.cn',
                'Content-Type': 'application/json',
                if (cookieJar.isNotEmpty)
                  'Cookie': UcAuthService._formatCookieJar(cookieJar),
              },
              body: jsonEncode({
                'fids': [fid],
                'pwd_id': pwdId,
                'stoken': activeStoken,
                'fids_token': [activeFidToken],
              }),
            )
            .timeout(const Duration(seconds: 15));
        UcAuthService._mergeSetCookies(dlResp.headers['set-cookie'], cookieJar);
        final dlJson = jsonDecode(utf8.decode(dlResp.bodyBytes));
        final errCode = dlJson is Map ? (dlJson['code'] as num?)?.toInt() : null;
        final errMsg =
            dlJson is Map ? (dlJson['message']?.toString().toLowerCase() ?? '') : '';
        if (dlResp.statusCode == 401 ||
            errCode == 31001 ||
            errMsg.contains('require login')) {
          loginRequired = true;
          break;
        }
        if ((dlResp.statusCode == 403 ||
                errCode == 41020 ||
                errCode == 41006) &&
            attempt == 0) {
          // stoken / share_fid_token 已过期，同步重新拉取绑定对后重试一次
          await refreshStokenAndFidToken();
          continue;
        }
        if (dlJson is Map && dlJson['data'] is List) {
          final list = dlJson['data'] as List;
          if (list.isNotEmpty && list.first is Map) {
            final dlUrl =
                (list.first as Map)['download_url']?.toString().trim() ?? '';
            if (dlUrl.isNotEmpty) {
              final cookieHeader = UcAuthService._formatCookieJar(cookieJar);
              return (
                stream: QuarkPlayStream(
                  url: dlUrl,
                  headers: {
                    'User-Agent': _browserUa,
                    'Referer': 'https://drive.uc.cn/',
                    if (cookieHeader.isNotEmpty) 'Cookie': cookieHeader,
                  },
                ),
                loginRequired: false,
              );
            }
          }
        }
        break;
      } catch (_) {
        if (attempt == 0) {
          try {
            await refreshStokenAndFidToken();
            continue;
          } catch (_) {}
        }
      }
    }

    return (stream: null, loginRequired: loginRequired);
  }

  Future<QuarkPlayStream> resolvePlayUrlForShareToken(
    String token, {
    String? fileName,
  }) async {
    final raw = token.startsWith('ucShare:')
        ? token.substring('ucShare:'.length)
        : token;
    final parts = raw.split('|');
    if (parts.length < 4) {
      throw const QuarkDriveException('UC 剧集参数无效');
    }
    final pwdId = parts[0];
    var stoken = Uri.decodeComponent(parts[1]);
    final fid = parts[2];
    var rawFidToken = Uri.decodeComponent(parts[3]);
    var pdirFid = parts.length >= 5 ? Uri.decodeComponent(parts[4]) : '0';
    if (rawFidToken.contains('@@')) {
      final split = rawFidToken.split('@@');
      rawFidToken = split.first;
      if (split.length > 1 && split[1].isNotEmpty) {
        pdirFid = split[1];
      }
    }
    final shareFidToken = rawFidToken;

    // 已登录 UC 网盘时，直接走完整原画转存直连，避免触发游客 401 限制或拿到短预览流
    if (_auth.isLoggedIn) {
      var activeStoken = stoken;
      var activeFidToken = shareFidToken;
      if (activeStoken.isEmpty || activeFidToken.isEmpty) {
        activeStoken = await getShareToken(pwdId);
        final refreshedList =
            await listShareFiles(pwdId, activeStoken, pdirFid: pdirFid);
        for (final item in refreshedList) {
          if (item.fid == fid && (item.shareFidToken?.isNotEmpty ?? false)) {
            activeFidToken = item.shareFidToken!;
            break;
          }
        }
      }
      String savedFid;
      try {
        savedFid = await _saveShareFileToTemp(
          pwdId: pwdId,
          stoken: activeStoken,
          fid: fid,
          shareFidToken: activeFidToken,
          pdirFid: pdirFid,
          fileName: fileName,
        );
      } on UcAuthRequiredException {
        rethrow;
      } on QuarkDriveException catch (e) {
        if (_isCapacityLimitError(e)) rethrow;
        // stoken / share_fid_token 过期或 pdir_fid 变化时自动刷新配对令牌后重试一次
        try {
          final freshStoken = await getShareToken(pwdId);
          var freshFidToken = activeFidToken;
          final refreshedList =
              await listShareFiles(pwdId, freshStoken, pdirFid: pdirFid);
          for (final item in refreshedList) {
            if (item.fid == fid && (item.shareFidToken?.isNotEmpty ?? false)) {
              freshFidToken = item.shareFidToken!;
              break;
            }
          }
          savedFid = await _saveShareFileToTemp(
            pwdId: pwdId,
            stoken: freshStoken,
            fid: fid,
            shareFidToken: freshFidToken,
            pdirFid: pdirFid,
            fileName: fileName,
          );
        } on UcAuthRequiredException {
          rethrow;
        } catch (_) {
          if (pdirFid != '0') {
            savedFid = await _saveShareFileToTemp(
              pwdId: pwdId,
              stoken: activeStoken,
              fid: fid,
              shareFidToken: activeFidToken,
              pdirFid: '0',
              fileName: fileName,
            );
          } else {
            rethrow;
          }
        }
      }
      return resolvePlayUrlForMyFile(savedFid, fileName: fileName);
    }

    // 未登录时尝试游客原画直连（若分享仍开放游客下载）
    final guestRes = await _tryResolveGuestShareStream(
      pwdId: pwdId,
      stoken: stoken,
      fid: fid,
      shareFidToken: shareFidToken,
      pdirFid: pdirFid,
    );
    final guestStream = guestRes.stream;
    if (guestStream != null) {
      if (_useAcceleratorProxy &&
          QuarkAuthService.instance.proxyEnabled &&
          !guestStream.url.toLowerCase().contains('.m3u8')) {
        final resolvedName =
            (fileName != null && fileName.trim().isNotEmpty)
                ? fileName.trim()
                : 'video.mkv';
        final globalAuth = QuarkAuthService.instance;
        final ucGuestChunkBytes = globalAuth.guestChunkSizeKb * 1024;
        final ucGuestConcurrency = globalAuth.guestConcurrency;
        final localUrl = await QuarkProxyServer.instance.registerStream(
          QuarkStreamTarget(
            url: guestStream.url,
            headers: guestStream.headers,
            fileName: resolvedName,
            isGuestProfile: true,
            preferredChunkSizeBytes: ucGuestChunkBytes,
            preferredConcurrency: ucGuestConcurrency,
            onRefresh: () async {
              final refreshed = await _tryResolveGuestShareStream(
                pwdId: pwdId,
                stoken: '',
                fid: fid,
                shareFidToken: '',
                pdirFid: pdirFid,
              );
              final s = refreshed.stream;
              if (s == null) return null;
              return QuarkStreamTarget(
                url: s.url,
                headers: s.headers,
                fileName: resolvedName,
                isGuestProfile: true,
              );
            },
          ),
        );
        unawaited(
          Future.wait(
            List.generate(
              3,
              (_) => _tryResolveGuestShareStream(
                pwdId: pwdId,
                stoken: stoken,
                fid: fid,
                shareFidToken: shareFidToken,
                pdirFid: pdirFid,
              ),
            ),
          ).then((mirrors) {
            for (final m in mirrors) {
              final s = m.stream;
              if (s != null) {
                QuarkProxyServer.instance.addStreamMirror(
                  localUrl,
                  url: s.url,
                  headers: s.headers,
                );
              }
            }
          }).catchError((_) {}),
        );
        return QuarkPlayStream(url: localUrl, headers: const {});
      }
      if (_useAcceleratorProxy &&
          !guestStream.url.toLowerCase().contains('.m3u8')) {
        final localUrl = await QuarkProxyServer.instance.registerSingleStream(
          url: guestStream.url,
          headers: guestStream.headers,
          fileName: fileName ?? 'video.mkv',
          onRefresh: () async {
            final refreshed = await _tryResolveGuestShareStream(
              pwdId: pwdId,
              stoken: '',
              fid: fid,
              shareFidToken: '',
              pdirFid: pdirFid,
            );
            final s = refreshed.stream;
            if (s == null) {
              throw const QuarkDriveException('刷新 UC 播放直链失败');
            }
            return (url: s.url, headers: s.headers);
          },
        );
        return QuarkPlayStream(url: localUrl, headers: const {});
      }
      return guestStream;
    }

    if (guestRes.loginRequired) {
      throw const UcAuthRequiredException(
        'UC 网盘已限制未登录游客直接下载视频，请先登录 UC 网盘后播放完整原画',
      );
    }

    throw const QuarkDriveException('未能解析该 UC 网盘分享直链（分享可能已失效或需登录 UC 网盘）');
  }

  Future<QuarkPlayStream> resolvePlayUrlForShareUrl(
    String shareUrl, {
    String passcode = '',
  }) async {
    final videos = await listShareVideosRecursive(shareUrl, passcode: passcode);
    if (videos.isEmpty) {
      throw const QuarkDriveException('该 UC 网盘分享中未找到可播放的视频文件');
    }
    final first = videos.first;
    return resolvePlayUrlForShareToken(
      toUcShareEpisodeToken(first),
      fileName: first.fileName,
    );
  }
}

// =============================================================================
// 123 云盘 (123pan.com / 123684.com / 123865.com / 123912.com / 123592.com) 服务
// =============================================================================

class Pan123ShareEntry {
  final String shareKey;
  final String sharePwd;
  final String fileId;
  final String fileName;
  final bool isDir;
  final int size;
  final String s3KeyFlag;
  final String etag;
  final String? directDownloadUrl;

  const Pan123ShareEntry({
    required this.shareKey,
    required this.sharePwd,
    required this.fileId,
    required this.fileName,
    required this.isDir,
    this.size = 0,
    this.s3KeyFlag = '',
    this.etag = '',
    this.directDownloadUrl,
  });

  bool get isVideo {
    if (isDir) return false;
    final lower = fileName.toLowerCase();
    const exts = [
      '.mp4',
      '.mkv',
      '.avi',
      '.mov',
      '.ts',
      '.m2ts',
      '.flv',
      '.webm',
      '.rmvb',
      '.wmv',
      '.m4v',
      '.mpg',
      '.mpeg',
    ];
    return exts.any(lower.endsWith);
  }

  String toShareEpisodeToken() =>
      'pan123Share:$shareKey|$sharePwd|$fileId|${Uri.encodeComponent(s3KeyFlag)}|$size|${Uri.encodeComponent(etag)}';
}

class Pan123AuthRequiredException implements Exception {
  final String message;
  const Pan123AuthRequiredException(this.message);
  @override
  String toString() => message;
}

class UcAuthRequiredException implements Exception {
  final String message;
  const UcAuthRequiredException(this.message);
  @override
  String toString() => message;
}

class Pan123AuthService extends ChangeNotifier {
  Pan123AuthService._();

  static final Pan123AuthService instance = Pan123AuthService._();

  static const _tokenPrefsKey = 'pan123_token_v1';
  static const _accountPrefsKey = 'pan123_account_v1';

  String _token = '';
  QuarkAccountInfo? _account;
  bool _loaded = false;

  String get token => _token;
  QuarkAccountInfo? get account => _account;
  bool get isLoggedIn => _token.trim().isNotEmpty;

  Future<void> preload() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _token = prefs.getString(_tokenPrefsKey) ?? '';
      final rawAcc = prefs.getString(_accountPrefsKey);
      if (rawAcc != null && rawAcc.isNotEmpty) {
        final decoded = jsonDecode(rawAcc);
        if (decoded is Map) {
          _account = QuarkAccountInfo.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }
      _loaded = true;
      notifyListeners();
    } catch (_) {
      _loaded = true;
    }
  }

  Future<void> logout() async {
    _token = '';
    _account = null;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenPrefsKey);
    await prefs.remove(_accountPrefsKey);
  }

  Future<QuarkAccountInfo> loginWithPassword({
    required String passport,
    required String password,
    http.Client? client,
  }) async {
    final trimmedUser = passport.trim();
    if (trimmedUser.isEmpty || password.isEmpty) {
      throw const FormatException('请输入 123 云盘手机号/邮箱与密码');
    }
    final httpClient = client ?? http.Client();
    try {
      final endpoints = [
        'https://login.123pan.com/api/user/sign_in',
        'https://user.123pan.cn/api/user/sign_in',
        'https://api.123278.com/api/user/sign_in',
      ];
      String? lastErr;
      for (final endpoint in endpoints) {
        try {
          final resp = await httpClient
              .post(
                Uri.parse(endpoint),
                headers: {
                  'Content-Type': 'application/json',
                  'App-Version': '3',
                  'platform': 'web',
                  'Origin': 'https://www.123pan.com',
                  'Referer': 'https://www.123pan.com/',
                  'User-Agent':
                      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
                },
                body: jsonEncode({
                  'passport': trimmedUser,
                  'password': password,
                  'remember': true,
                }),
              )
              .timeout(const Duration(seconds: 15));
          final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
          if (decoded is Map) {
            final code = (decoded['code'] as num?)?.toInt();
            final data = decoded['data'];
            final tok = (data is Map ? data['token'] : null)?.toString() ?? '';
            if ((code == 0 || code == 200) && tok.isNotEmpty) {
              return await validateAndSaveToken(tok, client: httpClient);
            }
            lastErr = decoded['message']?.toString();
          }
        } catch (e) {
          lastErr = e.toString();
        }
      }
      throw Exception(lastErr ?? '123 云盘账号密码登录失败');
    } finally {
      if (client == null) httpClient.close();
    }
  }

  Future<QuarkAccountInfo> validateAndSaveToken(
    String rawToken, {
    http.Client? client,
  }) async {
    var tok = rawToken.trim();
    if (tok.toLowerCase().startsWith('bearer ')) {
      tok = tok.substring(7).trim();
    }
    if (tok.isEmpty) {
      throw const FormatException('请输入有效的 123 云盘 Authorization Token');
    }

    final httpClient = client ?? http.Client();
    try {
      Map<String, dynamic>? decoded;
      for (final infoUrl in const [
        'https://api.123278.com/api/user/info',
        'https://api.123panapi.com/api/user/info',
        'https://www.123pan.com/b/api/user/info',
      ]) {
        try {
          final resp = await httpClient
              .get(
                Uri.parse(infoUrl),
                headers: {
                  'Authorization': 'Bearer $tok',
                  'App-Version': '3',
                  'platform': 'web',
                  'LoginUuid': 'BovaPlayer123GuestUid',
                  'Referer': 'https://www.123pan.com/',
                  'User-Agent':
                      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
                },
              )
              .timeout(const Duration(seconds: 12));
          if (resp.statusCode == 404) continue;
          final rawText = utf8.decode(resp.bodyBytes, allowMalformed: true);
          if (!rawText.trimLeft().startsWith('{')) continue;
          final json = jsonDecode(rawText);
          if (json is Map) {
            decoded = Map<String, dynamic>.from(json);
            break;
          }
        } catch (_) {}
      }

      if (decoded == null || (decoded['code'] as num?)?.toInt() != 0) {
        final msg = decoded?['message']?.toString() ?? '123 云盘 Token 无效或已过期';
        throw Exception(msg);
      }

      final data = decoded['data'] is Map
          ? Map<String, dynamic>.from(decoded['data'] as Map)
          : <String, dynamic>{};
      final nickname = data['Nickname']?.toString().trim().isNotEmpty == true
          ? data['Nickname'].toString().trim()
          : (data['Mail']?.toString() ?? '123云盘用户');
      final isVip = data['Vip'] == true ||
          ((data['VipLevel'] as num?)?.toInt() ?? 0) > 0;
      final account = QuarkAccountInfo(
        nickname: nickname,
        avatarUrl: data['HeadImage']?.toString(),
        isVip: isVip,
        vipType: isVip ? 'VIP' : '',
        totalCapacity: (data['SpacePermanent'] as num?)?.toInt() ?? 0,
        useCapacity: (data['SpaceUsed'] as num?)?.toInt() ?? 0,
      );

      _token = tok;
      _account = account;
      notifyListeners();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tokenPrefsKey, tok);
      await prefs.setString(_accountPrefsKey, jsonEncode(account.toJson()));
      return account;
    } finally {
      if (client == null) httpClient.close();
    }
  }
}

class Pan123Service {
  Pan123Service({
    Pan123AuthService? authService,
    http.Client? client,
    bool? useAcceleratorProxy,
  })  : _auth = authService ?? Pan123AuthService.instance,
        _client = client ?? http.Client(),
        _useAcceleratorProxy = useAcceleratorProxy ?? (client == null);

  final Pan123AuthService _auth;
  final http.Client _client;
  final bool _useAcceleratorProxy;

  static const _apiBases = [
    'https://api.123278.com/api',
    'https://api.123panapi.com/api',
    'https://api.123panapi.cn/api',
    'https://www.123684.com/b/api',
    'https://www.123865.com/b/api',
    'https://www.123pan.com/b/api',
  ];
  static const _baseWeb = 'https://www.123pan.com';
  static const _androidUa = '123pan/v2.4.0(Android_14;Xiaomi)';
  static const _guestLoginUuid = 'BovaPlayer123GuestUid';

  static bool isPan123ShareUrl(String url) =>
      extractShareRef(url) != null || url.startsWith('pan123Share:');

  static QuarkShareRef? extractShareRef(String rawUrl) {
    final trimmed = rawUrl.trim();
    final match = RegExp(
      r'(?:[a-z0-9-]+\.)?123(?:pan|\d{3,4})\.(?:com|cn|cc|vip)/s/([A-Za-z0-9-]+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (match == null) return null;
    final shareKey = match
        .group(1)!
        .replaceAll(RegExp(r'\.html$', caseSensitive: false), '');
    final uri = Uri.tryParse(trimmed);
    final passcode = uri?.queryParameters['pwd'] ??
        uri?.queryParameters['extract'] ??
        RegExp(r'(?:pwd|提取码)[=：:\s]*([A-Za-z0-9]{4})')
            .firstMatch(trimmed)
            ?.group(1) ??
        '';
    return QuarkShareRef(pwdId: shareKey, passcode: passcode);
  }

  Map<String, String> _webHeaders({required String shareKey}) {
    final tok = _auth.token.trim();
    return {
      if (tok.isNotEmpty) 'Authorization': 'Bearer $tok',
      'App-Version': '3',
      'platform': 'web',
      'LoginUuid': _guestLoginUuid,
      'Origin': _baseWeb,
      'Referer': '$_baseWeb/s/$shareKey',
      'Accept': 'application/json, text/plain, */*',
      'Content-Type': 'application/json;charset=UTF-8',
      'User-Agent':
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    };
  }

  Future<Map<String, dynamic>> _request123Api({
    required String subPathAndQuery,
    required Map<String, String> headers,
    String? postBody,
  }) async {
    Object? lastError;
    for (final base in _apiBases) {
      try {
        final uri = Uri.parse('$base$subPathAndQuery');
        final resp = postBody == null
            ? await _client
                .get(uri, headers: headers)
                .timeout(const Duration(seconds: 12))
            : await _client
                .post(uri, headers: headers, body: postBody)
                .timeout(const Duration(seconds: 12));
        if (resp.statusCode == 404) continue;
        final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
        if (!text.trimLeft().startsWith('{')) continue;
        final decoded = jsonDecode(text);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (e) {
        lastError = e;
      }
    }
    throw QuarkDriveException('123 云盘接口请求失败: ${lastError ?? "无可用节点"}');
  }

  Future<List<Pan123ShareEntry>> listShareFiles(
    String shareKey, {
    String sharePwd = '',
    String parentFileId = '0',
    int page = 1,
  }) async {
    final decoded = await _request123Api(
      subPathAndQuery: '/share/get'
          '?limit=100&next=1&orderBy=file_name&orderDirection=asc'
          '&shareKey=${Uri.encodeComponent(shareKey)}'
          '&SharePwd=${Uri.encodeComponent(sharePwd)}'
          '&ParentFileId=${Uri.encodeComponent(parentFileId)}'
          '&Page=$page',
      headers: _webHeaders(shareKey: shareKey),
    );
    final code = (decoded['code'] as num?)?.toInt() ?? -1;
    if (code != 0) {
      throw QuarkDriveException(
        decoded['message']?.toString() ?? '获取 123 云盘分享失败 (code=$code)',
      );
    }
    final data = decoded['data'];
    if (data is Map && data['Expired'] == true) {
      throw const QuarkDriveException('123 云盘分享链接已过期失效');
    }
    final infoList = data is Map ? data['InfoList'] : null;
    if (infoList is! List) return const [];

    return infoList
        .whereType<Map>()
        .map((m) => Pan123ShareEntry(
              shareKey: shareKey,
              sharePwd: sharePwd,
              fileId: m['FileId']?.toString() ?? '',
              fileName: m['FileName']?.toString() ?? '',
              isDir: (m['Type'] as num?)?.toInt() == 1,
              size: (m['Size'] as num?)?.toInt() ?? 0,
              s3KeyFlag: m['S3KeyFlag']?.toString() ??
                  m['S3keyFlag']?.toString() ??
                  '',
              etag: m['Etag']?.toString() ?? '',
              directDownloadUrl: m['DownloadUrl']?.toString(),
            ))
        .where((e) => e.fileId.isNotEmpty && e.fileName.isNotEmpty)
        .toList(growable: false);
  }

  Future<List<Pan123ShareEntry>> listShareVideosRecursive(
    String shareUrl, {
    String passcode = '',
    int maxDepth = 4,
  }) async {
    final ref = extractShareRef(shareUrl);
    if (ref == null) {
      throw const QuarkDriveException('无效的 123 云盘分享链接');
    }
    final pwd = passcode.isNotEmpty ? passcode : ref.passcode;
    final videos = <Pan123ShareEntry>[];

    Future<void> walk(String parentId, int depth) async {
      final entries = await listShareFiles(
        ref.pwdId,
        sharePwd: pwd,
        parentFileId: parentId,
      );
      for (final entry in entries) {
        if (entry.isVideo) {
          videos.add(entry);
        } else if (entry.isDir && depth < maxDepth) {
          await walk(entry.fileId, depth + 1);
        }
      }
    }

    await walk('0', 0);
    videos.sort((a, b) => compareNaturalFileName(a.fileName, b.fileName));
    return videos;
  }

  Future<QuarkPlayStream> _fetchShareDownloadStream({
    required String shareKey,
    required String fileId,
    required String s3KeyFlag,
    required int size,
    required String etag,
  }) async {
    final tok = _auth.token.trim();
    final numericFileId = int.tryParse(fileId) ?? fileId;
    final body = jsonEncode({
      'ShareKey': shareKey,
      'FileID': numericFileId,
      'S3keyFlag': s3KeyFlag,
      'Size': size,
      'Etag': etag,
    });

    final headers = <String, String>{
      if (tok.isNotEmpty) 'Authorization': 'Bearer $tok',
      'App-Version': '61',
      'Platform': 'android',
      'LoginUuid': _guestLoginUuid,
      'Content-Type': 'application/json;charset=UTF-8',
      'Accept': 'application/json',
      'User-Agent': _androidUa,
    };

    final decoded = await _request123Api(
      subPathAndQuery: '/share/download/info',
      headers: headers,
      postBody: body,
    );
    final code = (decoded['code'] as num?)?.toInt() ?? -1;
    if (code != 0) {
      final msg = decoded['message']?.toString() ?? '获取 123 云盘直链失败 (code=$code)';
      if (!_auth.isLoggedIn &&
          (code == 401 ||
              code == 5112 ||
              code == 5113 ||
              msg.contains('登录') ||
              msg.contains('流量') ||
              msg.contains('限制'))) {
        throw Pan123AuthRequiredException('该 123 云盘资源需登录账号后播放：$msg');
      }
      throw QuarkDriveException(msg);
    }

    final data = decoded['data'];
    var dlUrl = (data is Map
                ? (data['DownloadURL'] ?? data['DownloadUrl'] ?? data['url'])
                : null)
            ?.toString()
            .trim() ??
        '';
    if (dlUrl.isEmpty) {
      throw const QuarkDriveException('123 云盘未返回有效下载地址');
    }

    // 解包 123 云盘可能存在的二次 JSON 调度跳转 (params=...&auto_redirect=0)
    dlUrl = await _unwrapRedirectJsonIfNeeded(dlUrl);

    return QuarkPlayStream(
      url: dlUrl,
      headers: const {
        'User-Agent': _androidUa,
        'Referer': 'https://www.123pan.com/',
      },
    );
  }

  Future<String> _unwrapRedirectJsonIfNeeded(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return rawUrl;
    final paramsB64 = uri.queryParameters['params'];
    if (paramsB64 != null && paramsB64.isNotEmpty) {
      try {
        final normalized = base64.normalize(
          paramsB64.replaceAll('-', '+').replaceAll('_', '/'),
        );
        final decodedUrl = utf8.decode(base64.decode(normalized)).trim();
        if (decodedUrl.startsWith('http://') ||
            decodedUrl.startsWith('https://')) {
          return decodedUrl;
        }
      } catch (_) {}
    }

    if (rawUrl.contains('/download-v2/') ||
        uri.queryParameters['auto_redirect'] == '0') {
      try {
        final probeUrl = rawUrl.contains('auto_redirect=')
            ? rawUrl
            : '$rawUrl${rawUrl.contains('?') ? '&' : '?'}auto_redirect=0';
        final resp = await _client.get(
          Uri.parse(probeUrl),
          headers: const {'User-Agent': _androidUa},
        ).timeout(const Duration(seconds: 10));
        if (resp.headers['content-type']?.contains('json') == true ||
            utf8
                .decode(resp.bodyBytes.take(16).toList(), allowMalformed: true)
                .trimLeft()
                .startsWith('{')) {
          final json = jsonDecode(utf8.decode(resp.bodyBytes));
          if (json is Map && json['data'] is Map) {
            final redirect =
                (json['data'] as Map)['redirect_url']?.toString().trim();
            if (redirect != null && redirect.isNotEmpty) {
              return redirect;
            }
          }
        }
      } catch (_) {}
    }
    return rawUrl;
  }

  Future<QuarkPlayStream> _wrapProxyIfNeeded(
    QuarkPlayStream direct, {
    required String fileName,
    required Future<QuarkPlayStream> Function() refresh,
  }) async {
    if (!_useAcceleratorProxy ||
        !QuarkAuthService.instance.proxyEnabled ||
        direct.url.toLowerCase().contains('.m3u8')) {
      return direct;
    }
    final resolvedName =
        fileName.trim().isNotEmpty ? fileName.trim() : 'video.mp4';
    final isGuest = !_auth.isLoggedIn || _auth.account?.isVip != true;
    final proxyUrl = await QuarkProxyServer.instance.registerStream(
      QuarkStreamTarget(
        url: direct.url,
        headers: direct.headers,
        fileName: resolvedName,
        isGuestProfile: isGuest,
        onRefresh: () async {
          final next = await refresh();
          return QuarkStreamTarget(
            url: next.url,
            headers: next.headers,
            fileName: resolvedName,
            isGuestProfile: isGuest,
          );
        },
      ),
    );
    return QuarkPlayStream(url: proxyUrl, headers: const {});
  }

  Future<QuarkPlayStream> resolvePlayUrlForShareToken(
    String token, {
    String? fileName,
  }) async {
    // Format: pan123Share:shareKey|sharePwd|fileId|s3KeyFlag|size|etag
    final raw = token.startsWith('pan123Share:')
        ? token.substring('pan123Share:'.length)
        : token;
    final parts = raw.split('|');
    if (parts.length < 6) {
      throw const QuarkDriveException('123 云盘剧集参数无效');
    }
    final shareKey = parts[0];
    final fileId = parts[2];
    final s3KeyFlag = Uri.decodeComponent(parts[3]);
    final size = int.tryParse(parts[4]) ?? 0;
    final etag = Uri.decodeComponent(parts[5]);

    Future<QuarkPlayStream> fetch() => _fetchShareDownloadStream(
          shareKey: shareKey,
          fileId: fileId,
          s3KeyFlag: s3KeyFlag,
          size: size,
          etag: etag,
        );

    final direct = await fetch();
    return _wrapProxyIfNeeded(
      direct,
      fileName: fileName ?? 'video.mp4',
      refresh: fetch,
    );
  }

  Future<QuarkPlayStream> resolvePlayUrlForShareUrl(
    String shareUrl, {
    String passcode = '',
  }) async {
    final videos = await listShareVideosRecursive(shareUrl, passcode: passcode);
    if (videos.isEmpty) {
      throw const QuarkDriveException('该 123 云盘分享中未找到可播放的视频文件');
    }
    final first = videos.first;
    return resolvePlayUrlForShareToken(
      first.toShareEpisodeToken(),
      fileName: first.fileName,
    );
  }
}
