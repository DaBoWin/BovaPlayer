import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'quark_proxy_server.dart';

class QuarkAccountInfo {
  final String nickname;
  final String? avatarUrl;
  final bool isVip;
  final String vipType;
  final int totalCapacity;
  final int useCapacity;

  const QuarkAccountInfo({
    required this.nickname,
    this.avatarUrl,
    this.isVip = false,
    this.vipType = '',
    this.totalCapacity = 0,
    this.useCapacity = 0,
  });

  Map<String, dynamic> toJson() => {
        'nickname': nickname,
        if (avatarUrl != null) 'avatarUrl': avatarUrl,
        'isVip': isVip,
        'vipType': vipType,
        'totalCapacity': totalCapacity,
        'useCapacity': useCapacity,
      };

  factory QuarkAccountInfo.fromJson(Map<String, dynamic> json) =>
      QuarkAccountInfo(
        nickname: json['nickname']?.toString() ?? '夸克用户',
        avatarUrl: json['avatarUrl']?.toString(),
        isVip: json['isVip'] == true,
        vipType: json['vipType']?.toString() ?? '',
        totalCapacity: (json['totalCapacity'] as num?)?.toInt() ?? 0,
        useCapacity: (json['useCapacity'] as num?)?.toInt() ?? 0,
      );
}

enum QuarkQrPollStatus { waiting, scanned, confirmed, expired, error }

class QuarkQrPollResult {
  final QuarkQrPollStatus status;
  final String? message;

  const QuarkQrPollResult({required this.status, this.message});
}

class QuarkQrSession {
  final String token;
  final String requestId;
  final String qrUrl;

  const QuarkQrSession({
    required this.token,
    required this.requestId,
    required this.qrUrl,
  });
}

class QuarkAuthService extends ChangeNotifier {
  QuarkAuthService._();

  static final QuarkAuthService instance = QuarkAuthService._();

