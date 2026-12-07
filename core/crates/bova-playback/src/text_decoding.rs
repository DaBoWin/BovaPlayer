//! Subtitle text decoding with automatic charset detection.
//!
//! 阶段1优化: 解决中文字幕常见的 GBK / GB18030 / Big5 / UTF-16 乱码问题。
//!
//! 检测策略（按优先级）:
//!   1. BOM 嗅探 (UTF-8 / UTF-16LE / UTF-16BE)
//!   2. 严格 UTF-8 校验（无 BOM 的 UTF-8）
//!   3. 统计启发式: 对常见东亚编码做字符频率打分
//!   4. 回退到 UTF-8 有损解码，保证不 panic

/// 支持的字幕文本编码
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SubtitleEncoding {
    Utf8,
    Utf16Le,
    Utf16Be,
    Gbk,
    Big5,
    ShiftJis,
    Latin1,
}

impl SubtitleEncoding {
    pub fn name(&self) -> &'static str {
        match self {
            Self::Utf8 => "UTF-8",
            Self::Utf16Le => "UTF-16LE",
            Self::Utf16Be => "UTF-16BE",
            Self::Gbk => "GBK",
            Self::Big5 => "Big5",
            Self::ShiftJis => "Shift_JIS",
            Self::Latin1 => "Latin-1",
        }
    }
}

/// 解码结果
#[derive(Debug, Clone)]
pub struct DecodedSubtitle {
    pub text: String,
    pub encoding: SubtitleEncoding,
    /// true 表示使用了有损替换字符，文本可能不完整
    pub lossy: bool,
}

/// 从原始字节解码字幕文本，自动识别编码。
pub fn decode_subtitle_text(bytes: &[u8]) -> DecodedSubtitle {
    // ── 1. BOM 嗅探 ──
    if bytes.len() >= 3 && &bytes[0..3] == b"\xEF\xBB\xBF" {
        return DecodedSubtitle {
            text: String::from_utf8_lossy(&bytes[3..]).into_owned(),
            encoding: SubtitleEncoding::Utf8,
            lossy: false,
        };
    }
    if bytes.len() >= 2 && &bytes[0..2] == b"\xFF\xFE" {
        return decode_utf16(&bytes[2..], true);
    }
    if bytes.len() >= 2 && &bytes[0..2] == b"\xFE\xFF" {
        return decode_utf16(&bytes[2..], false);
    }

    // ── 2. 严格 UTF-8 校验 ──
    // 中文 UTF-8 字幕通常含多字节序列，严格校验通过即可确定
    if let Ok(s) = std::str::from_utf8(bytes) {
        return DecodedSubtitle {
            text: s.to_string(),
            encoding: SubtitleEncoding::Utf8,
            lossy: false,
        };
    }

    // ── 3. 东亚编码判定 ──
    // 关键: 不能只看字节范围（GBK 与 Big5 区段大量重叠），
    // 必须用「码表无错解码」作为主判据。
    let gbk_res = decode_with(bytes, SubtitleEncoding::Gbk);
    let big5_res = decode_with(bytes, SubtitleEncoding::Big5);

    match (gbk_res.lossy, big5_res.lossy) {
        // 只有一方能无损解码 → 直接采用
        (false, true) => return gbk_res,
        (true, false) => return big5_res,
        // 两者都能解码（区段重叠）→ 用常用字频率裁决
        (false, false) => {
            return if better_decode(&gbk_res.text, &big5_res.text) { gbk_res } else { big5_res };
        }
        // 两者都有错 → 用字节形态打分挑一个，仍标记 lossy
        (true, true) => {
            let gbk_score = score_gbk(bytes);
            let big5_score = score_big5(bytes);
            return if gbk_score >= big5_score {
                DecodedSubtitle { lossy: true, ..gbk_res }
            } else {
                DecodedSubtitle { lossy: true, ..big5_res }
            };
        }
    }

    // match 所有分支均已 return，无需额外回退
}
fn decode_utf16(bytes: &[u8], little_endian: bool) -> DecodedSubtitle {
    let mut u16s: Vec<u16> = Vec::with_capacity(bytes.len() / 2);
    let mut i = 0;
    while i + 1 < bytes.len() {
        let v = if little_endian {
            u16::from_le_bytes([bytes[i], bytes[i + 1]])
        } else {
            u16::from_be_bytes([bytes[i], bytes[i + 1]])
        };
        u16s.push(v);
        i += 2;
    }
    let text = String::from_utf16_lossy(&u16s);
    DecodedSubtitle {
        text,
        encoding: if little_endian {
            SubtitleEncoding::Utf16Le
        } else {
            SubtitleEncoding::Utf16Be
        },
        lossy: false,
    }
}

