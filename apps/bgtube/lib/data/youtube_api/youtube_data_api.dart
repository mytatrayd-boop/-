import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException, HandshakeException;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/app_failure.dart';
import '../../domain/models/video_ref.dart';
import '../../domain/models/youtube_content.dart';
import '../../domain/ports/api_cache_store.dart';
import '../../domain/ports/auth_service.dart';
import '../../domain/ports/youtube_api.dart';
import 'quota_meter.dart';
import 'youtube_json.dart';

/// مدد صلاحية الكاش (ARCHITECTURE: الذاكرة المؤقتة).
abstract final class CacheTtl {
  static const search = Duration(hours: 6);
  static const lists = Duration(minutes: 15);
  static const details = Duration(hours: 24);

  /// الرئيسية «مقترحة» (الميزة 11، D31).
  static const home = Duration(hours: 6);
}

/// حدود «مقترحة» (الميزة 11، D31). التكلفة الكاملة بلا كاش:
/// الرواج ≤ 3 + «لأنك استمعت» ≤ 5 (مقاطع المصدر، ثم رفع كل قناة، ثم المدد) = 8.
abstract final class HomeLimits {
  /// تصنيفات الرواج بترتيب الأولوية (معرّفات videoCategoryId): 10 الموسيقى،
  /// 24 الترفيه، 27 التعليم. حتى 3 طلبات.
  static const categories = ['10', '24', '27'];

  /// مقاطع كل تصنيف في طلبه الواحد.
  static const perCategory = 20;

  /// مقاطع الرواج العام (احتياط حين تسقط كل التصنيفات).
  static const generalChart = 25;

  /// أقصى ما يُعرض في «مختارة من يوتيوب».
  static const trendingTotal = 50;

  /// أقصى قنوات «لأنك استمعت».
  static const channels = 3;

  /// مقاطع تُجلب من قائمة رفع كل قناة، وأقصى ما يُعرض منها بعد الاستبعاد.
  static const fetchPerChannel = 10;
  static const showPerChannel = 8;

  /// أقصى مقاطع مصدر (السجل ثم المفضلة) في طلب videos.list الواحد.
  static const seeds = 50;
}

/// حدود الرئيسية «أحدث فيديوهات اشتراكاتي» (D29).
abstract final class FeedLimits {
  /// عدد القنوات المأخوذة من الاشتراكات (صفحة واحدة، الأنشط أولاً).
  static const channels = 25;

  /// آخر المقاطع من كل قناة.
  static const perChannel = 5;

  /// أقصى ما يُعرض في الرئيسية.
  static const total = 50;

  /// طلبات القوائم المتزامنة.
  static const parallel = 5;
}

/// تنفيذ [YouTubeApi] فوق HTTP (D29). الرمز من [AuthService] عند كل طلب، في
/// ترويسة Authorization فقط؛ لا مفتاح API، ولا رمز في الكاش أو السجلات أو
/// `AppFailure.debugDetail`. لا يُستعمل مع المستخرج أبداً (D4).
class YouTubeDataApi implements YouTubeApi {
  YouTubeDataApi({
    required AuthService auth,
    required http.Client client,
    required ApiCacheStore cache,
    required QuotaMeter quota,
    Clock? clock,
    this.timeout = const Duration(seconds: 20),
  })  : _auth = auth,
        // ignore: prefer_initializing_formals
        _client = client,
        // ignore: prefer_initializing_formals
        _cache = cache,
        // ignore: prefer_initializing_formals
        _quota = quota,
        _clock = clock ?? const Clock() {
    // الكاش كله يخص الحساب (حتى قوائم الرفع والمدد تكشف الاشتراكات والبحث): يُمسح
    // عند الخروج، وعند الدخول بعد انتهاء الجلسة (قد يكون حساباً آخر)، D29.
    _lastStatus = auth.status;
    _authSub = auth.statusChanges.listen(_onStatus);
    unawaited(_safe(() => _cache.deleteOlderThan(_clock.now().subtract(const Duration(days: 7)))));
  }

  late AuthStatus _lastStatus;
  Future<void>? _wiping;

  /// يزيد مع كل مسح للكاش (خروج، أو دخول بعد انتهاء الجلسة).
  int _generation = 0;

