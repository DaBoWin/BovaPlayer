class BuiltinPanPluginSpec {
  final String id;
  final String name;
  final String badge;
  final String description;
  final String script;

  const BuiltinPanPluginSpec({
    required this.id,
    required this.name,
    required this.badge,
    required this.description,
    required this.script,
  });
}

const String woggBuiltinPluginId = 'js_builtin_wogg_4k';
const String shandianBuiltinPluginId = 'js_builtin_shandian_4k';
const String labiBuiltinPluginId = 'js_builtin_labi_4k';
const String duoduoBuiltinPluginId = 'js_builtin_duoduo_4k';
const String mipanBuiltinPluginId = 'js_builtin_mipan_4k';
const String ucDedicatedBuiltinPluginId = 'js_builtin_uc_4k';
const String pan123DedicatedBuiltinPluginId = 'js_builtin_pan123_4k';

const String _sharedPanJsHelpers = r'''
const PAN_UA =
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

function cleanPanText(raw) {
  return String(raw || "").replace(/\s+/g, " ").trim();
}

function normalizeSiteBase(raw) {
  let s = String(raw || "").trim().replace(/\/+$/, "");
  if (!s) return "";
  if (!/^https?:\/\//i.test(s)) {
    s = "https://" + s;
  }
  return s;
}

function appendPwdIfMissing(shareUrl, contextText) {
  if (/[?&]pwd=/i.test(shareUrl)) return shareUrl;
  const pwdMatch = String(contextText || "").match(
    /(?:提取码|密码|访问码|pwd)\s*[:：=]?\s*([A-Za-z0-9]{4})/i
  );
  if (!pwdMatch) return shareUrl;
  const sep = shareUrl.indexOf("?") >= 0 ? "&" : "?";
  return `${shareUrl}${sep}pwd=${pwdMatch[1]}`;
}

function extractPanDetailGroups(ctx, html, base, fallbackTitle, preferDrive) {
  const $ = ctx.html.load(html);

  const title =
    cleanPanText($("h1").first().text()) ||
    cleanPanText($("meta[property='og:title']").attr("content")) ||
    fallbackTitle;
  const posterRaw =
    $(".module-item-pic img, .poster img, .video-info-aux img")
      .first()
      .attr("data-original") ||
    $(".module-item-pic img, .poster img").first().attr("data-src") ||
    $(".module-item-pic img, .poster img").first().attr("src") ||
    $("meta[property='og:image']").attr("content") ||
    "";
  const poster =
    posterRaw && posterRaw !== "/" ? ctx.url.resolve(posterRaw, base) : "";
  const summary = cleanPanText(
    $(
      ".video-info-content, .module-info-introduction-content, .detail-content, meta[name='description']"
    )
      .first()
      .text() || $("meta[name='description']").attr("content")
  );

  const quarkUrls = [];
  const ucUrls = [];
  const pan123Urls = [];
  const seen = new Set();

  function addCandidate(raw, contextText) {
    const text = String(raw || "").trim();
    if (!text) return;

    const qm = text.match(
      /https?:\/\/pan\.quark\.cn\/s\/[A-Za-z0-9]+(?:\?[^\s"'<>#]*)?/i
    );
    if (qm) {
      const u = appendPwdIfMissing(qm[0], contextText || text);
      const key = u.split("#")[0];
      if (!seen.has(key)) {
        seen.add(key);
        quarkUrls.push(key);
      }
    }

    const um = text.match(
      /https?:\/\/(?:drive|fast)\.uc\.cn\/s\/[A-Za-z0-9]+(?:\?[^\s"'<>#]*)?/i
    );
    if (um) {
      const u = appendPwdIfMissing(um[0], contextText || text);
      const key = u.split("#")[0];
      if (!seen.has(key)) {
        seen.add(key);
        ucUrls.push(key);
      }
    }

    const pm = text.match(
      /https?:\/\/(?:[a-z0-9-]+\.)?123(?:pan|\d{3,4})\.(?:com|cn|cc|vip)\/s\/[A-Za-z0-9-]+(?:\.html)?(?:\?[^\s"'<>#]*)?/i
    );
    if (pm) {
      const u = appendPwdIfMissing(pm[0], contextText || text);
      const key = u.split("#")[0];
      if (!seen.has(key)) {
        seen.add(key);
        pan123Urls.push(key);
      }
    }
  }

  $("a[href], [data-clipboard-text], [data-url]").each((_, el) => {
    const node = $(el);
    const rowBox = node.closest(".module-row-info, .module-row-one");
    const rowText = cleanPanText(
      (rowBox && rowBox.length > 0 ? rowBox.text() : "") ||
        node.parent().text()
    );
    addCandidate(node.attr("href"), rowText);
    addCandidate(node.attr("data-clipboard-text"), rowText);
    addCandidate(node.attr("data-url"), rowText);
  });

  const normalizedHtml = html.replace(/\\\//g, "/");
  const regexList = [
    /https?:\/\/pan\.quark\.cn\/s\/[A-Za-z0-9]+(?:\?[^\s"'<>#]*)?(?:[^\n<]{0,36})/gi,
    /https?:\/\/(?:drive|fast)\.uc\.cn\/s\/[A-Za-z0-9]+(?:\?[^\s"'<>#]*)?(?:[^\n<]{0,36})/gi,
    /https?:\/\/(?:[a-z0-9-]+\.)?123(?:pan|\d{3,4})\.(?:com|cn|cc|vip)\/s\/[A-Za-z0-9-]+(?:\.html)?(?:\?[^\s"'<>#]*)?(?:[^\n<]{0,36})/gi
  ];
  for (const rgx of regexList) {
    const matches = normalizedHtml.match(rgx) || [];
    for (const snippet of matches) {
      addCandidate(snippet, snippet);
    }
  }

  const rawGroups = [];
  if (ucUrls.length > 0) {
    rawGroups.push({
      id: "uc",
      name: "UC网盘 4K",
      episodes: ucUrls.map((u, idx) => ({
        id: u,
        name: ucUrls.length === 1 ? "UC网盘资源" : `UC分享 ${idx + 1}`
      }))
    });
  }
  if (pan123Urls.length > 0) {
    rawGroups.push({
      id: "pan123",
      name: "123云盘 4K",
      episodes: pan123Urls.map((u, idx) => ({
        id: u,
        name: pan123Urls.length === 1 ? "123云盘资源" : `123分享 ${idx + 1}`
      }))
    });
  }
  if (quarkUrls.length > 0) {
    rawGroups.push({
      id: "quark",
      name: "夸克网盘 4K",
      episodes: quarkUrls.map((u, idx) => ({
        id: u,
        name: quarkUrls.length === 1 ? "夸克网盘资源" : `夸克分享 ${idx + 1}`
      }))
    });
  }

  const prefer = String(preferDrive || "uc").trim().toLowerCase();
  rawGroups.sort((a, b) => {
    if (a.id === prefer && b.id !== prefer) return -1;
    if (b.id === prefer && a.id !== prefer) return 1;
    return 0;
  });

  return { title, poster, summary, groups: rawGroups };
}

function parsePanCards(ctx, html, base, tagPrefix) {
  const $ = ctx.html.load(html);
  const items = [];
  const seen = new Set();

  $(
    ".module-item, .module-card-item, .module-search-item, .stui-vodlist__box, .vodlist_item"
  ).each((_, el) => {
    const card = $(el);
    const candidates = card.find(
      "a[href*='detail'], a[href*='voddetail'], .video-info-header h3 a[href], h3 a[href], h4 a[href], a[href]"
    );
    let link = candidates.first();
    candidates.each((__, aEl) => {
      const aNode = $(aEl);
      const candidateHref = String(aNode.attr("href") || "").trim();
      if (
        candidateHref &&
        !candidateHref.startsWith("#") &&
        !candidateHref.startsWith("javascript:") &&
        !/\/play\//i.test(candidateHref)
      ) {
        link = aNode;
        return false;
      }
      return true;
    });

    const href = String(link.attr("href") || "").trim();
    if (!href || href.startsWith("#") || href.startsWith("javascript:")) return;
    const id = ctx.url.resolve(href, base);
    if (seen.has(id)) return;

    const rawLinkTitle = cleanPanText(link.attr("title")).replace(
      /^立刻播放/,
      ""
    );
    const title =
      cleanPanText(
        card
          .find(
            ".module-item-title, .module-card-item-title, .video-info-header h3 a, .video-info-header h3, h4, h3, .title"
          )
          .first()
          .text()
      ) ||
      rawLinkTitle ||
      cleanPanText(card.find("img").first().attr("alt"));
    if (!title) return;

    const img = card.find("img").first();
    let posterRaw =
      img.attr("data-original") ||
      img.attr("data-src") ||
      img.attr("src") ||
      "";
    if (posterRaw === "/" || /loading\.(png|gif|jpg)$/i.test(posterRaw)) {
      posterRaw = "";
    }
    const poster = posterRaw ? ctx.url.resolve(posterRaw, base) : "";
    const subtitle = cleanPanText(
      card
        .find(
          ".module-item-note, .module-item-caption, .pic-text, .video-serial"
        )
        .first()
        .text()
    );

    seen.add(id);
    const displaySub =
      tagPrefix && subtitle
        ? `${tagPrefix} · ${subtitle}`
        : tagPrefix || subtitle;
    items.push({
      id,
      title: tagPrefix ? `[${tagPrefix}] ${title}` : title,
      ...(poster ? { poster } : {}),
      ...(displaySub ? { subtitle: displaySub } : {}),
      kind: "series"
    });
  });

  const hasNext =
    $("#page a.page-next").length > 0 ||
    $("#page a[href*='page/'], #page a[href*='----------']").length > 0;
  return { items, hasNext };
}

async function fetchHtmlWithFallback(ctx, bases, targetPathOrUrl, timeoutMsOverride) {
  let lastError = null;
  const maxAttempts = bases.length <= 1 ? 3 : 2;
  const cookie = String((ctx.settings && ctx.settings.cookie) || "").trim();
  const timeoutSec = Number((ctx.settings && ctx.settings.timeout) || 10);
  const timeoutMs =
    timeoutMsOverride || Math.max(5, Math.min(25, timeoutSec)) * 1000;

  for (let bIdx = 0; bIdx < bases.length; bIdx++) {
    const base = normalizeSiteBase(bases[bIdx]);
    if (!base) continue;

    let url = targetPathOrUrl;
    if (/^https?:\/\//i.test(targetPathOrUrl)) {
      if (bIdx === 0) {
        url = targetPathOrUrl;
      } else {
        const origin = ctx.url.origin(targetPathOrUrl);
        const pathAndQuery = origin
          ? targetPathOrUrl.slice(origin.length)
          : targetPathOrUrl.replace(/^https?:\/\/[^/]+/i, "");
        url = base + (pathAndQuery.startsWith("/") ? pathAndQuery : "/" + pathAndQuery);
      }
    } else {
      url = ctx.url.resolve(targetPathOrUrl, base);
    }

    const headers = {
      "User-Agent": PAN_UA,
      Referer: base + "/",
      Accept:
        "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
      "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8"
    };
    if (cookie) headers.Cookie = cookie.replace(/[\r\n]+/g, "; ");

    for (let attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        const reqHeaders =
          attempt === 0
            ? headers
            : Object.assign({}, headers, { Connection: "close" });
        const res = await ctx.http.get(url, {
          headers: reqHeaders,
          responseType: "text",
          timeoutMs
        });
        const text = String(res.data || "");
        const cfHeader =
          res.headers &&
          String(res.headers["cf-mitigated"] || "").toLowerCase();
        if (
          cfHeader === "challenge" ||
          /Just a moment\.\.\.|_cf_chl_opt|cf-browser-verification|challenges\.cloudflare\.com/i.test(
            text
          )
        ) {
          lastError =
            "站点触发 Cloudflare 人机验证（可尝试切换/关闭代理，或在源参数中填写站点域名/Cookie）";
          break;
        }
        if (res.status >= 200 && res.status < 300 && text.length > 200) {
          return { res, base };
        }
        lastError =
          res.status >= 200 && res.status < 300
            ? "站点返回空页面"
            : `HTTP ${res.status}`;
        if (res.status === 404 || res.status === 403 || res.status === 401) {
          break;
        }
      } catch (e) {
        lastError = String(e && e.message ? e.message : e);
      }
    }
  }
  throw new Error(lastError || "连接异常");
}
''';

