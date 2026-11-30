import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/strings.dart';
import '../../transcribe/application/transcribe_controller.dart';
import '../../transcribe/presentation/result_screen.dart';
import '../application/history_providers.dart';
import '../data/history_db.dart';

/// شاشة السجل. الهيكل جاهز لتبويبين: [_tabs] فيها تبويب التفريغات فقط الآن،
/// وتبويب التنزيلات يُضاف في الميزة 6.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  static const _tabs = <_HistoryTab>[
    _HistoryTab(AppStrings.historyTabTranscripts, _TranscriptsTab()),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // تبويب واحد: بلا شريط تبويب ظاهر حتى تُضاف التنزيلات.
    final single = _tabs.length == 1;
    return DefaultTabController(
      length: _tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(AppStrings.history),
          leading: const BackButton(),
          bottom: single
              ? null
              : TabBar(tabs: [for (final t in _tabs) Tab(text: t.label)]),
        ),
        body: SafeArea(
          child: single
              ? _tabs.first.body
              : TabBarView(children: [for (final t in _tabs) t.body]),
        ),
      ),
    );
  }
}

class _HistoryTab {
  const _HistoryTab(this.label, this.body);
  final String label;
  final Widget body;
}

class _TranscriptsTab extends ConsumerWidget {
  const _TranscriptsTab();

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    SavedTranscript item,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(AppStrings.deleteConfirmTitle),
        content: Text(item.title),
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
    if (ok == true) {
      await ref.read(historyDbProvider).deleteById(item.id);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(historyListProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => const Center(child: Text(AppStrings.historyLoadFailed)),
      data: (list) {
        if (list.items.isEmpty && list.skipped == 0) {
          return _Empty(onBack: () => Navigator.of(context).maybePop());
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (list.skipped > 0)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  AppStrings.historySkipped,
                  key: Key('historySkipped'),
                ),
              ),
            for (final item in list.items)
              _Card(
                item: item,
                onOpen: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ResultScreen(
                      result: TranscriptResult(
                        videoId: item.videoId,
                        title: item.title,
                        isAuto: item.isAuto,
                        lines: item.lines,
                      ),
                    ),
                  ),
                ),
                onDelete: () => _confirmDelete(context, ref, item),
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
      key: const Key('historyEmpty'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.history, size: 64),
            const SizedBox(height: 16),
            Text(
              AppStrings.historyEmptyTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(AppStrings.historyEmptyHint),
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

class _Card extends StatelessWidget {
  const _Card({
    required this.item,
    required this.onOpen,
    required this.onDelete,
  });
  final SavedTranscript item;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final preview = item.lines.isEmpty ? '' : item.lines.first.rendered;
    final date = DateFormat.yMMMMd('ar').format(item.createdAt);
    return Card(
      key: Key('historyItem_${item.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(date, style: const TextStyle(fontSize: 14)),
                    const SizedBox(height: 4),
                    Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: Key('historyDelete_${item.id}'),
                tooltip: AppStrings.delete,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.delete_outline),
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
