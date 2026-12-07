//! 播放引擎能力探测与路由决策。
//!
//! 双引擎架构的核心: 判断一个媒体能否交给 AVPlayer 原生播放。
//! - Compatible → AVPlayer with FlutterTexture output; decoding/performance
//!   characteristics must be verified on the actual hardware and media.
//! - Incompatible or failed native playback → MDK (FFmpeg fallback).
//!
//! AVPlayer 的限制来自 AVFoundation 本身，不是配置问题:
//! - 容器: 仅 MP4 / MOV / M4V / HLS
//! - 视频编码: H.264 / HEVC（HEVC 需 macOS 10.13+）
//! - 音频编码: AAC / AC-3 / E-AC-3 / ALAC / MP3
//! - 字幕: 当前 FlutterTexture 路径不渲染字幕，需要字幕时选择 MDK。

use crate::source::Protocol;

/// 容器格式
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Container {
    Mp4,
    Mov,
    M4v,
    Hls,
    Mkv,
    Avi,
    Wmv,
    Flv,
    Webm,
    Ts,
    M2ts,
    Rmvb,
    ThreeGp,
    /// 无法从 URL 判断，需实际探测
    Unknown,
}

impl Container {
    /// 从 URL 或文件名推断容器。
    ///
    /// 会跳过查询串（Emby 的 URL 常带 `?Static=true&...`）。
    pub fn from_url(url: &str) -> Self {
        let path = url.split(['?', '#']).next().unwrap_or(url);
        let lower = path.to_ascii_lowercase();

        // Only the media path's extension determines the container.
        if lower.ends_with(".m3u8") {
            return Self::Hls;
        }

        let ext = lower.rsplit('.').next().unwrap_or("");
        match ext {
            "mp4" => Self::Mp4,
            "mov" => Self::Mov,
            "m4v" => Self::M4v,
            "mkv" => Self::Mkv,
            "avi" => Self::Avi,
            "wmv" | "asf" => Self::Wmv,
            "flv" => Self::Flv,
            "webm" => Self::Webm,
            "ts" => Self::Ts,
            "m2ts" | "mts" => Self::M2ts,
            "rmvb" | "rm" => Self::Rmvb,
            "3gp" => Self::ThreeGp,
            _ => Self::Unknown,
        }
    }

    /// AVFoundation 是否原生支持该容器
    pub fn avfoundation_supported(&self) -> bool {
        matches!(self, Self::Mp4 | Self::Mov | Self::M4v | Self::Hls)
    }
}

/// 视频编码
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VideoCodec {
    H264,
    Hevc,
    Av1,
    Vp9,
    Mpeg4,
    /// 其他（如 MPEG-2、VC-1、RealVideo 等）
    Other,
    Unknown,
}

impl VideoCodec {
    /// 从 FFmpeg 的 codec 名称推断
    pub fn from_codec_name(name: &str) -> Self {
        let n = name.to_ascii_lowercase();
        if n.contains("h264") || n.contains("avc") {
            Self::H264
        } else if n.contains("hevc") || n.contains("h265") {
            Self::Hevc
        } else if n.contains("av1") || n.contains("av01") {
            Self::Av1
        } else if n.contains("vp9") {
            Self::Vp9
        } else if n.contains("mpeg4") || n.contains("xvid") || n.contains("divx") {
            Self::Mpeg4
        } else if n.is_empty() || n == "unknown" {
            Self::Unknown
        } else {
            Self::Other
        }
    }

    pub fn as_str(&self) -> &'static str {
        match self {
            Self::H264 => "h264",
            Self::Hevc => "hevc",
            Self::Av1 => "av1",
            Self::Vp9 => "vp9",
            Self::Mpeg4 => "mpeg4",
            Self::Other => "other",
            Self::Unknown => "unknown",
        }
    }
}

/// 音频编码
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AudioCodec {
    Aac,
    Ac3,
    Eac3,
    Alac,
    Mp3,
    Opus,
    Flac,
    Dts,
    Vorbis,
    Other,
    Unknown,
}

