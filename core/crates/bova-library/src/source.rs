//! 统一的媒体源抽象层。
//!
//! 阶段3目标: 让播放器用同一套接口访问本地 / SMB / WebDAV / FTP，
//! 上层无需关心协议差异。
//!
//! 设计要点:
//! - `MediaSource` trait 是唯一入口，所有协议实现它
//! - `SourceUri` 统一解析 `scheme://host/path` 形式
//! - 提供内存实现 `InMemorySource` 用于测试与离线开发

use std::collections::BTreeMap;
use std::io::{Read, Seek, SeekFrom};
use std::sync::Arc;
use std::time::SystemTime;

/// 支持的数据源协议
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Protocol {
    Local,
    Smb,
    WebDav,
    Ftp,
    Http,
}

impl Protocol {
    pub fn parse(scheme: &str) -> Option<Self> {
        match scheme.to_ascii_lowercase().as_str() {
            "file" | "local" | "" => Some(Self::Local),
            "smb" => Some(Self::Smb),
            "webdav" | "dav" | "davs" => Some(Self::WebDav),
            "ftp" | "ftps" => Some(Self::Ftp),
            "http" | "https" => Some(Self::Http),
            _ => None,
        }
    }

    pub fn scheme(&self) -> &'static str {
        match self {
            Self::Local => "file",
            Self::Smb => "smb",
            Self::WebDav => "webdav",
            Self::Ftp => "ftp",
            Self::Http => "https",
        }
    }
}

/// 统一资源标识
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SourceUri {
    pub protocol: Protocol,
    pub host: String,
    pub port: Option<u16>,
    pub path: String,
    /// 保留输入协议是否为加密变体（如 https/ftps/davs），避免无显式 443 端口时被降级为明文协议。
    pub secure: bool,
}

impl SourceUri {
    /// 解析 URI 字符串
    ///
    /// 支持:
    /// - `/local/path/movie.mkv`            → Local
    /// - `file:///local/path.mkv`           → Local
    /// - `smb://nas.local/share/movie.mkv`  → Smb
    /// - `webdav://host:5005/dav/x.mkv`     → WebDav
    pub fn parse(input: &str) -> Result<Self, SourceError> {
        let trimmed = input.trim();
        if trimmed.is_empty() {
            return Err(SourceError::InvalidUri("空字符串".into()));
        }

        // 无 scheme 视为本地路径
        if !trimmed.contains("://") {
            return Ok(Self {
                protocol: Protocol::Local,
                host: String::new(),
                port: None,
                path: trimmed.to_string(),
                secure: false,
            });
        }

        let (scheme, rest) = trimmed
            .split_once("://")
            .ok_or_else(|| SourceError::InvalidUri("缺少 ://".into()))?;

        let lower_scheme = scheme.to_ascii_lowercase();
        let secure = matches!(lower_scheme.as_str(), "https" | "ftps" | "davs");
        let protocol = Protocol::parse(scheme)
            .ok_or_else(|| SourceError::UnsupportedProtocol(scheme.to_string()))?;

        if protocol == Protocol::Local {
            return Ok(Self {
                protocol,
                host: String::new(),
                port: None,
                path: rest.to_string(),
                secure: false,
            });
        }

        let (authority, path) = match rest.find('/') {
            Some(idx) => (&rest[..idx], &rest[idx..]),
            None => (rest, "/"),
        };

        let (host, port) = match authority.rsplit_once(':') {
            Some((h, p)) if p.chars().all(|c| c.is_ascii_digit()) && !p.is_empty() => {
                let port_num = p
                    .parse::<u16>()
                    .map_err(|_| SourceError::InvalidUri("端口号越界".into()))?;
                (h.to_string(), Some(port_num))
            }
            _ => (authority.to_string(), None),
        };

        if host.is_empty() {
            return Err(SourceError::InvalidUri("缺少主机名".into()));
        }

        Ok(Self {
            protocol,
            host,
            port,
            path: path.to_string(),
            secure,
        })
    }

