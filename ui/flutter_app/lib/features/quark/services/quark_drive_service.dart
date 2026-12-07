import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'quark_auth_service.dart';
import 'quark_proxy_server.dart';

class QuarkShareRef {
  final String pwdId;
  final String passcode;

  const QuarkShareRef({required this.pwdId, this.passcode = ''});
}

class QuarkDriveEntry {
  final String fid;
  final String fileName;
  final bool isDir;
  final int size;
  final String? shareFidToken;
  final String? pwdId;
  final String? stoken;
  final String? formatType;

  const QuarkDriveEntry({
    required this.fid,
    required this.fileName,
    required this.isDir,
    this.size = 0,
    this.shareFidToken,
    this.pwdId,
    this.stoken,
    this.formatType,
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
    if (exts.any(lower.endsWith)) return true;
    return (formatType ?? '').toLowerCase().contains('video');
  }

  String toShareEpisodeToken() =>
      'quarkShare:${pwdId ?? ''}|${stoken ?? ''}|$fid|${shareFidToken ?? ''}';
}

class QuarkPlayStream {
  final String url;
  final Map<String, String> headers;

  const QuarkPlayStream({required this.url, required this.headers});
}

class QuarkDriveException implements Exception {
  final String message;

  const QuarkDriveException(this.message);

  @override
  String toString() => message;
}

class QuarkDriveService {
  QuarkDriveService({
    QuarkAuthService? authService,
    http.Client? client,
    bool? useAcceleratorProxy,
  })  : _auth = authService ?? QuarkAuthService.instance,
        _client = client ?? http.Client(),
        _useAcceleratorProxy = useAcceleratorProxy ?? (client == null);

  final QuarkAuthService _auth;
  final http.Client _client;
  final bool _useAcceleratorProxy;

  static const _baseApi = 'https://drive-pc.quark.cn/1/clouddrive';
  static const _tempDirName = 'BovaTemp';

  static bool isQuarkShareUrl(String url) =>
      extractShareRef(url) != null || url.startsWith('quarkShare:');

  static QuarkShareRef? extractShareRef(String rawUrl) {
    final trimmed = rawUrl.trim();
    final match = RegExp(
      r'pan\.quark\.cn/s/([A-Za-z0-9]+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (match == null) return null;
    final pwdId = match.group(1)!;
    final uri = Uri.tryParse(trimmed);
    final passcode = uri?.queryParameters['pwd'] ??
        RegExp(r'(?:pwd|提取码)[=：:\s]*([A-Za-z0-9]{4})')
            .firstMatch(trimmed)
            ?.group(1) ??
        '';
    return QuarkShareRef(pwdId: pwdId, passcode: passcode);
  }

  Map<String, String> _headers({bool requireAuth = true}) {
    final cookie = _auth.cookie.trim();
    if (requireAuth && cookie.isEmpty) {
      throw const QuarkDriveException('请先在「设置 → 夸克网盘」登录夸克账号');
    }
    return {
      if (cookie.isNotEmpty) 'Cookie': cookie,
      'User-Agent': QuarkAuthService.quarkUserAgent,
      'Referer': 'https://pan.quark.cn/',
      'Origin': 'https://pan.quark.cn',
      'Accept': 'application/json, text/plain, */*',
      'Content-Type': 'application/json',
    };
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> body, {
    bool requireAuth = true,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('$_baseApi$path'),
          headers: _headers(requireAuth: requireAuth),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));
    await _auth.applySetCookieHeader(resp.headers['set-cookie']);
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    if (decoded is! Map) {
      throw const QuarkDriveException('夸克接口返回格式无效');
    }
    final map = Map<String, dynamic>.from(decoded);
    final code = (map['code'] as num?)?.toInt();
    final status = (map['status'] as num?)?.toInt();
    if ((code != null && code != 0) || (status != null && status >= 400)) {
      throw QuarkDriveException(
        map['message']?.toString() ?? '夸克接口错误 (code=$code)',
      );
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
      throw const QuarkDriveException('夸克接口返回格式无效');
    }
    final map = Map<String, dynamic>.from(decoded);
    final code = (map['code'] as num?)?.toInt();
    final status = (map['status'] as num?)?.toInt();
    if ((code != null && code != 0) || (status != null && status >= 400)) {
      throw QuarkDriveException(
        map['message']?.toString() ?? '夸克接口错误 (code=$code)',
      );
    }
    return map;
  }

  static Map<dynamic, dynamic>? _asMap(dynamic value) =>
      value is Map ? value : null;

