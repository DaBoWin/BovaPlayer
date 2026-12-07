//! 文件名解析：从杂乱的文件名中提取标题、年份、季集号。
//!
//! 阶段2优化: 刮削命中率高度依赖文件名解析质量。
//! 本模块实现无依赖的启发式解析，覆盖常见发布组命名规范。

use crate::ParsedName;

/// 视频扩展名白名单
pub const VIDEO_EXTENSIONS: &[&str] = &[
    "mkv", "mp4", "avi", "mov", "wmv", "flv", "webm", "m4v", "mpg", "mpeg", "ts", "m2ts", "rmvb",
    "rm", "3gp", "vob", "iso",
];

/// 是否为受支持的视频文件
pub fn is_video_file(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    match lower.rsplit_once('.') {
        Some((_, ext)) => VIDEO_EXTENSIONS.contains(&ext),
        None => false,
    }
}

/// 从文件名解析媒体信息
///
/// 支持的形式示例:
/// - `Inception.2010.1080p.BluRay.x264-GROUP.mkv`  → title=Inception, year=2010
/// - `Show.S01E05.720p.mkv`                       → title=Show, season=1, episode=5
/// - `[字幕组] 进击的巨人 - 05 [1080p].mkv`       → title=进击的巨人, episode=5
pub fn parse_filename(filename: &str) -> ParsedName {
    // 去掉扩展名
    let stem = match filename.rsplit_once('.') {
        Some((s, ext)) if VIDEO_EXTENSIONS.contains(&ext.to_ascii_lowercase().as_str()) => s,
        _ => filename,
    };

    // 去掉开头的方括号/圆括号组（通常是字幕组、发布组）
    let mut work = strip_leading_groups(stem);

    // 优先匹配 SxxExx 形式
    let mut season: Option<u16> = None;
    let mut episode: Option<u16> = None;

    if let Some((s, e, idx)) = find_season_episode(&work) {
        season = Some(s);
        episode = Some(e);
        // 标题取 SxxExx 之前的部分
        work = work[..idx].to_string();
    } else if let Some((e, idx)) = find_episode_number(&work) {
        // 只有集号（如 " - 05"）
        episode = Some(e);
        work = work[..idx].to_string();
    }

    // 提取年份
    let year = find_year(&work);

    // 清理标题：去掉发布标记、分辨率等
    let title = clean_title(&work);

    ParsedName {
        title,
        year,
        season,
        episode,
    }
}

/// 去掉开头的 `[...]` 或 `(...)` 组
fn strip_leading_groups(s: &str) -> String {
    let mut cur = s.trim();
    loop {
        let trimmed = cur.trim_start();
        if trimmed.starts_with('[') {
            if let Some(end) = trimmed.find(']') {
                cur = &trimmed[end + 1..];
                continue;
            }
        }
        if trimmed.starts_with('(') {
            if let Some(end) = trimmed.find(')') {
                cur = &trimmed[end + 1..];
                continue;
            }
        }
        return trimmed.to_string();
    }
}

/// 查找 SxxExx 形式，返回 (season, episode, 匹配起始字节位置)
fn find_season_episode(s: &str) -> Option<(u16, u16, usize)> {
    let chars: Vec<char> = s.chars().collect();
    let mut i = 0;
    while i + 4 < chars.len() {
        let c = chars[i];
        if c == 'S' || c == 's' {
            // 期望 S + 至少1位数字 + E/e + 至少1位数字
            let mut j = i + 1;
            let season_start = j;
            while j < chars.len() && chars[j].is_ascii_digit() && j - season_start < 2 {
                j += 1;
            }
            if j > season_start && j < chars.len() && (chars[j] == 'E' || chars[j] == 'e') {
                let season_str: String = chars[season_start..j].iter().collect();
                let ep_start = j + 1;
                let mut k = ep_start;
                while k < chars.len() && chars[k].is_ascii_digit() && k - ep_start < 3 {
                    k += 1;
                }
                if k > ep_start {
                    // 集号后必须是边界，避免把 S01E050 误判
                    let boundary_ok = k >= chars.len()
                        || !chars[k].is_ascii_digit()
                        || chars[k] == '.';
                    if boundary_ok {
                        if let (Ok(se), Ok(ep)) = (
                            season_str.parse::<u16>(),
                            chars[ep_start..k].iter().collect::<String>().parse::<u16>(),
                        ) {
                            let byte_idx = char_to_byte_index(s, i);
                            return Some((se, ep, byte_idx));
                        }
                    }
                }
            }
        }
        i += 1;
    }
    None
}

/// 匹配 " - 05" 或 " 05 " 形式的独立集号
fn find_episode_number(s: &str) -> Option<(u16, usize)> {
    let chars: Vec<char> = s.chars().collect();
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '-' || chars[i] == ' ' {
            // 跳过空白与连字符
            let mut j = i;
            while j < chars.len() && (chars[j] == '-' || chars[j] == ' ') {
                j += 1;
            }
            // 收集连续数字
            let mut num = 0u32;
            let mut k = j;
            while k < chars.len() && chars[k].is_ascii_digit() {
                num = num * 10 + chars[k].to_digit(10).unwrap();
                k += 1;
            }
            let digit_count = k - j;
            // 集号典型为 1-3 位，且后面是分隔或结尾
            if digit_count >= 1 && digit_count <= 3 && num > 0 && num < 2000 {
                let end_ok = k >= chars.len()
                    || matches!(chars[k], ' ' | '-' | '[' | '(' | '.');
                if end_ok && j > i {
                    // 标题截止到连字符前
                    let byte_idx = char_to_byte_index(s, i);
                    return Some((num as u16, byte_idx));
                }
            }
            i = j;
        } else {
            i += 1;
        }
    }
    None
}

