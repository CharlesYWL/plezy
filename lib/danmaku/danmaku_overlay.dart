import 'dart:async';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/material.dart';

import '../media/media_item.dart';
import '../mpv/mpv.dart';
import '../services/pip_service.dart';
import '../services/settings_service.dart';
import 'danmaku_clock.dart';
import 'danmaku_filter.dart';
import 'danmaku_models.dart';
import 'danmaku_session.dart';
import 'danmaku_settings.dart';

/// Draws danmaku above the video and below the controls. Takes no input.
class DanmakuOverlay extends StatefulWidget {
  const DanmakuOverlay({super.key, required this.player, required this.item});

  final Player player;
  final MediaItem item;

  @override
  State<DanmakuOverlay> createState() => _DanmakuOverlayState();
}

class _DanmakuOverlayState extends State<DanmakuOverlay> {
  static const _tick = Duration(milliseconds: 100);
  static const _scrollSeconds = 10.0;
  static const _staticSeconds = 5.0;

  final _session = DanmakuSession.instance;
  final _settings = SettingsService.instance;
  late final Listenable _prefs = _settings.listenableOfAll(const [
    DanmakuPrefs.enabled,
    DanmakuPrefs.fontSize,
    DanmakuPrefs.opacity,
    DanmakuPrefs.area,
  ]);

  late final Listenable _filterPrefs = _settings.listenableOfAll(DanmakuPrefs.filters);

  late DanmakuFilter _filter = DanmakuFilter.fromSettings(_settings);
  DanmakuController<void>? _screen;
  DanmakuCursor _cursor = DanmakuCursor(const []);
  List<DanmakuComment> _comments = const [];
  late bool _enabled = _settings.read(DanmakuPrefs.enabled);
  double _rate = 1;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSession);
    _prefs.addListener(_onPrefs);
    _filterPrefs.addListener(_onFilter);
    _timer = Timer.periodic(_tick, (_) => _advance());
    _openAfterFrame();
  }

  @override
  void didUpdateWidget(DanmakuOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id || oldWidget.item.serverId != widget.item.serverId) _openAfterFrame();
  }

  // open() notifies listeners, which must not happen during a build.
  void _openAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _session.open(widget.item);
      _onSession();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _session.removeListener(_onSession);
    _prefs.removeListener(_onPrefs);
    _filterPrefs.removeListener(_onFilter);
    super.dispose();
  }

  void _onSession() {
    if (identical(_comments, _session.comments)) return;
    _comments = _session.comments;
    _cursor = DanmakuCursor(_comments);
    _screen?.clear();
  }

  void _onPrefs() {
    final enabled = _settings.read(DanmakuPrefs.enabled);
    if (enabled != _enabled) {
      setState(() => _enabled = enabled);
      if (enabled) {
        _cursor = DanmakuCursor(_comments);
        if (_comments.isEmpty) unawaited(_session.reload());
      } else {
        _screen = null;
      }
    }
    _screen?.updateOption(_option());
  }

  void _onFilter() {
    _filter = DanmakuFilter.fromSettings(_settings);
    // Newly blocked comments may already be on screen.
    _screen?.clear();
  }

  DanmakuOption _option() => DanmakuOption(
    fontSize: _settings.read(DanmakuPrefs.fontSize).toDouble(),
    opacity: _settings.read(DanmakuPrefs.opacity) / 100,
    area: _settings.read(DanmakuPrefs.area) / 100,
    duration: _scrollSeconds / _rate,
    staticDuration: _staticSeconds / _rate,
  );

  void _advance() {
    final screen = _screen;
    if (screen == null || !_enabled) return;
    final state = widget.player.state;
    final running = state.isActive && !state.buffering;
    if (running != screen.running) running ? screen.resume() : screen.pause();
    if (state.rate > 0 && state.rate != _rate) {
      _rate = state.rate;
      screen.updateOption(_option());
    }
    final step = _cursor.advance(widget.player.currentPosition - Duration(milliseconds: _session.offsetMs));
    if (step.jumped) screen.clear();
    if (!running) return;
    for (final comment in step.due) {
      if (_filter.blocks(comment)) continue;
      screen.addDanmaku(
        DanmakuContentItem<void>(
          comment.text,
          color: Color(0xFF000000 | comment.color),
          type: switch (comment.mode) {
            4 => DanmakuItemType.bottom,
            5 => DanmakuItemType.top,
            _ => DanmakuItemType.scroll,
          },
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: IgnorePointer(
        child: ValueListenableBuilder<bool>(
          valueListenable: PipService().isPipActive,
          builder: (context, inPip, child) => Offstage(offstage: inPip, child: child),
          child: DanmakuScreen<void>(option: _option(), createdController: (controller) => _screen = controller),
        ),
      ),
    );
  }
}