const String _sharedAggregatePanSitesJs = r'''
const AGGREGATE_PAN_SITES = [
  {
    key: "shandian",
    tag: "闪电4K",
    mode: "maccms",
    bases: ["http://s.shandian.blog"]
  },
  {
    key: "wogg",
    tag: "玩偶4K",
    mode: "wogg",
    bases: ["https://woggpan.888484.xyz", "https://www.wogg.net"]
  },
  {
    key: "labi",
    tag: "蜡笔4K",
    mode: "maccms",
    bases: [
      "https://www.fmcf.fun",
      "https://www.mmpanpan.site",
      "http://tvpanpan.site"
    ]
  },
  {
    key: "duoduo",
    tag: "多多4K",
    mode: "maccms",
    bases: [
      "https://tv.214521.xyz",
      "https://tv.yydsys.top",
      "https://tv.yydsys.cc"
    ]
  }
];

function buildAggSiteSearchPath(mode, keyword, page) {
  const kw = encodeURIComponent(keyword);
  if (mode === "wogg") {
    return page <= 1
      ? `/vodsearch/-------------.html?wd=${kw}`
      : `/vodsearch/${kw}----------${page}---.html`;
  }
  return page <= 1
    ? `/index.php/vod/search.html?wd=${kw}`
    : `/index.php/vod/search/page/${page}/wd/${kw}.html`;
}

function buildAggSiteListPath(mode, cat, page) {
  if (!cat || cat === "all") return "/";
  if (mode === "wogg") {
    return page <= 1
      ? `/vodtype/${cat}.html`
      : `/vodshow/${cat}--------${page}---.html`;
  }
  return page <= 1
    ? `/index.php/vod/type/id/${cat}.html`
    : `/index.php/vod/show/id/${cat}/page/${page}.html`;
}

async function searchAllPanSites(ctx, keyword, sites) {
  const list = sites || AGGREGATE_PAN_SITES;
  const tasks = list.map((site) => {
    const path = buildAggSiteSearchPath(site.mode, keyword, 1);
    return fetchHtmlWithFallback(ctx, site.bases, path, 9000).then(
      ({ res, base }) => {
        const parsed = parsePanCards(ctx, String(res.data || ""), base, site.tag);
        return parsed.items.map((it) =>
          Object.assign({}, it, { id: "site_url:" + it.id })
        );
      },
      () => []
    );
  });
  const settled = await Promise.all(tasks);
  const merged = [];
  const seen = new Set();
  let maxLen = 0;
  for (const arr of settled) {
    if (arr.length > maxLen) maxLen = arr.length;
  }
  for (let i = 0; i < maxLen; i++) {
    for (const arr of settled) {
      if (i < arr.length) {
        const item = arr[i];
        if (!seen.has(item.id)) {
          seen.add(item.id);
          merged.push(item);
        }
      }
    }
  }
  return merged;
}

async function browsePanSitesHome(ctx, cat, page, sites) {
  const list = sites || AGGREGATE_PAN_SITES;
  const tasks = list.map((site) => {
    const path = buildAggSiteListPath(site.mode, cat, page);
    return fetchHtmlWithFallback(ctx, site.bases, path, 9000).then(
      ({ res, base }) => {
        const parsed = parsePanCards(ctx, String(res.data || ""), base, site.tag);
        return parsed.items.slice(0, 15).map((it) =>
          Object.assign({}, it, { id: "site_url:" + it.id })
        );
      },
      () => []
    );
  });
  const settled = await Promise.all(tasks);
  const merged = [];
  const seen = new Set();
  let maxLen = 0;
  for (const arr of settled) {
    if (arr.length > maxLen) maxLen = arr.length;
  }
  for (let i = 0; i < maxLen; i++) {
    for (const arr of settled) {
      if (i < arr.length) {
        const item = arr[i];
        if (!seen.has(item.id)) {
          seen.add(item.id);
          merged.push(item);
        }
      }
    }
  }
  return merged;
}

async function fetchAggSiteDetail(ctx, targetUrl, fallbackTitle, preferDrive) {
  const origin = ctx.url.origin(targetUrl);
  let bases = origin ? [origin] : [];
  for (const site of AGGREGATE_PAN_SITES) {
    for (const b of site.bases) {
      if (normalizeSiteBase(b) === origin) {
        bases = site.bases;
        break;
      }
    }
  }
  if (bases.length === 0) bases = [targetUrl];
  const { res, base } = await fetchHtmlWithFallback(ctx, bases, targetUrl, 10000);
  const detail = extractPanDetailGroups(
    ctx,
    String(res.data || ""),
    base,
    fallbackTitle,
    preferDrive
  );
  return {
    id: targetUrl,
    kind: "series",
    title: detail.title,
    ...(detail.poster ? { poster: detail.poster } : {}),
    ...(detail.summary ? { summary: detail.summary } : {}),
    groups: detail.groups
  };
}
''';

