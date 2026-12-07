//! 媒体库与播放路由的 C ABI。
//!
//! 所有返回值均为 JSON 字符串（由调用方通过 `bova_string_free` 释放），
//! Dart 侧用 `jsonDecode` 解析即可，避免手写复杂结构体布局。

use bova_library::capability::{
    decide_route, AudioCodec, Container, MediaProfile, PlaybackRoute, VideoCodec,
};
use bova_library::name_parser::parse_filename;
use bova_library::source::{Protocol, SourceUri};
use std::ffi::{c_char, CStr, CString};

fn to_c_string(s: String) -> *mut c_char {
    // into_raw transfers ownership; bova_string_free returns it. Keeping a
    // second unbounded address registry neither owns the strings nor prevents
    // leaks and used to grow forever even when the caller freed every result.
    CString::new(s)
        .map(CString::into_raw)
        .unwrap_or(std::ptr::null_mut())
}

/// 释放由本模块分配的字符串（兼容旧签名）
///
/// 说明: 主 crate 已有 `bova_string_free`，此处不重复导出，
/// 调用方继续使用主 crate 的实现即可。

unsafe fn c_str_to_owned(p: *const c_char) -> Option<String> {
    if p.is_null() {
        return None;
    }
    CStr::from_ptr(p).to_str().ok().map(|s| s.to_string())
}

/// 路由判定。
///
/// 入参: `url`（UTF-8）、可选 `protocol`（"local"/"smb"/"webdav"/"ftp"/"http"）
/// 出参 JSON: `{"engine":"AVPlayer","route":"native","reason":"..."}`
#[no_mangle]
pub unsafe extern "C" fn bova_route_for_url(
    url: *const c_char,
    protocol: *const c_char,
) -> *mut c_char {
    let Some(url_s) = c_str_to_owned(url) else {
        return std::ptr::null_mut();
    };
    let proto = c_str_to_owned(protocol)
        .and_then(|p| Protocol::parse(&p))
        .unwrap_or(Protocol::Local);

    let profile = MediaProfile::from_url(&url_s);
    let decision = decide_route(&profile, proto);

    let route = match decision.route {
        PlaybackRoute::Native => "native",
        PlaybackRoute::Fallback => "fallback",
    };

    let json = serde_json::json!({
        "engine": decision.route.engine_name(),
        "route": route,
        "reason": decision.reason,
        "container": format!("{:?}", profile.container),
    });

    to_c_string(json.to_string())
}

/// Capability profile passed by Flutter or another C ABI client. Metadata is
/// optional: unknown information is never fabricated as an ffprobe result.
#[derive(serde::Deserialize)]
struct RoutingProfile {
    url: String,
    protocol: Option<String>,
    container: Option<String>,
    video_codec: Option<String>,
    audio_codec: Option<String>,
    width: Option<u32>,
    height: Option<u32>,
    #[serde(default)]
    has_ass_subtitle: bool,
    #[serde(default)]
    has_embedded_subtitles: bool,
    #[serde(default)]
    requires_subtitle_rendering: bool,
}