  /// الحساب تغيّر منذ بدأ الطلب: لا تُعاد بياناته (وللمستدعي: لا جلسة لهذا الطلب).
  void _guard(int generation) {
    if (generation != _generation) throw const AppFailure(FailureKind.notSignedIn, 'session changed');
  }

  /// للطلبات المركّبة: ما بدأ قبل مسح لا يُعاد بعده (حتى ما ابتُلع فشله كالمدد).
  Future<T> _scoped<T>(Future<T> Function() body) async {
    _onStatus(_auth.status);
    final generation = _generation;
    final result = await body();
    _guard(generation);
    return result;
  }

  /// يُستدعى من الحدث ومن كل طلب (الحالة تتغيّر قبل وصول الحدث، فلا يُقرأ كاش
  /// الحساب السابق في الفجوة).
  void _onStatus(AuthStatus s) {
    final prev = _lastStatus;
    if (s == prev) return;
    _lastStatus = s;
    if (s == AuthStatus.signedOut || (s == AuthStatus.signedIn && prev == AuthStatus.expired)) _wipe();
  }

  /// يمسح الكاش؛ الطلبات اللاحقة تنتظر انتهاء المسح فلا تقرأ بيانات الحساب السابق.
  void _wipe() {
    // جيل جديد: أي رد أو نسخة محفوظة من قبله لا يُكتب ولا يُعاد.
    _generation++;
    final previous = _wiping ?? Future<void>.value();
    _wiping = previous.then((_) => _safe(_cache.deleteAll));
  }

  /// بعد استعادة الجلسة عند الإقلاع (main): إن لم تكن جلسة يُمسح ما بقي (خروج لم
  /// يكتمل مسحه، أو تثبيت سابق).
  Future<void> clearIfSignedOut() async {
    if (_auth.status == AuthStatus.signedOut) {
      _wipe();
      await _wiping;
    }
  }

  static const host = 'www.googleapis.com';
  static const basePath = '/youtube/v3/';

  final AuthService _auth;
  final http.Client _client;
  final ApiCacheStore _cache;
  final QuotaMeter _quota;
  final Clock _clock;
  final Duration timeout;
  late final StreamSubscription<AuthStatus> _authSub;

  Future<void> dispose() => _authSub.cancel();

  // ───────────────────────── الطلبات العامة ─────────────────────────

  @override
  Future<ApiPage<SearchResult>> search(String query, {String? pageToken}) =>
      _scoped(() => _searchImpl(query, pageToken: pageToken));

  Future<ApiPage<SearchResult>> _searchImpl(String query, {String? pageToken}) async {
    final q = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    final r = await _get(
      'search',
      {
        'part': 'snippet',
        'type': 'video,channel',
        'maxResults': '20',
        'q': q,
        'pageToken': ?pageToken,
        'fields': 'nextPageToken,items(id(kind,videoId,channelId),'
            'snippet(title,channelTitle,thumbnails(default/url,medium/url)))',
      },
      bucket: QuotaBucket.search,
      cost: QuotaCost.search,
      ttl: CacheTtl.search,
      private: true,
    );
    final items = parseSearchItems(r.body);
    final durations = await _durations([
      for (final i in items)
        if (i is VideoResult) i.video.videoId,
    ]);
    return ApiPage(
      [
        for (final i in items)
          if (i is VideoResult) VideoResult(_withDuration(i.video, durations)) else i,
      ],
      nextPageToken: nextTokenOf(r.body),
      stale: r.stale,
    );
  }

  @override
  Future<ApiPage<VideoRef>> channelVideos(String channelId, {String? pageToken, bool refresh = false}) =>
      _scoped(() => _channelVideosImpl(channelId, pageToken: pageToken, refresh: refresh));

  Future<ApiPage<VideoRef>> _channelVideosImpl(String channelId, {String? pageToken, bool refresh = false}) async {
    final uploads = await _uploads([channelId]);
    final playlist = uploads.map[channelId];
    if (playlist == null) return ApiPage(const [], stale: uploads.stale);
    final r = await _playlistPage(playlist, max: 20, pageToken: pageToken, refresh: refresh);
    final videos = parsePlaylistItems(r.body).map((v) => v.ref).toList();
    final durations = await _durations([for (final v in videos) v.videoId]);
    return ApiPage(
      [for (final v in videos) _withDuration(v, durations)],
      nextPageToken: nextTokenOf(r.body),
      stale: r.stale || uploads.stale,
      rawCount: itemsOf(r.body).length,
    );
  }