    /// 规范化字符串形式
    pub fn canonical(&self) -> String {
        match self.protocol {
            Protocol::Local => format!("file://{}", self.path),
            _ => match self.port {
                Some(p) => format!("{}://{}:{}{}", self.protocol.scheme(), self.host, p, self.path),
                None => format!("{}://{}{}", self.protocol.scheme(), self.host, self.path),
            },
        }
    }

    /// 由一个「根」字符串（本地路径或 `scheme://host[:port]/path`）构造。
    ///
    /// 这是索引层唯一的来源入口：`MediaId` 必须由完整的来源 URI 派生，
    /// 否则不同 NAS 上的同名文件会得到相同 id。
    pub fn from_root(input: &str) -> Result<Self, SourceError> {
        let mut uri = Self::parse(input)?;
        // 末尾斜杠会让 `root/name` 拼接出现双斜杠，先统一去掉
        while uri.path.len() > 1 && uri.path.ends_with('/') {
            uri.path.pop();
        }
        if uri.path.is_empty() {
            uri.path.push('/');
        }
        Ok(uri)
    }

    /// 把源内相对路径（如 `S01E02.mkv` 或 `/Movies/a.mkv`）拼成源内绝对路径。
    ///
    /// 不解析 `..`，网络源上不存在可验证的父目录语义。
    pub fn entry_path(&self, relative: &str) -> String {
        let rel = relative.trim_start_matches('/');
        if rel.is_empty() {
            return self.path.clone();
        }
        if self.path == "/" {
            format!("/{rel}")
        } else {
            format!("{}/{rel}", self.path)
        }
    }

    /// 某个条目对应的完整 URI（规范化），作为 `MediaId` 的输入。
    pub fn item_uri(&self, relative: &str) -> String {
        let mut copy = self.clone();
        copy.path = self.entry_path(relative);
        copy.canonical()
    }

    /// 交给播放器的 URL：本地用 `file://`，网络源保留原始 scheme（含端口）。
    pub fn playback_url_for(&self, relative: &str) -> String {
        match self.protocol {
            Protocol::Local => {
                let path = self.entry_path(relative);
                if path.starts_with('/') {
                    format!("file://{path}")
                } else {
                    path
                }
            }
            _ => {
                let mut copy = self.clone();
                copy.path = self.entry_path(relative);
                let scheme = match self.protocol {
                    Protocol::Http if self.secure || self.port == Some(443) => "https",
                    Protocol::Http => "http",
                    Protocol::Ftp if self.secure => "ftps",
                    Protocol::Ftp => "ftp",
                    other => other.scheme(),
                };
                match copy.port {
                    Some(p) => format!("{scheme}://{}:{p}{}", copy.host, copy.path),
                    None => format!("{scheme}://{}{}", copy.host, copy.path),
                }
            }
        }
    }

    /// 可作为来源身份使用的稳定字符串
    pub fn identity(&self) -> String {
        self.canonical()
    }
}

/// 文件条目元信息
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SourceEntry {
    /// 相对于源根目录的路径
    pub path: String,
    pub is_dir: bool,
    pub size: u64,
    /// 修改时间（Unix 秒）。远程源可能为 0
    pub modified: u64,
}

impl SourceEntry {
    pub fn is_video(&self) -> bool {
        !self.is_dir && crate::name_parser::is_video_file(&self.path)
    }

    /// 人类可读的大小
    pub fn human_size(&self) -> String {
        const UNITS: [&str; 5] = ["B", "KB", "MB", "GB", "TB"];
        let mut size = self.size as f64;
        let mut idx = 0;
        while size >= 1024.0 && idx < UNITS.len() - 1 {
            size /= 1024.0;
            idx += 1;
        }
        if idx == 0 {
            format!("{} {}", self.size, UNITS[0])
        } else {
            format!("{:.1} {}", size, UNITS[idx])
        }
    }
}

