import 'danmaku_models.dart';

const _cnDigits = {'一': 1, '二': 2, '三': 3, '四': 4, '五': 5, '六': 6, '七': 7, '八': 8, '九': 9, '十': 10};

final _seasonPatterns = [
  RegExp(r'第\s*([0-9]+|[一二三四五六七八九十])\s*[季期]'),
  RegExp(r'\bseason\s*([0-9]+)', caseSensitive: false),
  RegExp(r'\bs([0-9]{1,2})\b', caseSensitive: false),
  RegExp(r'\b([0-9]+)(?:st|nd|rd|th)\s+season', caseSensitive: false),
];

/// Season named in [title]; 1 when it names none.
int seasonOf(String title) {
  for (final pattern in _seasonPatterns) {
    final value = pattern.firstMatch(title)?.group(1);
    if (value != null) return _cnDigits[value] ?? int.tryParse(value) ?? 1;
  }
  return 1;
}

/// [title] without year, type, source and season; still readable as a keyword.
String baseTitle(String title) {
  var out = title.replaceAll(RegExp(r'【[^】]*】\s*from .*$'), '').replaceAll(RegExp(r'[(（]\d{4}[)）]'), '');
  for (final pattern in _seasonPatterns) {
    out = out.replaceAll(pattern, '');
  }
  return out.trim();
}

/// [baseTitle] reduced to letters and digits, for comparison.
String normalizeTitle(String title) =>
    baseTitle(title).toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

final _partSuffix = RegExp(r'^(?:第?[0-9一二三四五六七八九十]+部分|part[0-9]+|cour[0-9]+)$');

/// Whether [candidate] is [wanted] plus more words, i.e. a trailer, documentary
/// or spin-off rather than the show. A later cour of the show is not one.
bool isDifferentWork(String wanted, String candidate) {
  final a = normalizeTitle(wanted);
  final b = normalizeTitle(candidate);
  if (a.isEmpty || a == b || !b.contains(a)) return false;
  return !(b.startsWith(a) && _partSuffix.hasMatch(b.substring(a.length)));
}

/// Candidates that name the same show and season, best first. The server's own
/// source order breaks ties.
List<DanmakuAnime> rankCandidates(DanmakuQuery query, List<DanmakuAnime> animes) {
  final wanted = normalizeTitle(query.title);
  if (wanted.isEmpty) return const [];
  // Specials are never numbered consistently across sources.
  if (query.season == 0) return const [];

  int score(DanmakuAnime anime) {
    if (query.isEpisode && seasonOf(anime.title) != (query.season ?? 1)) return 0;
    var best = 0;
    for (final name in [anime.title, ...anime.aliases]) {
      final normalized = normalizeTitle(name);
      if (normalized == wanted) return 2;
      if (normalized.startsWith(wanted) && !isDifferentWork(query.title, name)) best = 1;
    }
    return best;
  }

  final scored = [for (final (i, anime) in animes.indexed) (score: score(anime), index: i, anime: anime)]
    ..removeWhere((entry) => entry.score == 0)
    ..sort((a, b) => a.score != b.score ? b.score - a.score : a.index - b.index);
  return [for (final entry in scored) entry.anime];
}

final _episodeNumber = RegExp(r'第\s*([0-9]+)\s*[话話集回]');
final _extraEpisode = RegExp(r'^(?:【[^】]*】)?\s*[CSOP][0-9]+\s', caseSensitive: false);

/// The number a source printed on [episode], if any.
int? episodeNumberOf(DanmakuEpisode episode) => int.tryParse(_episodeNumber.firstMatch(episode.title)?.group(1) ?? '');

/// Episode [number] in [episodes]. The printed number wins over list position,
/// because a second cour may start its list at 14.
DanmakuEpisode? findEpisode(List<DanmakuEpisode> episodes, int number) {
  final regular = [
    for (final e in episodes)
      if (!_extraEpisode.hasMatch(e.title)) e,
  ];
  for (final episode in regular) {
    if (episodeNumberOf(episode) == number) return episode;
  }
  if (number < 1 || number > regular.length) return null;
  return regular[number - 1];
}