/// Route a real media profile, not just a filename. The caller must free the
/// returned JSON with bova_string_free. Invalid JSON produces an error object.
#[no_mangle]
pub unsafe extern "C" fn bova_route_for_profile(profile_json: *const c_char) -> *mut c_char {
    let Some(raw) = c_str_to_owned(profile_json) else {
        return std::ptr::null_mut();
    };
    let request: RoutingProfile = match serde_json::from_str(&raw) {
        Ok(value) => value,
        Err(_) => {
            return to_c_string(serde_json::json!({"error":"invalid routing profile"}).to_string())
        }
    };
    let mut profile = MediaProfile::from_url(&request.url);
    if let Some(container) = request.container {
        let normalized = container.to_ascii_lowercase();
        let extension = match normalized.as_str() {
            "hls" => "m3u8",
            "matroska" => "mkv",
            "mpegts" => "ts",
            "threegp" => "3gp",
            name => name,
        };
        let known = Container::from_url(&format!("media.{extension}"));
        if known != Container::Unknown {
            profile.container = known;
        }
    }
    profile.video = request
        .video_codec
        .as_deref()
        .map(VideoCodec::from_codec_name)
        .unwrap_or(VideoCodec::Unknown);
    profile.audio = request
        .audio_codec
        .as_deref()
        .filter(|name| !name.is_empty() && !name.eq_ignore_ascii_case("none"))
        .map(AudioCodec::from_codec_name);
    profile.width = request.width.filter(|value| *value > 0);
    profile.height = request.height.filter(|value| *value > 0);
    profile.has_ass_subtitle = request.has_ass_subtitle;

    let protocol = match request.protocol.as_deref() {
        Some(name) => Protocol::parse(name),
        None => SourceUri::parse(&request.url)
            .ok()
            .map(|source| source.protocol),
    };
    let decision = if request.requires_subtitle_rendering || request.has_embedded_subtitles {
        bova_library::capability::RouteDecision {
            route: PlaybackRoute::Fallback,
            reason: "当前原生纹理不渲染字幕；使用 MDK 保留字幕能力".into(),
        }
    } else if let Some(protocol) = protocol {
        decide_route(&profile, protocol)
    } else {
        bova_library::capability::RouteDecision {
            route: PlaybackRoute::Fallback,
            reason: "数据源协议不支持直接 AVPlayer 播放".into(),
        }
    };
    to_c_string(
        serde_json::json!({
            "route": if decision.route == PlaybackRoute::Native {"native"} else {"fallback"},
            "engine": decision.route.engine_name(),
            "reason": decision.reason,
            "container": format!("{:?}", profile.container),
            "metadata_complete": profile.video != VideoCodec::Unknown && profile.audio.is_some(),
        })
        .to_string(),
    )
}

/// 文件名解析。
///
/// 出参 JSON: `{"title":"...","year":2010,"season":1,"episode":5}`
#[no_mangle]
pub unsafe extern "C" fn bova_parse_filename(filename: *const c_char) -> *mut c_char {
    let Some(name) = c_str_to_owned(filename) else {
        return std::ptr::null_mut();
    };
    let parsed = parse_filename(&name);
    let json = serde_json::json!({
        "title": parsed.title,
        "year": parsed.year,
        "season": parsed.season,
        "episode": parsed.episode,
    });
    to_c_string(json.to_string())
}

/// 动态预缓冲时长建议（对应 preferredForwardBufferDuration）。
///
/// 入参: 实测带宽 bps、视频码率 bps、是否本地文件(1/0)
/// 出参: 秒数（浮点字符串，如 "4.0"）
#[no_mangle]
pub extern "C" fn bova_preferred_buffer_seconds(
    bandwidth_bps: u64,
    video_bitrate_bps: u64,
    is_local: i32,
) -> *mut c_char {
    let policy = bova_library::metrics::BufferPolicy::default();
    let secs =
        policy.preferred_duration_with_bitrate(bandwidth_bps, video_bitrate_bps, is_local != 0);
    to_c_string(format!("{:.2}", secs))
}

/// 性能预算查询：给定是否为 4K HEVC，返回 JSON 阈值。
///
/// 出参 JSON: `{"min_fps":23.0,"max_drop_rate":0.01,"max_cpu_percent":20.0,"max_gpu_percent":60.0}`
#[no_mangle]
pub extern "C" fn bova_performance_budget(is_4k_hevc: i32) -> *mut c_char {
    let b = if is_4k_hevc != 0 {
        bova_library::metrics::PerformanceBudget::for_4k_hevc()
    } else {
        bova_library::metrics::PerformanceBudget::for_1080p()
    };
    let json = serde_json::json!({
        "min_fps": b.min_fps,
        "max_drop_rate": b.max_drop_rate,
        "max_cpu_percent": b.max_cpu_percent,
        "max_gpu_percent": b.max_gpu_percent,
    });
    to_c_string(json.to_string())
}