  /// subscriptions.list (وحدة) ← channels.list للرفع (وحدة لكل 50) ← playlistItems
  /// لكل قناة (وحدة لكل قناة) ← videos.list للمدد (وحدة). ≈28 وحدة من الوعاء
  /// العام لتحديث كامل، ولا شيء من وعاء البحث.
  @override
  Future<ApiPage<VideoRef>> subscriptionFeed({bool refresh = false}) =>
      _scoped(() => _subscriptionFeedImpl(refresh: refresh));

  Future<ApiPage<VideoRef>> _subscriptionFeedImpl({bool refresh = false}) async {
    final subs = await _get(
      'subscriptions',
      {
        'part': 'snippet',
        'mine': 'true',
        'order': 'unread',
        'maxResults': '${FeedLimits.channels}',
        'fields': 'items(snippet(resourceId/channelId))',
      },
      cost: QuotaCost.read,
      ttl: CacheTtl.lists,
      private: true,
      refresh: refresh,
    );
    final channelIds = parseSubscriptionChannelIds(subs.body);
    if (channelIds.isEmpty) return ApiPage(const [], stale: subs.stale);
    final uploads = await _uploads(channelIds);
    var stale = subs.stale || uploads.stale;

    final playlists = [for (final id in channelIds) ?uploads.map[id]];
    final collected = <PlaylistVideo>[];
    AppFailure? firstFailure;
    var succeeded = 0;
    var next = 0;
    Future<void> worker() async {
      while (next < playlists.length) {
        final p = playlists[next++];
        try {
          final r = await _playlistPage(p, max: FeedLimits.perChannel, refresh: refresh);
          collected.addAll(parsePlaylistItems(r.body));
          if (r.stale) stale = true;
          succeeded++;
        } on AppFailure catch (f) {
          // الجلسة لا تخص قناة بعينها: توقف الكل.
          if (f.kind == FailureKind.authExpired || f.kind == FailureKind.notSignedIn) rethrow;
          if (f.kind == FailureKind.insufficientPermissions) rethrow;
          // قناة بلا رفع (404) أو نفاد الحصة لقناة غير مخزّنة: نتخطاها.
          if (f.kind == FailureKind.quotaExceeded) stale = true;
          firstFailure ??= f;
        }
      }
    }

    await Future.wait([for (var i = 0; i < FeedLimits.parallel; i++) worker()]);
    if (succeeded == 0 && firstFailure != null) throw firstFailure!;

    final seen = <String>{};
    collected.sort((a, b) {
      final x = a.publishedAt, y = b.publishedAt;
      if (x == null || y == null) return x == null ? (y == null ? 0 : 1) : -1;
      return y.compareTo(x);
    });
    final top = [
      for (final v in collected)
        if (seen.add(v.ref.videoId)) v.ref,
    ].take(FeedLimits.total).toList();
    final durations = await _durations([for (final v in top) v.videoId]);
    return ApiPage([for (final v in top) _withDuration(v, durations)], stale: stale);
  }

  // ───────────────────────── الرئيسية «مقترحة» (الميزة 11، D31) ─────────────────────────

  @override
  Future<ApiPage<VideoRef>> trendingForListening({required String regionCode, bool refresh = false}) =>
      _scoped(() => _trendingImpl(regionCode, refresh: refresh));

  static bool _fatalForSection(AppFailure f) =>
      f.kind == FailureKind.authExpired ||
      f.kind == FailureKind.notSignedIn ||
      f.kind == FailureKind.insufficientPermissions;

  /// لا يغيّر الرواج العام شيئاً: إعادة الطلب ستفشل بالسبب نفسه.
  static bool _outage(AppFailure f) =>
      f.kind == FailureKind.network || f.kind == FailureKind.quotaExceeded || f.kind == FailureKind.rateLimited;

  Future<ApiPage<VideoRef>?> _tryChart(String region, String category, bool refresh, List<AppFailure> failures) async {
    try {
      return await _chart(region, category, refresh);
    } on AppFailure catch (f) {
      if (_fatalForSection(f)) rethrow;
      // تصنيف غير مدعوم في المنطقة (400) أو نفاد أو انقطاع: يُسقط بصمت.
      failures.add(f);
      return null;
    }
  }