/// 数据源错误
#[derive(Debug, Clone)]
pub enum SourceError {
    InvalidUri(String),
    UnsupportedProtocol(String),
    NotFound(String),
    PermissionDenied(String),
    ConnectionFailed(String),
    Io(String),
    NotSupported(String),
}

impl std::fmt::Display for SourceError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::InvalidUri(m) => write!(f, "无效 URI: {m}"),
            Self::UnsupportedProtocol(m) => write!(f, "不支持的协议: {m}"),
            Self::NotFound(m) => write!(f, "路径不存在: {m}"),
            Self::PermissionDenied(m) => write!(f, "无权限: {m}"),
            Self::ConnectionFailed(m) => write!(f, "连接失败: {m}"),
            Self::Io(m) => write!(f, "IO 错误: {m}"),
            Self::NotSupported(m) => write!(f, "不支持的操作: {m}"),
        }
    }
}

impl std::error::Error for SourceError {}

/// 媒体源统一接口
///
/// 所有实现必须可跨线程共享（`Send + Sync`），以便刮削与播放并行工作。
pub trait MediaSource: Send + Sync {
    /// 列出目录内容
    fn list(&self, dir: &str) -> Result<Vec<SourceEntry>, SourceError>;

    /// 获取单个文件元信息
    fn stat(&self, path: &str) -> Result<SourceEntry, SourceError>;

    /// 判断文件是否存在
    fn exists(&self, path: &str) -> bool {
        self.stat(path).is_ok()
    }

    /// 读取文件的指定字节区间（用于播放器的 Range 请求与探测）
    fn read_range(&self, path: &str, offset: u64, length: usize) -> Result<Vec<u8>, SourceError>;

    /// 协议类型
    fn protocol(&self) -> Protocol;

    /// 生成可交给播放器的 URL
    fn playback_url(&self, path: &str) -> String;

    /// 递归枚举所有视频文件。
    ///
    /// 默认实现带深度限制，避免误入极深的目录树或循环链接。
    fn scan_videos(&self, root: &str, max_depth: usize) -> Vec<SourceEntry> {
        let mut out = Vec::new();
        self.scan_recursive(root, max_depth, &mut out);
        out
    }

    fn scan_recursive(&self, dir: &str, depth_left: usize, out: &mut Vec<SourceEntry>) {
        if depth_left == 0 {
            return;
        }
        let entries = match self.list(dir) {
            Ok(e) => e,
            Err(_) => return,
        };
        for entry in entries {
            if entry.is_dir {
                self.scan_recursive(&entry.path, depth_left - 1, out);
            } else if entry.is_video() {
                out.push(entry);
            }
        }
    }
}

/// 内存实现：用于单元测试与离线演示
pub struct InMemorySource {
    /// path → (内容, modified)
    files: BTreeMap<String, (Vec<u8>, u64)>,
}

impl InMemorySource {
    pub fn new() -> Self {
        Self {
            files: BTreeMap::new(),
        }
    }

    pub fn add_file(&mut self, path: &str, content: Vec<u8>) {
        let modified = SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        self.files.insert(path.to_string(), (content, modified));
    }

    pub fn add_dir(&mut self, _path: &str) {
        // 目录由文件路径推导，无需显式存储
    }
}

impl Default for InMemorySource {
    fn default() -> Self {
        Self::new()
    }
}

impl MediaSource for InMemorySource {
    fn list(&self, dir: &str) -> Result<Vec<SourceEntry>, SourceError> {
        let prefix = if dir.ends_with('/') || dir.is_empty() {
            dir.to_string()
        } else {
            format!("{dir}/")
        };

        let mut seen: BTreeMap<String, SourceEntry> = BTreeMap::new();

        for (path, (content, modified)) in &self.files {
            if !path.starts_with(&prefix) {
                continue;
            }
            let remainder = &path[prefix.len()..];
            if remainder.is_empty() {
                continue;
            }
            match remainder.split_once('/') {
                Some((child, _)) => {
                    // 子目录
                    let child_path = format!("{prefix}{child}");
                    seen.entry(child_path.clone()).or_insert(SourceEntry {
                        path: child_path,
                        is_dir: true,
                        size: 0,
                        modified: 0,
                    });
                }
                None => {
                    seen.insert(
                        path.clone(),
                        SourceEntry {
                            path: path.clone(),
                            is_dir: false,
                            size: content.len() as u64,
                            modified: *modified,
                        },
                    );
                }
            }
        }

        Ok(seen.into_values().collect())
    }

