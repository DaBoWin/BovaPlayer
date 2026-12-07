import 'package:shared_preferences/shared_preferences.dart';

/// 播放器配置管理
class PlayerConfig {
  static const String _keyHardwareDecode = 'hardware_decode';
  static const String _keyPreferMdk = 'prefer_mdk';
  static const String _keyLoudnessNorm = 'loudness_norm';
  static const String _keyEqEnabled = 'eq_enabled';
  static const String _keyEqPreset = 'eq_preset';
  static const String _keyAudioChannels = 'audio_channels';

  // 硬件解码 & 引擎策略
  bool hardwareDecodeEnabled = true;
  bool preferMdk = false;
  
  // 音频增强
  bool loudnessNormEnabled = false;
  bool eqEnabled = false;
  String eqPreset = 'flat';
  List<double> eqBands = List.filled(10, 0.0); // 10段均衡器
  String audioChannels = 'auto'; // auto, stereo, 5.1, 7.1
  
  PlayerConfig._();
  
  static final PlayerConfig _instance = PlayerConfig._();
  factory PlayerConfig() => _instance;
  
  /// 加载配置
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    hardwareDecodeEnabled = prefs.getBool(_keyHardwareDecode) ?? true;
    preferMdk = prefs.getBool(_keyPreferMdk) ?? false;
    loudnessNormEnabled = prefs.getBool(_keyLoudnessNorm) ?? false;
    eqEnabled = prefs.getBool(_keyEqEnabled) ?? false;
    eqPreset = prefs.getString(_keyEqPreset) ?? 'flat';
    audioChannels = prefs.getString(_keyAudioChannels) ?? 'auto';

