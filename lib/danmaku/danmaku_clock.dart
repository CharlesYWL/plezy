import 'danmaku_models.dart';

/// Hands out comments as the playhead passes them.
class DanmakuCursor {
  DanmakuCursor(this._comments);

  /// Larger moves are seeks: what was skipped must not all fire at once.
  static const _maxStep = Duration(seconds: 2);
  static const _maxBackstep = Duration(milliseconds: 500);

  final List<DanmakuComment> _comments;
  int _next = 0;
  Duration? _last;

  /// Comments due at [position]. `jumped` means the screen should be cleared.
  ({List<DanmakuComment> due, bool jumped}) advance(Duration position) {
    final last = _last;
    final jumped = last != null && (position - last > _maxStep || last - position > _maxBackstep);
    if (last == null || jumped) {
      _last = position;
      _next = _firstAtOrAfter(position);
      return (due: const [], jumped: jumped);
    }
    // Small backwards jitter between player ticks: hold, never replay.
    if (position <= last) return (due: const [], jumped: false);
    final start = _next;
    while (_next < _comments.length && _comments[_next].time < position) {
      _next++;
    }
    _last = position;
    return (due: _comments.sublist(start, _next), jumped: false);
  }

  int _firstAtOrAfter(Duration position) {
    var low = 0;
    var high = _comments.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (_comments[mid].time < position) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }
}