impl AudioCodec {
    pub fn from_codec_name(name: &str) -> Self {
        let n = name.to_ascii_lowercase();
        // 归一化: 去掉连字符后再比较，否则 "E-AC-3" 会被 ac3 分支先截获
        let normalized: String = n.chars().filter(|c| *c != '-' && *c != '_').collect();

        if normalized.contains("eac3") {
            Self::Eac3
        } else if normalized.contains("ac3") {
            Self::Ac3
        } else if normalized.contains("aac") {
            Self::Aac
        } else if normalized.contains("alac") {
            Self::Alac
        } else if normalized.contains("mp3") {
            Self::Mp3
        } else if normalized.contains("opus") {
            Self::Opus
        } else if normalized.contains("flac") {
            Self::Flac
        } else if normalized.contains("dts") {
            Self::Dts
        } else if normalized.contains("vorbis") {
            Self::Vorbis
        } else if n.is_empty() || n == "unknown" {
            Self::Unknown
        } else {
            Self::Other
        }
    }

    pub fn avfoundation_supported(&self) -> bool {
        matches!(
            self,
            Self::Aac | Self::Ac3 | Self::Eac3 | Self::Alac | Self::Mp3 | Self::Unknown
        )
    }
}

/// 媒体特征，用于路由判定
#[derive(Debug, Clone)]
pub struct MediaProfile {
    pub container: Container,
    pub video: VideoCodec,
    pub audio: Option<AudioCodec>,
    pub width: Option<u32>,
    pub height: Option<u32>,
    /// 是否含 ASS/SSA 字幕轨（AVPlayer 不支持，需要外部渲染）
    pub has_ass_subtitle: bool,
}

impl MediaProfile {
    /// 仅凭 URL 推断（无法得知编码时的降级路径）
    pub fn from_url(url: &str) -> Self {
        let container = Container::from_url(url);
        Self {
            container,
            video: VideoCodec::Unknown,
            audio: None,
            width: None,
            height: None,
            has_ass_subtitle: false,
        }
    }

    /// 从 bova-probe 的 MediaInfo 构造
    pub fn from_media_info(url: &str, info: &bova_probe::MediaInfo) -> Self {
        let container = Container::from_url(url);

        let mut video = VideoCodec::Unknown;
        let mut audio = None;
        let mut width = None;
        let mut height = None;
        let mut has_ass = false;

        for s in &info.streams {
            match s.kind.as_str() {
                "video" if video == VideoCodec::Unknown => {
                    video = VideoCodec::from_codec_name(&s.codec);
                    width = s.width;
                    height = s.height;
                }
                "audio" if audio.is_none() => {
                    audio = Some(AudioCodec::from_codec_name(&s.codec));
                }
                "subtitle" => {
                    let c = s.codec.to_ascii_lowercase();
                    if c.contains("ass") || c.contains("ssa") {
                        has_ass = true;
                    }
                }
                _ => {}
            }
        }

        Self {
            container,
            video,
            audio,
            width,
            height,
            has_ass_subtitle: has_ass,
        }
    }

    /// 是否为公认的 4K
    pub fn is_4k(&self) -> bool {
        matches!((self.width, self.height), (Some(w), Some(h)) if w >= 3840 || h >= 2160)
    }
}

/// 播放路由
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PlaybackRoute {
    /// 走 AVPlayer + VideoToolbox
    Native,
    /// 走 MDK / mpv（FFmpeg）
    Fallback,
}

impl PlaybackRoute {
    pub fn engine_name(&self) -> &'static str {
        match self {
            Self::Native => "AVPlayer",
            Self::Fallback => "MDK",
        }
    }
}

/// 路由判定结果，带原因说明（便于日志与排查）
#[derive(Debug, Clone)]
pub struct RouteDecision {
    pub route: PlaybackRoute,
    pub reason: String,
}