/// 用指定编码解码；GBK / Big5 / Shift_JIS 使用 encoding_rs 的真实码表
fn decode_with(bytes: &[u8], enc: SubtitleEncoding) -> DecodedSubtitle {
    use encoding_rs::{BIG5, GB18030, SHIFT_JIS, WINDOWS_1252};

    let (text, had_errors) = match enc {
        SubtitleEncoding::Gbk => {
            let (cow, _, err) = GB18030.decode(bytes);
            (cow.into_owned(), err)
        }
        SubtitleEncoding::Big5 => {
            let (cow, _, err) = BIG5.decode(bytes);
            (cow.into_owned(), err)
        }
        SubtitleEncoding::ShiftJis => {
            let (cow, _, err) = SHIFT_JIS.decode(bytes);
            (cow.into_owned(), err)
        }
        SubtitleEncoding::Latin1 => {
            let (cow, _, err) = WINDOWS_1252.decode(bytes);
            (cow.into_owned(), err)
        }
        _ => {
            let cow = String::from_utf8_lossy(bytes);
            let err = cow.contains('\u{FFFD}');
            (cow.into_owned(), err)
        }
    };

    DecodedSubtitle {
        text,
        encoding: enc,
        lossy: had_errors,
    }
}

/// GBK / GB2312 双字节区段（首字节范围）
const GBK_HIGH_RANGES: [(u8, u8); 3] = [(0x81, 0xFE), (0x81, 0xFE), (0x81, 0xFE)];

/// Big5 双字节区段（首字节范围）
const BIG5_HIGH_RANGES: [(u8, u8); 3] = [(0xA1, 0xF9), (0x81, 0xFE), (0x81, 0xFE)];

/// 双字节编码的启发式打分
///
/// 思路：遍历字节流，遇到高位字节(>=0x80)就尝试按双字节解析，
/// 统计「合法双字节对」比例与「第二字节落在常用区」比例。
fn score_gbk(bytes: &[u8]) -> f64 {
    score_double_byte(bytes, &GBK_HIGH_RANGES, |lead, trail| {
        // GBK 第二字节范围: 0x40-0xFE 但排除 0x7F
        let t_ok = (0x40..=0xFE).contains(&trail) && trail != 0x7F;
        // GB2312 常用区: 首字节 0xA1-0xF7, 尾字节 0xA1-0xFE（最常出现）
        let common = (0xA1..=0xF7).contains(&lead) && (0xA1..=0xFE).contains(&trail);
        (t_ok, common)
    })
}

/// 统计文本中「简体常用字」的比例，用于在多种编码均能解码时裁决。
///
/// 原理: 简繁字幕的常用字集差异显著。GBK 解出的文本若多为简体常用字、
/// Big5 解出的多为生僻字，则说明前者才对。
fn common_cjk_ratio(text: &str) -> f64 {
    // 简体中文高频字（字幕中占比极高的一批）
    const COMMON: &str = "的一是不了人我在有他这中大来上国个到说们为子和你地出道也时年得就那要下以生会自着去之过家学对可她里后小么心多天而能好都然没日于起还发成事只作当想看文无开手十用主行方又如前所本见经头面公同三已老从动两长知民样现分将外但身些与高意进把法此实回二理美点月明其种声全工己话儿者向情部正名定女问力机给等几很业最间新什打便位因重被走电四第门相次东政海口使教西再平真听世气信北少关并内加化由却代军产入先山五太水万市眼体别处总才场师书比住员九笑性通目华报立马命张活难神数件安表原车白应路期叫死常提感金何更反合放做系计或司利受光王果亲界及今京务制解各任至清物台象记边共风战干接它许八特觉望直服毛林题建南度统色字请交爱让认算论百吃义科怎元社术结六功指思非流每青管夫连远资队跟带花快条院变联言权往展该领传近留红治决周保达办运武半候七必城父强步完革深区即求品士转量空甚众技轻程告江语英基派满式李息写呢识极令黄德收脸钱党倒未持取设始版双历越史商千片容研像找友孩站广改议形委早房音火际则首单据导影失拿网香似斯专石若兵弟谁校读志飞观争究包组造落视济喜离虽坐集编宝谈府拉黑且随格尽剑讲布杀微怕母调局根曾准团段终乐切级克精哪官示冷域吗欢希整省养夜计规易完克越";

    let mut cjk_total = 0usize;
    let mut common_hits = 0usize;
    for ch in text.chars() {
        // 只统计 CJK 统一汉字
        if ('\u{4E00}'..='\u{9FFF}').contains(&ch) {
            cjk_total += 1;
            if COMMON.contains(ch) {
                common_hits += 1;
            }
        }
    }
    if cjk_total == 0 {
        return 0.0;
    }
    common_hits as f64 / cjk_total as f64
}