  Future<ApiPage<VideoRef>> _trendingImpl(String regionCode, {required bool refresh}) async {
    final region = RegExp(r'^[A-Za-z]{2}$').hasMatch(regionCode) ? regionCode.toUpperCase() : 'SA';
    final failures = <AppFailure>[];
    final pages = await Future.wait([
      for (final c in HomeLimits.categories) _tryChart(region, c, refresh, failures),
    ]);
    final seen = <String>{};
    final merged = <VideoRef>[];
    var stale = false;
    DateTime? oldest;
    for (final p in pages) {
      if (p == null) continue;
      stale = stale || p.stale;
      if (p.fetchedAt != null) oldest = oldest == null ? p.fetchedAt : _older(oldest, p.fetchedAt!);
      for (final v in p.items) {
        if (merged.length < HomeLimits.trendingTotal && seen.add(v.videoId)) merged.add(v);
      }
    }
    if (merged.isEmpty) {
      // كلها فشلت أو فارغة: الرواج العام، إلا إن كان السبب انقطاعاً/حصة لا يغيّره الطلب العام.
      if (failures.isNotEmpty && failures.every(_outage)) throw failures.first;
      return _chart(region, null, refresh);
    }
    return ApiPage(merged, stale: stale, fetchedAt: oldest);
  }

  /// `videos.list?chart=mostPopular` بوحدة واحدة. [category] null = الرواج العام.
  Future<ApiPage<VideoRef>> _chart(String region, String? category, bool refresh) async {
    final r = await _get(
      'videos',
      {
        'part': 'snippet,contentDetails',
        'chart': 'mostPopular',
        'regionCode': region,
        'videoCategoryId': ?category,
        'maxResults': '${category == null ? HomeLimits.generalChart : HomeLimits.perCategory}',
        'fields': 'items(id,snippet(title,channelTitle,thumbnails(default/url,medium/url)),contentDetails/duration)',
      },
      cost: QuotaCost.read,
      ttl: CacheTtl.home,
      private: false,
      refresh: refresh,
    );
    final items = parseRatedVideos(r.body);
    return ApiPage(items, stale: r.stale, fetchedAt: r.fetchedAt, rawCount: itemsOf(r.body).length);
  }

  /// مقاطع المصدر ← قنواتها (videos.list، وحدة) ← قائمة رفع كل قناة (UC→UU بلا
  /// طلب، وحدة للقناة) ← مدد الكل دفعة واحدة (وحدة). الاستبعاد بعد الجلب فلا
  /// يغيّر مفاتيح الكاش.
  @override
  Future<ApiPage<ListenedChannelPicks>> listenedChannelPicks(
    List<String> seedVideoIds, {
    Set<String> exclude = const {},
    bool refresh = false,
  }) =>
      _scoped(() => _listenedImpl(seedVideoIds, exclude, refresh: refresh));

  Future<ApiPage<ListenedChannelPicks>> _listenedImpl(
    List<String> seedVideoIds,
    Set<String> exclude, {
    required bool refresh,
  }) async {
    final seeds = seedVideoIds.toSet().take(HomeLimits.seeds).toList();
    if (seeds.isEmpty) return const ApiPage([]);
    final src = await _get(
      'videos',
      {'part': 'snippet', 'id': seeds.join(','), 'fields': 'items(id,snippet(channelId,channelTitle))'},
      cost: QuotaCost.read,
      ttl: CacheTtl.home,
      private: true,
      refresh: refresh,
    );
    final channelOf = parseVideoChannels(src.body);
    // الأكثر حضوراً في المصدر أولاً (المصدر مرتّب بالأحدث)، والتعادل للأسبق ظهوراً.
    final count = <String, int>{};
    final first = <String, int>{};
    final title = <String, String>{};
    for (var i = 0; i < seeds.length; i++) {
      final c = channelOf[seeds[i]];
      if (c == null) continue;
      count[c.channelId] = (count[c.channelId] ?? 0) + 1;
      first.putIfAbsent(c.channelId, () => i);
      title.putIfAbsent(c.channelId, () => c.title);
    }
    final ranked = (count.keys.where((id) => uploadsPlaylistOf(id) != null).toList()
          ..sort((a, b) => count[b]! != count[a]! ? count[b]!.compareTo(count[a]!) : first[a]!.compareTo(first[b]!)))
        .take(HomeLimits.channels)
        .toList();
    if (ranked.isEmpty) return ApiPage(const [], stale: src.stale, fetchedAt: src.fetchedAt);

    var stale = src.stale;
    var oldest = src.fetchedAt;
    final failures = <AppFailure>[];
    final fetched = await Future.wait([
      for (final id in ranked)
        () async {
          try {
            final r = await _playlistPage(uploadsPlaylistOf(id)!,
                max: HomeLimits.fetchPerChannel, refresh: refresh, private: true, ttl: CacheTtl.home);
            return (id: id, videos: parsePlaylistItems(r.body).map((v) => v.ref).toList(), r: r);
          } on AppFailure catch (f) {
            if (_fatalForSection(f)) rethrow;
            failures.add(f);
            return null;
          }
        }(),
    ]);
    final ok = [for (final f in fetched) ?f];
    if (ok.isEmpty) throw failures.first;
    for (final f in ok) {
      stale = stale || f.r.stale;
      oldest = _older(oldest, f.r.fetchedAt);
    }
    // مدد كل ما جُلب (قبل الاستبعاد) دفعة واحدة: وحدة واحدة ومفتاح كاش ثابت.
    final durations = await _durations([for (final f in ok) for (final v in f.videos) v.videoId]);
    final picks = <ListenedChannelPicks>[];
    for (final f in ok) {
      final videos = [
        for (final v in f.videos)
          if (!exclude.contains(v.videoId)) _withDuration(v, durations),
      ].take(HomeLimits.showPerChannel).toList();
      if (videos.isNotEmpty) picks.add(ListenedChannelPicks(channelId: f.id, title: title[f.id] ?? '', videos: videos));
    }
    return ApiPage(picks, stale: stale, fetchedAt: oldest);
  }

