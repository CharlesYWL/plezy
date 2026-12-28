import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../focus/focusable_text_field.dart';
import '../services/settings_service.dart';
import '../widgets/app_icon.dart';
import '../widgets/focusable_list_tile.dart';
import '../widgets/overlay_sheet.dart';
import '../widgets/pill_input_decoration.dart';
import '../widgets/video_controls/sheets/base_video_control_sheet.dart';
import 'danmaku_filter.dart';
import 'danmaku_models.dart';
import 'danmaku_session.dart';
import 'danmaku_settings.dart';

String danmakuStatusText(DanmakuSession session) => switch (session.status) {
  _ when !SettingsService.instance.read(DanmakuPrefs.enabled) => '已关闭',
  DanmakuStatus.idle => '无',
  DanmakuStatus.loading => '加载中…',
  DanmakuStatus.ready => '${session.comments.length} 条',
  DanmakuStatus.empty => '没有弹幕',
  DanmakuStatus.failed => '加载失败',
};

/// Danmaku controls, pushed from the player settings sheet.
class DanmakuSheet extends StatefulWidget {
  const DanmakuSheet({super.key});

  @override
  State<DanmakuSheet> createState() => _DanmakuSheetState();
}

class _DanmakuSheetState extends State<DanmakuSheet> {
  final _session = DanmakuSession.instance;
  final _settings = SettingsService.instance;

  /// Selecting a row steps to the next value and wraps, so one key is enough.
  Widget _cycle(String title, IntPref pref, List<int> values, String Function(int) label) {
    final current = _settings.read(pref);
    return FocusableListTile(
      title: Text(title),
      trailing: Text(label(current)),
      onTap: () async {
        final next = values.where((v) => v > current).firstOrNull ?? values.first;
        await _settings.write(pref, next);
        if (mounted) setState(() {});
      },
    );
  }

  Widget _offset(String title, int deltaMs) => FocusableListTile(
    title: Text(title),
    onTap: () => unawaited(_session.setOffset(deltaMs == 0 ? 0 : _session.offsetMs + deltaMs)),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) {
        final enabled = _settings.read(DanmakuPrefs.enabled);
        final offset = _session.offsetMs / 1000;
        return BaseVideoControlSheet(
          title: '弹幕',
          icon: Symbols.chat_rounded,
          onBack: () => OverlaySheetController.of(context).pop(),
          child: ListView(
            shrinkWrap: true,
            children: [
              FocusableListTile(
                autofocus: true,
                title: const Text('显示弹幕'),
                trailing: Text(enabled ? '开' : '关'),
                onTap: () async {
                  await _settings.write(DanmakuPrefs.enabled, !enabled);
                  if (mounted) setState(() {});
                },
              ),
              FocusableListTile(
                title: Text('当前来源：${danmakuStatusText(_session)}'),
                subtitle: Text(
                  _session.sourceTitle == null ? '选择重新加载' : '${_session.sourceTitle}\n${_session.episodeTitle}',
                ),
                onTap: () => unawaited(_session.reload()),
              ),
              if (_session.query != null)
                FocusableListTile(
                  title: const Text('手动选择来源和集数'),
                  trailing: const AppIcon(Symbols.chevron_right_rounded),
                  onTap: () => unawaited(
                    OverlaySheetController.of(context).push<void>(builder: (_) => const DanmakuSearchSheet()),
                  ),
                ),
              if (_session.hasManualChoice)
                FocusableListTile(title: const Text('恢复自动匹配'), onTap: () => unawaited(_session.resetChoice())),
              FocusableListTile(
                title: const Text('屏蔽设置'),
                subtitle: Text(danmakuBlockedText(_session)),
                trailing: const AppIcon(Symbols.chevron_right_rounded),
                onTap: () async {
                  await OverlaySheetController.of(context).push<void>(builder: (_) => const DanmakuFilterSheet());
                  if (mounted) setState(() {});
                },
              ),
              FocusableListTile(
                enabled: false,
                title: Text('时间偏移：${offset == 0 ? '无' : '弹幕${offset > 0 ? '推迟' : '提前'} ${offset.abs()} 秒'}'),
              ),
              _offset('弹幕提前 0.5 秒', -500),
              _offset('弹幕推迟 0.5 秒', 500),
              _offset('弹幕提前 5 秒', -5000),
              _offset('弹幕推迟 5 秒', 5000),
              if (offset != 0) _offset('清除偏移', 0),
              _cycle('字号', DanmakuPrefs.fontSize, const [16, 20, 24, 28, 32, 38], (v) => '$v'),
              _cycle('不透明度', DanmakuPrefs.opacity, const [20, 40, 60, 80, 100], (v) => '$v%'),
              _cycle('显示区域', DanmakuPrefs.area, const [25, 50, 75, 100], (v) => v == 100 ? '全屏' : '上方 $v%'),
            ],
          ),
        );
      },
    );
  }
}