  Future<String> getShareToken(String pwdId, {String passcode = ''}) async {
    final json = await _postJson(
      '/share/sharepage/token?pr=ucpro&fr=pc',
      {'pwd_id': pwdId, 'passcode': passcode},
      requireAuth: false,
    );
    final data = _asMap(json['data']);
    final stoken = data?['stoken']?.toString() ?? '';
    if (stoken.isEmpty) {
      throw const QuarkDriveException('获取夸克分享 stoken 失败（链接可能已失效或需提取码）');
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
      '/share/sharepage/detail?pr=ucpro&fr=pc'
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
      throw const QuarkDriveException('无效的夸克分享链接');
    }
    final stoken = await getShareToken(
      ref.pwdId,
      passcode: passcode.isNotEmpty ? passcode : ref.passcode,
    );
    final videos = <QuarkDriveEntry>[];

    Future<void> walk(String pdirFid, int depth) async {
      final entries = await listShareFiles(ref.pwdId, stoken, pdirFid: pdirFid);
      for (final entry in entries) {
        if (entry.isVideo) {
          videos.add(entry);
        } else if (entry.isDir && depth < maxDepth) {
          await walk(entry.fid, depth + 1);
        }
      }
    }

    await walk('0', 0);
    videos.sort((a, b) => _compareNatural(a.fileName, b.fileName));
    return videos;
  }

