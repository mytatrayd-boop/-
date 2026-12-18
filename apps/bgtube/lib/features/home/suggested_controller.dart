import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_failure.dart';
import '../../core/providers.dart';
import '../../domain/models/video_ref.dart';
import '../../domain/models/youtube_content.dart';
import '../../domain/ports/auth_service.dart';
import '../login/auth_status_provider.dart';

enum SectionPhase { idle, loading, ready, failed, hidden }

/// حالة قسم واحد؛ الأقسام مستقلة فلا يخفي فشلُ أحدها الآخر. تبقى [data] السابقة
/// ظاهرة عند فشل التحديث.
class SectionState<T> {
  const SectionState({this.phase = SectionPhase.idle, this.data, this.failure, this.stale = false, this.fetchedAt});

  final SectionPhase phase;
  final T? data;
  final AppFailure? failure;
  final bool stale;
  final DateTime? fetchedAt;

  bool get loading => phase == SectionPhase.loading;
  bool get hasData => data != null;

  SectionState<T> toLoading() =>
      SectionState(phase: SectionPhase.loading, data: data, stale: stale, fetchedAt: fetchedAt);
  SectionState<T> toFailed(AppFailure f) =>
      SectionState(phase: SectionPhase.failed, data: data, failure: f, stale: data != null || stale, fetchedAt: fetchedAt);
}

class SuggestedState {
  const SuggestedState({
    this.trending = const SectionState(),
    this.listened = const SectionState(),
    this.updatedAt,
  });

  final SectionState<List<VideoRef>> trending;
  final SectionState<List<ListenedChannelPicks>> listened;

  /// آخر تحديث فعلي لما يُعرض (أقدم الأقسام الجاهزة؛ الكاش: وقت كتابته).
  final DateTime? updatedAt;

  bool get idle => trending.phase == SectionPhase.idle && listened.phase == SectionPhase.idle;
  bool get stale => trending.stale || listened.stale;

  SuggestedState copyWith({
    SectionState<List<VideoRef>>? trending,
    SectionState<List<ListenedChannelPicks>>? listened,
  }) {
    final t = trending ?? this.trending;
    final l = listened ?? this.listened;
    final times = [
      if (t.hasData && t.fetchedAt != null) t.fetchedAt!,
      if (l.hasData && l.fetchedAt != null) l.fetchedAt!,
    ];
    DateTime? oldest;
    for (final x in times) {
      if (oldest == null || x.isBefore(oldest)) oldest = x;
    }
    return SuggestedState(trending: t, listened: l, updatedAt: oldest ?? updatedAt);
  }
}

/// حالة «مقترحة» (الميزة 11، D31). تبقى في الذاكرة مع تبديل الوجه والتنقل فلا
/// إعادة تحميل، ولا تحديث إلا [refresh] (السحب) أو إعادة محاولة قسم. تُعاد
/// للصفر مع أي تغيّر في حالة الحساب (الخروج يمسح بيانات الحساب السابق).
final suggestedProvider = NotifierProvider<SuggestedController, SuggestedState>(SuggestedController.new);

class SuggestedController extends Notifier<SuggestedState> {
  int _gen = 0;

  @override
  SuggestedState build() {
    ref.watch(authStatusProvider);
    _gen++;
    return const SuggestedState();
  }

  bool get _signedIn => ref.read(authStatusProvider) == AuthStatus.signedIn;

  /// أول عرض: يجلب مرة (من الكاش إن وُجد صالحاً). الضيف: لا طلب شبكة إطلاقاً.
  Future<void> ensureLoaded() async {
    if (!_signedIn || !state.idle) return;
    await _loadAll(refresh: false);
  }

  /// السحب للتحديث: يتجاوز الكاش.
  Future<void> refresh() async {
    if (!_signedIn) return;
    await _loadAll(refresh: true);
  }

  Future<void> retryTrending() async {
    if (!_signedIn) return;
    await _loadTrending(_gen, refresh: false);
  }

  Future<void> retryListened() async {
    if (!_signedIn) return;
    await _loadListened(_gen, refresh: false);
  }

  Future<void> _loadAll({required bool refresh}) {
    final g = _gen;
    return Future.wait([_loadTrending(g, refresh: refresh), _loadListened(g, refresh: refresh)]);
  }

  static AppFailure _asFailure(Object e) =>
      e is AppFailure ? e : AppFailure(FailureKind.apiFailed, e.runtimeType.toString());

  Future<void> _loadTrending(int g, {required bool refresh}) async {
    state = state.copyWith(trending: state.trending.toLoading());
    try {
      final page = await ref
          .read(youTubeApiProvider)
          .trendingForListening(regionCode: ref.read(regionCodeProvider), refresh: refresh);
      if (g != _gen) return;
      state = state.copyWith(
        trending: SectionState(
          phase: SectionPhase.ready,
          data: List.unmodifiable(page.items),
          stale: page.stale,
          fetchedAt: page.fetchedAt ?? clock.now(),
        ),
      );
    } catch (e) {
      if (g != _gen) return;
      state = state.copyWith(trending: state.trending.toFailed(_asFailure(e)));
    }
  }

  Future<void> _loadListened(int g, {required bool refresh}) async {
    state = state.copyWith(listened: state.listened.toLoading());
    try {
      final inputs = await _inputs();
      if (g != _gen) return;
      if (inputs.seeds.isEmpty) {
        // لا سجل ولا مفضلة: لا قسم ولا طلب.
        state = state.copyWith(listened: const SectionState(phase: SectionPhase.hidden));
        return;
      }
      final page = await ref
          .read(youTubeApiProvider)
          .listenedChannelPicks(inputs.seeds, exclude: inputs.exclude, refresh: refresh);
      if (g != _gen) return;
      state = state.copyWith(
        listened: SectionState(
          // كلها مسموعة حديثاً: لا قسم فارغ.
          phase: page.items.isEmpty ? SectionPhase.hidden : SectionPhase.ready,
          data: List.unmodifiable(page.items),
          stale: page.stale,
          fetchedAt: page.fetchedAt ?? clock.now(),
        ),
      );
    } catch (e) {
      if (g != _gen) return;
      state = state.copyWith(listened: state.listened.toFailed(_asFailure(e)));
    }
  }

  /// المصدر: السجل (الأحدث أولاً) ثم المفضلة. المستبعد: كل السجل وما في الطابور.
  Future<({List<String> seeds, Set<String> exclude})> _inputs() async {
    var history = const <VideoRef>[];
    var favorites = const <VideoRef>[];
    try {
      history = [for (final e in await ref.read(historyRepositoryProvider).list()) e.ref];
    } catch (e) {
      debugPrint('history read failed: ${e.runtimeType}');
    }
    try {
      favorites = await ref.read(favoritesRepositoryProvider).list();
    } catch (e) {
      debugPrint('favorites read failed: ${e.runtimeType}');
    }
    final queued = <String>{};
    try {
      queued.addAll(ref.read(playbackQueueProvider).queueState.value.entries.map((e) => e.ref.videoId));
    } catch (e) {
      debugPrint('queue read skipped: ${e.runtimeType}');
    }
    final seeds = <String>{
      ...history.take(30).map((v) => v.videoId),
      ...favorites.map((v) => v.videoId),
    }.take(50).toList();
    return (seeds: seeds, exclude: {...history.map((v) => v.videoId), ...queued});
  }
}