/// 判定是否可走原生 AVPlayer 管线。
///
/// Known incompatible formats use MDK. Unknown codecs in a supported container
/// may try AVPlayer, but the host must enforce readiness/first-frame timeouts and
/// the coordinator must fall back on failure.
pub fn decide_route(profile: &MediaProfile, protocol: Protocol) -> RouteDecision {
    // 1. 容器
    if !profile.container.avfoundation_supported() {
        return RouteDecision {
            route: PlaybackRoute::Fallback,
            reason: format!("容器 {:?} 不被 AVFoundation 支持", profile.container),
        };
    }

    // 2. 本地/HTTP 可直接读；SMB/FTP 需要先经本地代理
    if matches!(protocol, Protocol::Smb | Protocol::Ftp) {
        return RouteDecision {
            route: PlaybackRoute::Fallback,
            reason: format!("{:?} 协议需代理转发，走 FFmpeg 更稳定", protocol),
        };
    }

    // 3. 编码未知时，只有在容器明确受支持的情况下才冒险走原生
    //    （MP4 里绝大多数是 H.264/AAC）
    match profile.video {
        VideoCodec::H264 | VideoCodec::Hevc => {}
        // Unknown video must not bypass a known incompatible audio track.
        VideoCodec::Unknown => {}
        other => {
            return RouteDecision {
                route: PlaybackRoute::Fallback,
                reason: format!("视频编码 {} 不被 AVFoundation 支持", other.as_str()),
            };
        }
    }

    // 4. 音频
    if let Some(a) = profile.audio {
        if !a.avfoundation_supported() {
            return RouteDecision {
                route: PlaybackRoute::Fallback,
                reason: format!("音频编码 {:?} 不被 AVFoundation 支持", a),
            };
        }
    }

    // The current AVPlayer texture path does not render ASS. Keep subtitles
    // functional by choosing MDK instead of claiming an overlay exists.
    if profile.has_ass_subtitle {
        return RouteDecision {
            route: PlaybackRoute::Fallback,
            reason: "ASS/SSA 字幕需要 MDK 渲染".into(),
        };
    }
    let reason = if profile.video == VideoCodec::Unknown {
        "容器受支持，编码未知；尝试原生，失败时自动回退 MDK".to_string()
    } else {
        "容器与编码均被 AVFoundation 原生支持".to_string()
    };

    RouteDecision {
        route: PlaybackRoute::Native,
        reason,
    }
}