String danmakuBlockedText(DanmakuSession session) {
  final filter = DanmakuFilter.fromSettings(SettingsService.instance);
  final blocked = session.comments.where(filter.blocks).length;
  return '本集屏蔽 $blocked / ${session.comments.length} 条';
}

/// Block by type, colour and keyword.
class DanmakuFilterSheet extends StatefulWidget {
  const DanmakuFilterSheet({super.key});

  @override
  State<DanmakuFilterSheet> createState() => _DanmakuFilterSheetState();
}

class _DanmakuFilterSheetState extends State<DanmakuFilterSheet> {
  final _settings = SettingsService.instance;
  final _word = TextEditingController();
  final _wordFocus = FocusNode(debugLabel: 'DanmakuBlockedWord');

  @override
  void dispose() {
    _word.dispose();
    _wordFocus.dispose();
    super.dispose();
  }

  Future<void> _write<T>(Pref<T> pref, T value) async {
    await _settings.write(pref, value);
    if (mounted) setState(() {});
  }

  Widget _toggle(String title, BoolPref pref, {bool autofocus = false}) {
    final blocked = _settings.read(pref);
    return FocusableListTile(
      autofocus: autofocus,
      title: Text(title),
      trailing: Text(blocked ? '已屏蔽' : '显示'),
      onTap: () => unawaited(_write(pref, !blocked)),
    );
  }

  void _addWord() {
    final word = _word.text.trim();
    _word.clear();
    final words = _settings.read(DanmakuPrefs.blockedWords);
    if (word.isEmpty || words.contains(word)) return;
    unawaited(_write(DanmakuPrefs.blockedWords, [...words, word]));
  }

  @override
  Widget build(BuildContext context) {
    final words = _settings.read(DanmakuPrefs.blockedWords);
    return BaseVideoControlSheet(
      title: '屏蔽设置',
      icon: Symbols.block_rounded,
      onBack: () => OverlaySheetController.of(context).pop(),
      child: ListView(
        shrinkWrap: true,
        children: [
          _toggle('滚动弹幕', DanmakuPrefs.blockScroll, autofocus: true),
          _toggle('顶部固定弹幕', DanmakuPrefs.blockTop),
          _toggle('底部固定弹幕', DanmakuPrefs.blockBottom),
          _toggle('彩色弹幕', DanmakuPrefs.blockColored),
          FocusableListTile(enabled: false, title: Text(danmakuBlockedText(DanmakuSession.instance))),
          Padding(
            padding: const EdgeInsets.all(12),
            child: FocusableTextField(
              controller: _word,
              focusNode: _wordFocus,
              tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
              decoration: pillInputDecoration(
                context,
                hintText: '添加屏蔽词',
                prefixIcon: const AppIcon(Symbols.add_rounded, size: 20),
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _addWord(),
            ),
          ),
          for (final word in words)
            FocusableListTile(
              key: ValueKey(word),
              title: Text(word),
              trailing: const AppIcon(Symbols.close_rounded),
              onTap: () {
                unawaited(_write(DanmakuPrefs.blockedWords, [...words]..remove(word)));
                OverlaySheetController.maybeOf(context)?.refocus();
              },
            ),
        ],
      ),
    );
  }
}

/// Search, then pick a source, then an episode.
class DanmakuSearchSheet extends StatefulWidget {
  const DanmakuSearchSheet({super.key});