/// 统计文本中「繁体专用字」的比例。
///
/// 简繁字幕区分的关键: 若 GBK 解出的文本含大量繁体字，说明它其实被 Big5 编码、
/// 被错误地用 GBK 硬解了。反之亦然。
fn traditional_ratio(text: &str) -> f64 {
    // 繁体专用字（与简体字形不同且繁体中高频）
    const TRAD: &str = "這們來國個說著對時會後學過發為經從動兩長現點無開見頭還將與實處當體車書門問間東馬風飛給話樣歷史親愛覺聽讀寫記講進遠邊連運達選讓認論議語變難聲點嚴繼續觀歡權氣電當種義會製網線級殺軍戰區業樂習圖團壓勢層屬歲島嶺師帶幫廣廠廳張強彈歸徑德態總戀戲戰戶擁擇擊據擔掛擋操據擺攝敗敵數斷於舊藍藝蟲術衝補裝製複見規視覽觸計訂討訓設許訴診詞試詩話該詳誌誰課調談請課諭諷諸講謝證識譯護讀變讓讚貝負財責敗貨質販貪購賽贈趕趙踴躍蹺邊輝輸辛辯農迴遊遞遺遠適鄧鄭鄰醜醫釋針釣鈴銀銅銳餘館餵馬驅驗骨髮鬥魚鳥鴻默黨齊齡龍龜";

    let mut cjk_total = 0usize;
    let mut trad_hits = 0usize;
    for ch in text.chars() {
        if ('\u{4E00}'..='\u{9FFF}').contains(&ch) {
            cjk_total += 1;
            if TRAD.contains(ch) {
                trad_hits += 1;
            }
        }
    }
    if cjk_total == 0 { return 0.0; }
    trad_hits as f64 / cjk_total as f64
}

/// 综合裁决: 在两种编码都能无损解码时，选出更可信的一方。
/// 优先看繁体特征，其次看常用字比例。
fn better_decode(gbk_text: &str, big5_text: &str) -> bool {
    let gbk_trad = traditional_ratio(gbk_text);
    let big5_trad = traditional_ratio(big5_text);

    // 明显含繁体字的那个文本，说明是 Big5 原文
    if (big5_trad - gbk_trad).abs() > 0.15 {
        return gbk_trad > big5_trad; // true => 该用 GBK
    }
    // 繁体特征不明显时，用常用字比例
    common_cjk_ratio(gbk_text) >= common_cjk_ratio(big5_text)
}

fn score_big5(bytes: &[u8]) -> f64 {
    score_double_byte(bytes, &BIG5_HIGH_RANGES, |lead, trail| {
        // Big5 第二字节: 0x40-0x7E 或 0xA1-0xFE
        let t_ok = (0x40..=0x7E).contains(&trail) || (0xA1..=0xFE).contains(&trail);
        let common = (0xA4..=0xC6).contains(&lead) && (0xA1..=0xFE).contains(&trail);
        (t_ok, common)
    })
}

fn score_double_byte<F>(bytes: &[u8], _ranges: &[(u8, u8)], check: F) -> f64
where
    F: Fn(u8, u8) -> (bool, bool),
{
    let mut high_bytes = 0usize;
    let mut valid_pairs = 0usize;
    let mut common_pairs = 0usize;

    let mut i = 0;
    let limit = bytes.len().min(64 * 1024); // 只采样前 64KB，足够判定
    while i < limit {
        let b = bytes[i];
        if b < 0x80 {
            i += 1;
            continue;
        }
        high_bytes += 1;
        if i + 1 < limit {
            let t = bytes[i + 1];
            let (ok, common) = check(b, t);
            if ok {
                valid_pairs += 1;
                if common {
                    common_pairs += 1;
                }
                i += 2;
                continue;
            }
        }
        i += 1;
    }

    if high_bytes == 0 {
        return 0.0;
    }
    let valid_ratio = valid_pairs as f64 * 2.0 / high_bytes as f64;
    let common_ratio = common_pairs as f64 / valid_pairs.max(1) as f64;
    // 综合评分：合法性权重 0.6，常用区权重 0.4
    valid_ratio.min(1.0) * 0.6 + common_ratio * 0.4
}



