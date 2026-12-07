import 'content_source.dart';

class ContentCategory {
  final String id;
  final String name;
  final String? url0;
  final String? url1;

  const ContentCategory({
    required this.id,
    required this.name,
    this.url0,
    this.url1,
  });
}

class ContentEpisode {
  final String title;
  final String url;
  final String? groupId;

  const ContentEpisode({
    required this.title,
    required this.url,
    this.groupId,
  });
}

class ContentPlayLine {
  final String? id;
  final String name;
  final List<ContentEpisode> episodes;

  const ContentPlayLine({
    this.id,
    required this.name,
    required this.episodes,
  });
}

class ContentItem {
  final String id;
  final String title;
  final String? posterUrl;
  final Map<String, dynamic>? posterDecode;
  final String? backdropUrl;
  final String? score;
  final String? remarks;
  final String? year;
  final String? area;
  final String? categoryName;
  final String? overview;
  final String? actor;
  final String? director;
  final String? detailUrl;
  final String? directPlayUrl;
  final String sourceId;
  final String sourceName;
  final ContentSourceType sourceType;
  final List<ContentPlayLine> playLines;
  final Map<String, String> headers;

  const ContentItem({
    required this.id,
    required this.title,
    this.posterUrl,
    this.posterDecode,
    this.backdropUrl,
    this.score,
    this.remarks,
    this.year,
    this.area,
    this.categoryName,
    this.overview,
    this.actor,
    this.director,
    this.detailUrl,
    this.directPlayUrl,
    required this.sourceId,
    required this.sourceName,
    required this.sourceType,
    this.playLines = const [],
    this.headers = const {},
  });

  ContentItem copyWith({
    String? posterUrl,
    Map<String, dynamic>? posterDecode,
    String? backdropUrl,
    String? score,
    String? remarks,
    String? year,
    String? area,
    String? categoryName,
    String? overview,
    String? actor,
    String? director,
    String? detailUrl,
    String? directPlayUrl,
    List<ContentPlayLine>? playLines,
    Map<String, String>? headers,
  }) {
    return ContentItem(
      id: id,
      title: title,
      posterUrl: posterUrl ?? this.posterUrl,
      posterDecode: posterDecode ?? this.posterDecode,
      backdropUrl: backdropUrl ?? this.backdropUrl,
      score: score ?? this.score,
      remarks: remarks ?? this.remarks,
      year: year ?? this.year,
      area: area ?? this.area,
      categoryName: categoryName ?? this.categoryName,
      overview: overview ?? this.overview,
      actor: actor ?? this.actor,
      director: director ?? this.director,
      detailUrl: detailUrl ?? this.detailUrl,
      directPlayUrl: directPlayUrl ?? this.directPlayUrl,
      sourceId: sourceId,
      sourceName: sourceName,
      sourceType: sourceType,
      playLines: playLines ?? this.playLines,
      headers: headers ?? this.headers,
    );
  }
}

class ContentBrowseResult {
  final List<ContentCategory> categories;
  final List<ContentItem> items;
  final int page;
  final bool hasMore;

  const ContentBrowseResult({
    required this.categories,
    required this.items,
    required this.page,
    required this.hasMore,
  });
}

class ResolvedPlayStream {
  final String url;
  final Map<String, String> headers;

  const ResolvedPlayStream({
    required this.url,
    this.headers = const {},
  });
}
