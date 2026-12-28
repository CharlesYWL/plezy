import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/danmaku/danmaku_client.dart';
import 'package:plezy/danmaku/danmaku_clock.dart';
import 'package:plezy/danmaku/danmaku_filter.dart';
import 'package:plezy/danmaku/danmaku_matcher.dart';
import 'package:plezy/danmaku/danmaku_models.dart';

DanmakuAnime anime(String title, [List<String> aliases = const []]) =>
    DanmakuAnime(bangumiId: title, title: title, aliases: aliases);
DanmakuComment at(int ms) => DanmakuComment(
  time: Duration(milliseconds: ms),
  mode: 1,
  color: 0xFFFFFF,
  text: '$ms',
);

void main() {
  test('seasonOf reads Chinese and English seasons, not cours', () {
    expect(seasonOf('侦探已经死了。 第二季(2026)【TV动画】from dandan'), 2);
    expect(seasonOf('Foo Season 3'), 3);
    expect(seasonOf('Foo 2nd Season'), 2);
    expect(seasonOf('弹珠汽水瓶里的千岁同学 第2部分(2026)【TV动画】from dandan'), 1);
    expect(seasonOf('魂环(2026)【TV动画】from animeko'), 1);
  });

  test('rankCandidates keeps the right season and drops unrelated shows', () {
    final s1 = anime('侦探已死(2021)【动漫】from 360');
    final s2 = anime('侦探已经死了。 第二季(2026)【TV动画】from animeko', ['侦探已死 第二季']);
    const second = DanmakuQuery(title: '侦探已死', season: 2, episode: 8);
    expect(rankCandidates(second, [s1, s2]), [s2]);

    final right = anime('魂环(2026)【TV动画】from animeko');
    final wrong = anime('先天九魂环：开局震慑大荒魂兽(2026)【动漫】from 360');
    expect(rankCandidates(const DanmakuQuery(title: '魂环', season: 1, episode: 1), [wrong, right]), [right]);
    expect(rankCandidates(const DanmakuQuery(title: '魂环', season: 0, episode: 1), [right]), isEmpty);
  });

  test('spin-offs that merely contain the title are not the show', () {
    final junk = [
      anime('哈利波特八部：魔法史诗全回顾(2026)【动漫】from 360'),
      anime('哈利·波特与魔法石(2026)【电视剧】from tencent'),
      anime('创造哈利·波特的世界(2009)【纪录片】from renren'),
    ];
    expect(rankCandidates(const DanmakuQuery(title: '哈利·波特', season: 1, episode: 1), junk), isEmpty);
    for (final a in junk) {
      expect(isDifferentWork('哈利·波特', a.title), isTrue);
    }
    expect(isDifferentWork('千岁同学', '千岁同学 第2部分(2026)【TV动画】from dandan'), isFalse);
    expect(isDifferentWork('侦探已死', '侦探已经死了。 第二季(2026)【TV动画】from dandan'), isFalse);
  });

  test('findEpisode prefers printed numbers, then position, and skips extras', () {
    DanmakuEpisode ep(int id, String title) => DanmakuEpisode(id: id, title: title);
    final secondCour = [ep(1, '【animeko】 第14话 a'), ep(2, '【animeko】 第15话 b')];
    expect(findEpisode(secondCour, 15)?.id, 2);
    expect(findEpisode(secondCour, 25), isNull);
    // A recap shifts printed numbers by one, so episode 3 only exists by position.
    final shifted = [ep(1, '【bahamut】 第1集'), ep(2, '【bahamut】 特别篇'), ep(3, '【bahamut】 第2集')];
    expect(findEpisode(shifted, 3)?.id, 3);
    final extras = [ep(1, '【dandan】 第1话 x'), ep(2, '【dandan】 C1 Opening')];
    expect(findEpisode(extras, 2), isNull);
  });

  test('filter blocks by type, colour and keyword', () {
    DanmakuComment c(int mode, int color, String text) =>
        DanmakuComment(time: Duration.zero, mode: mode, color: color, text: text);
    final scroll = c(1, 0xFFFFFF, 'Hello 前方高能');
    final bottom = c(4, 0xFFFFFF, 'b');
    final top = c(5, 0xFFFFFF, 't');
    final red = c(1, 0xFE0302, 'r');
    final all = [scroll, bottom, top, red];
    Iterable<DanmakuComment> kept(DanmakuFilter f) => all.where((x) => !f.blocks(x));

    expect(kept(DanmakuFilter()), all);
    expect(kept(DanmakuFilter(top: true)), [scroll, bottom, red]);
    expect(kept(DanmakuFilter(bottom: true)), [scroll, top, red]);
    expect(kept(DanmakuFilter(scroll: true)), [bottom, top]);
    expect(kept(DanmakuFilter(colored: true)), [scroll, bottom, top]);
    expect(kept(DanmakuFilter(words: ['hello'])), [bottom, top, red]);
    expect(kept(DanmakuFilter(words: ['', '  '])), all);
  });

  test('cursor emits once, survives jitter and does not flood after a seek', () {
    final cursor = DanmakuCursor([at(100), at(500), at(900), at(60000), at(60100)]);
    expect(cursor.advance(Duration.zero).due, isEmpty);
    expect(cursor.advance(const Duration(milliseconds: 600)).due.map((c) => c.text), ['100', '500']);
    expect(cursor.advance(const Duration(milliseconds: 550)).due, isEmpty);
    expect(cursor.advance(const Duration(milliseconds: 1000)).due.map((c) => c.text), ['900']);
    final seek = cursor.advance(const Duration(milliseconds: 60050));
    expect((seek.jumped, seek.due.length), (true, 0));
    expect(cursor.advance(const Duration(milliseconds: 60200)).due.map((c) => c.text), ['60100']);
    expect(cursor.advance(Duration.zero).jumped, isTrue);
    expect(cursor.advance(const Duration(milliseconds: 200)).due.map((c) => c.text), ['100']);
  });

  test('client parses comments and never leaks the token in errors', () async {
    final ok = DanmakuClient(
      'http://nas:9321/secret/',
      httpClient: MockClient((request) async {
        expect(request.url.path, '/secret/api/v2/comment/7');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'comments': [
                {'p': '2.5,5,255,[x]', 'm': '后'},
                {'p': '1.00,1,16777215,[x]', 'm': '先'},
                {'p': 'bad', 'm': 'x'},
              ],
            }),
          ),
          200,
        );
      }),
    );
    final comments = await ok.comments(7);
    expect(comments.map((c) => c.text), ['先', '后']);
    expect((comments.last.mode, comments.last.color), (5, 255));

    final denied = DanmakuClient('http://nas/secret', httpClient: MockClient((_) async => http.Response('', 401)));
    await expectLater(
      denied.comments(1),
      throwsA(isA<DanmakuServerException>().having((e) => '$e', 'text', isNot(contains('secret')))),
    );
  });
}