#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_utf8_with_bom() {
        let mut data = vec![0xEF, 0xBB, 0xBF];
        data.extend_from_slice("你好".as_bytes());
        let r = decode_subtitle_text(&data);
        assert_eq!(r.encoding, SubtitleEncoding::Utf8);
        assert_eq!(r.text, "你好");
    }

    #[test]
    fn detects_plain_utf8() {
        let data = "1\n00:00:01,000 --> 00:00:02,000\n中文字幕\n".as_bytes();
        let r = decode_subtitle_text(data);
        assert_eq!(r.encoding, SubtitleEncoding::Utf8);
        assert!(r.text.contains("中文字幕"));
    }

    #[test]
    fn detects_ascii_only() {
        let data = b"1\n00:00:01,000 --> 00:00:02,000\nHello world\n";
        let r = decode_subtitle_text(data);
        assert_eq!(r.encoding, SubtitleEncoding::Utf8);
        assert!(r.text.contains("Hello world"));
        assert!(!r.lossy);
    }

    #[test]
    fn detects_gbk_by_byte_pattern() {
        // GBK 编码的 "你好" = C4 E3 BA C3
        let data = vec![b'1', b'\n', 0xC4, 0xE3, 0xBA, 0xC3, b'\n'];
        let r = decode_subtitle_text(&data);
        // 应识别为 GBK 而非 UTF-8（因为非法 UTF-8 序列）
        assert_eq!(r.encoding, SubtitleEncoding::Gbk);
    }

    #[test]
    fn detects_utf16le_with_bom() {
        let mut data = vec![0xFF, 0xFE];
        for u in "测试".encode_utf16() {
            data.extend_from_slice(&u.to_le_bytes());
        }
        let r = decode_subtitle_text(&data);
        assert_eq!(r.encoding, SubtitleEncoding::Utf16Le);
        assert_eq!(r.text, "测试");
    }

    #[test]
    fn never_panics_on_garbage() {
        let data: Vec<u8> = (0..=255u8).cycle().take(1000).collect();
        let r = decode_subtitle_text(&data);
        assert!(!r.text.is_empty() || data.is_empty());
    }

    /// 核心验收: GBK 中文字幕必须被正确还原为汉字，而非替换符
    #[test]
    fn gbk_chinese_restored_correctly() {
        // "你好世界" 的 GBK 字节
        let gbk_bytes = vec![
            0xC4, 0xE3, // 你
            0xBA, 0xC3, // 好
            0xCA, 0xC0, // 世
            0xBD, 0xE7, // 界
        ];
        let r = decode_subtitle_text(&gbk_bytes);
        assert_eq!(r.encoding, SubtitleEncoding::Gbk);
        assert_eq!(r.text, "你好世界", "GBK 应还原为正确汉字，实际: {}", r.text);
        assert!(!r.lossy);
    }

    /// Big5 繁体字幕还原
    #[test]
    fn big5_chinese_restored_correctly() {
        // "測試" 的 Big5 字节
        let big5_bytes = vec![0xB4, 0xFA, 0xB8, 0xD5];
        let r = decode_subtitle_text(&big5_bytes);
        assert_eq!(r.text, "測試", "Big5 应还原为正确汉字，实际: {}", r.text);
    }

    /// 完整 SRT 文件场景：GBK 编码 + 时间轴
    #[test]
    fn gbk_full_srt_file() {
        let mut data = Vec::new();
        data.extend_from_slice(b"1\n00:00:01,000 --> 00:00:03,000\n");
        data.extend_from_slice(&[0xC4, 0xE3, 0xBA, 0xC3]); // 你好
        data.extend_from_slice(b"\n\n");
        let r = decode_subtitle_text(&data);
        assert!(r.text.contains("你好"), "SRT 内容应正确，实际: {}", r.text);
        assert!(r.text.contains("00:00:01,000"));
    }
}