  @override
  Future<String?> myChannelTitle() =>
      _scoped(() => _myChannelTitleImpl());

  Future<String?> _myChannelTitleImpl() async {
    final r = await _get(
      'channels',
      {'part': 'snippet', 'mine': 'true', 'fields': 'items(snippet/title)'},
      cost: QuotaCost.read,
      ttl: CacheTtl.details,
      private: true,
    );
    return parseMyChannelTitle(r.body);
  }

  @override
  Future<QuotaUsage> quotaToday() => _quota.today();

  // ───────────────────────── المكتبة (الميزة 5) ─────────────────────────

  @override
  Future<ApiPage<PlaylistSummary>> myPlaylists({String? pageToken, bool refresh = false}) => _scoped(() async {
        final r = await _get(
          'playlists',
          {
            'part': 'snippet,contentDetails',
            'mine': 'true',
            'maxResults': '50',
            'pageToken': ?pageToken,
            'fields': 'nextPageToken,pageInfo/totalResults,'
                'items(id,snippet(title,thumbnails(default/url,medium/url)),contentDetails/itemCount)',
          },
          cost: QuotaCost.read,
          ttl: CacheTtl.lists,
          private: true,
          refresh: refresh,
        );
        return ApiPage(parsePlaylists(r.body),
            nextPageToken: nextTokenOf(r.body),
            stale: r.stale,
            total: totalOf(r.body),
            rawCount: itemsOf(r.body).length);
      });

  @override
  Future<ApiPage<VideoRef>> playlistVideos(String playlistId, {String? pageToken, bool refresh = false}) =>
      _scoped(() => _playlistVideosImpl(playlistId, pageToken: pageToken, refresh: refresh));

  /// صفحة من 50 (وحدة) ثم المدد (وحدة). [tokenPrefix] يميّز مصدر صفحات الإعجابات.
  Future<ApiPage<VideoRef>> _playlistVideosImpl(
    String playlistId, {
    String? pageToken,
    bool refresh = false,
    String tokenPrefix = '',
  }) async {
    final r = await _playlistPage(playlistId,
        max: 50, pageToken: pageToken, refresh: refresh, withTotal: true, private: true);
    final videos = parsePlaylistItems(r.body).map((v) => v.ref).toList();
    final durations = await _durations([for (final v in videos) v.videoId]);
    final next = nextTokenOf(r.body);
    return ApiPage(
      [for (final v in videos) _withDuration(v, durations)],
      nextPageToken: next == null ? null : '$tokenPrefix$next',
      stale: r.stale,
      total: totalOf(r.body),
      rawCount: itemsOf(r.body).length,
    );
  }