  static int _compareNatural(String a, String b) {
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

  Future<List<QuarkDriveEntry>> listMyDriveFiles({
    String pdirFid = '0',
    int page = 1,
  }) async {
    final json = await _getJson(
      '/file/sort?pr=ucpro&fr=pc&uc_param_str='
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
      '/file?pr=ucpro&fr=pc',
      {
        'pdir_fid': '0',
        'file_name': _tempDirName,
        'dir_path': '',
        'dir_init_lock': false,
      },
    );
    final fid = _asMap(created['data'])?['fid']?.toString() ?? '';
    if (fid.isEmpty) {
      throw const QuarkDriveException('创建夸克临时目录失败');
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
    String failureFallback = '夸克任务执行失败',
  }) async {
    for (var retry = 0; retry < 15; retry++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final taskResp = await _getJson(
        '/task?pr=ucpro&fr=pc&task_id=${Uri.encodeComponent(taskId)}&retry_index=$retry',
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
        '/file/recycle/list?pr=ucpro&fr=pc&uc_param_str=&_page=1&_size=100',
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
        '/file/recycle/remove?pr=ucpro&fr=pc&uc_param_str=',
        {
          'select_mode': 2,
          'record_list': recordIds,
        },
      );
      final taskId = _asMap(removeResp['data'])?['task_id']?.toString();
      if (taskId != null && taskId.isNotEmpty) {
        await _waitForTask(taskId, failureFallback: '清理回收站临时文件失败');
      }
    } catch (_) {
      // Best-effort purge: never fail playback if recycle endpoint varies.
    }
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

    final delResp = await _postJson('/file/delete?pr=ucpro&fr=pc', {
      'action_type': 2,
      'filelist': allFids,
      'exclude_fids': const [],
    });
    final taskId = _asMap(delResp['data'])?['task_id']?.toString();
    if (taskId != null && taskId.isNotEmpty) {
      try {
        await _waitForTask(taskId, failureFallback: '清理夸克临时文件失败');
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
  }) async {
    final saveResp = await _postJson('/share/sharepage/save?pr=ucpro&fr=pc', {
      'fid_list': [fid],
      'fid_token_list': [shareFidToken],
      'to_pdir_fid': tempFid,
      'pwd_id': pwdId,
      'stoken': stoken,
      'pdir_fid': '0',
      'scene': 'link',
    });

    final saveData = _asMap(saveResp['data']);
    final taskId = saveData?['task_id']?.toString();
    if (taskId == null || taskId.isEmpty) {
      final fids = saveData?['save_as_top_fids'];
      if (fids is List && fids.isNotEmpty) {
        return fids.first.toString();
      }
      throw const QuarkDriveException('转存夸克文件未返回任务 ID');
    }

    final taskData = await _waitForTask(
      taskId,
      failureFallback: '夸克转存失败（可能网盘空间不足）',
    );
    final topFids = _asMap(taskData?['save_as'])?['save_as_top_fids'];
    if (topFids is List && topFids.isNotEmpty) {
      return topFids.first.toString();
    }

    // Fallback: pick latest file from /BovaTemp
    final tempItems = await listMyDriveFiles(pdirFid: tempFid);
    if (tempItems.isNotEmpty) {
      return tempItems.last.fid;
    }
    throw const QuarkDriveException('等待夸克转存超时');
  }

  Future<String> _saveShareFileToTemp({
    required String pwdId,
    required String stoken,
    required String fid,
    required String shareFidToken,
    String? fileName,
  }) async {
    final tempFid = await _ensureTempFolderFid();
    if (fileName != null && fileName.trim().isNotEmpty) {
      try {
        final existing = await listMyDriveFiles(pdirFid: tempFid);
        for (final item in existing) {
          if (!item.isDir && item.fileName == fileName.trim()) {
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
          );
        } on QuarkDriveException catch (retryErr) {
          if (_isCapacityLimitError(retryErr)) {
            throw const QuarkDriveException(
              '夸克网盘空间不足，无法转存该视频（已自动清理 BovaTemp 临时缓存，请清理网盘/回收站空间、选择较小体积剧集，或优先切换 UC / 123 网盘线路）',
            );
          }
          rethrow;
        }
      }
      throw const QuarkDriveException(
        '夸克网盘空间不足，无法转存该视频（请清理夸克网盘/回收站空间、选择较小体积剧集，或优先切换 UC / 123 网盘线路）',
      );
    }
  }

  Future<QuarkPlayStream> resolvePlayUrlForShareToken(
    String token, {
    String? fileName,
  }) async {
    // Format: quarkShare:pwdId|stoken|fid|shareFidToken
    final raw = token.startsWith('quarkShare:')
        ? token.substring('quarkShare:'.length)
        : token;
    final parts = raw.split('|');
    if (parts.length < 4) {
      throw const QuarkDriveException('夸克剧集参数无效');
    }
    final pwdId = parts[0];
    var stoken = parts[1];
    final fid = parts[2];
    final shareFidToken = parts[3];

    if (stoken.isEmpty) {
      stoken = await getShareToken(pwdId);
    }
    final savedFid = await _saveShareFileToTemp(
      pwdId: pwdId,
      stoken: stoken,
      fid: fid,
      shareFidToken: shareFidToken,
      fileName: fileName,
    );
    return resolvePlayUrlForMyFile(savedFid, fileName: fileName);
  }

  Future<QuarkPlayStream> resolvePlayUrlForShareUrl(
    String shareUrl, {
    String passcode = '',
  }) async {
    final videos = await listShareVideosRecursive(shareUrl, passcode: passcode);
    if (videos.isEmpty) {
      throw const QuarkDriveException('该夸克分享中未找到可播放的视频文件');
    }
    final first = videos.first;
    final savedFid = await _saveShareFileToTemp(
      pwdId: first.pwdId!,
      stoken: first.stoken!,
      fid: first.fid,
      shareFidToken: first.shareFidToken ?? '',
      fileName: first.fileName,
    );
    return resolvePlayUrlForMyFile(savedFid, fileName: first.fileName);
  }

  Future<QuarkPlayStream> _fetchDirectPlayStream(String fid) async {
    try {
      final dlJson = await _postJson(
        '/file/download?pr=ucpro&fr=pc',
        {
          'fids': [fid],
        },
      );
      final list = dlJson['data'];
      if (list is List && list.isNotEmpty && list.first is Map) {
        final dlUrl = list.first['download_url']?.toString().trim() ?? '';
        if (dlUrl.isNotEmpty) {
          return QuarkPlayStream(
            url: dlUrl,
            headers: {
              'Cookie': _auth.cookie.trim(),
              'User-Agent': QuarkAuthService.quarkUserAgent,
              'Referer': 'https://pan.quark.cn/',
            },
          );
        }
      }
    } catch (_) {}

    // Fallback to v2/play transcoding/m3u8 URLs
    final playJson = await _postJson(
      '/file/v2/play?pr=ucpro&fr=pc',
      {
        'fid': fid,
        'resolutions': 'normal,low,high,super,2k,4k',
        'supports': 'fmp4,m3u8',
      },
    );
    final videoList = _asMap(playJson['data'])?['video_list'];
    if (videoList is List) {
      final headers = {
        'Cookie': _auth.cookie.trim(),
        'User-Agent': QuarkAuthService.quarkUserAgent,
        'Referer': 'https://pan.quark.cn/',
      };
      for (final item in videoList.reversed) {
        final itemMap = _asMap(item);
        final videoInfo = _asMap(itemMap?['video_info']);
        final url = videoInfo?['url']?.toString().trim() ?? '';
        if (url.isNotEmpty) {
          return QuarkPlayStream(url: url, headers: headers);
        }
      }
    }
    throw const QuarkDriveException('未能从夸克网盘获取到可播放的视频地址');
  }

  Future<QuarkPlayStream> resolvePlayUrlForMyFile(
    String fid, {
    String? fileName,
  }) async {
    final direct = await _fetchDirectPlayStream(fid);
    if (!_useAcceleratorProxy ||
        !_auth.proxyEnabled ||
        direct.url.toLowerCase().contains('.m3u8')) {
      return direct;
    }

    final resolvedName = (fileName != null && fileName.trim().isNotEmpty)
        ? fileName.trim()
        : (Uri.tryParse(direct.url)?.pathSegments.lastWhere(
              (s) => s.isNotEmpty,
              orElse: () => 'video.mp4',
            ) ??
            'video.mp4');

    // 夸克登录账号始终使用「1. 夸克/会员直连档」配置，并异步挂载额外 2 个独立 CDN 下载连接池突破单节点限速
    final proxyUrl = await QuarkProxyServer.instance.registerStream(
      QuarkStreamTarget(
        url: direct.url,
        headers: direct.headers,
        fileName: resolvedName,
        isGuestProfile: false,
        onRefresh: () async {
          final refreshed = await _fetchDirectPlayStream(fid);
          return QuarkStreamTarget(
            url: refreshed.url,
            headers: refreshed.headers,
            fileName: resolvedName,
            isGuestProfile: false,
          );
        },
      ),
    );
    unawaited(
      Future.wait(
        List.generate(2, (_) => _fetchDirectPlayStream(fid)),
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
}
