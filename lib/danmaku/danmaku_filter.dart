import '../services/settings_service.dart';
import 'danmaku_models.dart';
import 'danmaku_settings.dart';

/// Which comments the user does not want to see.
class DanmakuFilter {
  DanmakuFilter({
    this.scroll = false,
    this.top = false,
    this.bottom = false,
    this.colored = false,
    List<String> words = const [],
  }) : _words = [
         for (final word in words)
           if (word.trim().isNotEmpty) word.trim().toLowerCase(),
       ];

  factory DanmakuFilter.fromSettings(SettingsService settings) => DanmakuFilter(
    scroll: settings.read(DanmakuPrefs.blockScroll),
    top: settings.read(DanmakuPrefs.blockTop),
    bottom: settings.read(DanmakuPrefs.blockBottom),
    colored: settings.read(DanmakuPrefs.blockColored),
    words: settings.read(DanmakuPrefs.blockedWords),
  );

  static const _white = 0xFFFFFF;

  final bool scroll;
  final bool top;
  final bool bottom;

  /// Anything that is not plain white.
  final bool colored;
  final List<String> _words;

  bool blocks(DanmakuComment comment) {
    final byType = switch (comment.mode) {
      4 => bottom,
      5 => top,
      _ => scroll,
    };
    if (byType || (colored && comment.color != _white)) return true;
    if (_words.isEmpty) return false;
    final text = comment.text.toLowerCase();
    return _words.any(text.contains);
  }
}