/// 查找 19xx / 20xx 年份
fn find_year(s: &str) -> Option<u16> {
    let chars: Vec<char> = s.chars().collect();
    let mut i = 0;
    while i + 3 < chars.len() {
        if chars[i].is_ascii_digit() {
            let candidate: String = chars[i..i + 4].iter().collect();
            if let Ok(y) = candidate.parse::<u16>() {
                if (1900..=2100).contains(&y) {
                    // 前后应是边界
                    let prev_ok = i == 0 || !chars[i - 1].is_ascii_digit();
                    let next_ok = i + 4 >= chars.len() || !chars[i + 4].is_ascii_digit();
                    if prev_ok && next_ok {
                        return Some(y);
                    }
                }
            }
        }
        i += 1;
    }
    None
}

/// 清理标题中的发布标记与噪声
///
/// 策略:
/// 1. 按 `.` `_` `-` 空格分词
/// 2. 遇到第一个噪声词（分辨率/编码/来源）即停止 —— 其后全部是发布信息
/// 3. 剔除独立的年份数字
/// 4. 剔除末尾的全大写发布组名（如 `-GROUP`）
fn clean_title(s: &str) -> String {
    const NOISE: &[&str] = &[
        "1080p", "720p", "2160p", "480p", "4k", "uhd", "hdr", "hdr10", "dolby",
        "bluray", "blu-ray", "bdrip", "brrip", "webrip", "web-dl", "webdl", "hdrip",
        "dvdrip", "hdtv", "remux", "x264", "x265", "h264", "h265", "hevc", "avc",
        "aac", "ac3", "dts", "truehd", "atmos", "flac", "ddp", "dd5", "10bit", "8bit",
        "proper", "repack", "extended", "uncut", "internal", "limited", "ma10p", "ma10p",
    ];

    let mut kept: Vec<String> = Vec::new();

    for token in s.split(|c: char| c == '.' || c == '_' || c == ' ' || c == '-') {
        let t = token.trim();
        if t.is_empty() {
            continue;
        }
        let lower = t.to_ascii_lowercase();

        // 命中噪声词 → 标题结束，后续都是发布信息
        if NOISE.iter().any(|n| lower == *n || lower.starts_with(n)) {
            break;
        }

        // 独立年份 → 不作为标题的一部分
        if t.len() == 4 && t.chars().all(|c| c.is_ascii_digit()) {
            if let Ok(y) = t.parse::<u16>() {
                if (1900..=2100).contains(&y) {
                    continue;
                }
            }
        }

        kept.push(t.to_string());
    }

    // 剔除末尾的全大写短词（发布组名，如 GROUP、VCB）
    while kept.len() > 1 {
        let last = kept.last().unwrap();
        let is_all_caps = last.chars().all(|c| c.is_ascii_uppercase() || c.is_ascii_digit());
        if is_all_caps && last.len() <= 12 {
            kept.pop();
        } else {
            break;
        }
    }

    kept.join(" ").trim().to_string()
}

/// 字符索引转字节索引
fn char_to_byte_index(s: &str, char_idx: usize) -> usize {
    s.char_indices()
        .nth(char_idx)
        .map(|(b, _)| b)
        .unwrap_or(s.len())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_movie_with_year() {
        let p = parse_filename("Inception.2010.1080p.BluRay.x264-GROUP.mkv");
        assert_eq!(p.title, "Inception");
        assert_eq!(p.year, Some(2010));
        assert_eq!(p.season, None);
    }

    #[test]
    fn parses_tv_episode() {
        let p = parse_filename("Breaking.Bad.S05E14.720p.HDTV.x264.mkv");
        assert_eq!(p.title, "Breaking Bad");
        assert_eq!(p.season, Some(5));
        assert_eq!(p.episode, Some(14));
    }

    #[test]
    fn parses_chinese_anime_with_group_prefix() {
        let p = parse_filename("[SubGroup] 进击的巨人 - 05 [1080p].mkv");
        assert_eq!(p.title, "进击的巨人");
        assert_eq!(p.episode, Some(5));
    }

    #[test]
    fn parses_bracket_group_prefix() {
        let p = parse_filename("[VCB-Studio] Movie Title [Ma10p_1080p].mkv");
        // 组名被剥离，标题保留
        assert!(p.title.contains("Movie") || p.title.contains("Title"));
    }

    #[test]
    fn identifies_video_extensions() {
        assert!(is_video_file("a.mkv"));
        assert!(is_video_file("a.MP4"));
        assert!(!is_video_file("a.srt"));
        assert!(!is_video_file("a.txt"));
        assert!(!is_video_file("noext"));
    }

    #[test]
    fn rejects_spurious_years() {
        // 1080 不是年份
        let y = find_year("Movie.1080p");
        assert_eq!(y, None);
    }

    #[test]
    fn strips_quality_noise_from_title() {
        let t = clean_title("Some.Movie.2019.2160p.WEB-DL.DDP5.1.HDR.x265");
        assert!(!t.to_ascii_lowercase().contains("2160p"));
        assert!(!t.to_ascii_lowercase().contains("x265"));
        assert!(t.contains("Some"));
    }

    #[test]
    fn handles_no_episode_info() {
        let p = parse_filename("My Home Video.mkv");
        assert_eq!(p.title, "My Home Video");
        assert_eq!(p.season, None);
        assert_eq!(p.episode, None);
    }
}