    // 加载 EQ 频段
    for (int i = 0; i < 10; i++) {
      eqBands[i] = prefs.getDouble('eq_band_$i') ?? 0.0;
    }
  }

  /// 保存配置
  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyHardwareDecode, hardwareDecodeEnabled);
    await prefs.setBool(_keyPreferMdk, preferMdk);
    await prefs.setBool(_keyLoudnessNorm, loudnessNormEnabled);
    await prefs.setBool(_keyEqEnabled, eqEnabled);
    await prefs.setString(_keyEqPreset, eqPreset);
    await prefs.setString(_keyAudioChannels, audioChannels);

    // 保存 EQ 频段
    for (int i = 0; i < 10; i++) {
      await prefs.setDouble('eq_band_$i', eqBands[i]);
    }
  }

  /// 设置硬件解码
  Future<void> setHardwareDecode(bool enabled) async {
    hardwareDecodeEnabled = enabled;
    await save();
  }

  /// 设置是否优先使用 MDK 播放器
  Future<void> setPreferMdk(bool enabled) async {
    preferMdk = enabled;
    await save();
  }
  
  /// 设置响度归一化
  Future<void> setLoudnessNorm(bool enabled) async {
    loudnessNormEnabled = enabled;
    await save();
  }
  
  /// 设置均衡器
  Future<void> setEq(bool enabled, {String? preset, List<double>? bands}) async {
    eqEnabled = enabled;
    if (preset != null) eqPreset = preset;
    if (bands != null && bands.length == 10) {
      eqBands = List.from(bands);
    }
    await save();
  }
  
  /// 设置声道配置
  Future<void> setAudioChannels(String channels) async {
    audioChannels = channels;
    await save();
  }
  
  /// 是否开启了任意需要 FFmpeg/MPV 音频滤镜或声道控制的增强项
  bool get hasActiveAudioFilters =>
      loudnessNormEnabled ||
      _activeEqFilter.isNotEmpty ||
      audioChannels != 'auto';

  String get _activeEqFilter {
    if (!eqEnabled) return '';
    return eqPreset != 'custom'
        ? _getEqPresetFilter(eqPreset)
        : _getCustomEqFilter();
  }

  /// 构建 MDK (`audio.avfilter`) 使用的 FFmpeg libavfilter 滤镜链。
  /// 仅使用 libmdk 内置 FFmpeg 已编译支持的滤镜（loudnorm / equalizer / aformat）。
  String buildMdkAudioFilter() {
    final filters = <String>[];
    if (loudnessNormEnabled) {
      filters.add('loudnorm=I=-16:TP=-1.5:LRA=11');
    }
    final eq = _activeEqFilter;
    if (eq.isNotEmpty) {
      filters.add(eq);
    }
    final layout = _aformatChannelLayout(audioChannels);
    if (layout.isNotEmpty) {
      filters.add('aformat=channel_layouts=$layout');
    }
    return filters.join(',');
  }

  /// 构建 MPV (`af` 属性) 使用的音频滤镜链；声道配置由 `mpvAudioChannelsOption` 原生控制。
  String buildMpvAudioFilter() {
    final filters = <String>[];
    if (loudnessNormEnabled) {
      filters.add('lavfi=[loudnorm=I=-16:TP=-1.5:LRA=11]');
    }
    final eq = _activeEqFilter;
    if (eq.isNotEmpty) {
      filters.add('lavfi=[$eq]');
    }
    return filters.join(',');
  }

  /// 构建 MPV `audio-channels` 属性值。
  String get mpvAudioChannelsOption {
    switch (audioChannels) {
      case 'stereo':
        return 'stereo';
      case '5.1':
        return '5.1';
      case '7.1':
        return '7.1';
      default:
        return 'auto-safe';
    }
  }

  /// 获取 libmpv 配置参数
  Map<String, String> getMpvOptions() {
    final options = <String, String>{};
    
    // 硬件解码配置
    if (hardwareDecodeEnabled) {
      options['hwdec'] = 'auto-safe'; // 自动选择安全的硬件解码器
      options['hwdec-codecs'] = 'all'; // 所有编码格式尝试硬解
    } else {
      options['hwdec'] = 'no';
    }
    
    // 音频解码器配置 - 添加 TrueHD 支持
    options['ad'] = 'lavc:libavcodec'; // 使用 libavcodec 音频解码器
    options['audio-spdif'] = 'ac3,eac3,dts,dts-hd,truehd'; // 支持的音频格式
    options['audio-channels'] = mpvAudioChannelsOption;
    
    // 音频滤镜链
    final af = buildMpvAudioFilter();
    if (af.isNotEmpty) {
      options['af'] = af;
    }
    
    // 其他优化配置
    options['vo'] = 'gpu'; // GPU 渲染
    options['gpu-api'] = 'auto'; // 自动选择 GPU API
    options['video-sync'] = 'display-resample'; // 视频同步优化
    options['interpolation'] = 'yes'; // 帧插值
    options['tscale'] = 'oversample'; // 时间缩放算法
    
    // 解码器回退策略
    options['vd-lavc-software-fallback'] = 'yes'; // 硬解失败时回退到软解
    options['ad-lavc-downmix'] = 'yes'; // 自动降混音
    options['audio-normalize-downmix'] = 'yes'; // 降混音时归一化
    
    return options;
  }
  
  /// 获取 EQ 预设滤镜
  String _getEqPresetFilter(String preset) {
    switch (preset) {
      case 'rock':
        return 'equalizer=f=60:width_type=o:width=2:g=8,'
               'equalizer=f=170:width_type=o:width=2:g=4,'
               'equalizer=f=310:width_type=o:width=2:g=-4,'
               'equalizer=f=600:width_type=o:width=2:g=-6,'
               'equalizer=f=1000:width_type=o:width=2:g=-4,'
               'equalizer=f=3000:width_type=o:width=2:g=4,'
               'equalizer=f=6000:width_type=o:width=2:g=6,'
               'equalizer=f=12000:width_type=o:width=2:g=8,'
               'equalizer=f=14000:width_type=o:width=2:g=8,'
               'equalizer=f=16000:width_type=o:width=2:g=8';
      case 'pop':
        return 'equalizer=f=60:width_type=o:width=2:g=-2,'
               'equalizer=f=170:width_type=o:width=2:g=4,'
               'equalizer=f=310:width_type=o:width=2:g=6,'
               'equalizer=f=600:width_type=o:width=2:g=6,'
               'equalizer=f=1000:width_type=o:width=2:g=4,'
               'equalizer=f=3000:width_type=o:width=2:g=-2,'
               'equalizer=f=6000:width_type=o:width=2:g=-2,'
               'equalizer=f=12000:width_type=o:width=2:g=-2,'
               'equalizer=f=14000:width_type=o:width=2:g=-2,'
               'equalizer=f=16000:width_type=o:width=2:g=-2';
      case 'jazz':
        return 'equalizer=f=60:width_type=o:width=2:g=4,'
               'equalizer=f=170:width_type=o:width=2:g=3,'
               'equalizer=f=310:width_type=o:width=2:g=2,'
               'equalizer=f=600:width_type=o:width=2:g=2,'
               'equalizer=f=1000:width_type=o:width=2:g=-2,'
               'equalizer=f=3000:width_type=o:width=2:g=-2,'
               'equalizer=f=6000:width_type=o:width=2:g=0,'
               'equalizer=f=12000:width_type=o:width=2:g=2,'
               'equalizer=f=14000:width_type=o:width=2:g=3,'
               'equalizer=f=16000:width_type=o:width=2:g=4';
      case 'classical':
        return 'equalizer=f=60:width_type=o:width=2:g=4,'
               'equalizer=f=170:width_type=o:width=2:g=3,'
               'equalizer=f=310:width_type=o:width=2:g=2,'
               'equalizer=f=600:width_type=o:width=2:g=0,'
               'equalizer=f=1000:width_type=o:width=2:g=0,'
               'equalizer=f=3000:width_type=o:width=2:g=0,'
               'equalizer=f=6000:width_type=o:width=2:g=2,'
               'equalizer=f=12000:width_type=o:width=2:g=3,'
               'equalizer=f=14000:width_type=o:width=2:g=4,'
               'equalizer=f=16000:width_type=o:width=2:g=4';
      case 'bass':
        return 'equalizer=f=60:width_type=o:width=2:g=8,'
               'equalizer=f=170:width_type=o:width=2:g=6,'
               'equalizer=f=310:width_type=o:width=2:g=4,'
               'equalizer=f=600:width_type=o:width=2:g=2,'
               'equalizer=f=1000:width_type=o:width=2:g=0,'
               'equalizer=f=3000:width_type=o:width=2:g=0,'
               'equalizer=f=6000:width_type=o:width=2:g=0,'
               'equalizer=f=12000:width_type=o:width=2:g=0,'
               'equalizer=f=14000:width_type=o:width=2:g=0,'
               'equalizer=f=16000:width_type=o:width=2:g=0';
      case 'treble':
        return 'equalizer=f=60:width_type=o:width=2:g=0,'
               'equalizer=f=170:width_type=o:width=2:g=0,'
               'equalizer=f=310:width_type=o:width=2:g=0,'
               'equalizer=f=600:width_type=o:width=2:g=0,'
               'equalizer=f=1000:width_type=o:width=2:g=0,'
               'equalizer=f=3000:width_type=o:width=2:g=2,'
               'equalizer=f=6000:width_type=o:width=2:g=4,'
               'equalizer=f=12000:width_type=o:width=2:g=6,'
               'equalizer=f=14000:width_type=o:width=2:g=8,'
               'equalizer=f=16000:width_type=o:width=2:g=8';
      default: // flat
        return '';
    }
  }
  
  /// 获取自定义 EQ 滤镜
  String _getCustomEqFilter() {
    final frequencies = [60, 170, 310, 600, 1000, 3000, 6000, 12000, 14000, 16000];
    final filters = <String>[];
    
    for (int i = 0; i < 10; i++) {
      if (eqBands[i] != 0.0) {
        filters.add('equalizer=f=${frequencies[i]}:width_type=o:width=2:g=${eqBands[i]}');
      }
    }
    
    return filters.join(',');
  }
  
  /// 获取 MDK aformat 声道布局
  String _aformatChannelLayout(String channels) {
    switch (channels) {
      case 'stereo':
        return 'stereo';
      case '5.1':
        return '5.1';
      case '7.1':
        return '7.1';
      default:
        return '';
    }
  }
  
  /// EQ 预设列表
  static const List<Map<String, String>> eqPresets = [
    {'id': 'flat', 'name': '平坦'},
    {'id': 'rock', 'name': '摇滚'},
    {'id': 'pop', 'name': '流行'},
    {'id': 'jazz', 'name': '爵士'},
    {'id': 'classical', 'name': '古典'},
    {'id': 'bass', 'name': '重低音'},
    {'id': 'treble', 'name': '高音增强'},
    {'id': 'custom', 'name': '自定义'},
  ];
  
  /// 声道配置列表
  static const List<Map<String, String>> channelConfigs = [
    {'id': 'auto', 'name': '自动'},
    {'id': 'stereo', 'name': '立体声'},
    {'id': '5.1', 'name': '5.1 环绕声'},
    {'id': '7.1', 'name': '7.1 环绕声'},
  ];
}