  /// بادئتا رمز الصفحة: قائمة الإعجابات أو `myRating=like`، فتبقى الصفحات التالية
  /// من المصدر نفسه.
  static const likesPlaylistPrefix = 'p:';
  static const likesRatingPrefix = 'r:';

  /// قائمة الإعجابات أولاً (`relatedPlaylists.likes`، موثّقة: الأحدث أولاً)، وإن
  /// لم تكن قناة أو ردّت 404/403 أو كانت أول صفحة فارغة فـ`videos.list?myRating=like`
  /// (وحدة لكل 50 بالمدد، وحد 1000 مقطع). D30.
  @override
  Future<ApiPage<VideoRef>> likedVideos({String? pageToken, bool refresh = false}) => _scoped(() async {
        if (pageToken != null && pageToken.startsWith(likesRatingPrefix)) {
          return _ratedPage(pageToken.substring(likesRatingPrefix.length), refresh: refresh);
        }
        final likes = await _likesPlaylistId();
        if (pageToken != null && pageToken.startsWith(likesPlaylistPrefix)) {
          if (likes == null) return _ratedPage(null, refresh: refresh);
          return _playlistVideosImpl(likes,
              pageToken: pageToken.substring(likesPlaylistPrefix.length),
              refresh: refresh,
              tokenPrefix: likesPlaylistPrefix);
        }
        if (likes != null) {
          try {
            final page =
                await _playlistVideosImpl(likes, refresh: refresh, tokenPrefix: likesPlaylistPrefix);
            if (!page.emptyResponse) return page;
          } on _HttpFailure catch (f) {
            if (f.status != 404 && f.status != 403) rethrow;
            debugPrint('likes playlist unavailable: HTTP ${f.status}');
          }
        }
        return _ratedPage(null, refresh: refresh);
      });

  /// معرّف قائمة الإعجابات من قناة المستخدم (وحدة، كاش 24 ساعة). null دون قناة.
  Future<String?> _likesPlaylistId() async {
    final r = await _get(
      'channels',
      {'part': 'contentDetails', 'mine': 'true', 'fields': 'items(contentDetails/relatedPlaylists/likes)'},
      cost: QuotaCost.read,
      ttl: CacheTtl.details,
      private: true,
    );
    return parseLikesPlaylistId(r.body);
  }

  Future<ApiPage<VideoRef>> _ratedPage(String? pageToken, {bool refresh = false}) async {
    final r = await _get(
      'videos',
      {
        'part': 'snippet,contentDetails',
        'myRating': 'like',
        'maxResults': '50',
        'pageToken': ?pageToken,
        'fields': 'nextPageToken,pageInfo/totalResults,'
            'items(id,snippet(title,channelTitle,thumbnails(default/url,medium/url)),contentDetails/duration)',
      },
      cost: QuotaCost.read,
      ttl: CacheTtl.lists,
      private: true,
      refresh: refresh,
    );
    final next = nextTokenOf(r.body);
    return ApiPage(
      parseRatedVideos(r.body),
      nextPageToken: next == null ? null : '$likesRatingPrefix$next',
      stale: r.stale,
      total: totalOf(r.body),
      rawCount: itemsOf(r.body).length,
    );
  }

  @override
  Future<ApiPage<ChannelSummary>> mySubscriptions({String? pageToken, bool refresh = false}) => _scoped(() async {
        final r = await _get(
          'subscriptions',
          {
            'part': 'snippet',
            'mine': 'true',
            'order': 'alphabetical',
            'maxResults': '50',
            'pageToken': ?pageToken,
            'fields': 'nextPageToken,items(snippet(title,resourceId/channelId,thumbnails(default/url,medium/url)))',
          },
          cost: QuotaCost.read,
          ttl: CacheTtl.lists,
          private: true,
          refresh: refresh,
        );
        return ApiPage(parseSubscriptionChannels(r.body),
            nextPageToken: nextTokenOf(r.body), stale: r.stale, rawCount: itemsOf(r.body).length);
      });

  // ───────────────────────── مساعدات مركّبة ─────────────────────────