/// 来源身份与条目 URI。
///
/// 入参 JSON: `{"root":"smb://nas/Media/Movies/","entry":"S01E02.mkv"}`
/// `entry` 可省略，此时只返回来源本身的身份。
/// 出参 JSON: `{"protocol","host","port","root_path","identity","entry_path",
/// "item_uri","playback_url"}`；非法输入返回 `{"error":...}`。
///
/// 这是「来源」进入索引的唯一通道：`item_uri` 是 `MediaId` 的输入，
/// 因此不同协议/主机上的同名文件不会被合并成同一条目。
#[no_mangle]
pub unsafe extern "C" fn bova_source_identity(request_json: *const c_char) -> *mut c_char {
    #[derive(serde::Deserialize)]
    struct Request {
        root: String,
        #[serde(default)]
        entry: Option<String>,
    }

    let Some(raw) = c_str_to_owned(request_json) else {
        return to_c_string(serde_json::json!({"error": "missing request"}).to_string());
    };
    let request: Request = match serde_json::from_str(&raw) {
        Ok(value) => value,
        Err(error) => {
            return to_c_string(serde_json::json!({"error": format!("{error}")}).to_string())
        }
    };
    let uri = match SourceUri::from_root(&request.root) {
        Ok(uri) => uri,
        Err(error) => {
            return to_c_string(serde_json::json!({"error": format!("{error}")}).to_string())
        }
    };

    let entry = request.entry.unwrap_or_default();
    let entry_path = uri.entry_path(&entry);
    let json = serde_json::json!({
        "protocol": uri.protocol.scheme(),
        "host": uri.host,
        "port": uri.port,
        "root_path": uri.path,
        "identity": uri.identity(),
        "entry_path": entry_path,
        "item_uri": uri.item_uri(&entry),
        "playback_url": uri.playback_url_for(&entry),
    });
    to_c_string(json.to_string())
}

/// 把一个媒体源的文件列表合并进索引，返回可直接渲染的条目。
///
/// 入参 JSON:
/// ```json
/// {
///   "source": {"kind":"local|smb|webdav|ftp|http","id":"...","root":"..."},
///   "entries": [{"path":"Show/S01E01.mkv","size":123,"modified":1700000000}],
///   "existing": [{"id":"m...","source_id":"...","scrape":"matched","metadata":{...}}]
/// }
/// ```
/// `existing` 用来保留已刮削的元数据与进度：同一个 `MediaId` 再次出现时
/// 不会退回 `pending`，文件被替换（大小/时间变化）时才生成新 id。
///
/// 出参 JSON: `{"source":{...},"items":[...],"summary":{"scanned","added",
/// "skipped","total"}}`。字幕、目录等非视频条目会被跳过而不是入库。
#[no_mangle]
pub unsafe extern "C" fn bova_library_scan(request_json: *const c_char) -> *mut c_char {
    use bova_library::lib_index::{LibraryScanRequest, LibraryScanner};
    use bova_library::source::Protocol;

    let Some(raw) = c_str_to_owned(request_json) else {
        return to_c_string(serde_json::json!({"error": "missing request"}).to_string());
    };
    let request: LibraryScanRequest = match serde_json::from_str(&raw) {
        Ok(value) => value,
        Err(error) => {
            return to_c_string(serde_json::json!({"error": format!("{error}")}).to_string())
        }
    };
    let uri = match SourceUri::from_root(&request.source.root) {
        Ok(uri) => uri,
        Err(error) => {
            return to_c_string(serde_json::json!({"error": format!("{error}")}).to_string())
        }
    };
    let declared = Protocol::parse(&request.source.kind);
    if let Some(declared) = declared {
        if declared != uri.protocol {
            return to_c_string(
                serde_json::json!({
                    "error": format!(
                        "source kind {} does not match root protocol {}",
                        request.source.kind,
                        uri.protocol.scheme()
                    )
                })
                .to_string(),
            );
        }
    } else {
        return to_c_string(
            serde_json::json!({"error": format!("unsupported source kind {}", request.source.kind)})
                .to_string(),
        );
    }

    let result = LibraryScanner::new(&uri).scan(&request);
    to_c_string(serde_json::to_string(&result).unwrap_or_else(|error| {
        serde_json::json!({"error": format!("{error}")}).to_string()
    }))
}