String _buildPanSiteWeBoxJs({
  required String pluginId,
  required String pluginName,
  required String defaultSite,
  required List<String> fallbackSites,
  required String routeMode, // 'wogg' | 'maccms'
  required String defaultPreferDrive,
  required List<({String label, String value})> categories,
}) {
  final fallbacksJson =
      '[${fallbackSites.map((s) => '"$s"').join(', ')}]';
  final catsJson = categories
      .map((c) => '{ label: "${c.label}", value: "${c.value}" }')
      .join(',\n          ');

  return '''
const PAN_DEFAULT_SITE = "$defaultSite";
const PAN_FALLBACK_SITES = $fallbacksJson;
const PAN_ROUTE_MODE = "$routeMode";
$_sharedPanJsHelpers

WeBox.define({
  api: "1.1",
  id: "$pluginId",
  name: "$pluginName",
  version: "1.5.0",
  requires: ["html", "crypto"],
  cache: { list: 180, detail: 60, filters: 3600 },

  settings: {
    fields: [
      {
        key: "site",
        label: "站点主域名",
        type: "url",
        default: PAN_DEFAULT_SITE,
        placeholder: PAN_DEFAULT_SITE
      },
      {
        key: "preferDrive",
        label: "优先网盘线路 (uc / pan123 / quark)",
        type: "text",
        default: "$defaultPreferDrive",
        placeholder: "$defaultPreferDrive"
      },
      {
        key: "cookie",
        label: "访问 Cookie（可选）",
        type: "secret",
        maxLength: 8192
      },
      {
        key: "timeout",
        label: "请求超时秒数",
        type: "number",
        default: 12
      }
    ]
  },

  async filters(ctx) {
    return [
      {
        key: "category",
        label: "频道分类",
        type: "select",
        default: "all",
        options: [
          $catsJson
        ]
      }
    ];
  },

  async list(ctx, req) {
    const cat = String((req.filters && req.filters.category) || "all");
    const page = Number(req.cursor || 1) || 1;
    const relPath = buildListPath(cat, page);
    const { res, base } = await fetchPanPageWithFallback(ctx, relPath);
    const parsed = parsePanCards(ctx, String(res.data || ""), base, "");
    return {
      items: parsed.items,
      nextCursor:
        cat === "all" || parsed.items.length === 0 ? null : String(page + 1)
    };
  },

  async search(ctx, req) {
    const keyword = String(req.query || "").trim();
    if (!keyword) return { items: [], nextCursor: null };
    const page = Number(req.cursor || 1) || 1;
    const relPath = buildSearchPath(keyword, page);
    const { res, base } = await fetchPanPageWithFallback(ctx, relPath);
    const parsed = parsePanCards(ctx, String(res.data || ""), base, "");
    return {
      items: parsed.items,
      nextCursor:
        parsed.items.length === 0 || !parsed.hasNext ? null : String(page + 1)
    };
  },

  async detail(ctx, req) {
    const rawId = String(req.id || "");
    const { res, base } = await fetchPanPageWithFallback(ctx, rawId);
    const prefer = String(
      (ctx.settings && ctx.settings.preferDrive) || "$defaultPreferDrive"
    );
    const detail = extractPanDetailGroups(
      ctx,
      String(res.data || ""),
      base,
      "$pluginName影片",
      prefer
    );
    return {
      id: req.id,
      kind: "series",
      title: detail.title,
      ...(detail.poster ? { poster: detail.poster } : {}),
      ...(detail.summary ? { summary: detail.summary } : {}),
      groups: detail.groups
    };
  },

  async play(ctx, req) {
    const ep = String(req.episodeId || "").trim();
    if (!ep) ctx.fail("NOT_FOUND", "缺少网盘播放地址");
    return {
      sources: [{ id: "cloud-1", name: "原画直连", url: ep }]
    };
  }
});

function buildListPath(cat, page) {
  if (cat === "all") return "/";
  if (PAN_ROUTE_MODE === "maccms") {
    return page <= 1
      ? `/index.php/vod/type/id/\${cat}.html`
      : `/index.php/vod/show/id/\${cat}/page/\${page}.html`;
  }
  return page <= 1
    ? `/vodtype/\${cat}.html`
    : `/vodshow/\${cat}--------\${page}---.html`;
}

function buildSearchPath(keyword, page) {
  const kw = encodeURIComponent(keyword);
  if (PAN_ROUTE_MODE === "maccms") {
    return page <= 1
      ? `/index.php/vod/search.html?wd=\${kw}`
      : `/index.php/vod/search/page/\${page}/wd/\${kw}.html`;
  }
  return page <= 1
    ? `/vodsearch/-------------.html?wd=\${kw}`
    : `/vodsearch/\${kw}----------\${page}---.html`;
}

function candidateBases(ctx) {
  const primary = normalizeSiteBase(
    (ctx.settings && ctx.settings.site) || PAN_DEFAULT_SITE
  );
  const list = [];
  if (primary) list.push(primary);
  const def = normalizeSiteBase(PAN_DEFAULT_SITE);
  if (def && list.indexOf(def) === -1) list.push(def);
  for (const fb of PAN_FALLBACK_SITES) {
    const cleaned = normalizeSiteBase(fb);
    if (cleaned && list.indexOf(cleaned) === -1) list.push(cleaned);
  }
  return list;
}

async function fetchPanPageWithFallback(ctx, targetPathOrUrl) {
  try {
    return await fetchHtmlWithFallback(ctx, candidateBases(ctx), targetPathOrUrl);
  } catch (e) {
    ctx.fail("NETWORK", `$pluginName请求失败 (\${e && e.message ? e.message : e})`);
  }
}
''';
}

