import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/strings.dart';
import '../../../theme/app_theme.dart';
import '../../history/application/history_providers.dart';
import '../application/download_controller.dart';
import '../application/downloads_providers.dart';
import '../data/downloads_dao.dart';
import '../data/media_store_writer.dart';
import '../domain/format.dart';

/// تبويب "التنزيلات" داخل شاشة السجل (DESIGN §4).
class DownloadsTab extends ConsumerWidget {
  const DownloadsTab({super.key});

  void _snack(BuildContext context, String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _play(
    BuildContext context,
    WidgetRef ref,
    SavedDownload d,
  ) async {
    final r = await ref
        .read(mediaStoreWriterProvider)
        .open(d.contentUri, d.mime);
    if (!context.mounted) return;
    switch (r) {
      case LaunchResult.ok:
        break;
      case LaunchResult.noApp:
        _snack(context, AppStrings.noPlayerApp);
      case LaunchResult.missing:
        _snack(context, AppStrings.playFailed);
    }
  }

  Future<void> _share(
    BuildContext context,
    WidgetRef ref,
    SavedDownload d,
  ) async {
    final r = await ref
        .read(mediaStoreWriterProvider)
        .share(d.contentUri, d.mime);
    if (!context.mounted) return;
    if (r != LaunchResult.ok) _snack(context, AppStrings.actionFailed);
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    SavedDownload d,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(AppStrings.deleteFileTitle),
        content: Text('${d.title}\n\n${AppStrings.deleteFileNote}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(AppStrings.cancel),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(AppStrings.delete),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final writer = ref.read(mediaStoreWriterProvider);
    try {
      final deleted = await writer.delete(d.contentUri);
      // رفض النظام الحذف والملف باقٍ: لا نحذف السجل.
      if (!deleted && await writer.exists(d.contentUri)) {
        if (context.mounted) _snack(context, AppStrings.actionFailed);
        return;
      }
      await ref.read(historyDbProvider).deleteDownloadById(d.id);
    } catch (_) {
      if (context.mounted) _snack(context, AppStrings.actionFailed);
    }
  }

  Future<void> _removeFromList(
    BuildContext context,
    WidgetRef ref,
    SavedDownload d,
  ) async {
    try {
      await ref.read(historyDbProvider).deleteDownloadById(d.id);
    } catch (_) {
      if (context.mounted) _snack(context, AppStrings.actionFailed);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(downloadEntriesProvider);
    final dl = ref.watch(downloadControllerProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) =>
          const Center(child: Text(AppStrings.downloadsLoadFailed)),
      data: (list) {
        final active = dl is DownloadRunning || dl is DownloadFailed;
        if (list.items.isEmpty && list.skipped == 0 && !active) {
          return _Empty(onBack: () => Navigator.of(context).maybePop());
        }
        final colors = Theme.of(context).extension<AppColors>()!;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (dl is DownloadRunning) _RunningCard(state: dl),
            if (dl is DownloadFailed) _FailedCard(state: dl),
            if (list.skipped > 0)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  AppStrings.downloadsSkipped,
                  key: Key('downloadsSkipped'),
                ),
              ),
            if (list.items.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  formatTotal(list.items.length, list.totalBytes),
                  key: const Key('downloadsTotal'),
                  style: TextStyle(color: colors.secondaryText, fontSize: 14),
                ),
              ),
            for (final e in list.items)
              _Card(
                entry: e,
                onPlay: () => _play(context, ref, e.item),
                onShare: () => _share(context, ref, e.item),
                onDelete: () => _delete(context, ref, e.item),
                onRemove: () => _removeFromList(context, ref, e.item),
              ),
          ],
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onBack});
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Center(
      key: const Key('downloadsEmpty'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.music_note, size: 64),
            const SizedBox(height: 16),
            Text(
              AppStrings.downloadsEmptyTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(AppStrings.downloadsEmptyHint),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: onBack,
              child: const Text(AppStrings.backToHome),
            ),
          ],
        ),
      ),
    );
  }
}

class _RunningCard extends ConsumerWidget {
  const _RunningCard({required this.state});
  final DownloadRunning state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = state.percent;
    return Card(
      key: const Key('downloadsRunning'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              state.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: p == null ? null : p / 100),
            Row(
              children: [
                Expanded(
                  child: Text(
                    p == null
                        ? AppStrings.downloadPreparing
                        : AppStrings.downloadProgress(p),
                  ),
                ),
                TextButton(
                  key: const Key('downloadsCancel'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () =>
                      ref.read(downloadControllerProvider.notifier).cancel(),
                  child: const Text(AppStrings.cancel),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FailedCard extends ConsumerWidget {
  const _FailedCard({required this.state});
  final DownloadFailed state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final c = ref.read(downloadControllerProvider.notifier);
    return Card(
      key: const Key('downloadsFailed'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              state.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.error_outline, color: scheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    state.failure.message,
                    style: TextStyle(color: scheme.error),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                if (state.failure.retryable)
                  TextButton(
                    key: const Key('downloadsRetry'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => c.start(state.videoId, state.title),
                    child: const Text(AppStrings.retryDownload),
                  ),
                TextButton(
                  key: const Key('downloadsDismiss'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: c.reset,
                  child: const Text(AppStrings.remove),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.entry,
    required this.onPlay,
    required this.onShare,
    required this.onDelete,
    required this.onRemove,
  });
  final DownloadEntry entry;
  final VoidCallback onPlay;
  final VoidCallback onShare;
  final VoidCallback onDelete;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final d = entry.item;
    final colors = Theme.of(context).extension<AppColors>()!;
    final scheme = Theme.of(context).colorScheme;
    final meta = [
      if (d.durationMs != null) formatDuration(d.durationMs!),
      formatBytes(d.sizeBytes),
      formatDate(d.createdAt),
    ].join(' · ');

    if (!entry.exists) {
      return Card(
        key: Key('downloadItem_${d.id}'),
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: colors.warnText),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      AppStrings.fileMissing,
                      key: Key('downloadMissing_${d.id}'),
                      style: TextStyle(color: colors.warnText, fontSize: 14),
                    ),
                  ],
                ),
              ),
              TextButton(
                key: Key('downloadRemove_${d.id}'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: onRemove,
                child: const Text(AppStrings.removeFromList),
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      key: Key('downloadItem_${d.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onPlay,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.music_note, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      style: TextStyle(
                        color: colors.secondaryText,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: Key('downloadPlay_${d.id}'),
                tooltip: AppStrings.play,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.play_arrow),
                onPressed: onPlay,
              ),
              PopupMenuButton<String>(
                key: Key('downloadMenu_${d.id}'),
                tooltip: AppStrings.more,
                onSelected: (v) => v == 'share' ? onShare() : onDelete(),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'share', child: Text(AppStrings.share)),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(AppStrings.delete),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
