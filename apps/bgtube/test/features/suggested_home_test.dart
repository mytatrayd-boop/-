import 'dart:async';

import 'package:bgtube/app.dart';
import 'package:bgtube/core/app_failure.dart';
import 'package:bgtube/core/providers.dart';
import 'package:bgtube/data/settings/prefs_home_tab_store.dart';
import 'package:bgtube/domain/models/library_entries.dart';
import 'package:bgtube/domain/models/video_ref.dart';
import 'package:bgtube/domain/models/youtube_content.dart';
import 'package:bgtube/domain/playback_queue_model.dart';
import 'package:bgtube/domain/ports/auth_service.dart';
import 'package:bgtube/domain/ports/favorites_repository.dart';
import 'package:bgtube/domain/ports/home_tab_store.dart';
import 'package:bgtube/domain/ports/play_history.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'package:bgtube/features/home/suggested_controller.dart';

import '../fakes/fake_auth_service.dart';
import 'home_screen_test.dart' show FakeApi, vid;
import 'player_screen_test.dart' show FakeController;
import 'queue_screen_test.dart' show FakePlaylists;

class MemTabStore implements HomeTabStore {
  MemTabStore([this.value]);
  HomeTab? value;
  bool failing = false;
  @override
  Future<HomeTab?> load() async => value;
  @override
  Future<void> save(HomeTab tab) async {
    if (failing) throw StateError('disk');
    value = tab;
  }
}

HistoryEntry hist(int i, VideoRef v) => HistoryEntry(id: i, ref: v, playedAt: DateTime(2026, 11, 26, 10, i));

ApiPage<ListenedChannelPicks> picks(Map<String, List<VideoRef>> m, {bool stale = false}) => ApiPage([
      for (final e in m.entries) ListenedChannelPicks(channelId: 'UC${e.key}', title: e.key, videos: e.value),
    ], stale: stale);