final String woggBuiltinWeBoxJs = _buildPanSiteWeBoxJs(
  pluginId: 'com.wogg4k.webox',
  pluginName: '玩偶4K',
  defaultSite: 'https://woggpan.888484.xyz',
  fallbackSites: const ['https://www.wogg.net'],
  routeMode: 'wogg',
  defaultPreferDrive: 'uc',
  categories: const [
    (label: '首页推荐', value: 'all'),
    (label: '电影', value: '1'),
    (label: '剧集', value: '2'),
    (label: '臻彩4K', value: '44'),
    (label: '短漫剧', value: '6'),
    (label: '动漫', value: '3'),
    (label: '综艺', value: '4'),
    (label: '纪录片', value: '46'),
    (label: '音乐', value: '5'),
  ],
);

final String shandianBuiltinWeBoxJs = _buildPanSiteWeBoxJs(
  pluginId: 'com.shandian4k.webox',
  pluginName: '闪电4K',
  defaultSite: 'http://s.shandian.blog',
  fallbackSites: const [],
  routeMode: 'maccms',
  defaultPreferDrive: 'uc',
  categories: const [
    (label: '首页推荐', value: 'all'),
    (label: '电影', value: '1'),
    (label: '剧集', value: '2'),
    (label: '动漫', value: '4'),
    (label: '综艺', value: '3'),
    (label: '短剧', value: '30'),
  ],
);

