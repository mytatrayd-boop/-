import 'dart:async';
import 'dart:io';

import 'package:bgtube/core/app_failure.dart';
import 'package:bgtube/data/local/app_database.dart';
import 'package:bgtube/data/local/drift_api_cache_store.dart';
import 'package:bgtube/data/youtube_api/quota_meter.dart';
import 'package:bgtube/data/youtube_api/youtube_data_api.dart';
import 'package:bgtube/data/youtube_api/youtube_json.dart';
import 'package:bgtube/domain/ports/auth_service.dart';
import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'youtube_data_api_test.dart' show FakeServer, TokenAuth, apiError, durationsBody, ok, playlistBody;

Map<String, dynamic> chartBody(List<String> ids) => {
      'items': [
        for (final id in ids)
          {
            'id': id,
            'snippet': {
              'title': 'T $id',
              'channelTitle': 'Chan',
              'thumbnails': {
                'medium': {'url': 'https://i.ytimg.com/$id.jpg'},
              },
            },
            'contentDetails': {'duration': 'PT3M5S'},
          },
      ],
    };

Map<String, dynamic> sourceBody(Map<String, (String channel, String title)> m) => {
      'items': [
        for (final e in m.entries)
          {
            'id': e.key,
            'snippet': {'channelId': e.value.$1, 'channelTitle': e.value.$2},
          },
      ],
    };

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late FakeServer server;
  late TokenAuth auth;
  late DateTime now;
  late YouTubeDataApi api;
  late DriftQuotaStore quotaStore;

  YouTubeDataApi build({http.Client? client}) {
    final c = Clock(() => now);
    return YouTubeDataApi(
      auth: auth,
      client: client ?? server.client,
      cache: DriftApiCacheStore(db),
      quota: QuotaMeter(quotaStore, clock: c),
      clock: c,
    );
  }

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    server = FakeServer();
    auth = TokenAuth();
    now = DateTime.utc(2026, 11, 26, 12);
    quotaStore = DriftQuotaStore(db);
    api = build();
  });
  tearDown(() async {
    await api.dispose();
    await db.close();
  });

  Future<int> general() async => (await api.quotaToday()).general.used;
  Future<int> searches() async => (await api.quotaToday()).search.used;

  /// الرواج: كل تصنيف يرد معرّفاته الخاصة (مع تكرار واحد بين الموسيقى والترفيه).
  void serveCharts() {
    server.handlers['videos'] = (r) {
      final q = r.url.queryParameters;
      if (q['chart'] != 'mostPopular') return ok(durationsBody({}));
      return switch (q['videoCategoryId']) {
        '10' => ok(chartBody(['m1', 'm2'])),
        '24' => ok(chartBody(['m2', 'e1'])),
        '27' => ok(chartBody(['d1'])),
        _ => ok(chartBody(['g1', 'g2'])),
      };
    };
  }

  group('trending (videos.list chart=mostPopular)', () {
    test('three category requests in the general bucket; music first; duplicates dropped', () async {
      serveCharts();
      final page = await api.trendingForListening(regionCode: 'SA');
      expect([for (final v in page.items) v.videoId], ['m1', 'm2', 'e1', 'd1']);
      expect(page.items.first.duration, const Duration(minutes: 3, seconds: 5));
      expect(page.stale, isFalse);
      final q = [for (final r in server.requests) r.url.queryParameters];
      expect([for (final p in q) p['videoCategoryId']]..sort(), ['10', '24', '27']);
      expect(q.every((p) => p['chart'] == 'mostPopular' && p['regionCode'] == 'SA'), isTrue);
      expect(server.requests.every((r) => r.url.host == 'www.googleapis.com'), isTrue);
      expect(server.requests.first.url.queryParameters.containsKey('key'), isFalse, reason: 'no API key (D29)');
      expect(await general(), 3);
      expect(await searches(), 0);
    });

    test('region: device value is upper-cased; an invalid value falls back to SA', () async {
      serveCharts();
      await api.trendingForListening(regionCode: 'tr');
      expect(server.requests.first.url.queryParameters['regionCode'], 'TR');
      server.requests.clear();
      await api.trendingForListening(regionCode: 'xyz', refresh: true);
      expect(server.requests.first.url.queryParameters['regionCode'], 'SA');
    });

    test('a failing or empty category is silently dropped; the rest still show', () async {
      server.handlers['videos'] = (r) => switch (r.url.queryParameters['videoCategoryId']) {
            '10' => ok(chartBody(['m1'])),
            '24' => apiError(400, 'videoChartNotFound'),
            _ => ok(chartBody([])),
          };
      final page = await api.trendingForListening(regionCode: 'SA');
      expect([for (final v in page.items) v.videoId], ['m1']);
      expect(server.requests.length, 3, reason: 'no general fallback while something remains');
    });

    test('all categories fail: the general chart is fetched', () async {
      server.handlers['videos'] = (r) => r.url.queryParameters.containsKey('videoCategoryId')
          ? apiError(400, 'videoChartNotFound')
          : ok(chartBody(['g1', 'g2']));
      final page = await api.trendingForListening(regionCode: 'SA');
      expect([for (final v in page.items) v.videoId], ['g1', 'g2']);
      expect(server.requests.length, 4);
      expect(server.requests.last.url.queryParameters.containsKey('videoCategoryId'), isFalse);
    });

    test('all categories empty: the general chart is fetched', () async {
      server.handlers['videos'] =
          (r) => r.url.queryParameters.containsKey('videoCategoryId') ? ok(chartBody([])) : ok(chartBody(['g1']));
      final page = await api.trendingForListening(regionCode: 'SA');
      expect(page.items.single.videoId, 'g1');
    });

    test('no internet on all: network failure and no pointless general request', () async {
      final calls = <Uri>[];
      api = build(client: MockClient((r) async {
        calls.add(r.url);
        throw const SocketException('offline');
      }));
      await expectLater(api.trendingForListening(regionCode: 'SA'),
          throwsA(isA<AppFailure>().having((f) => f.kind, 'kind', FailureKind.network)));
      expect(calls.length, 3);
    });

    test('quota exceeded without a cache: quotaExceeded; the other bucket is not touched', () async {
      server.handlers['videos'] = (_) => apiError(403, 'quotaExceeded');
      await expectLater(api.trendingForListening(regionCode: 'SA'),
          throwsA(isA<AppFailure>().having((f) => f.kind, 'kind', FailureKind.quotaExceeded)));
      expect((await api.quotaToday()).search.exhausted, isFalse);
    });

    test('quota exceeded after a cached copy: the saved copy is served as stale', () async {
      serveCharts();
      await api.trendingForListening(regionCode: 'SA');
      now = now.add(const Duration(hours: 7));
      server.handlers['videos'] = (_) => apiError(403, 'quotaExceeded');
      final page = await api.trendingForListening(regionCode: 'SA');
      expect(page.stale, isTrue);
      expect(page.items.length, 4);
      expect(page.fetchedAt!.toUtc(), DateTime.utc(2026, 11, 26, 12), reason: 'the time of the saved copy');
    });

    test('expired session passes through (not swallowed as a category failure)', () async {
      server.handlers['videos'] = (_) => http.Response('{"error":{"code":401}}', 401);
      await expectLater(api.trendingForListening(regionCode: 'SA'), throwsA(isA<AuthExpired>()));
    });

    test('missing permission passes through', () async {
      server.handlers['videos'] = (_) => apiError(403, 'insufficientPermissions');
      await expectLater(api.trendingForListening(regionCode: 'SA'),
          throwsA(isA<AppFailure>().having((f) => f.kind, 'kind', FailureKind.insufficientPermissions)));
    });

    test('6-hour cache: no request inside the window; a request after it; refresh bypasses', () async {
      serveCharts();
      await api.trendingForListening(regionCode: 'SA');
      expect(server.requests.length, 3);
      now = now.add(const Duration(hours: 5, minutes: 59));
      final cached = await api.trendingForListening(regionCode: 'SA');
      expect(server.requests.length, 3);
      expect(cached.fetchedAt!.toUtc(), DateTime.utc(2026, 11, 26, 12));
      await api.trendingForListening(regionCode: 'SA', refresh: true);
      expect(server.requests.length, 6);
      now = now.add(const Duration(hours: 6, minutes: 1));
      await api.trendingForListening(regionCode: 'SA');
      expect(server.requests.length, 9);
    });

    test('guest: notSignedIn, no request, no quota', () async {
      auth.status = AuthStatus.signedOut;
      await expectLater(api.trendingForListening(regionCode: 'SA'),
          throwsA(isA<AppFailure>().having((f) => f.kind, 'kind', FailureKind.notSignedIn)));
      expect(server.requests, isEmpty);
      expect(await general(), 0);
    });

    test('signing out mid-flight: the response is not returned', () async {
      final gate = Completer<void>();
      server.handlers['videos'] = (_) async {
        await gate.future;
        return ok(chartBody(['m1']));
      };
      final f = api.trendingForListening(regionCode: 'SA');
      final expectation = expectLater(f, throwsA(isA<AppFailure>().having((e) => e.kind, 'kind', FailureKind.notSignedIn)));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      auth.status = AuthStatus.signedOut;
      auth.changes.add(AuthStatus.signedOut);
      gate.complete();
      await expectation;
    });

    test('sign-out wipes the cache: signing in again fetches anew', () async {
      serveCharts();
      await api.trendingForListening(regionCode: 'SA');
      auth.status = AuthStatus.signedOut;
      auth.changes.add(AuthStatus.signedOut);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      auth.status = AuthStatus.signedIn;
      auth.changes.add(AuthStatus.signedIn);
      await api.trendingForListening(regionCode: 'SA');
      expect(server.requests.length, 6);
    });
  });

  group('listened channels (because you listened to …)', () {
    /// المصدر: قناتان (A مرتان، B مرة) + قناة بمعرّف غير UC.
    void serveListened() {
      server.handlers['videos'] = (r) {
        final q = r.url.queryParameters;
        if (q['part'] == 'snippet') {
          return ok(sourceBody({
            's1': ('UCaaaa', 'Chan A'),
            's2': ('UCbbbb', 'Chan B'),
            's3': ('UCaaaa', 'Chan A'),
            's4': ('HLweird', 'Weird'),
          }));
        }
        return ok(durationsBody({for (final id in q['id']!.split(',')) id: 'PT4M'}));
      };
      server.handlers['playlistItems'] = (r) {
        final p = r.url.queryParameters['playlistId'];
        return switch (p) {
          'UUaaaa' => ok(playlistBody([('a1', '2026-11-20T00:00:00Z'), ('s1', '2026-11-19T00:00:00Z'), ('a2', '2026-11-18T00:00:00Z')])),
          'UUbbbb' => ok(playlistBody([('b1', '2026-11-20T00:00:00Z')])),
          _ => http.Response('{"error":{"code":404}}', 404),
        };
      };
    }

    test('2 channels cost 4 units (3 channels = 5); the uploads playlist is derived UC->UU (no channels.list)', () async {
      serveListened();
      final page = await api.listenedChannelPicks(['s1', 's2', 's3', 's4']);
      expect(server.endpoints, ['videos', 'playlistItems', 'playlistItems', 'videos']);
      expect(server.endpoints.contains('channels'), isFalse);
      expect(await general(), 4, reason: 'source + 2 playlists + durations; the non-UC channel is skipped');
      expect(await searches(), 0);
      expect([for (final p in page.items) p.title], ['Chan A', 'Chan B'], reason: 'most listened first');
      expect(page.items.first.videos.first.duration, const Duration(minutes: 4));
      final playlists = [for (final r in server.requests) r.url.queryParameters['playlistId']].whereType<String>();
      expect(playlists, containsAll(['UUaaaa', 'UUbbbb']));
    });

    test('exclusion: heard (history) and queued videos are dropped; an emptied channel disappears', () async {
      serveListened();
      final page = await api.listenedChannelPicks(['s1', 's2', 's3'], exclude: {'s1', 'a1', 'b1'});
      expect([for (final p in page.items) p.title], ['Chan A']);
      expect([for (final v in page.items.single.videos) v.videoId], ['a2']);
    });

    test('exclusion changes nothing in the cache keys (no extra requests)', () async {
      serveListened();
      await api.listenedChannelPicks(['s1', 's2', 's3']);
      final n = server.requests.length;
      await api.listenedChannelPicks(['s1', 's2', 's3'], exclude: {'a1'});
      expect(server.requests.length, n);
    });

    test('at most 3 channels and the combined home open stays within 8 units', () async {
      server.handlers['videos'] = (r) {
        final q = r.url.queryParameters;
        if (q['chart'] == 'mostPopular') return ok(chartBody(['m1']));
        if (q['part'] == 'snippet') {
          return ok(sourceBody({
            for (var i = 1; i <= 5; i++) 'x$i': ('UCch$i', 'Chan $i'),
          }));
        }
        return ok(durationsBody({}));
      };
      server.handlers['playlistItems'] = (_) => ok(playlistBody([('p', '2026-11-20T00:00:00Z')]));
      final page = await api.listenedChannelPicks(['x1', 'x2', 'x3', 'x4', 'x5']);
      expect(page.items.length, lessThanOrEqualTo(3));
      await api.trendingForListening(regionCode: 'SA');
      expect(await general(), lessThanOrEqualTo(8));
      expect(await general(), 8);
    });

    test('a failing channel is skipped; all failing throws the first failure', () async {
      serveListened();
      server.handlers['playlistItems'] = (r) => r.url.queryParameters['playlistId'] == 'UUaaaa'
          ? http.Response('{"error":{"code":404}}', 404)
          : ok(playlistBody([('b1', '2026-11-20T00:00:00Z')]));
      final page = await api.listenedChannelPicks(['s1', 's2', 's3']);
      expect([for (final p in page.items) p.title], ['Chan B']);
    });

    test('all channels failing without a cache throws the first failure', () async {
      serveListened();
      server.handlers['playlistItems'] = (_) => http.Response('{"error":{"code":500}}', 500);
      await expectLater(api.listenedChannelPicks(['s1', 's2', 's3']),
          throwsA(isA<AppFailure>().having((f) => f.kind, 'kind', FailureKind.apiFailed)));
    });

    test('no seeds: empty and no request', () async {
      final page = await api.listenedChannelPicks(const []);
      expect(page.items, isEmpty);
      expect(server.requests, isEmpty);
    });

    test('guest: notSignedIn and no request', () async {
      auth.status = AuthStatus.signedOut;
      await expectLater(api.listenedChannelPicks(['s1']),
          throwsA(isA<AppFailure>().having((f) => f.kind, 'kind', FailureKind.notSignedIn)));
      expect(server.requests, isEmpty);
    });

    test('quota exhausted with a saved copy: served stale', () async {
      serveListened();
      await api.listenedChannelPicks(['s1', 's2', 's3']);
      now = now.add(const Duration(hours: 7));
      server.handlers['videos'] = (_) => apiError(403, 'quotaExceeded');
      server.handlers['playlistItems'] = (_) => apiError(403, 'quotaExceeded');
      final page = await api.listenedChannelPicks(['s1', 's2', 's3']);
      expect(page.stale, isTrue);
      expect(page.items, isNotEmpty);
    });
  });

  group('helpers', () {
    test('uploadsPlaylistOf: UC -> UU, anything else null', () {
      expect(uploadsPlaylistOf('UCabc123'), 'UUabc123');
      expect(uploadsPlaylistOf('UU123'), isNull);
      expect(uploadsPlaylistOf('UC'), isNull);
      expect(uploadsPlaylistOf(''), isNull);
    });

    test('parseVideoChannels reads channel id and unescaped title', () {
      final m = parseVideoChannels(sourceBody({'v1': ('UCx', 'A &amp; B')}));
      expect(m['v1'], (channelId: 'UCx', title: 'A & B'));
    });
  });
}