  static const _cookiePrefsKey = 'quark_cookie_v1';
  static const _accountPrefsKey = 'quark_account_v1';
  static const _proxyEnabledPrefsKey = 'quark_proxy_enabled_v1';
  static const _chunkKbPrefsKey = 'quark_chunk_kb_v1';
  static const _concurrencyPrefsKey = 'quark_concurrency_v1';
  static const _guestChunkKbPrefsKey = 'quark_guest_chunk_kb_v1';
  static const _guestConcurrencyPrefsKey = 'quark_guest_concurrency_v1';
  static const quarkUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) quark-cloud-drive/2.5.20 Chrome/100.0.4896.160 Electron/18.3.5.4-b478491100 Safari/537.36 Channel/pckk_other_ch';

  String _cookie = '';
  QuarkAccountInfo? _account;
  bool _loaded = false;
  bool _proxyEnabled = true;
  // 档位 1：会员直连配置（默认作用于已登录 VIP 的夸克 / UC / 123）
  int _chunkSizeKb = 1024;
  int _concurrency = 10;
  // 档位 2：免登 / 非会员极速配置（桌面默认 256KB/112线程，移动端默认 512KB/32线程防 FD 与内存过载）
  int _guestChunkSizeKb = QuarkProxyServer.defaultGuestChunkSizeKb;
  int _guestConcurrency = QuarkProxyServer.defaultGuestConcurrency;

  String get cookie => _cookie;
  QuarkAccountInfo? get account => _account;
  bool get isLoggedIn => _cookie.trim().isNotEmpty;
  bool get proxyEnabled => _proxyEnabled;
  int get chunkSizeKb => _chunkSizeKb;
  int get concurrency => _concurrency;
  int get guestChunkSizeKb => _guestChunkSizeKb;
  int get guestConcurrency => _guestConcurrency;

  Future<void> setAccelerationConfig({
    bool? proxyEnabled,
    int? chunkSizeKb,
    int? concurrency,
    int? guestChunkSizeKb,
    int? guestConcurrency,
  }) async {
    if (proxyEnabled != null) _proxyEnabled = proxyEnabled;
    if (chunkSizeKb != null) _chunkSizeKb = chunkSizeKb.clamp(128, 8192);
    if (concurrency != null) _concurrency = concurrency.clamp(1, 160);
    if (guestChunkSizeKb != null) {
      _guestChunkSizeKb = guestChunkSizeKb.clamp(128, 8192);
    }
    if (guestConcurrency != null) {
      _guestConcurrency = guestConcurrency.clamp(1, 160);
    }
    QuarkProxyServer.instance.configure(
      chunkSizeKb: _chunkSizeKb,
      concurrency: _concurrency,
      guestChunkSizeKb: _guestChunkSizeKb,
      guestConcurrency: _guestConcurrency,
    );
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_proxyEnabledPrefsKey, _proxyEnabled);
      await prefs.setInt(_chunkKbPrefsKey, _chunkSizeKb);
      await prefs.setInt(_concurrencyPrefsKey, _concurrency);
      await prefs.setInt(_guestChunkKbPrefsKey, _guestChunkSizeKb);
      await prefs.setInt(_guestConcurrencyPrefsKey, _guestConcurrency);
    } catch (_) {}
  }

  Future<void> preload() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _cookie = prefs.getString(_cookiePrefsKey) ?? '';
      _proxyEnabled = prefs.getBool(_proxyEnabledPrefsKey) ?? true;
      _chunkSizeKb = (prefs.getInt(_chunkKbPrefsKey) ?? 1024).clamp(128, 8192);
      _concurrency = (prefs.getInt(_concurrencyPrefsKey) ?? 10).clamp(1, 160);
      _guestChunkSizeKb = (prefs.getInt(_guestChunkKbPrefsKey) ??
              QuarkProxyServer.defaultGuestChunkSizeKb)
          .clamp(128, 8192);
      _guestConcurrency = (prefs.getInt(_guestConcurrencyPrefsKey) ??
              QuarkProxyServer.defaultGuestConcurrency)
          .clamp(1, 160);
      QuarkProxyServer.instance.configure(
        chunkSizeKb: _chunkSizeKb,
        concurrency: _concurrency,
        guestChunkSizeKb: _guestChunkSizeKb,
        guestConcurrency: _guestConcurrency,
      );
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
      throw const FormatException('请输入有效的夸克网盘 Cookie');
    }

    final httpClient = client ?? http.Client();
    final cookieJar = _parseCookieString(normalized);
    try {
      Map<String, String> buildHeaders() => {
            'Cookie': _formatCookieJar(cookieJar),
            'User-Agent': quarkUserAgent,
            'Referer': 'https://pan.quark.cn/',
            'Accept': 'application/json, text/plain, */*',
          };

      final memberResp = await httpClient
          .get(
            Uri.parse(
              'https://drive-pc.quark.cn/1/clouddrive/member?pr=ucpro&fr=pc&fetch_subscribe=true&_ch=home',
            ),
            headers: buildHeaders(),
          )
          .timeout(const Duration(seconds: 15));
      _mergeSetCookies(memberResp.headers['set-cookie'], cookieJar);

      final memberJson = jsonDecode(utf8.decode(memberResp.bodyBytes));
      if (memberResp.statusCode < 200 ||
          memberResp.statusCode >= 300 ||
          memberJson is! Map ||
          memberJson['code'] != 0 && memberJson['status'] != 200) {
        final msg = (memberJson is Map ? memberJson['message'] : null)
                ?.toString() ??
            'Cookie 无效或已过期';
        throw Exception(msg);
      }

      final memberData = memberJson['data'] is Map
          ? Map<String, dynamic>.from(memberJson['data'] as Map)
          : <String, dynamic>{};

      var nickname = '夸克用户';
      String? avatarUrl;
      try {
        final infoResp = await httpClient
            .get(
              Uri.parse('https://pan.quark.cn/account/info?fr=pc&platform=pc'),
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
        totalCapacity:
            (memberData['total_capacity'] as num?)?.toInt() ?? 0,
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
      if (client == null) {
        httpClient.close();
      }
    }
  }

  Future<QuarkQrSession> startQrLogin({http.Client? client}) async {
    final httpClient = client ?? http.Client();
    final requestId = _randomId();
    try {
      final resp = await httpClient
          .get(
            Uri.parse(
              'https://uop.quark.cn/cas/ajax/getTokenForQrcodeLogin'
              '?client_id=532&v=1.2&request_id=$requestId',
            ),
            headers: {'User-Agent': quarkUserAgent},
          )
          .timeout(const Duration(seconds: 12));

      final json = jsonDecode(utf8.decode(resp.bodyBytes));
      final rootMap = json is Map ? json : null;
      final dataMap = rootMap?['data'] is Map ? rootMap!['data'] as Map : null;
      final membersMap =
          dataMap?['members'] is Map ? dataMap!['members'] as Map : null;
      final token = membersMap?['token']?.toString();
      if (token == null || token.isEmpty) {
        throw Exception('获取夸克登录二维码失败');
      }
      final qrUrl =
          'https://su.quark.cn/4_eMHBJ?token=$token&client_id=532&ssb=weblogin'
          '&uc_param_str=&uc_biz_str=S%3Acustom%7COPT%3ASAREA%400'
          '%7COPT%3AIMMERSIVE%401%7COPT%3ABACK_BTN_STYLE%400';
      return QuarkQrSession(
        token: token,
        requestId: requestId,
        qrUrl: qrUrl,
      );
    } finally {
      if (client == null) {
        httpClient.close();
      }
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
              'https://uop.quark.cn/cas/ajax/getServiceTicketByQrcodeToken'
              '?client_id=532&v=1.2&token=${Uri.encodeComponent(session.token)}'
              '&request_id=${session.requestId}',
            ),
            headers: {'User-Agent': quarkUserAgent},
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
            message: '未获取到登录凭证',
          );
        }

        final cookieJar = <String, String>{};
        _mergeSetCookies(resp.headers['set-cookie'], cookieJar);

        final infoResp = await httpClient
            .get(
              Uri.parse(
                'https://pan.quark.cn/account/info?st=${Uri.encodeComponent(serviceTicket)}&lw=scan',
              ),
              headers: {
                'User-Agent': quarkUserAgent,
                if (cookieJar.isNotEmpty) 'Cookie': _formatCookieJar(cookieJar),
              },
            )
            .timeout(const Duration(seconds: 12));
        _mergeSetCookies(infoResp.headers['set-cookie'], cookieJar);

        // Also hit config/member to ensure __puus / drive cookies are captured
        final driveResp = await httpClient
            .get(
              Uri.parse(
                'https://drive-pc.quark.cn/1/clouddrive/config?pr=ucpro&fr=pc&uc_param_str=',
              ),
              headers: {
                'User-Agent': quarkUserAgent,
                'Cookie': _formatCookieJar(cookieJar),
              },
            )
            .timeout(const Duration(seconds: 10));
        _mergeSetCookies(driveResp.headers['set-cookie'], cookieJar);

        final cookieStr = _formatCookieJar(cookieJar);
        if (cookieStr.isEmpty) {
          return const QuarkQrPollResult(
            status: QuarkQrPollStatus.error,
            message: '扫码确认成功但未能获取 Cookie，请改用 Cookie 登录',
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
      if (client == null) {
        httpClient.close();
      }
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
        if (name.isNotEmpty) {
          jar[name] = value;
        }
      }
    }
    return jar;
  }

  static String _normalizeCookie(String raw) {
    return raw
        .replaceAll(RegExp(r'[\r\n]+'), '; ')
        .split(';')
        .map((s) => s.trim())
        .where((s) => s.contains('='))
        .join('; ');
  }

  static void _mergeSetCookies(String? header, Map<String, String> jar) {
    if (header == null || header.isEmpty) return;
    // Split on comma only before cookieName=value pairs (avoid Expires=Thu, 01-Jan-...)
    final parts = header.split(RegExp(r',(?=\s*[^;=,\s]+=)'));
    for (final part in parts) {
      final firstSemi = part.split(';').first.trim();
      final eq = firstSemi.indexOf('=');
      if (eq > 0) {
        final name = firstSemi.substring(0, eq).trim();
        final value = firstSemi.substring(eq + 1).trim();
        if (name.isNotEmpty) {
          jar[name] = value;
        }
      }
    }
  }

  static String _formatCookieJar(Map<String, String> jar) =>
      jar.entries.map((e) => '${e.key}=${e.value}').join('; ');

  static String _randomId() {
    final rng = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(16, (_) => chars[rng.nextInt(chars.length)]).join();
  }
}