void main() {
  late FakeController c;
  late FakeApi api;
  late MemTabStore store;
  late FakeAuthService auth;
  setUp(() {
    c = FakeController();
    api = FakeApi();
    store = MemTabStore();
    auth = FakeAuthService(AuthStatus.signedIn);
    api.onTrending = (_, _) => ApiPage([vid(1), vid(2)], fetchedAt: DateTime(2026, 11, 26, 15, 10));
  });

  Future<void> pump(
    WidgetTester t, {
    Locale locale = const Locale('ar'),
    List<HistoryEntry> history = const [],
    List<VideoRef> favorites = const [],
    String? region,
    Size? size,
    double? textScale,
  }) async {
    {
      // الافتراضي: طويلة كي تُبنى كل الأقسام (القائمة كسولة)؛ التمرير بحجم صريح.
      t.view.physicalSize = size ?? const Size(400, 3000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
    }
    if (textScale != null) {
      t.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    }
    final initial = await store.load();
    await t.pumpWidget(ProviderScope(
      overrides: [
        playbackControllerProvider.overrideWithValue(c),
        youTubeApiProvider.overrideWithValue(api),
        authServiceProvider.overrideWithValue(auth),
        riskAckStoreProvider.overrideWithValue(MemRiskAckStore(true)),
        localPlaylistRepositoryProvider.overrideWithValue(FakePlaylists()),
        homeTabStoreProvider.overrideWithValue(store),
        initialHomeTabProvider.overrideWithValue(initial),
        historyRepositoryProvider.overrideWithValue(MemoryHistoryRepository(initial: history)),
        favoritesRepositoryProvider.overrideWithValue(MemoryFavoritesRepository(favorites)),
        if (region != null) regionCodeProvider.overrideWithValue(region),
      ],
      child: BgtubeApp(locale: locale),
    ));
    await t.pumpAndSettle();
  }

  /// يستدعي refresh مباشرة عبر ProviderScope (ما يعادل سحب للتحديث).
  Future<void> pullToRefresh(WidgetTester t) async {
    final ctx = t.element(find.byType(BgtubeApp));
    final container = ProviderScope.containerOf(ctx);
    await container.read(suggestedProvider.notifier).refresh();
    await t.pump(); // إطار واحد لإيصال إشعار Riverpod.
    await t.pumpAndSettle();
  }

  group('remembering the face', () {
    testWidgets('first run opens on Suggested and does not touch the subscriptions feed', (t) async {
      await pump(t);
      expect(find.byKey(const Key('suggestedFace')), findsOneWidget);
      expect(find.text('مختارة من يوتيوب'), findsOneWidget);
      expect(api.feedCalls, isEmpty, reason: 'the hidden face costs no quota');
      expect(api.trendingCalls.length, 1);
    });

    testWidgets('opens on the last chosen face; the choice is saved when tapped', (t) async {
      store.value = HomeTab.subscriptions;
      await pump(t);
      expect(find.text('أحدث فيديوهات اشتراكاتك'), findsOneWidget);
      expect(api.trendingCalls, isEmpty, reason: 'Suggested was not opened');
      await t.tap(find.byKey(const Key('tabSuggested')));
      await t.pumpAndSettle();
      expect(store.value, HomeTab.suggested);
      expect(api.trendingCalls.length, 1);
    });

    testWidgets('after a restart the saved face wins', (t) async {
      await pump(t);
      await t.tap(find.byKey(const Key('tabSubscriptions')));
      await t.pumpAndSettle();
      expect(store.value, HomeTab.subscriptions);
      await t.pumpWidget(const SizedBox());
      await pump(t);
      expect(find.text('أحدث فيديوهات اشتراكاتك'), findsOneWidget);
    });

    testWidgets('a failing save still switches', (t) async {
      store.failing = true;
      await pump(t);
      await t.tap(find.byKey(const Key('tabSubscriptions')));
      await t.pumpAndSettle();
      expect(find.text('أحدث فيديوهات اشتراكاتك'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('switching back and forth does not reload (no automatic refresh)', (t) async {
      await pump(t);
      await t.tap(find.byKey(const Key('tabSubscriptions')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('tabSuggested')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('tabSubscriptions')));
      await t.pumpAndSettle();
      expect(api.trendingCalls.length, 1);
      expect(api.feedCalls.length, 1);
      expect(find.byKey(const Key('suggestedFace'), skipOffstage: false), findsOneWidget, reason: 'kept alive offstage');
    });

    testWidgets('each face keeps its scroll position', (t) async {
      api.onTrending = (_, _) => ApiPage([for (var i = 1; i <= 30; i++) vid(i)]);
      await pump(t, size: const Size(400, 700));
      await t.drag(find.byKey(const Key('suggestedList')), const Offset(0, -600));
      await t.pumpAndSettle();
      double offset() => t
          .state<ScrollableState>(find.descendant(of: find.byKey(const Key('suggestedList')), matching: find.byType(Scrollable)))
          .position
          .pixels;
      final before = offset();
      expect(before, greaterThan(300));
      await t.tap(find.byKey(const Key('tabSubscriptions')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('tabSuggested')));
      await t.pumpAndSettle();
      expect(offset(), before);
    });

    test('PrefsHomeTabStore round-trips; unknown values mean no choice', () async {
      SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
      final s = PrefsHomeTabStore(SharedPreferencesAsync());
      expect(await s.load(), isNull);
      await s.save(HomeTab.subscriptions);
      expect(await PrefsHomeTabStore(SharedPreferencesAsync()).load(), HomeTab.subscriptions);
      await SharedPreferencesAsync().setString(PrefsHomeTabStore.key, 'garbage');
      expect(await s.load(), isNull);
    });
  });

  group('the chip', () {
    testWidgets('sits above the search field; Suggested is on the right in RTL; 48dp tall', (t) async {
      await pump(t);
      final chip = t.getRect(find.byKey(const Key('homeTabChip')));
      expect(chip.height, 48);
      expect(chip.bottom, lessThanOrEqualTo(t.getRect(find.byKey(const Key('searchField'))).top));
      expect(t.getCenter(find.byKey(const Key('tabSuggested'))).dx,
          greaterThan(t.getCenter(find.byKey(const Key('tabSubscriptions'))).dx));
    });

    testWidgets('English is LTR: Suggested on the left', (t) async {
      await pump(t, locale: const Locale('en'));
      expect(t.getCenter(find.byKey(const Key('tabSuggested'))).dx,
          lessThan(t.getCenter(find.byKey(const Key('tabSubscriptions'))).dx));
    });

    testWidgets('semantics: current face and option number', (t) async {
      final h = t.ensureSemantics();
      await pump(t);
      expect(find.bySemanticsLabel('الوجه الحالي: مقترحة، الخيار 1 من 2'), findsOneWidget);
      expect(find.bySemanticsLabel('اشتراكاتي، الخيار 2 من 2'), findsOneWidget);
      h.dispose();
    });

    testWidgets('search results replace the face; the chip and the field stay', (t) async {
      api.onSearch = (_, _) => ApiPage([VideoResult(vid(9))]);
      await pump(t);
      await t.enterText(find.byKey(const Key('searchField')), 'rock');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('video_VID00000009')), findsOneWidget);
      expect(find.byKey(const Key('homeTabChip')), findsOneWidget);
      expect(find.byKey(const Key('searchField')), findsOneWidget);
      expect(find.text('مختارة من يوتيوب'), findsNothing);
      await t.tap(find.byKey(const Key('closeSearch')));
      await t.pumpAndSettle();
      expect(find.text('مختارة من يوتيوب'), findsOneWidget);
      expect(api.trendingCalls.length, 1);
    });
  });

  group('guest', () {
    testWidgets('invitation without any network request; the search and paste stay', (t) async {
      auth = FakeAuthService(AuthStatus.signedOut);
      await pump(t);
      expect(find.byKey(const Key('suggestedGuest')), findsOneWidget);
      expect(find.text('سجّل الدخول لرؤية المقترحات'), findsOneWidget);
      expect(find.byKey(const Key('suggestedSignIn')), findsOneWidget);
      expect(find.byKey(const Key('searchField')), findsOneWidget);
      expect(find.byKey(const Key('pasteButton')), findsOneWidget);
      expect(find.byKey(const Key('homeTabChip')), findsOneWidget);
      expect(api.trendingCalls, isEmpty);
      expect(api.listenedCalls, isEmpty);
      expect(api.feedCalls, isEmpty);
    });

    testWidgets('the subscriptions face is the same invitation as before', (t) async {
      auth = FakeAuthService(AuthStatus.signedOut);
      store.value = HomeTab.subscriptions;
      await pump(t);
      expect(find.byKey(const Key('guestHome')), findsOneWidget);
      expect(api.feedCalls, isEmpty);
    });

    testWidgets('signing out clears the sections; signing in again loads anew', (t) async {
      await pump(t);
      expect(find.byKey(const Key('video_VID00000001')), findsOneWidget);
      auth.emit(AuthStatus.signedOut);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('suggestedGuest')), findsOneWidget);
      expect(find.byKey(const Key('video_VID00000001')), findsNothing);
      auth.emit(AuthStatus.signedIn);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('video_VID00000001')), findsOneWidget);
      expect(api.trendingCalls.length, 2);
    });

    testWidgets('expired session: message and sign-in, no request', (t) async {
      auth = FakeAuthService(AuthStatus.expired);
      await pump(t);
      expect(find.byKey(const Key('suggestedSignIn')), findsOneWidget);
      expect(api.trendingCalls, isEmpty);
    });
  });

  group('trending section', () {
    testWidgets('disclaimer, rows, last update time; region comes from the device (default SA)', (t) async {
      t.platformDispatcher.localesTestValue = [const Locale('ar')];
      addTearDown(t.platformDispatcher.clearLocalesTestValue);
      await pump(t);
      expect(find.textContaining('وليست توصيات حسابك الشخصية في يوتيوب'), findsOneWidget);
      expect(find.byKey(const Key('video_VID00000001')), findsOneWidget);
      expect(find.byKey(const Key('video_VID00000002')), findsOneWidget);
      expect(find.textContaining('آخر تحديث'), findsOneWidget);
      expect(api.trendingCalls.single.region, 'SA');
      expect(api.trendingCalls.single.refresh, isFalse);
    });

    testWidgets('the device region is used', (t) async {
      await pump(t, region: 'EG');
      expect(api.trendingCalls.single.region, 'EG');
    });

    testWidgets('the info button opens the detailed explanation', (t) async {
      await pump(t);
      await t.tap(find.byKey(const Key('suggestedInfo')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('suggestedInfoBody')), findsOneWidget);
      expect(find.textContaining('الواجهة الرسمية ليوتيوب لا تتيح'), findsOneWidget);
    });

    testWidgets('the info button is a 48dp target', (t) async {
      await pump(t);
      final r = t.getRect(find.byKey(const Key('suggestedInfo')));
      expect(r.width, greaterThanOrEqualTo(48));
      expect(r.height, greaterThanOrEqualTo(48));
    });

    testWidgets('tapping a row plays it', (t) async {
      await pump(t);
      await t.tap(find.byKey(const Key('video_VID00000001')));
      await t.pumpAndSettle();
      expect(c.played, ['VID00000001']);
    });

    testWidgets('empty: friendly text, not a blank screen', (t) async {
      api.onTrending = (_, _) => const ApiPage([]);
      await pump(t);
      expect(find.byKey(const Key('trendingEmpty')), findsOneWidget);
      expect(find.text('لا مقاطع رائجة لمنطقتك الآن. اسحب للتحديث لاحقاً'), findsOneWidget);
    });

    testWidgets('loading: skeletons per section while the other already shows', (t) async {
      final gate = Completer<ApiPage<VideoRef>>();
      api.onTrending = (_, _) => gate.future;
      api.onListened = (_, _, _) => picks({'Alpha': [vid(5)]});
      await pump(t, history: [hist(1, vid(100))]);
      expect(find.byKey(const Key('trendingSkeleton')), findsOneWidget);
      expect(find.byKey(const Key('video_VID00000005')), findsOneWidget, reason: 'ready sections appear at once');
      gate.complete(ApiPage([vid(1)]));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('trendingSkeleton')), findsNothing);
      expect(find.byKey(const Key('video_VID00000001')), findsOneWidget);
    });
  });

  group('because you listened', () {
    testWidgets('hidden without history or favorites, and no request is made', (t) async {
      await pump(t);
      expect(api.listenedCalls, isEmpty);
      expect(find.textContaining('لأنك استمعت'), findsNothing);
      expect(find.byKey(const Key('listenedSkeleton')), findsNothing);
    });

    testWidgets('seeds: history newest first then favorites; excluded: history and the queue', (t) async {
      api.onListened = (_, _, _) => picks({
            'Alpha': [vid(10), vid(11)],
            'Beta': [vid(12)],
          });
      c.queueState.value = QueueSnapshot(
        entries: [QueueEntry(key: 1, ref: vid(77))],
        currentKey: 1,
      );
      await pump(t,
          history: [hist(2, vid(50)), hist(1, vid(51))],
          favorites: [vid(60), vid(50)]);
      final call = api.listenedCalls.single;
      expect(call.seeds, [vid(50).videoId, vid(51).videoId, vid(60).videoId]);
      expect(call.exclude, {vid(50).videoId, vid(51).videoId, vid(77).videoId});
      expect(find.text('لأنك استمعت إلى Alpha'), findsOneWidget);
      expect(find.text('لأنك استمعت إلى Beta'), findsOneWidget);
      expect(find.byKey(const Key('video_VID00000010')), findsOneWidget);
      expect(find.byKey(const Key('video_VID00000012')), findsOneWidget);
    });

    testWidgets('favorites alone are enough', (t) async {
      api.onListened = (_, _, _) => picks({'Alpha': [vid(10)]});
      await pump(t, favorites: [vid(60)]);
      expect(api.listenedCalls.length, 1);
      expect(find.text('لأنك استمعت إلى Alpha'), findsOneWidget);
    });

    testWidgets('everything already heard: no empty section', (t) async {
      api.onListened = (_, _, _) => const ApiPage([]);
      await pump(t, history: [hist(1, vid(50))]);
      expect(find.textContaining('لأنك استمعت'), findsNothing);
      expect(find.byKey(const Key('listenedSkeleton')), findsNothing);
    });

    testWidgets('English heading', (t) async {
      api.onListened = (_, _, _) => picks({'Alpha': [vid(10)]});
      await pump(t, locale: const Locale('en'), history: [hist(1, vid(50))]);
      expect(find.text('Because you listened to Alpha'), findsOneWidget);
      expect(find.text('Picked from YouTube'), findsOneWidget);
    });
  });

  group('failures stay inside the affected section', () {
    testWidgets('trending fails (no internet): its card shows, the listened section stays; retry only reloads it',
        (t) async {
      var fail = true;
      api.onTrending = (_, _) => fail ? throw const AppFailure(FailureKind.network) : ApiPage([vid(1)]);
      api.onListened = (_, _, _) => picks({'Alpha': [vid(10)]});
      await pump(t, history: [hist(1, vid(50))]);
      expect(find.byKey(const Key('trendingError')), findsOneWidget);
      expect(find.text('لا يوجد اتصال بالإنترنت'), findsOneWidget);
      expect(find.byKey(const Key('video_VID00000010')), findsOneWidget);
      fail = false;
      await t.tap(find.byKey(const Key('sectionRetry')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('trendingError')), findsNothing);
      expect(find.byKey(const Key('video_VID00000001')), findsOneWidget);
      expect(api.trendingCalls.length, 2);
      expect(api.listenedCalls.length, 1);
    });

    testWidgets('listened fails: trending stays', (t) async {
      api.onListened = (_, _, _) => throw const AppFailure(FailureKind.apiFailed);
      await pump(t, history: [hist(1, vid(50))]);
      expect(find.byKey(const Key('listenedError')), findsOneWidget);
      expect(find.byKey(const Key('trendingError')), findsNothing);
      expect(find.byKey(const Key('video_VID00000001')), findsOneWidget);
      expect(find.byKey(const Key('sectionRetry')), findsOneWidget);
    });

    testWidgets('quota: message with "open my subscriptions", which switches the face', (t) async {
      api.onTrending = (_, _) => throw const AppFailure(FailureKind.quotaExceeded);
      await pump(t);
      expect(find.text('انتهت حصة المقترحات اليوم. تتجدد غداً'), findsOneWidget);
      await t.tap(find.byKey(const Key('sectionOpenSubscriptions')));
      await t.pumpAndSettle();
      expect(find.text('أحدث فيديوهات اشتراكاتك'), findsOneWidget);
      expect(store.value, HomeTab.subscriptions);
    });

    testWidgets('expired session in a section: sign-in action', (t) async {
      api.onTrending = (_, _) => throw const AuthExpired();
      await pump(t);
      expect(find.byKey(const Key('sectionSignIn')), findsOneWidget);
    });

    testWidgets('missing permission: grant action asks again then reloads', (t) async {
      var fail = true;
      api.onTrending = (_, _) => fail ? throw const AppFailure(FailureKind.insufficientPermissions) : ApiPage([vid(1)]);
      await pump(t);
      fail = false;
      await t.tap(find.byKey(const Key('sectionGrant')));
      await t.pumpAndSettle();
      expect(auth.signInCalls, 1);
      expect(find.byKey(const Key('video_VID00000001')), findsOneWidget);
    });

    testWidgets('a saved copy: banner stays and the rows stay', (t) async {
      api.onTrending = (_, _) => ApiPage([vid(1)], stale: true);
      await pump(t);
      expect(find.byKey(const Key('staleBanner')), findsOneWidget);
      expect(find.text('هذه نسخة محفوظة'), findsOneWidget);
      expect(find.byKey(const Key('video_VID00000001')), findsOneWidget);
    });

    testWidgets('a failed refresh keeps the previous rows with the saved-copy banner and an error card', (t) async {
      await pump(t);
      api.onTrending = (_, _) => throw const AppFailure(FailureKind.network);
      await pullToRefresh(t);
      expect(find.byKey(const Key('video_VID00000001')), findsOneWidget);
      expect(find.byKey(const Key('trendingError')), findsOneWidget);
      expect(find.byKey(const Key('staleBanner')), findsOneWidget);
    });
  });

  group('refresh', () {
    testWidgets('pull to refresh reloads both sections with refresh=true', (t) async {
      api.onListened = (_, _, _) => picks({'Alpha': [vid(10)]});
      await pump(t, history: [hist(1, vid(50))]);
      await pullToRefresh(t);
      expect(api.trendingCalls.map((e) => e.refresh), [false, true]);
      expect(api.listenedCalls.map((e) => e.refresh), [false, true]);
    });

    testWidgets('no automatic refresh over time', (t) async {
      await pump(t);
      await t.pump(const Duration(hours: 7));
      expect(api.trendingCalls.length, 1);
    });
  });

  group('layout: 360 and 320 wide at 1.3x font, both languages, no overflow', () {
    for (final size in const [Size(360, 740), Size(320, 640)]) {
      for (final loc in ['ar', 'en']) {
        testWidgets('${size.width.toInt()} $loc: loaded, error and empty states', (t) async {
          final long = VideoRef(
              videoId: 'LONGLONGLON',
              title: 'A very long video title that goes on and on, مقطع بعنوان طويل جداً يتجاوز السطرين ويستمر',
              author: 'Some channel with a rather long name',
              duration: const Duration(minutes: 12, seconds: 3));
          api.onTrending = (_, _) => ApiPage([long, vid(2)], fetchedAt: DateTime(2026, 11, 26, 15, 10), stale: true);
          api.onListened = (_, _, _) => picks({'A channel with a very long display name for testing': [long]});
          await pump(t,
              locale: Locale(loc), size: size, textScale: 1.3, history: [hist(1, vid(50))]);
          expect(t.takeException(), isNull);
          await t.tap(find.byKey(const Key('suggestedInfo')));
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          // أغلق النافذة السفلية بـ Navigator.pop (tapAt قد يفشل على شاشات ضيقة عالية).
          final innerCtx = t.element(find.byKey(const Key('trendingTitle')));
          if (Navigator.canPop(innerCtx)) {
            Navigator.pop(innerCtx);
            await t.pumpAndSettle(); // اغلق الورقة كاملاً قبل الانتقال لحالة الخطأ.
          }
          // أخطاء.
          api.onTrending = (_, _) => throw const AppFailure(FailureKind.quotaExceeded);
          api.onListened = (_, _, _) => throw const AppFailure(FailureKind.network);
          await pullToRefresh(t);
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          // skipOffstage:false لأن الورقة قد تكون في حالة انتقالية على شاشات ضيقة.
          expect(find.byKey(const Key('trendingError'), skipOffstage: false), findsOneWidget);
          // الوجه الثاني وشريحة التبديل.
          await t.tap(find.byKey(const Key('tabSubscriptions')));
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          for (final k in const ['tabSuggested', 'tabSubscriptions']) {
            final r = t.getRect(find.byKey(Key(k)));
            expect(r.height, greaterThanOrEqualTo(48));
            expect(r.right, lessThanOrEqualTo(size.width));
            expect(r.left, greaterThanOrEqualTo(0));
          }
        });
      }
    }

    testWidgets('guest and empty at 320 wide, 1.3x', (t) async {
      auth = FakeAuthService(AuthStatus.signedOut);
      await pump(t, size: const Size(320, 640), textScale: 1.3, locale: const Locale('en'));
      expect(t.takeException(), isNull);
    });
  });
}
