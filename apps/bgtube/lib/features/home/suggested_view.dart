import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_failure.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/ports/auth_service.dart';
import '../../l10n/gen/app_localizations.dart';
import '../browse/paged_list_view.dart';
import '../browse/video_result_row.dart';
import '../login/auth_status_provider.dart';
import '../login/login_screen.dart';
import '../player/failure_message.dart';
import '../player/text_direction.dart';
import 'suggested_controller.dart';

/// وجه «مقترحة» (الميزة 11، DESIGN §1): قائمة واحدة بأقسام مستقلة. الضيف: دعوة
/// دخول بلا أي طلب شبكة. تحديث بالسحب فقط.
class SuggestedView extends ConsumerStatefulWidget {
  const SuggestedView({super.key, required this.onOpenSubscriptions});

  /// إجراء بطاقة «انتهت الحصة»: الانتقال إلى «اشتراكاتي».
  final VoidCallback onOpenSubscriptions;

  @override
  ConsumerState<SuggestedView> createState() => _SuggestedViewState();
}

class _SuggestedViewState extends ConsumerState<SuggestedView> {
  @override
  void initState() {
    super.initState();
    _kick();
    // الدخول بعد العرض كضيف: يبدأ الجلب حينها فقط.
    ref.listenManual<AuthStatus>(authStatusProvider, (_, _) => _kick());
  }

  void _kick() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(suggestedProvider.notifier).ensureLoaded();
      });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final status = ref.watch(authStatusProvider);
    if (status != AuthStatus.signedIn) {
      return EmptyListView(
        key: const Key('suggestedGuest'),
        icon: Icons.explore_outlined,
        message: status == AuthStatus.expired ? l.sessionExpired : l.suggestedGuestPrompt,
        action: FilledButton(
          key: const Key('suggestedSignIn'),
          onPressed: () => openLoginScreen(context),
          child: Text(l.signIn),
        ),
      );
    }
    final s = ref.watch(suggestedProvider);
    final c = ref.read(suggestedProvider.notifier);
    final children = <Widget>[
      const _Disclaimer(),
      if (s.updatedAt != null) _UpdatedAt(time: s.updatedAt!),
      if (s.stale)
        Container(
          key: const Key('staleBanner'),
          width: double.infinity,
          color: AppColors.surfaceHigh,
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 8),
          child: Text(l.staleBanner, style: const TextStyle(color: AppColors.warning)),
        ),
      ..._trending(context, s, c),
      ..._listened(context, s, c),
      const SizedBox(height: 16),
    ];
    return RefreshIndicator(
      onRefresh: c.refresh,
      child: ListView(key: const Key('suggestedList'), physics: const AlwaysScrollableScrollPhysics(), children: children),
    );
  }

  List<Widget> _trending(BuildContext context, SuggestedState s, SuggestedController c) {
    final l = AppLocalizations.of(context);
    final t = s.trending;
    final items = t.data ?? const [];
    return [
      _SectionTitle(key: const Key('trendingTitle'), text: l.suggestedPickedTitle, count: t.hasData ? items.length : null),
      if (t.phase == SectionPhase.failed && t.failure != null)
        _SectionError(
          key: const Key('trendingError'),
          failure: t.failure!,
          onRetry: c.retryTrending,
          onOpenSubscriptions: widget.onOpenSubscriptions,
        ),
      if (!t.hasData && (t.loading || t.phase == SectionPhase.idle))
        const _SkeletonSection(key: Key('trendingSkeleton'), rows: 3)
      else if (t.phase == SectionPhase.ready && items.isEmpty)
        Padding(
          key: const Key('trendingEmpty'),
          padding: const EdgeInsetsDirectional.all(24),
          child: Column(
            children: [
              const Icon(Icons.trending_up, size: 48, color: AppColors.textSecondary),
              const SizedBox(height: 12),
              Text(l.suggestedEmpty,
                  textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary)),
            ],
          ),
        )
      else
        for (final v in items) VideoResultRow(key: ValueKey('trending_${v.videoId}'), video: v),
    ];
  }

  List<Widget> _listened(BuildContext context, SuggestedState s, SuggestedController c) {
    final l = AppLocalizations.of(context);
    final t = s.listened;
    if (t.phase == SectionPhase.hidden) return const [];
    final picks = t.data ?? const [];
    if (picks.isEmpty && t.phase == SectionPhase.failed && t.failure != null) {
      return [
        _SectionTitle(key: const Key('listenedTitle'), text: l.suggestedBecauseGeneric),
        _SectionError(
          key: const Key('listenedError'),
          failure: t.failure!,
          onRetry: c.retryListened,
          onOpenSubscriptions: widget.onOpenSubscriptions,
        ),
      ];
    }
    if (picks.isEmpty) {
      // قبل أول رد: هيكلان لقناة واحدة (عددها غير معروف بعد).
      return const [_SkeletonSection(key: Key('listenedSkeleton'), rows: 2, withHeader: true)];
    }
    return [
      if (t.phase == SectionPhase.failed && t.failure != null)
        _SectionError(
          key: const Key('listenedError'),
          failure: t.failure!,
          onRetry: c.retryListened,
          onOpenSubscriptions: widget.onOpenSubscriptions,
        ),
      for (final p in picks) ...[
        _ChannelTitle(
          key: Key('listened_${p.channelId}'),
          title: p.title,
          count: p.videos.length,
        ),
        for (final v in p.videos) VideoResultRow(key: ValueKey('listened_${p.channelId}_${v.videoId}'), video: v),
      ],
    ];
  }
}