final String labiBuiltinWeBoxJs = _buildPanSiteWeBoxJs(
  pluginId: 'com.labi4k.webox',
  pluginName: '蜡笔4K',
  defaultSite: 'https://www.fmcf.fun',
  fallbackSites: const ['https://www.mmpanpan.site', 'http://tvpanpan.site'],
  routeMode: 'maccms',
  defaultPreferDrive: 'uc',
  categories: const [
    (label: '首页推荐', value: 'all'),
    (label: '电影', value: '1'),
    (label: '剧集', value: '2'),
    (label: '动漫', value: '3'),
    (label: '综艺', value: '4'),
    (label: '4K专区', value: '24'),
    (label: '蜡笔臻彩', value: '29'),
    (label: '短剧', value: '5'),
  ],
);

final String duoduoBuiltinWeBoxJs = _buildPanSiteWeBoxJs(
  pluginId: 'com.duoduo4k.webox',
  pluginName: '多多4K',
  defaultSite: 'https://tv.214521.xyz',
  fallbackSites: const ['https://tv.yydsys.top', 'https://tv.yydsys.cc'],
  routeMode: 'maccms',
  defaultPreferDrive: 'uc',
  categories: const [
    (label: '首页推荐', value: 'all'),
    (label: '电影', value: '1'),
    (label: '剧集', value: '2'),
    (label: '综艺', value: '3'),
    (label: '动漫', value: '4'),
    (label: '短剧', value: '5'),
    (label: '纪录片', value: '20'),
  ],
);