/// 评估一组采样数据并返回报告。
///
/// 入参 JSON 数组: `[{"frames":60,"dropped":0,"cpu_percent":10.0,"gpu_percent":-1.0}, ...]`
/// 入参 `is_4k_hevc`: 使用哪套预算
/// 出参 JSON: 完整报告，含每项判定与摘要
#[no_mangle]
pub unsafe extern "C" fn bova_evaluate_metrics(
    samples_json: *const c_char,
    is_4k_hevc: i32,
) -> *mut c_char {
    let Some(raw) = c_str_to_owned(samples_json) else {
        return std::ptr::null_mut();
    };

    fn one_second() -> u64 {
        1000
    }
    fn unknown_count() -> i64 {
        -1
    }
    fn unknown_load() -> f32 {
        -1.0
    }
    #[derive(serde::Deserialize)]
    struct RawSample {
        frames: u32,
        #[serde(default = "unknown_count")]
        dropped: i64,
        #[serde(default = "unknown_load", alias = "cpuPercent")]
        cpu_percent: f32,
        #[serde(default = "unknown_load", alias = "gpuPercent")]
        gpu_percent: f32,
        // Legacy clients omitted the interval and documented one-second windows.
        #[serde(default = "one_second", alias = "elapsedMs")]
        elapsed_ms: u64,
    }

    let raws: Vec<RawSample> = match serde_json::from_str(&raw) {
        Ok(v) => v,
        Err(e) => {
            return to_c_string(
                serde_json::json!({ "error": format!("解析采样失败: {e}") }).to_string(),
            )
        }
    };

    let budget = if is_4k_hevc != 0 {
        bova_library::metrics::PerformanceBudget::for_4k_hevc()
    } else {
        bova_library::metrics::PerformanceBudget::for_1080p()
    };
    let mut collector = bova_library::metrics::MetricsCollector::new(budget, raws.len().max(1));

    for r in raws {
        collector.push(bova_library::metrics::FrameSample {
            elapsed_ms: r.elapsed_ms,
            frames: r.frames,
            dropped: r.dropped,
            cpu_percent: r.cpu_percent,
            gpu_percent: r.gpu_percent,
        });
    }

    let report = collector.report();

    let verdict_str = |v: &bova_library::metrics::MetricVerdict| match v {
        bova_library::metrics::MetricVerdict::Pass => "pass".to_string(),
        bova_library::metrics::MetricVerdict::Insufficient => "insufficient".to_string(),
        bova_library::metrics::MetricVerdict::Violated(m) => format!("violated: {m}"),
    };

    let json = serde_json::json!({
        "sample_count": report.sample_count,
        "avg_fps": report.avg_fps,
        "min_fps": report.min_fps,
        "avg_drop_rate": report.avg_drop_rate,
        "avg_cpu": report.avg_cpu,
        "peak_cpu": report.peak_cpu,
        "avg_gpu": report.avg_gpu,
        "peak_gpu": report.peak_gpu,
        "all_pass": report.is_all_pass(),
        "summary": report.summary(),
        "fps_verdict": verdict_str(&report.fps_verdict),
        "drop_verdict": verdict_str(&report.drop_verdict),
        "cpu_verdict": verdict_str(&report.cpu_verdict),
        "gpu_verdict": verdict_str(&report.gpu_verdict),
    });

    to_c_string(json.to_string())
}