class _Disclaimer extends StatelessWidget {
  const _Disclaimer();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 16, end: 4, top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l.suggestedDisclaimer,
              key: const Key('suggestedDisclaimer'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ),
          IconButton(
            key: const Key('suggestedInfo'),
            tooltip: l.suggestedInfoTooltip,
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsetsDirectional.all(24),
                  child: Text(l.suggestedInfoBody, key: const Key('suggestedInfoBody')),
                ),
              ),
            ),
            icon: const Icon(Icons.info_outline),
          ),
        ],
      ),
    );
  }
}

class _UpdatedAt extends StatelessWidget {
  const _UpdatedAt({required this.time});
  final DateTime time;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 4),
        child: Text(
          AppLocalizations.of(context).suggestedUpdatedAt(time),
          key: const Key('suggestedUpdatedAt'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
        ),
      );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({super.key, required this.text, this.count});
  final String text;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Semantics(
      header: true,
      label: count == null ? text : l.suggestedSectionCount(text, count!),
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(text, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
      ),
    );
  }
}

/// عنوان فرعي لقناة: صورة دائرية 32 (حرف القناة، لا طلب إضافي لصورتها) و«لأنك استمعت إلى …».
class _ChannelTitle extends StatelessWidget {
  const _ChannelTitle({super.key, required this.title, required this.count});
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = l.suggestedBecauseTitle(title);
    final initial = title.trim().isEmpty ? '' : String.fromCharCode(title.trim().runes.first);
    return Semantics(
      header: true,
      label: l.suggestedSectionCount(text, count),
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 4),
          child: Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: AppColors.surfaceHigh,
                child: Text(initial, style: const TextStyle(color: AppColors.textPrimary, fontSize: 14)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textDirection: textDirectionFor(text),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SkeletonSection extends StatelessWidget {
  const _SkeletonSection({super.key, required this.rows, this.withHeader = false});
  final int rows;
  final bool withHeader;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          if (withHeader)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 4),
              child: Row(
                children: [
                  Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle)),
                  const SizedBox(width: 12),
                  Container(
                      width: 160,
                      height: 16,
                      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(6))),
                ],
              ),
            ),
          for (var i = 0; i < rows; i++) const SkeletonRow(),
        ],
      );
}

/// بطاقة خطأ داخل القسم المتضرر فقط: أيقونة وجملة وإجراء واحد.
class _SectionError extends ConsumerWidget {
  const _SectionError({super.key, required this.failure, required this.onRetry, required this.onOpenSubscriptions});
  final AppFailure failure;
  final VoidCallback onRetry;
  final VoidCallback onOpenSubscriptions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final (IconData icon, String message, Widget action) = switch (failure.kind) {
      FailureKind.quotaExceeded || FailureKind.searchQuotaExceeded => (
          Icons.hourglass_bottom,
          l.suggestedQuotaExceeded,
          FilledButton(
              key: const Key('sectionOpenSubscriptions'),
              onPressed: onOpenSubscriptions,
              child: Text(l.suggestedOpenSubscriptions)),
        ),
      FailureKind.network => (
          Icons.wifi_off,
          l.suggestedNoConnection,
          FilledButton(key: const Key('sectionRetry'), onPressed: onRetry, child: Text(l.retry)),
        ),
      FailureKind.authExpired || FailureKind.notSignedIn => (
          Icons.account_circle_outlined,
          l.sessionExpired,
          FilledButton(
            key: const Key('sectionSignIn'),
            onPressed: () async {
              if (await openLoginScreen(context)) onRetry();
            },
            child: Text(l.signIn),
          ),
        ),
      FailureKind.insufficientPermissions => (
          Icons.lock_open,
          failureMessage(l, failure),
          FilledButton(
            key: const Key('sectionGrant'),
            onPressed: () async {
              try {
                if (await ref.read(authServiceProvider).signIn() == SignInOutcome.signedIn) onRetry();
              } on AppFailure catch (_) {
                // يبقى الخطأ ظاهراً؛ الإعادة بزر الصلاحية نفسه.
              }
            },
            child: Text(l.grantPermission),
          ),
        ),
      _ => (
          Icons.error_outline,
          failureMessage(l, failure),
          FilledButton(key: const Key('sectionRetry'), onPressed: onRetry, child: Text(l.retry)),
        ),
    };
    final quota = failure.kind == FailureKind.quotaExceeded || failure.kind == FailureKind.searchQuotaExceeded;
    final color = quota ? AppColors.warning : AppColors.error;
    return Container(
      margin: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsetsDirectional.all(16),
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(12)),
      child: Column(
        children: [
          Icon(icon, size: 32, color: color),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center, key: const Key('sectionErrorMessage')),
          const SizedBox(height: 12),
          action,
        ],
      ),
    );
  }
}