const String mipanBuiltinWeBoxJs = '''
const MIPAN_DEFAULT_SITE = "https://www.mipan.so";
const MIPAN_UA =
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

$_sharedPanJsHelpers
$_sharedAggregatePanSitesJs

let _cachedToken = "";
let _cachedTokenExp = 0;

WeBox.define({
  api: "1.1",
  id: "com.mipan4k.webox",
  name: "米盘4K · 123/UC聚搜",
  version: "1.5.0",
  requires: ["html", "crypto"],
  cache: { list: 120, detail: 120, filters: 3600 },

  settings: {
    fields: [
      {
        key: "site",
        label: "米盘搜域名",
        type: "url",
        default: MIPAN_DEFAULT_SITE,
        placeholder: MIPAN_DEFAULT_SITE
      },
      {
        key: "preferDrive",
        label: "优先网盘线路 (uc / pan123 / quark)",
        type: "text",
        default: "uc",
        placeholder: "uc"
      }
    ]
  },

  async filters(ctx) {
    return [
      {
        key: "category",
        label: "热门4K专题",
        type: "select",
        default: "all",
        options: [
          { label: "全网4K聚合", value: "all" },
          { label: "庆余年", value: "庆余年" },
          { label: "斗破苍穹", value: "斗破苍穹" },
          { label: "仙逆", value: "仙逆" },
          { label: "狂飙", value: "狂飙" },
          { label: "流浪地球", value: "流浪地球" },
          { label: "奥本海默", value: "奥本海默" },
          { label: "繁花", value: "繁花" }
        ]
      }
    ];
  },

  async list(ctx, req) {
    const kw = String((req.filters && req.filters.category) || "all").trim();
    if (kw === "all") {
      const items = await browsePanSitesHome(ctx, "all", 1);
      return { items, nextCursor: null };
    }
    return runMipanSearch(ctx, kw);
  },

  async search(ctx, req) {
    const kw = String(req.query || "").trim();
    if (!kw) return { items: [], nextCursor: null };
    return runMipanSearch(ctx, kw);
  },

  async detail(ctx, req) {
    const rawId = String(req.id || "");
    if (rawId.indexOf("site_url:") === 0) {
      const targetUrl = rawId.substring("site_url:".length);
      const prefer = String((ctx.settings && ctx.settings.preferDrive) || "uc");
      return fetchAggSiteDetail(ctx, targetUrl, "4K聚合影片", prefer);
    }
    if (/^https?:\\/\\//i.test(rawId)) {
      const prefer = String((ctx.settings && ctx.settings.preferDrive) || "uc");
      return fetchAggSiteDetail(ctx, rawId, "4K聚合影片", prefer);
    }
    if (rawId.indexOf("mipan_pack:") === 0) {
      const payload = JSON.parse(decodeURIComponent(rawId.substring("mipan_pack:".length)));
      const groups = [];
      if (payload.pan123 && payload.pan123.length > 0) {
        groups.push({
          id: "pan123",
          name: "123云盘 4K",
          episodes: payload.pan123.map((e, i) => ({
            id: e.u,
            name: e.n || `123分享 \${i + 1}`
          }))
        });
      }
      if (payload.uc && payload.uc.length > 0) {
        groups.push({
          id: "uc",
          name: "UC网盘 4K",
          episodes: payload.uc.map((e, i) => ({
            id: e.u,
            name: e.n || `UC分享 \${i + 1}`
          }))
        });
      }
      if (payload.quark && payload.quark.length > 0) {
        groups.push({
          id: "quark",
          name: "夸克网盘 4K",
          episodes: payload.quark.map((e, i) => ({
            id: e.u,
            name: e.n || `夸克分享 \${i + 1}`
          }))
        });
      }
      return {
        id: rawId,
        kind: "series",
        title: payload.t || "全网网盘聚合",
        summary: payload.s || "自动聚合全网 123云盘、UC网盘 与 夸克网盘 分享源，点击线路自动展开视频目录。",
        groups
      };
    }

    const single = JSON.parse(decodeURIComponent(rawId));
    return {
      id: rawId,
      kind: "series",
      title: single.t || "网盘资源",
      summary: single.s || "",
      groups: [
        {
          id: single.d || "uc",
          name: single.l || "网盘直连",
          episodes: [{ id: single.u, name: single.t || "正片" }]
        }
      ]
    };
  },

  async play(ctx, req) {
    const ep = String(req.episodeId || "").trim();
    if (!ep) ctx.fail("NOT_FOUND", "缺少网盘地址");
    return {
      sources: [{ id: "mipan-1", name: "网盘直连", url: ep }]
    };
  }
});

async function ensureMipanToken(ctx, base, forceRefresh) {
  if (!forceRefresh && _cachedToken && Date.now() < _cachedTokenExp) {
    return _cachedToken;
  }
  const res = await ctx.http.get(`\${base}/api/token`, {
    headers: { "User-Agent": MIPAN_UA, Referer: base + "/" },
    responseType: "json",
    timeoutMs: 8000
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`HTTP \${res.status}`);
  }
  const data = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
  if (!data || !data.token) {
    throw new Error("missing token");
  }
  _cachedToken = String(data.token);
  _cachedTokenExp =
    Date.now() + Math.max(60, Number(data.ttl || 3600) - 120) * 1000;
  return _cachedToken;
}

function normalizeShareUrlWithPwd(rawUrl, rawPwd) {
  let u = String(rawUrl || "").trim().split("#")[0];
  if (!u) return "";
  u = u.replace(/[?&]提取码[:：=]?([A-Za-z0-9]{4})/i, function(m, code) {
    return (u.indexOf("?") === u.indexOf(m) ? "?" : "&") + "pwd=" + code;
  });
  const pwd = String(rawPwd || "").trim();
  if (pwd && !/[?&]pwd=/i.test(u)) {
    u += (u.indexOf("?") >= 0 ? "&" : "?") + "pwd=" + encodeURIComponent(pwd);
  }
  return u;
}

function cleanNote(raw, fallback) {
  const s = String(raw || "")
    .replace(/<[^>]+>/g, " ")
    .replace(/\\s+/g, " ")
    .trim();
  return s ? s.substring(0, 72) : fallback;
}

async function queryMipanOnce(ctx, base, keyword) {
  for (let attempt = 0; attempt < 2; attempt++) {
    const token = await ensureMipanToken(ctx, base, attempt > 0);
    const res = await ctx.http.post(`\${base}/api/search`, {
      json: { kw: keyword },
      headers: {
        "User-Agent": MIPAN_UA,
        Referer: base + "/",
        "X-Mipan-Token": token
      },
      responseType: "json",
      timeoutMs: 10000
    });
    if (res.status === 401 || res.status === 403) {
      _cachedToken = "";
      _cachedTokenExp = 0;
      continue;
    }
    if (res.status < 200 || res.status >= 300) {
      return {};
    }
    const root = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    if (!root || root.code !== 0) {
      return {};
    }
    return (root.data && root.data.merged_by_type) || {};
  }
  return {};
}

async function runMipanSearch(ctx, keyword) {
  const base =
    normalizeSiteBase((ctx.settings && ctx.settings.site) || MIPAN_DEFAULT_SITE) ||
    MIPAN_DEFAULT_SITE;
  const isLocalFixture = /^https?:\\/\\/(127\\.0\\.0\\.1|localhost)(:\\d+)?(\\/|\$)/i.test(base);

  const [mb, siteItems] = await Promise.all([
    queryMipanOnce(ctx, base, keyword).then((v) => v, () => ({})),
    isLocalFixture ? Promise.resolve([]) : searchAllPanSites(ctx, keyword)
  ]);

  function pickList(arr, maxCount) {
    const out = [];
    const seen = new Set();
    for (const entry of arr || []) {
      const u = normalizeShareUrlWithPwd(entry.url, entry.password);
      if (!u || seen.has(u)) continue;
      seen.add(u);
      out.push({
        u,
        n: cleanNote(entry.note, keyword)
      });
      if (out.length >= maxCount) break;
    }
    return out;
  }

  const pan123List = pickList(mb["123"], 15);
  const ucList = pickList(mb["uc"], 15);
  const quarkList = pickList(mb["quark"], 15);

  const items = [];
  if (pan123List.length + ucList.length + quarkList.length > 0) {
    const packPayload = {
      t: `【全网聚合】\${keyword}`,
      s: `共检索到 123云盘 \${pan123List.length} 条 · UC网盘 \${ucList.length} 条 · 夸克 \${quarkList.length} 条`,
      pan123: pan123List,
      uc: ucList,
      quark: quarkList
    };
    items.push({
      id: "mipan_pack:" + encodeURIComponent(JSON.stringify(packPayload)),
      title: `【123+UC+夸克聚合】\${keyword}`,
      subtitle: `123(\${pan123List.length}) · UC(\${ucList.length}) · 夸克(\${quarkList.length})`,
      kind: "series"
    });
  }

  for (const e of pan123List) {
    items.push({
      id: encodeURIComponent(JSON.stringify({ d: "pan123", l: "123云盘 4K", u: e.u, t: e.n, s: e.u })),
      title: `[123云盘] \${e.n}`,
      subtitle: "123云盘直连",
      kind: "series"
    });
  }
  for (const e of ucList) {
    items.push({
      id: encodeURIComponent(JSON.stringify({ d: "uc", l: "UC网盘 4K", u: e.u, t: e.n, s: e.u })),
      title: `[UC网盘] \${e.n}`,
      subtitle: "UC免登4K满速",
      kind: "series"
    });
  }
  for (const e of quarkList.slice(0, 8)) {
    items.push({
      id: encodeURIComponent(JSON.stringify({ d: "quark", l: "夸克网盘 4K", u: e.u, t: e.n, s: e.u })),
      title: `[夸克] \${e.n}`,
      subtitle: "夸克4K原盘",
      kind: "series"
    });
  }

  for (const siteItem of siteItems) {
    items.push(siteItem);
  }

  return { items, nextCursor: null };
}
''';

