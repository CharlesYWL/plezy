/// One comment, timed against the source video.
class DanmakuComment {
  const DanmakuComment({required this.time, required this.mode, required this.color, required this.text});

  final Duration time;

  /// Dandanplay mode: 1 scroll, 4 bottom, 5 top.
  final int mode;

  /// 24-bit RGB.
  final int color;
  final String text;

  /// Parses `{"p": "12.30,1,16777215,[src]", "m": "text"}`; null when malformed.
  static DanmakuComment? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final fields = '${raw['p'] ?? ''}'.split(',');
    final text = '${raw['m'] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (fields.length < 3 || text.isEmpty) return null;
    final seconds = double.tryParse(fields[0]);
    if (seconds == null || !seconds.isFinite || seconds < 0) return null;
    return DanmakuComment(
      time: Duration(milliseconds: (seconds * 1000).round()),
      mode: int.tryParse(fields[1]) ?? 1,
      color: (int.tryParse(fields[2]) ?? 0xFFFFFF) & 0xFFFFFF,
      text: text,
    );
  }
}

class DanmakuAnime {
  const DanmakuAnime({required this.bangumiId, required this.title, this.aliases = const [], this.episodeCount = 0});

  final String bangumiId;

  /// Includes year, type and source, e.g. `X 第二季(2026)【TV动画】from dandan`.
  final String title;
  final List<String> aliases;
  final int episodeCount;

  factory DanmakuAnime.fromJson(Map<String, dynamic> json) => DanmakuAnime(
    bangumiId: '${json['bangumiId'] ?? json['animeId'] ?? ''}',
    title: '${json['animeTitle'] ?? ''}',
    aliases: [for (final alias in (json['aliases'] as List?) ?? const []) '$alias'],
    episodeCount: (json['episodeCount'] as num?)?.toInt() ?? 0,
  );
}

class DanmakuEpisode {
  const DanmakuEpisode({required this.id, required this.title});

  final int id;
  final String title;
}

/// What is playing, reduced to what matching needs.
class DanmakuQuery {
  const DanmakuQuery({required this.title, this.season, this.episode});

  final String title;
  final int? season;
  final int? episode;

  bool get isEpisode => episode != null;

  String get fileName {
    if (!isEpisode) return title;
    String pad(int n) => n.toString().padLeft(2, '0');
    return '$title S${pad(season ?? 1)}E${pad(episode!)}';
  }
}
