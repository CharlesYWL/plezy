import 'dart:convert';

import '../services/base_shared_preferences_service.dart';

/// What the user picked for one show. Server ids are not stable across
/// restarts, so the choice is stored as the search that finds it again.
class DanmakuShowChoice {
  const DanmakuShowChoice({this.keyword, this.animeTitle, this.episodeShift = 0, this.offsetMs = 0});

  final String? keyword;
  final String? animeTitle;

  /// Added to the library's episode number to get the source's.
  final int episodeShift;

  /// Positive delays the comments.
  final int offsetMs;

  DanmakuShowChoice withOffset(int value) =>
      DanmakuShowChoice(keyword: keyword, animeTitle: animeTitle, episodeShift: episodeShift, offsetMs: value);

  Map<String, dynamic> toJson() => {
    'keyword': ?keyword,
    'animeTitle': ?animeTitle,
    'episodeShift': episodeShift,
    'offsetMs': offsetMs,
  };

  factory DanmakuShowChoice.fromJson(Map<String, dynamic> json) => DanmakuShowChoice(
    keyword: json['keyword'] as String?,
    animeTitle: json['animeTitle'] as String?,
    episodeShift: (json['episodeShift'] as num?)?.toInt() ?? 0,
    offsetMs: (json['offsetMs'] as num?)?.toInt() ?? 0,
  );
}

abstract final class DanmakuPrefs {
  static const enabled = BoolPref('danmaku_enabled', defaultValue: true);

  /// Base URL including the access token. Supplied at build time so the token
  /// never lands in the repository.
  static const server = StringPref('danmaku_server', defaultValue: String.fromEnvironment('DANMAKU_SERVER'));
  static const fontSize = IntPref('danmaku_font_size', defaultValue: 24);
  static const opacity = IntPref('danmaku_opacity', defaultValue: 80);
  static const area = IntPref('danmaku_area', defaultValue: 50);

  static const blockScroll = BoolPref('danmaku_block_scroll');
  static const blockTop = BoolPref('danmaku_block_top');
  static const blockBottom = BoolPref('danmaku_block_bottom');
  static const blockColored = BoolPref('danmaku_block_colored');
  static const blockedWords = StringListPref('danmaku_blocked_words');

  static const filters = <Pref<Object?>>[blockScroll, blockTop, blockBottom, blockColored, blockedWords];

  static final choices = JsonPref<Map<String, DanmakuShowChoice>>(
    'danmaku_show_choices',
    defaultValue: const {},
    encode: (value) => jsonEncode({for (final e in value.entries) e.key: e.value.toJson()}),
    decode: (raw) => {
      for (final e in (raw as Map).entries)
        '${e.key}': DanmakuShowChoice.fromJson((e.value as Map).cast<String, dynamic>()),
    },
  );
}