/// 自动探测编码（BOM / UTF-8 / GB18030 / Big5 / Shift_JIS）并解码外挂字幕字节流。
/// 返回 UTF-8 C 字符串，调用方使用 `bova_string_free` 释放。
#[no_mangle]
pub unsafe extern "C" fn bova_decode_subtitle_bytes(
    bytes_ptr: *const u8,
    bytes_len: usize,
) -> *mut c_char {
    if bytes_ptr.is_null() || bytes_len == 0 {
        return to_c_string(String::new());
    }
    let slice = std::slice::from_raw_parts(bytes_ptr, bytes_len);
    let decoded = bova_playback::text_decoding::decode_subtitle_text(slice);
    // 清理可能的内嵌 NUL 字节，避免 CString::new 失败
    let sanitized = if decoded.text.contains('\0') {
        decoded.text.replace('\0', "")
    } else {
        decoded.text
    };
    to_c_string(sanitized)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn route_profile(value: serde_json::Value) -> serde_json::Value {
        let input = CString::new(value.to_string()).unwrap();
        let output = unsafe { bova_route_for_profile(input.as_ptr()) };
        assert!(!output.is_null());
        // Reclaim exactly the allocation returned by the ABI.
        let owned = unsafe { CString::from_raw(output) };
        serde_json::from_slice(owned.as_bytes()).unwrap()
    }

    #[test]
    fn profile_route_uses_codec_metadata() {
        let native = route_profile(serde_json::json!({
            "url":"file:///tmp/电影.mp4", "video_codec":"h264", "audio_codec":"aac"
        }));
        assert_eq!(native["route"], "native");
        assert_eq!(native["metadata_complete"], true);
        for codec in ["av1", "vp9", "mpeg2video"] {
            let fallback = route_profile(serde_json::json!({
                "url":"https://a/movie.mp4", "video_codec":codec, "audio_codec":"aac"
            }));
            assert_eq!(fallback["route"], "fallback");
        }
    }

    #[test]
    fn profile_routes_subtitles_and_incompatible_audio_to_mdk() {
        for field in [
            "has_ass_subtitle",
            "has_embedded_subtitles",
            "requires_subtitle_rendering",
        ] {
            let mut input = serde_json::json!({"url":"https://a/movie.mp4"});
            input[field] = serde_json::Value::Bool(true);
            assert_eq!(route_profile(input)["route"], "fallback");
        }
        assert_eq!(
            route_profile(serde_json::json!({
                "url":"https://a/movie.mp4", "audio_codec":"dts"
            }))["route"],
            "fallback"
        );
    }

    #[test]
    fn profile_honors_container_and_protocol() {
        assert_eq!(
            route_profile(serde_json::json!({
                "url":"https://a/Videos/123/stream", "container":"mp4"
            }))["route"],
            "native"
        );
        assert_eq!(
            route_profile(serde_json::json!({
                "url":"smb://nas/share/movie.mp4"
            }))["route"],
            "fallback"
        );
        assert_eq!(
            route_profile(serde_json::json!({
                "url":"rtsp://camera/movie.mp4"
            }))["route"],
            "fallback"
        );
    }

    #[test]
    fn profile_rejects_invalid_inputs_without_unwinding() {
        let invalid = CString::new("not-json").unwrap();
        let output = unsafe { bova_route_for_profile(invalid.as_ptr()) };
        let owned = unsafe { CString::from_raw(output) };
        assert!(owned.to_str().unwrap().contains("invalid routing profile"));
        assert!(unsafe { bova_route_for_profile(std::ptr::null()) }.is_null());
    }

    #[test]
    fn route_mp4_is_native() {
        let url = CString::new("https://a/b.mp4").unwrap();
        let proto = CString::new("http").unwrap();
        let out = unsafe { bova_route_for_url(url.as_ptr(), proto.as_ptr()) };
        assert!(!out.is_null());
        let s = unsafe { CStr::from_ptr(out) }.to_str().unwrap().to_string();
        assert!(s.contains("\"native\""), "实际输出: {s}");
        assert!(s.contains("AVPlayer"));
    }

    #[test]
    fn route_mkv_is_fallback() {
        let url = CString::new("smb://nas/a.mkv").unwrap();
        let proto = CString::new("smb").unwrap();
        let out = unsafe { bova_route_for_url(url.as_ptr(), proto.as_ptr()) };
        let s = unsafe { CStr::from_ptr(out) }.to_str().unwrap().to_string();
        assert!(s.contains("\"fallback\""), "实际输出: {s}");
    }

    #[test]
    fn parse_filename_returns_json() {
        let name = CString::new("Show.S02E08.1080p.mkv").unwrap();
        let out = unsafe { bova_parse_filename(name.as_ptr()) };
        let s = unsafe { CStr::from_ptr(out) }.to_str().unwrap().to_string();
        assert!(s.contains("\"season\":2"), "实际输出: {s}");
        assert!(s.contains("\"episode\":8"));
    }

    #[test]
    fn buffer_seconds_for_low_bandwidth() {
        let out = bova_preferred_buffer_seconds(2_000_000, 1_500_000, 0);
        let s = unsafe { CStr::from_ptr(out) }.to_str().unwrap().to_string();
        let v: f64 = s.parse().unwrap();
        assert!(v >= 10.0, "弱网应加大缓冲，实际 {v}");
    }

    #[test]
    fn buffer_seconds_local_is_zero() {
        let out = bova_preferred_buffer_seconds(0, 0, 1);
        let s = unsafe { CStr::from_ptr(out) }.to_str().unwrap().to_string();
        assert_eq!(s, "0.00");
    }

    #[test]
    fn evaluate_healthy_samples() {
        let samples = r#"[{"frames":60,"dropped":0,"cpu_percent":10.0,"gpu_percent":-1.0},
                          {"frames":60,"dropped":0,"cpu_percent":10.0,"gpu_percent":-1.0},
                          {"frames":60,"dropped":0,"cpu_percent":10.0,"gpu_percent":-1.0},
                          {"frames":60,"dropped":0,"cpu_percent":10.0,"gpu_percent":-1.0}]"#;
        let c = CString::new(samples).unwrap();
        let out = unsafe { bova_evaluate_metrics(c.as_ptr(), 0) };
        let s = unsafe { CStr::from_ptr(out) }.to_str().unwrap().to_string();
        assert!(s.contains("\"all_pass\":false"), "实际输出: {s}");
        assert!(s.contains("\"gpu_verdict\":\"insufficient\""));
    }

    #[test]
    fn evaluate_bad_samples_reports_violation() {
        let samples = r#"[{"frames":10,"dropped":5,"cpu_percent":90.0,"gpu_percent":-1.0},
                          {"frames":10,"dropped":5,"cpu_percent":90.0,"gpu_percent":-1.0},
                          {"frames":10,"dropped":5,"cpu_percent":90.0,"gpu_percent":-1.0},
                          {"frames":10,"dropped":5,"cpu_percent":90.0,"gpu_percent":-1.0},
                          {"frames":10,"dropped":5,"cpu_percent":90.0,"gpu_percent":-1.0}]"#;
        let c = CString::new(samples).unwrap();
        let out = unsafe { bova_evaluate_metrics(c.as_ptr(), 0) };
        let s = unsafe { CStr::from_ptr(out) }.to_str().unwrap().to_string();
        assert!(s.contains("\"all_pass\":false"));
        assert!(s.contains("violated"));
    }

    #[test]
    fn evaluate_invalid_json_returns_error() {
        let c = CString::new("not json").unwrap();
        let out = unsafe { bova_evaluate_metrics(c.as_ptr(), 0) };
        let s = unsafe { CStr::from_ptr(out) }.to_str().unwrap().to_string();
        assert!(s.contains("error"));
    }

    #[test]
    fn budget_4k_values() {
        let out = bova_performance_budget(1);
        let s = unsafe { CStr::from_ptr(out) }.to_str().unwrap().to_string();
        assert!(s.contains("\"max_cpu_percent\":20.0"), "实际: {s}");
    }

    fn read_json(ptr: *mut c_char) -> serde_json::Value {
        assert!(!ptr.is_null(), "C ABI 不应返回空指针");
        // Reclaim exactly the allocation returned by the ABI, like a real client.
        let owned = unsafe { CString::from_raw(ptr) };
        let s = owned.into_string().unwrap_or_else(|e| {
            panic!("返回的 JSON 不是合法 UTF-8: {e}");
        });
        serde_json::from_str(&s).unwrap_or_else(|e| panic!("不是合法 JSON ({e}): {s}"))
    }

    #[test]
    fn source_identity_includes_protocol_host_and_unicode_path() {
        let req = serde_json::json!({
            "root": "smb://nas-a.local/share/电影/",
            "entry": "预告.mkv"
        });
        let c = CString::new(req.to_string()).unwrap();
        let v = read_json(unsafe { bova_source_identity(c.as_ptr()) });
        assert_eq!(v["protocol"], "smb");
        assert_eq!(v["host"], "nas-a.local");
        assert_eq!(v["root_path"], "/share/电影");
        assert_eq!(v["identity"], "smb://nas-a.local/share/电影");
        assert_eq!(v["entry_path"], "/share/电影/预告.mkv");
        assert_eq!(v["item_uri"], "smb://nas-a.local/share/电影/预告.mkv");
        assert_eq!(
            v["playback_url"],
            "smb://nas-a.local/share/电影/预告.mkv"
        );

        let other = CString::new(
            serde_json::json!({"root":"smb://nas-b.local/share/电影","entry":"预告.mkv"}).to_string(),
        )
        .unwrap();
        let w = read_json(unsafe { bova_source_identity(other.as_ptr()) });
        assert_ne!(
            w["item_uri"], v["item_uri"],
            "不同 NAS 的同名文件不能共享身份"
        );
    }

    #[test]
    fn source_identity_rejects_unsupported_scheme() {
        let c = CString::new(serde_json::json!({"root":"gopher://example/x"}).to_string()).unwrap();
        let v = read_json(unsafe { bova_source_identity(c.as_ptr()) });
        assert!(v.get("error").is_some(), "实际: {v}");
    }

    #[test]
    fn library_scan_adds_skips_and_replaces_entries() {
        let req = serde_json::json!({
            "source": {"kind": "local", "id": "local-1", "root": "/tmp/fixtures"},
            "entries": [
                {"path": "Movies/Inception.2010.1080p.BluRay.x264-GROUP.mkv", "size": 100, "modified": 1000},
                {"path": "Movies/x264-sample.mp4", "size": 200, "modified": 2000},
                {"path": "Show/S01E05.mkv", "size": 300, "modified": 3000},
                {"path": "Show/S01E05.srt", "size": 20, "modified": 3000},
                {"path": "Show", "size": 0, "modified": 0}
            ]
        })
        .to_string();
        let c = CString::new(req.clone()).unwrap();
        let v = read_json(unsafe { bova_library_scan(c.as_ptr()) });
        assert_eq!(v["summary"]["scanned"], 5);
        assert_eq!(v["summary"]["added"], 3, "字幕和目录不能入库: {v}");
        assert_eq!(v["items"].as_array().unwrap().len(), 3);
        let items = v["items"].as_array().unwrap();
        assert!(items
            .iter()
            .all(|i| i["source_id"] == "local-1" && i["source_kind"] == "local"));
        let inception = items
            .iter()
            .find(|i| i["relative_path"] == "Movies/Inception.2010.1080p.BluRay.x264-GROUP.mkv")
            .unwrap();
        assert_eq!(inception["title"], "Inception");
        assert_eq!(inception["year"], 2010);
        assert_eq!(inception["kind"], "Movie");
        assert_eq!(inception["playback_url"], "file:///tmp/fixtures/Movies/Inception.2010.1080p.BluRay.x264-GROUP.mkv");
        let episode = items
            .iter()
            .find(|i| i["relative_path"] == "Show/S01E05.mkv")
            .unwrap();
        assert_eq!(episode["season"], 1);
        assert_eq!(episode["episode"], 5);
        assert_eq!(episode["kind"], "Episode");

        // 再次扫描：现有条目 id 未变 → 跳过并保留刮削结果
        let inception_id = inception["id"].clone();
        let trailer_id = items
            .iter()
            .find(|i| i["relative_path"] == "Movies/x264-sample.mp4")
            .map(|i| i["id"].clone())
            .expect("样例条目应已入库");
        let mut again = serde_json::from_str::<serde_json::Value>(&req).unwrap();
        again["existing"] = serde_json::json!([
            {
                "id": episode["id"],
                "source_id": "local-1",
                "scrape": "matched",
                "metadata": {"tmdbId": 42, "displayTitle": "Show", "posterUrl": "p.jpg"}
            },
            {"id": inception_id, "source_id": "local-1"},
            {"id": trailer_id, "source_id": "local-1"}
        ]);
        let c2 = CString::new(again.to_string()).unwrap();
        let v2 = read_json(unsafe { bova_library_scan(c2.as_ptr()) });
        assert_eq!(v2["summary"]["added"], 0, "{v2}");
        assert_eq!(v2["summary"]["skipped"], 3, "{v2}");
        assert_eq!(v2["summary"]["total"], 3);
        let kept = v2["items"]
            .as_array()
            .unwrap()
            .iter()
            .find(|i| i["relative_path"] == "Show/S01E05.mkv")
            .unwrap();
        eprintln!("KEPT={kept}");
        assert_eq!(kept["scrape"], "Matched");
        assert_eq!(kept["metadata"]["tmdb_id"], 42);

        // 文件被替换（大小变化）→ 新 id，旧条目不再复用
        let mut replaced = serde_json::from_str::<serde_json::Value>(&req).unwrap();
        replaced["entries"][2]["size"] = serde_json::json!(999);
        replaced["existing"] = again["existing"].clone();
        let c3 = CString::new(replaced.to_string()).unwrap();
        let v3 = read_json(unsafe { bova_library_scan(c3.as_ptr()) });
        assert_eq!(v3["summary"]["added"], 1, "只有被替换的文件是新条目: {v3}");
        assert_eq!(v3["summary"]["skipped"], 2, "其余未变化的条目仍应复用: {v3}");
        let fresh = v3["items"]
            .as_array()
            .unwrap()
            .iter()
            .find(|i| i["relative_path"] == "Show/S01E05.mkv")
            .unwrap();
        assert_ne!(fresh["id"], episode["id"]);
        assert_eq!(fresh["scrape"], "Pending");
    }

    #[test]
    fn library_scan_rejects_malformed_input() {
        let c = CString::new("not json").unwrap();
        let v = read_json(unsafe { bova_library_scan(c.as_ptr()) });
        assert!(v.get("error").is_some());

        let bad = CString::new(serde_json::json!({"entries": []}).to_string()).unwrap();
        let v2 = read_json(unsafe { bova_library_scan(bad.as_ptr()) });
        assert!(v2.get("error").is_some(), "缺 source 必须报错而非静默: {v2}");
    }
}