  /// [withTotal] يطلب `pageInfo/totalResults` (قوائم المكتبة ورسالة «n من m»).
  Future<_Fetched> _playlistPage(
    String playlistId, {
    required int max,
    String? pageToken,
    bool refresh = false,
    bool withTotal = false,
    bool private = false,
    Duration ttl = CacheTtl.lists,
  }) =>
      _get(
        'playlistItems',
        {
          'part': 'snippet,contentDetails',
          'playlistId': playlistId,
          'maxResults': '$max',
          'pageToken': ?pageToken,
          'fields': '${withTotal ? 'pageInfo/totalResults,' : ''}'
              'nextPageToken,items(snippet(title,videoOwnerChannelTitle,resourceId/videoId,'
              'thumbnails(default/url,medium/url)),contentDetails/videoPublishedAt)',
        },
        cost: QuotaCost.read,
        ttl: ttl,
        private: private,
        refresh: refresh,
      );

  /// قوائم الرفع للقنوات (وحدة لكل 50 قناة، كاش 24 ساعة).
  Future<({Map<String, String> map, bool stale})> _uploads(List<String> channelIds) async {
    final map = <String, String>{};
    var stale = false;
    for (var i = 0; i < channelIds.length; i += 50) {
      final batch = channelIds.sublist(i, i + 50 > channelIds.length ? channelIds.length : i + 50);
      final r = await _get(
        'channels',
        {
          'part': 'contentDetails',
          'id': batch.join(','),
          'maxResults': '50',
          'fields': 'items(id,contentDetails/relatedPlaylists/uploads)',
        },
        cost: QuotaCost.read,
        ttl: CacheTtl.details,
        private: false,
      );
      map.addAll(parseUploads(r.body));
      stale = stale || r.stale;
    }
    return (map: map, stale: stale);
  }

  /// المدد دفعة واحدة (حتى 50 معرّفاً لكل وحدة). تحسين لا يُفشل القائمة: أي خطأ
  /// هنا يعيد ما توفّر بلا مدد.
  Future<Map<String, Duration>> _durations(List<String> ids) async {
    final unique = ids.toSet().toList();
    final out = <String, Duration>{};
    for (var i = 0; i < unique.length; i += 50) {
      final batch = unique.sublist(i, i + 50 > unique.length ? unique.length : i + 50);
      try {
        final r = await _get(
          'videos',
          {'part': 'contentDetails', 'id': batch.join(','), 'fields': 'items(id,contentDetails/duration)'},
          cost: QuotaCost.read,
          ttl: CacheTtl.details,
          private: false,
        );
        out.addAll(parseDurations(r.body));
      } on AppFailure catch (f) {
        debugPrint('durations skipped: ${f.kind.name}');
        return out;
      }
    }
    return out;
  }

  static VideoRef _withDuration(VideoRef v, Map<String, Duration> d) =>
      d[v.videoId] == null ? v : v.copyWith(duration: d[v.videoId]);

  // ───────────────────────── الطلب الواحد ─────────────────────────

  /// مفتاح الكاش: المسار + المعاملات مرتبة. لا رمز فيه.
  @visibleForTesting
  static String cacheKey(String endpoint, Map<String, String> params) {
    final keys = params.keys.toList()..sort();
    return '$endpoint?${keys.map((k) => '$k=${Uri.encodeQueryComponent(params[k]!)}').join('&')}';
  }

