import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'danmaku_models.dart';

/// Client for a dandanplay-compatible server (huangxd-/danmu_api).
class DanmakuClient {
  DanmakuClient(String baseUrl, {http.Client? httpClient})
    : _base = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
      _http = httpClient ?? http.Client();

  static const _timeout = Duration(seconds: 25);

  final String _base;
  final http.Client _http;

  /// The server's own match for [query]; null when it found none.
  Future<({DanmakuAnime anime, DanmakuEpisode episode})?> match(DanmakuQuery query) async {
    final response = await _http
        .post(
          Uri.parse('$_base/api/v2/match'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'fileName': query.fileName}),
        )
        .timeout(_timeout);
    final matches = _decode(response)['matches'];
    if (matches is! List || matches.isEmpty) return null;
    final first = (matches.first as Map).cast<String, dynamic>();
    final episodeId = (first['episodeId'] as num?)?.toInt();
    if (episodeId == null) return null;
    return (
      anime: DanmakuAnime.fromJson(first),
      episode: DanmakuEpisode(id: episodeId, title: '${first['episodeTitle'] ?? ''}'),
    );
  }

  Future<List<DanmakuAnime>> search(String keyword) async {
    final json = await _get('/api/v2/search/anime?keyword=${Uri.encodeQueryComponent(keyword)}');
    return [
      for (final anime in (json['animes'] as List?) ?? const [])
        DanmakuAnime.fromJson((anime as Map).cast<String, dynamic>()),
    ];
  }

  Future<List<DanmakuEpisode>> episodes(DanmakuAnime anime) async {
    final json = await _get('/api/v2/bangumi/${Uri.encodeComponent(anime.bangumiId)}');
    final episodes = (json['bangumi'] as Map?)?['episodes'];
    return [
      for (final episode in (episodes as List?) ?? const [])
        if ((episode as Map)['episodeId'] case final num id)
          DanmakuEpisode(id: id.toInt(), title: '${episode['episodeTitle'] ?? ''}'),
    ];
  }

  /// Comments of [episodeId], ordered by time.
  Future<List<DanmakuComment>> comments(int episodeId) async {
    final json = await _get('/api/v2/comment/$episodeId?format=json');
    return [for (final raw in (json['comments'] as List?) ?? const []) ?DanmakuComment.tryParse(raw)]
      ..sort((a, b) => a.time.compareTo(b.time));
  }

  Future<Map<String, dynamic>> _get(String path) async =>
      _decode(await _http.get(Uri.parse('$_base$path')).timeout(_timeout));

  // The URL carries the access token, so errors must not include it.
  Map<String, dynamic> _decode(http.Response response) {
    if (response.statusCode != 200) throw DanmakuServerException('HTTP ${response.statusCode}');
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body is! Map<String, dynamic>) throw const DanmakuServerException('unexpected response');
    return body;
  }

  void close() => _http.close();
}

class DanmakuServerException implements Exception {
  const DanmakuServerException(this.message);

  final String message;

  @override
  String toString() => message;
}
