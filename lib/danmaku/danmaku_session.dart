import 'dart:async';

import 'package:flutter/foundation.dart';

import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../services/settings_service.dart';
import '../utils/app_logger.dart';
import 'danmaku_client.dart';
import 'danmaku_matcher.dart';
import 'danmaku_models.dart';
import 'danmaku_settings.dart';

enum DanmakuStatus { idle, loading, ready, empty, failed }

/// Danmaku for the item being played. Shared by the overlay and its sheet.
class DanmakuSession extends ChangeNotifier {
  DanmakuSession({DanmakuClient Function(String url)? clientFactory})
    : _clientFactory = clientFactory ?? DanmakuClient.new;

  static final DanmakuSession instance = DanmakuSession();

  /// Below this a source is probably dead, so the next one is tried.
  static const _enoughComments = 20;
  static const _maxCandidates = 5;

  final DanmakuClient Function(String url) _clientFactory;

  DanmakuStatus status = DanmakuStatus.idle;
  List<DanmakuComment> comments = const [];
  String? sourceTitle;
  String? episodeTitle;
  DanmakuQuery? query;

  String? _itemKey;
  String? _showKey;
  int _generation = 0;

  SettingsService get _settings => SettingsService.instance;
  String get _server => _settings.read(DanmakuPrefs.server);

  DanmakuShowChoice get _choice => _settings.read(DanmakuPrefs.choices)[_showKey] ?? const DanmakuShowChoice();
  int get offsetMs => _choice.offsetMs;

  Future<void> _saveChoice(DanmakuShowChoice choice) async {
    final key = _showKey;
    if (key == null) return;
    await _settings.write(DanmakuPrefs.choices, {..._settings.read(DanmakuPrefs.choices), key: choice});
  }

  Future<void> setOffset(int value) async {
    await _saveChoice(_choice.withOffset(value));
    notifyListeners();
  }

  /// Loads danmaku for [item] unless it is already loaded.
  void open(MediaItem item) {
    final itemKey = '${item.serverId}:${item.id}';
    if (itemKey == _itemKey) return;
    _itemKey = itemKey;
    final isEpisode = item.kind == MediaKind.episode;
    final title = isEpisode ? item.grandparentTitle : item.title;
    if ((!isEpisode && item.kind != MediaKind.movie) || title == null || title.isEmpty) {
      _generation++;
      query = null;
      _showKey = null;
      _publish(DanmakuStatus.idle);
      return;
    }
    query = DanmakuQuery(
      title: title,
      season: isEpisode ? item.parentIndex : null,
      episode: isEpisode ? item.index : null,
    );
    // Seasons are separate shows on every source.
    _showKey = '${item.serverId}:${isEpisode ? item.parentId ?? item.grandparentId : item.id}';
    unawaited(reload());
  }

  Future<void> reload() async {
    final wanted = query;
    if (wanted == null || !_settings.read(DanmakuPrefs.enabled)) return;
    if (_server.isEmpty) return _publish(DanmakuStatus.failed);
    final generation = ++_generation;
    _publish(DanmakuStatus.loading);
    final client = _clientFactory(_server);
    try {
      final found = await resolve(client, wanted, _choice);
      if (generation != _generation) return;
      if (found == null) return _publish(DanmakuStatus.empty);
      _publish(
        found.comments.isEmpty ? DanmakuStatus.empty : DanmakuStatus.ready,
        comments: found.comments,
        source: found.anime.title,
        episode: found.episode.title,
      );
    } catch (error, stackTrace) {
      if (generation != _generation) return;
      appLogger.w('Danmaku load failed', error: error, stackTrace: stackTrace);
      _publish(DanmakuStatus.failed);
    } finally {
      client.close();
    }
  }

  void _publish(DanmakuStatus next, {List<DanmakuComment> comments = const [], String? source, String? episode}) {
    status = next;
    this.comments = comments;
    sourceTitle = source;
    episodeTitle = episode;
    notifyListeners();
  }

  Future<T> withClient<T>(Future<T> Function(DanmakuClient client) action) async {
    final client = _clientFactory(_server);
    try {
      return await action(client);
    } finally {
      client.close();
    }
  }

  /// Applies a manual pick and remembers it for the rest of the season.
  Future<void> choose({
    required String keyword,
    required DanmakuAnime anime,
    required List<DanmakuEpisode> episodes,
    required DanmakuEpisode episode,
  }) async {
    final wanted = query?.episode;
    final picked = episodeNumberOf(episode) ?? episodes.indexOf(episode) + 1;
    await _saveChoice(
      DanmakuShowChoice(
        keyword: keyword,
        animeTitle: anime.title,
        episodeShift: wanted == null ? 0 : picked - wanted,
        offsetMs: _choice.offsetMs,
      ),
    );
    await reload();
  }

  /// Forgets the manual pick but keeps the time offset.
  Future<void> resetChoice() async {
    await _saveChoice(DanmakuShowChoice(offsetMs: _choice.offsetMs));
    await reload();
  }

  bool get hasManualChoice => _choice.animeTitle != null;

  @visibleForTesting
  static Future<DanmakuResult?> resolve(DanmakuClient client, DanmakuQuery query, DanmakuShowChoice choice) async {
    final keyword = choice.keyword;
    if (keyword != null && choice.animeTitle != null) {
      final animes = await client.search(keyword);
      for (final anime in animes) {
        if (anime.title != choice.animeTitle) continue;
        final result = await _load(client, anime, query, shift: choice.episodeShift);
        if (result != null) return result;
      }
    }

    DanmakuResult? best;
    final tried = <String>{};
    Future<bool> tryAll(DanmakuQuery q) async {
      final animes = await client.search(q.title);
      for (final anime in rankCandidates(q, animes).take(_maxCandidates)) {
        if (!tried.add(anime.title)) continue;
        final DanmakuResult? result;
        try {
          result = await _load(client, anime, q);
        } on DanmakuServerException {
          continue;
        }
        if (result == null) continue;
        if (best == null || result.comments.length > best!.comments.length) best = result;
        if (result.comments.length >= _enoughComments) return true;
      }
      return false;
    }

    if (await tryAll(query)) return best;

    // The library's title may differ from every source's. The server knows
    // aliases, so take its answer when the season agrees, then retry by it.
    final matched = await client.match(query);
    if (matched == null) return best;
    if (isDifferentWork(query.title, matched.anime.title)) return best;
    final season = query.season ?? 1;
    if (query.isEpisode && seasonOf(matched.anime.title) != season) return best;
    final comments = await client.comments(matched.episode.id);
    if (best == null || comments.length > best!.comments.length) {
      best = (anime: matched.anime, episode: matched.episode, comments: comments);
    }
    if (comments.length < _enoughComments) {
      await tryAll(DanmakuQuery(title: baseTitle(matched.anime.title), season: query.season, episode: query.episode));
    }
    return best;
  }

  static Future<DanmakuResult?> _load(
    DanmakuClient client,
    DanmakuAnime anime,
    DanmakuQuery query, {
    int shift = 0,
  }) async {
    final episodes = await client.episodes(anime);
    final wanted = query.episode;
    final episode = wanted == null ? episodes.firstOrNull : findEpisode(episodes, wanted + shift);
    if (episode == null) return null;
    return (anime: anime, episode: episode, comments: await client.comments(episode.id));
  }
}

typedef DanmakuResult = ({DanmakuAnime anime, DanmakuEpisode episode, List<DanmakuComment> comments});