  Future<_Fetched> _get(
    String endpoint,
    Map<String, String> params, {
    QuotaBucket bucket = QuotaBucket.general,
    required int cost,
    required Duration ttl,
    required bool private,
    bool refresh = false,
  }) async {
    final key = cacheKey(endpoint, params);
    _onStatus(_auth.status);
    final generation = _generation;
    final wiping = _wiping;
    if (wiping != null) await wiping;
    final cached = await _safeRead(key);
    _guard(generation);
    final now = _clock.now();
    if (!refresh && cached != null && cached.isFresh(now)) {
      final body = _decode(cached.json);
      if (body != null) return _Fetched(body, stale: false, fetchedAt: cached.fetchedAt);
    }

    // النسخة المحفوظة قُرئت قبل أي مسح لاحق: لا تُعاد إن تغيّر الجيل.
    _Fetched fallback(AppFailure f) {
      _guard(generation);
      final body = cached == null ? null : _decode(cached.json);
      if (body == null) throw f;
      return _Fetched(body, stale: true, fetchedAt: cached!.fetchedAt);
    }

    final exhaustedKind =
        bucket == QuotaBucket.search ? FailureKind.searchQuotaExceeded : FailureKind.quotaExceeded;
    if (!await _quota.canSpend(bucket, cost)) {
      return fallback(AppFailure(exhaustedKind));
    }

    final uri = Uri.https(host, '$basePath$endpoint', params);
    http.Response? res;
    for (var attempt = 0; attempt < 2; attempt++) {
      // notSignedIn وAuthExpired من المنفذ تمر كما هي (ولا تُحسب من الحصة).
      final token = await _auth.accessToken();
      // يُحسب مرة واحدة لكل طلب يُرسل (إعادة 401 لا تُحسب مرتين).
      if (attempt == 0) await _quota.spend(bucket, cost);
      try {
        res = await _client
            .get(uri, headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'})
            .timeout(timeout);
      } on TimeoutException {
        return fallback(AppFailure(FailureKind.network, '$endpoint timeout'));
      } on SocketException {
        return fallback(AppFailure(FailureKind.network, '$endpoint socket'));
      } on HandshakeException {
        return fallback(AppFailure(FailureKind.network, '$endpoint tls'));
      } on http.ClientException {
        return fallback(AppFailure(FailureKind.network, '$endpoint client'));
      }
      if (res.statusCode != 401) break;
      // رمز مرفوض: يُبطَل ويُطلب جديد مرة واحدة؛ رفض ثانٍ = انتهت الجلسة.
      await _auth.invalidateAccessToken(token);
      if (attempt == 1) throw const AuthExpired();
    }
    final response = res!;
    // رد أُرسل قبل الخروج ووصل بعده: لا يُكتب ولا يُعاد.
    _guard(generation);

    if (response.statusCode == 200) {
      final body = _decode(response.body);
      if (body == null) return fallback(AppFailure(FailureKind.apiFailed, '$endpoint bad json'));
      // الفحص متزامن قبل إصدار الكتابة؛ أي مسح بعده يُصدَر بعدها في طابور drift.
      _guard(generation);
      await _safe(() => _cache.write(
            key,
            CachedResponse(json: response.body, fetchedAt: _clock.now(), ttl: ttl),
            private: private,
          ));
      _guard(generation);
      return _Fetched(body, stale: false, fetchedAt: _clock.now());
    }

    Object? errorBody;
    try {
      errorBody = jsonDecode(response.body);
    } catch (_) {}
    final reasons = errorReasons(errorBody);
    final detail = '$endpoint HTTP ${response.statusCode}${reasons.isEmpty ? '' : ' ${reasons.join(',')}'}';
    if (reasons.contains('quotaExceeded') || reasons.contains('dailyLimitExceeded')) {
      // وعاء نقطة النهاية التي ردّت وحدها (نفاد البحث لا يوقف الرئيسية).
      await _quota.markExhausted(bucket);
      return fallback(AppFailure(exhaustedKind, detail));
    }
    // الإذن الممنوح لا يغطي النطاق (رُفض مربع youtube.readonly أو سُحب): يلزم منحه.
    if (reasons.contains('insufficientPermissions') ||
        response.headers['www-authenticate']?.contains('insufficient_scope') == true) {
      throw AppFailure(FailureKind.insufficientPermissions, detail);
    }
    if (response.statusCode == 429 ||
        reasons.contains('rateLimitExceeded') ||
        reasons.contains('userRateLimitExceeded')) {
      return fallback(AppFailure(FailureKind.rateLimited, detail));
    }
    return fallback(_HttpFailure(FailureKind.apiFailed, detail, response.statusCode));
  }

  static Json? _decode(String s) {
    try {
      final v = jsonDecode(s);
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }

  Future<CachedResponse?> _safeRead(String key) async {
    try {
      return await _cache.read(key);
    } catch (e) {
      debugPrint('api cache read failed: ${e.runtimeType}');
      return null;
    }
  }

  static Future<void> _safe(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      debugPrint('api cache write failed: ${e.runtimeType}');
    }
  }
}

/// فشل HTTP بحالته (داخلي): لمعرفة أن قائمة الإعجابات غير متاحة (404/403) دون
/// تحليل النص التشخيصي.
class _HttpFailure extends AppFailure {
  const _HttpFailure(super.kind, super.debugDetail, this.status);
  final int status;
}

class _Fetched {
  const _Fetched(this.body, {required this.stale, required this.fetchedAt});
  final Json body;
  final bool stale;

  /// وقت جلب البيانات فعلاً (الكاش: وقت كتابته).
  final DateTime fetchedAt;
}

DateTime _older(DateTime a, DateTime b) => a.isBefore(b) ? a : b;