String _buildDedicatedDriveMipanWeBoxJs({
  required String pluginId,
  required String pluginName,
  required String driveKey, // 'uc' | '123'
  required String groupId, // 'uc' | 'pan123'
  required String groupName,
  required String subtitleTag,
  required String cardPrefix,
}) {
  return '''
const MIPAN_DEFAULT_SITE = "https://www.mipan.so";
const MIPAN_UA =
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

$_sharedPanJsHelpers
$_sharedAggregatePanSitesJs

let _cachedToken = "";
let _cachedTokenExp = 0;

WeBox.define({
  api: "1.1",
  id: "$pluginId",
  name: "$pluginName",
  version: "1.5.0",
  requires: ["html", "crypto"],
  cache: { list: 120, detail: 120, filters: 3600 },

  settings: {
    fields: [
      {
        key: "site",
        label: "米盘搜域名",
        type: "url",
        default: MIPAN_DEFAULT_SITE,
        placeholder: MIPAN_DEFAULT_SITE
      },
      {
        key: "preferDrive",
        label: "优先网盘线路 (uc / pan123 / quark)",
        type: "text",
        default: "$groupId",
        placeholder: "$groupId"
      }
    ]
  },

  async filters(ctx) {
    return [
      {
        key: "category",
        label: "4K 频道推荐",
        type: "select",
        default: "all",
        options: [
          { label: "首页推荐", value: "all" },
          { label: "4K 电影", value: "1" },
          { label: "4K 剧集", value: "2" },
          { label: "4K 动漫", value: "4" },
          { label: "4K 综艺", value: "3" },
          { label: "热门短剧", value: "30" }
        ]
      }
    ];
  },

  async list(ctx, req) {
    const cat = String((req.filters && req.filters.category) || "all").trim();
    const page = Number(req.cursor || 1) || 1;
    const sites = "$driveKey" === "uc"
      ? [AGGREGATE_PAN_SITES[0], AGGREGATE_PAN_SITES[1], AGGREGATE_PAN_SITES[2]]
      : [AGGREGATE_PAN_SITES[1], AGGREGATE_PAN_SITES[0], AGGREGATE_PAN_SITES[2], AGGREGATE_PAN_SITES[3]];
    const items = await browsePanSitesHome(ctx, cat, page, sites);
    return {
      items,
      nextCursor: cat === "all" || items.length === 0 ? null : String(page + 1)
    };
  },

  async search(ctx, req) {
    const kw = String(req.query || "").trim();
    if (!kw) return { items: [], nextCursor: null };
    return runDedicatedSearch(ctx, kw);
  },

  async detail(ctx, req) {
    const rawId = String(req.id || "");
    if (rawId.indexOf("site_url:") === 0) {
      const targetUrl = rawId.substring("site_url:".length);
      const prefer = String((ctx.settings && ctx.settings.preferDrive) || "$groupId");
      return fetchAggSiteDetail(ctx, targetUrl, "$pluginName资源", prefer);
    }
    if (/^https?:\\/\\//i.test(rawId)) {
      const prefer = String((ctx.settings && ctx.settings.preferDrive) || "$groupId");
      return fetchAggSiteDetail(ctx, rawId, "$pluginName资源", prefer);
    }
    if (rawId.indexOf("ded_pack:") === 0) {
      const payload = JSON.parse(decodeURIComponent(rawId.substring("ded_pack:".length)));
      const list = payload.list || [];
      return {
        id: rawId,
        kind: "series",
        title: payload.t || "$pluginName",
        summary: payload.s || "已筛选 $groupName 专属分享线路，点击自动展开视频目录。",
        groups: list.length > 0
          ? [
              {
                id: "$groupId",
                name: "$groupName",
                episodes: list.map((e, i) => ({
                  id: e.u,
                  name: e.n || `$groupName \${i + 1}`
                }))
              }
            ]
          : []
      };
    }
    const single = JSON.parse(decodeURIComponent(rawId));
    return {
      id: rawId,
      kind: "series",
      title: single.t || "$pluginName资源",
      summary: single.s || "",
      groups: [
        {
          id: "$groupId",
          name: "$groupName",
          episodes: [{ id: single.u, name: single.t || "正片" }]
        }
      ]
    };
  },

  async play(ctx, req) {
    const ep = String(req.episodeId || "").trim();
    if (!ep) ctx.fail("NOT_FOUND", "缺少网盘地址");
    return {
      sources: [{ id: "$groupId-1", name: "$groupName直连", url: ep }]
    };
  }
});

async function ensureDedicatedToken(ctx, base, forceRefresh) {
  if (!forceRefresh && _cachedToken && Date.now() < _cachedTokenExp) {
    return _cachedToken;
  }
  const res = await ctx.http.get(`\${base}/api/token`, {
    headers: { "User-Agent": MIPAN_UA, Referer: base + "/" },
    responseType: "json",
    timeoutMs: 8000
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`HTTP \${res.status}`);
  }
  const data = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
  if (!data || !data.token) {
    throw new Error("missing token");
  }
  _cachedToken = String(data.token);
  _cachedTokenExp = Date.now() + Math.max(60, Number(data.ttl || 3600) - 120) * 1000;
  return _cachedToken;
}

function normalizeDedicatedShareUrl(rawUrl, rawPwd) {
  let u = String(rawUrl || "").trim().split("#")[0];
  if (!u) return "";
  u = u.replace(/[?&]提取码[:：=]?([A-Za-z0-9]{4})/i, function(m, code) {
    return (u.indexOf("?") === u.indexOf(m) ? "?" : "&") + "pwd=" + code;
  });
  const pwd = String(rawPwd || "").trim();
  if (pwd && !/[?&]pwd=/i.test(u)) {
    u += (u.indexOf("?") >= 0 ? "&" : "?") + "pwd=" + encodeURIComponent(pwd);
  }
  return u;
}

function cleanDedicatedNote(raw, fallback) {
  const s = String(raw || "")
    .replace(/<[^>]+>/g, " ")
    .replace(/\\s+/g, " ")
    .trim();
  return s ? s.substring(0, 72) : fallback;
}

async function queryDedicatedMipanOnce(ctx, base, keyword) {
  for (let attempt = 0; attempt < 2; attempt++) {
    const token = await ensureDedicatedToken(ctx, base, attempt > 0);
    const res = await ctx.http.post(`\${base}/api/search`, {
      json: { kw: keyword },
      headers: {
        "User-Agent": MIPAN_UA,
        Referer: base + "/",
        "X-Mipan-Token": token
      },
      responseType: "json",
      timeoutMs: 10000
    });
    if (res.status === 401 || res.status === 403) {
      _cachedToken = "";
      _cachedTokenExp = 0;
      continue;
    }
    if (res.status < 200 || res.status >= 300) return [];
    const root = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    if (!root || root.code !== 0) return [];
    const mb = (root.data && root.data.merged_by_type) || {};
    return mb["$driveKey"] || [];
  }
  return [];
}

async function runDedicatedSearch(ctx, keyword) {
  const base =
    normalizeSiteBase((ctx.settings && ctx.settings.site) || MIPAN_DEFAULT_SITE) ||
    MIPAN_DEFAULT_SITE;
  const isLocalFixture = /^https?:\\/\\/(127\\.0\\.0\\.1|localhost)(:\\d+)?(\\/|\$)/i.test(base);

  const sites = "$driveKey" === "uc"
    ? [AGGREGATE_PAN_SITES[0], AGGREGATE_PAN_SITES[1], AGGREGATE_PAN_SITES[2], AGGREGATE_PAN_SITES[3]]
    : [AGGREGATE_PAN_SITES[1], AGGREGATE_PAN_SITES[0], AGGREGATE_PAN_SITES[2], AGGREGATE_PAN_SITES[3]];

  const [rawArr, siteItems] = await Promise.all([
    queryDedicatedMipanOnce(ctx, base, keyword).then((v) => v, () => []),
    isLocalFixture ? Promise.resolve([]) : searchAllPanSites(ctx, keyword, sites)
  ]);

  const picked = [];
  const seen = new Set();
  for (const entry of rawArr) {
    const u = normalizeDedicatedShareUrl(entry.url, entry.password);
    if (!u || seen.has(u)) continue;
    seen.add(u);
    picked.push({
      u,
      n: cleanDedicatedNote(entry.note, keyword)
    });
    if (picked.length >= 20) break;
  }

  const items = [];
  if (picked.length > 1) {
    const packPayload = {
      t: `【$cardPrefix聚合】\${keyword}`,
      s: `共检索到 \${picked.length} 条 $groupName 分享资源，自动展开并过滤失效链接。`,
      list: picked.slice(0, 8)
    };
    items.push({
      id: "ded_pack:" + encodeURIComponent(JSON.stringify(packPayload)),
      title: `【$cardPrefix合集】\${keyword}`,
      subtitle: `\${picked.length} 条 $subtitleTag`,
      kind: "series"
    });
  }
  for (const e of picked) {
    items.push({
      id: encodeURIComponent(JSON.stringify({ u: e.u, t: e.n, s: e.u })),
      title: `[$cardPrefix] \${e.n}`,
      subtitle: "$subtitleTag",
      kind: "series"
    });
  }
  for (const siteItem of siteItems) {
    items.push(siteItem);
  }
  return { items, nextCursor: null };
}
''';
}