    fn stat(&self, path: &str) -> Result<SourceEntry, SourceError> {
        if let Some((content, modified)) = self.files.get(path) {
            return Ok(SourceEntry {
                path: path.to_string(),
                is_dir: false,
                size: content.len() as u64,
                modified: *modified,
            });
        }
        // 判断是否作为目录存在
        let prefix = format!("{path}/");
        if self.files.keys().any(|k| k.starts_with(&prefix)) {
            return Ok(SourceEntry {
                path: path.to_string(),
                is_dir: true,
                size: 0,
                modified: 0,
            });
        }
        Err(SourceError::NotFound(path.to_string()))
    }

    fn read_range(&self, path: &str, offset: u64, length: usize) -> Result<Vec<u8>, SourceError> {
        let (content, _) = self
            .files
            .get(path)
            .ok_or_else(|| SourceError::NotFound(path.to_string()))?;
        let start = offset as usize;
        if start > content.len() {
            return Err(SourceError::Io("偏移超出文件长度".into()));
        }
        let end = (start + length).min(content.len());
        Ok(content[start..end].to_vec())
    }

    fn protocol(&self) -> Protocol {
        Protocol::Local
    }

    fn playback_url(&self, path: &str) -> String {
        format!("mem://{path}")
    }
}

/// 带 Seek 能力的读取适配器：把 MediaSource 包装成可 Seek 的 Read
///
/// 这样播放内核（需要 `Read + Seek`）可以无缝消费远程数据。
pub struct SourceReader {
    source: Arc<dyn MediaSource>,
    path: String,
    pos: u64,
    total: u64,
}

impl SourceReader {
    pub fn new(source: Arc<dyn MediaSource>, path: &str) -> Result<Self, SourceError> {
        let stat = source.stat(path)?;
        Ok(Self {
            source,
            path: path.to_string(),
            pos: 0,
            total: stat.size,
        })
    }

    pub fn total_size(&self) -> u64 {
        self.total
    }
}

impl Read for SourceReader {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        if self.pos >= self.total {
            return Ok(0);
        }
        let want = buf.len().min((self.total - self.pos) as usize);
        let data = self
            .source
            .read_range(&self.path, self.pos, want)
            .map_err(|e| std::io::Error::new(std::io::ErrorKind::Other, e.to_string()))?;
        let n = data.len().min(buf.len());
        buf[..n].copy_from_slice(&data[..n]);
        self.pos += n as u64;
        Ok(n)
    }
}