/// 面向调用方的便捷入口
pub fn route_for_url(url: &str, protocol: Protocol) -> RouteDecision {
    decide_route(&MediaProfile::from_url(url), protocol)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_container_from_extension() {
        assert_eq!(Container::from_url("https://a/b.mkv"), Container::Mkv);
        assert_eq!(Container::from_url("https://a/b.MP4"), Container::Mp4);
        assert_eq!(Container::from_url("https://a/b.mov"), Container::Mov);
        assert_eq!(Container::from_url("https://a/b.m3u8"), Container::Hls);
    }

    #[test]
    fn ignores_query_string_when_detecting() {
        // Emby 常见 URL 形式
        let url = "https://nas.local/emby/videos/123/stream.mp4?Static=true&api_key=abc";
        assert_eq!(Container::from_url(url), Container::Mp4);
    }

    #[test]
    fn mp4_h264_routes_native() {
        let profile = MediaProfile {
            container: Container::Mp4,
            video: VideoCodec::H264,
            audio: Some(AudioCodec::Aac),
            width: Some(1920),
            height: Some(1080),
            has_ass_subtitle: false,
        };
        let d = decide_route(&profile, Protocol::Http);
        assert_eq!(d.route, PlaybackRoute::Native, "原因: {}", d.reason);
    }

    #[test]
    fn mkv_routes_fallback() {
        let profile = MediaProfile {
            container: Container::Mkv,
            video: VideoCodec::Hevc,
            audio: Some(AudioCodec::Dts),
            width: Some(3840),
            height: Some(2160),
            has_ass_subtitle: true,
        };
        let d = decide_route(&profile, Protocol::Local);
        assert_eq!(d.route, PlaybackRoute::Fallback);
        assert!(
            d.reason.contains("容器"),
            "原因应说明容器问题: {}",
            d.reason
        );
    }

    #[test]
    fn av1_in_mp4_routes_fallback() {
        let profile = MediaProfile {
            container: Container::Mp4,
            video: VideoCodec::Av1,
            audio: Some(AudioCodec::Aac),
            width: Some(3840),
            height: Some(2160),
            has_ass_subtitle: false,
        };
        let d = decide_route(&profile, Protocol::Http);
        assert_eq!(d.route, PlaybackRoute::Fallback);
        assert!(d.reason.contains("av1"));
    }

    #[test]
    fn dts_audio_routes_fallback() {
        let profile = MediaProfile {
            container: Container::Mp4,
            video: VideoCodec::H264,
            audio: Some(AudioCodec::Dts),
            width: None,
            height: None,
            has_ass_subtitle: false,
        };
        let d = decide_route(&profile, Protocol::Http);
        assert_eq!(
            d.route,
            PlaybackRoute::Fallback,
            "DTS 不被 AVFoundation 支持"
        );
    }

    #[test]
    fn smb_routes_fallback_even_for_mp4() {
        let profile = MediaProfile::from_url("smb://nas/x.mp4");
        let d = decide_route(&profile, Protocol::Smb);
        assert_eq!(d.route, PlaybackRoute::Fallback);
    }

    #[test]
    fn unknown_video_in_mp4_optimistically_native() {
        let profile = MediaProfile::from_url("https://a/x.mp4");
        let d = decide_route(&profile, Protocol::Http);
        assert_eq!(d.route, PlaybackRoute::Native);
    }

    #[test]
    fn ass_subtitle_preserves_rendering_by_using_mdk() {
        let profile = MediaProfile {
            container: Container::Mp4,
            video: VideoCodec::Hevc,
            audio: Some(AudioCodec::Eac3),
            width: Some(3840),
            height: Some(2160),
            has_ass_subtitle: true,
        };
        let d = decide_route(&profile, Protocol::Local);
        assert_eq!(d.route, PlaybackRoute::Fallback);
        assert!(d.reason.contains("ASS"));
    }

    #[test]
    fn unknown_video_does_not_hide_incompatible_audio() {
        let mut profile = MediaProfile::from_url("https://a/movie.mp4");
        profile.audio = Some(AudioCodec::Dts);
        assert_eq!(
            decide_route(&profile, Protocol::Http).route,
            PlaybackRoute::Fallback
        );
        profile.audio = Some(AudioCodec::from_codec_name("truehd"));
        assert_eq!(
            decide_route(&profile, Protocol::Http).route,
            PlaybackRoute::Fallback
        );
    }

    #[test]
    fn container_ignores_fragments_and_directory_names() {
        assert_eq!(
            Container::from_url("https://a/movie.mp4#chapter-2"),
            Container::Mp4
        );
        assert_eq!(
            Container::from_url("https://a/folder.m3u8/movie.mkv"),
            Container::Mkv
        );
    }

    #[test]
    fn codec_name_parsing() {
        assert_eq!(VideoCodec::from_codec_name("h264"), VideoCodec::H264);
        assert_eq!(VideoCodec::from_codec_name("AVC1"), VideoCodec::H264);
        assert_eq!(VideoCodec::from_codec_name("hevc"), VideoCodec::Hevc);
        assert_eq!(VideoCodec::from_codec_name("H265"), VideoCodec::Hevc);
        assert_eq!(AudioCodec::from_codec_name("aac"), AudioCodec::Aac);
        assert_eq!(AudioCodec::from_codec_name("E-AC-3"), AudioCodec::Eac3);
        assert_eq!(AudioCodec::from_codec_name("ac3"), AudioCodec::Ac3);
        assert_eq!(AudioCodec::from_codec_name("AC-3"), AudioCodec::Ac3);
        assert_eq!(AudioCodec::from_codec_name("eac3"), AudioCodec::Eac3);
        assert_eq!(AudioCodec::from_codec_name("flac"), AudioCodec::Flac);
        assert_eq!(AudioCodec::from_codec_name("dts"), AudioCodec::Dts);
    }

    #[test]
    fn four_k_detection() {
        let p = MediaProfile {
            container: Container::Mp4,
            video: VideoCodec::Hevc,
            audio: None,
            width: Some(3840),
            height: Some(2160),
            has_ass_subtitle: false,
        };
        assert!(p.is_4k());

        let hd = MediaProfile {
            width: Some(1920),
            height: Some(1080),
            ..p
        };
        assert!(!hd.is_4k());
    }

    #[test]
    fn route_for_url_convenience() {
        let d = route_for_url("file:///movies/a.mkv", Protocol::Local);
        assert_eq!(d.route, PlaybackRoute::Fallback);
    }
}