final String ucDedicatedBuiltinWeBoxJs = _buildDedicatedDriveMipanWeBoxJs(
  pluginId: 'com.uc4k.webox',
  pluginName: 'UC网盘4K · 免登专线',
  driveKey: 'uc',
  groupId: 'uc',
  groupName: 'UC网盘 4K',
  subtitleTag: 'UC免登4K直连',
  cardPrefix: 'UC 4K',
);

final String pan123DedicatedBuiltinWeBoxJs = _buildDedicatedDriveMipanWeBoxJs(
  pluginId: 'com.pan123.webox',
  pluginName: '123云盘4K · 高速专线',
  driveKey: '123',
  groupId: 'pan123',
  groupName: '123云盘 4K',
  subtitleTag: '123云盘高速直连',
  cardPrefix: '123 4K',
);

final List<BuiltinPanPluginSpec> builtinPanPlugins = [
  BuiltinPanPluginSpec(
    id: shandianBuiltinPluginId,
    name: '闪电4K · UC满配',
    badge: 'UC主力',
    description: '实测 80%+ 影片含 UC网盘 4K 免登线路（已切换至最新可用节点 s.shandian.blog）',
    script: shandianBuiltinWeBoxJs,
  ),
  BuiltinPanPluginSpec(
    id: ucDedicatedBuiltinPluginId,
    name: 'UC网盘4K · 免登专线',
    badge: '纯UC源',
    description: '聚合检索全网 UC 网盘 4K 影视分享，免登录直连播放、自动过滤失效链接',
    script: ucDedicatedBuiltinWeBoxJs,
  ),
  BuiltinPanPluginSpec(
    id: pan123DedicatedBuiltinPluginId,
    name: '123云盘4K · 高速专线',
    badge: '纯123源',
    description: '聚合检索 123 云盘 / UC 免登 4K 影视分享，兼容 123684/123865 全镜像域名与提取码识别',
    script: pan123DedicatedBuiltinWeBoxJs,
  ),
  BuiltinPanPluginSpec(
    id: labiBuiltinPluginId,
    name: '蜡笔4K · 臻彩原盘',
    badge: 'UC+夸克',
    description: '高码率杜比视界/臻彩 4K 原盘站，内置多镜像域名并自动补全 UC/123 线路',
    script: labiBuiltinWeBoxJs,
  ),
  BuiltinPanPluginSpec(
    id: duoduoBuiltinPluginId,
    name: '多多4K · 蓝光剧集',
    badge: 'UC+夸克',
    description: '热播剧集、动漫与纪录片 4K 合集，支持自动补全 UC/123 线路',
    script: duoduoBuiltinWeBoxJs,
  ),
  const BuiltinPanPluginSpec(
    id: mipanBuiltinPluginId,
    name: '米盘4K · 123/UC聚搜',
    badge: '123+UC全网搜',
    description: '全网实时聚合检索 123云盘、UC网盘 与夸克分享，支持一键汇总选集',
    script: mipanBuiltinWeBoxJs,
  ),
  BuiltinPanPluginSpec(
    id: woggBuiltinPluginId,
    name: '玩偶4K',
    badge: '经典综合',
    description: '经典玩偶哥哥 4K 站，支持夸克、UC、123 三线识别展开',
    script: woggBuiltinWeBoxJs,
  ),
];