impl Seek for SourceReader {
    fn seek(&mut self, pos: SeekFrom) -> std::io::Result<u64> {
        let new_pos = match pos {
            SeekFrom::Start(p) => p as i128,
            SeekFrom::End(delta) => self.total as i128 + delta as i128,
            SeekFrom::Current(delta) => self.pos as i128 + delta as i128,
        };
        if new_pos < 0 {
            return Err(std::io::Error::new(
                std::io::ErrorKind::InvalidInput,
                "seek 到负偏移",
            ));
        }
        self.pos = new_pos as u64;
        Ok(self.pos)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_local_path() {
        let u = SourceUri::parse("/movies/a.mkv").unwrap();
        assert_eq!(u.protocol, Protocol::Local);
        assert_eq!(u.path, "/movies/a.mkv");
    }

    #[test]
    fn parses_smb_uri() {
        let u = SourceUri::parse("smb://nas.local/share/movies/a.mkv").unwrap();
        assert_eq!(u.protocol, Protocol::Smb);
        assert_eq!(u.host, "nas.local");
        assert_eq!(u.port, None);
        assert_eq!(u.path, "/share/movies/a.mkv");
    }

    #[test]
    fn parses_uri_with_port() {
        let u = SourceUri::parse("webdav://192.168.1.10:5005/dav/x.mkv").unwrap();
        assert_eq!(u.protocol, Protocol::WebDav);
        assert_eq!(u.host, "192.168.1.10");
        assert_eq!(u.port, Some(5005));
    }

    #[test]
    fn rejects_unknown_scheme() {
        let r = SourceUri::parse("gopher://host/path");
        assert!(matches!(r, Err(SourceError::UnsupportedProtocol(_))));
    }

    #[test]
    fn rejects_empty() {
        assert!(matches!(SourceUri::parse(""), Err(SourceError::InvalidUri(_))));
        assert!(matches!(SourceUri::parse("   "), Err(SourceError::InvalidUri(_))));
    }

    #[test]
    fn roundtrips_canonical_form() {
        let u = SourceUri::parse("webdav://host:8080/dav/a.mkv").unwrap();
        let c = u.canonical();
        let back = SourceUri::parse(&c).unwrap();
        assert_eq!(u, back);
    }

    #[test]
    fn memory_source_lists_directory() {
        let mut src = InMemorySource::new();
        src.add_file("/movies/a.mkv", vec![1, 2, 3]);
        src.add_file("/movies/b.mp4", vec![4, 5]);
        src.add_file("/movies/sub/c.mkv", vec![6]);

        let entries = src.list("/movies").unwrap();
        let names: Vec<&str> = entries.iter().map(|e| e.path.as_str()).collect();
        assert!(names.contains(&"/movies/a.mkv"));
        assert!(names.contains(&"/movies/b.mp4"));
        assert!(names.contains(&"/movies/sub"));
        // 子目录内的文件不应直接出现在第一层
        assert!(!names.contains(&"/movies/sub/c.mkv"));
    }

    #[test]
    fn memory_source_scans_videos_recursively() {
        let mut src = InMemorySource::new();
        src.add_file("/m/a.mkv", vec![1]);
        src.add_file("/m/sub/b.mp4", vec![2]);
        src.add_file("/m/sub/c.srt", vec![3]); // 字幕不算视频

        let videos = src.scan_videos("/m", 4);
        let names: Vec<&str> = videos.iter().map(|e| e.path.as_str()).collect();
        assert_eq!(videos.len(), 2, "应找到 2 个视频，实际: {names:?}");
        assert!(names.contains(&"/m/a.mkv"));
        assert!(names.contains(&"/m/sub/b.mp4"));
    }

    #[test]
    fn scan_respects_depth_limit() {
        let mut src = InMemorySource::new();
        src.add_file("/m/a/b/c/deep.mkv", vec![1]);
        let shallow = src.scan_videos("/m", 2);
        assert!(shallow.is_empty(), "深度限制应阻止越界扫描");
    }

    #[test]
    fn read_range_returns_correct_slice() {
        let mut src = InMemorySource::new();
        src.add_file("/f.bin", vec![0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);

        let chunk = src.read_range("/f.bin", 3, 4).unwrap();
        assert_eq!(chunk, vec![3, 4, 5, 6]);
    }

    #[test]
    fn source_reader_supports_seek_and_read() {
        let mut src = InMemorySource::new();
        src.add_file("/f.bin", (0u8..=20).collect());

        let src_arc = Arc::new(src);
        let mut reader = SourceReader::new(src_arc, "/f.bin").unwrap();
        assert_eq!(reader.total_size(), 21);

        let mut buf = [0u8; 5];
        reader.read_exact(&mut buf).unwrap();
        assert_eq!(buf, [0, 1, 2, 3, 4]);

        reader.seek(SeekFrom::Start(10)).unwrap();
        let mut buf2 = [0u8; 3];
        reader.read_exact(&mut buf2).unwrap();
        assert_eq!(buf2, [10, 11, 12]);

        // 相对 seek
        reader.seek(SeekFrom::Current(-2)).unwrap();
        let mut buf3 = [0u8; 2];
        reader.read_exact(&mut buf3).unwrap();
        assert_eq!(buf3, [11, 12]);
    }

    #[test]
    fn source_reader_eof_returns_zero() {
        let mut src = InMemorySource::new();
        src.add_file("/f.bin", vec![1, 2]);
        let reader_arc = Arc::new(src);
        let mut reader = SourceReader::new(reader_arc, "/f.bin").unwrap();

        let mut buf = [0u8; 10];
        let n = reader.read(&mut buf).unwrap();
        assert_eq!(n, 2);
        let n2 = reader.read(&mut buf).unwrap();
        assert_eq!(n2, 0);
    }

    #[test]
    fn human_size_formatting() {
        let e = SourceEntry {
            path: "x".into(),
            is_dir: false,
            size: 1_048_576,
            modified: 0,
        };
        assert_eq!(e.human_size(), "1.0 MB");
    }

    #[test]
    fn root_uri_normalizes_trailing_slashes() {
        let smb = SourceUri::from_root("smb://nas.local/Media/Movies/").unwrap();
        assert_eq!(smb.protocol, Protocol::Smb);
        assert_eq!(smb.host, "nas.local");
        assert_eq!(smb.path, "/Media/Movies");
        assert_eq!(smb.entry_path("a.mkv"), "/Media/Movies/a.mkv");

        let root = SourceUri::from_root("/Volumes/Media/").unwrap();
        assert_eq!(root.path, "/Volumes/Media");
        assert_eq!(root.entry_path("/a.mkv"), "/Volumes/Media/a.mkv");

        let bare = SourceUri::from_root("smb://nas.local").unwrap();
        assert_eq!(bare.path, "/");
        assert_eq!(bare.entry_path("a.mkv"), "/a.mkv");
    }

    #[test]
    fn item_uri_keeps_source_identity() {
        let a = SourceUri::from_root("smb://nas-a.local/share/Movies").unwrap();
        let b = SourceUri::from_root("smb://nas-b.local/share/Movies").unwrap();
        assert_ne!(
            a.item_uri("Movie.mkv"),
            b.item_uri("Movie.mkv"),
            "不同主机上的同名文件必须是不同来源"
        );
        let local = SourceUri::from_root("/Users/x/Movies").unwrap();
        assert_eq!(local.item_uri("Movie.mkv"), "file:///Users/x/Movies/Movie.mkv");
        assert_eq!(
            a.item_uri("Movie.mkv"),
            "smb://nas-a.local/share/Movies/Movie.mkv"
        );

        let with_port = SourceUri::from_root("http://127.0.0.1:8080/dav").unwrap();
        assert_eq!(
            with_port.item_uri("x.mkv"),
            "https://127.0.0.1:8080/dav/x.mkv",
            "canonical 使用协议默认 scheme，端口仍保留"
        );
        assert_eq!(with_port.playback_url_for("x.mkv"), "http://127.0.0.1:8080/dav/x.mkv");
    }

    #[test]
    fn playback_url_differs_between_local_and_remote() {
        let local = SourceUri::from_root("/tmp/fixtures").unwrap();
        assert_eq!(
            local.playback_url_for("a.mkv"),
            "file:///tmp/fixtures/a.mkv"
        );
        let ftp = SourceUri::from_root("ftp://host.example/media").unwrap();
        assert_eq!(ftp.playback_url_for("a.mkv"), "ftp://host.example/media/a.mkv");
        let https = SourceUri::from_root("https://cdn.example/media").unwrap();
        assert_eq!(https.playback_url_for("a.mp4"), "https://cdn.example/media/a.mp4");
    }
}