  @override
  State<DanmakuSearchSheet> createState() => _DanmakuSearchSheetState();
}

class _DanmakuSearchSheetState extends State<DanmakuSearchSheet> {
  final _session = DanmakuSession.instance;
  late final _keyword = TextEditingController(text: _session.query?.title);
  final _fieldFocus = FocusNode(debugLabel: 'DanmakuKeyword');
  final _firstResult = FocusNode(debugLabel: 'DanmakuFirstResult');

  List<DanmakuAnime> _animes = const [];
  String _searched = '';
  DanmakuAnime? _anime;
  List<DanmakuEpisode> _episodes = const [];
  bool _busy = false;
  String? _message;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_search());
  }

  @override
  void dispose() {
    _keyword.dispose();
    _fieldFocus.dispose();
    _firstResult.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(bool Function() current) action) async {
    final generation = ++_generation;
    bool current() => mounted && generation == _generation;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action(current);
    } catch (_) {
      if (current()) _message = '连接弹幕服务失败';
    }
    if (!current()) return;
    setState(() => _busy = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (current() && _firstResult.context != null) _firstResult.requestFocus();
    });
  }

  Future<void> _search() => _run((current) async {
    final keyword = _keyword.text.trim();
    if (keyword.isEmpty) return;
    final animes = await _session.withClient((client) => client.search(keyword));
    if (!current()) return;
    _searched = keyword;
    _animes = animes;
    if (animes.isEmpty) _message = '没有找到，换个名字试试';
  });

  Future<void> _open(DanmakuAnime anime) => _run((current) async {
    final episodes = await _session.withClient((client) => client.episodes(anime));
    if (!current()) return;
    if (episodes.isEmpty) {
      _message = '这个来源没有分集';
      return;
    }
    _anime = anime;
    _episodes = episodes;
  });

  void _back() {
    if (_anime == null) return OverlaySheetController.of(context).pop();
    setState(() {
      _generation++;
      _busy = false;
      _anime = null;
    });
    OverlaySheetController.maybeOf(context)?.refocus();
  }

  void _pick(DanmakuEpisode episode) {
    unawaited(_session.choose(keyword: _searched, anime: _anime!, episodes: _episodes, episode: episode));
    OverlaySheetController.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final anime = _anime;
    return BaseVideoControlSheet(
      title: anime == null ? '选择弹幕来源' : anime.title,
      icon: Symbols.search_rounded,
      onBack: _back,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (anime == null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: FocusableTextField(
                controller: _keyword,
                focusNode: _fieldFocus,
                tvTextInputAutoOpenBehavior: TvTextInputAutoOpenBehavior.never,
                decoration: pillInputDecoration(
                  context,
                  hintText: '番名',
                  prefixIcon: const AppIcon(Symbols.search_rounded, size: 20),
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => unawaited(_search()),
                onNavigateDown: _animes.isEmpty ? null : _firstResult.requestFocus,
              ),
            ),
          if (_busy) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
          if (_message case final message?) Padding(padding: const EdgeInsets.all(12), child: Text(message)),
          Flexible(
            child: anime == null
                ? ListView.builder(
                    key: const ValueKey('animes'),
                    shrinkWrap: true,
                    itemCount: _animes.length,
                    itemBuilder: (context, i) => FocusableListTile(
                      focusNode: i == 0 ? _firstResult : null,
                      title: Text(_animes[i].title),
                      trailing: Text('${_animes[i].episodeCount} 集'),
                      onTap: _busy ? null : () => unawaited(_open(_animes[i])),
                    ),
                  )
                : ListView.builder(
                    key: const ValueKey('episodes'),
                    shrinkWrap: true,
                    itemCount: _episodes.length,
                    itemBuilder: (context, i) => FocusableListTile(
                      focusNode: i == 0 ? _firstResult : null,
                      title: Text(_episodes[i].title),
                      onTap: () => _pick(_episodes[i]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
