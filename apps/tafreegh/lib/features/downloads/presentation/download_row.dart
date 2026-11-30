import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/strings.dart';
import '../../../theme/app_theme.dart';
import '../application/download_controller.dart';

/// صف "تنزيل الصوت" في شاشة النتيجة (DESIGN §4). لا يبدأ شيئاً إلا بالضغط.
class DownloadRow extends ConsumerWidget {
  const DownloadRow({
    super.key,
    required this.videoId,
    required this.title,
    required this.onView,
  });

  final String videoId;
  final String title;

  /// يفتح السجل على تبويب التنزيلات.
  final VoidCallback onView;

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final started = await ref
        .read(downloadControllerProvider.notifier)
        .start(videoId, title);
    if (!started) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text(AppStrings.downloadBusy)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<DownloadState>(downloadControllerProvider, (prev, next) {
      final messenger = ScaffoldMessenger.of(context);
      if (next is DownloadDone && next.videoId == videoId) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: const Text(AppStrings.downloadSaved),
              action: SnackBarAction(label: AppStrings.view, onPressed: onView),
            ),
          );
      } else if (next is DownloadCancelled && next.videoId == videoId) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text(AppStrings.downloadCancelled)),
          );
      }
    });
    final state = ref.watch(downloadControllerProvider);
    final scheme = Theme.of(context).colorScheme;
    final colors = Theme.of(context).extension<AppColors>()!;

    Widget defaultButton() => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: AppStrings.downloadAudio,
          excludeSemantics: true,
          child: OutlinedButton.icon(
            key: const Key('downloadButton'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              side: BorderSide(color: scheme.primary, width: 1.5),
            ),
            onPressed: () => _start(context, ref),
            icon: const Icon(Icons.download),
            label: const Text(AppStrings.downloadAudio),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            AppStrings.downloadLegalNote,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.secondaryText, fontSize: 12),
          ),
        ),
      ],
    );

    final child = switch (state) {
      DownloadRunning s when s.videoId == videoId => _Progress(
        percent: s.percent,
        onCancel: () => ref.read(downloadControllerProvider.notifier).cancel(),
      ),
      DownloadDone s when s.videoId == videoId => OutlinedButton(
        key: const Key('downloadDone'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          side: BorderSide(color: scheme.primary, width: 1.5),
        ),
        onPressed: onView,
        child: const Text(AppStrings.downloadDone),
      ),
      DownloadFailed s when s.videoId == videoId => Column(
        key: const Key('downloadError'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline, color: scheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.failure.message,
                  style: TextStyle(color: scheme.error, fontSize: 14),
                ),
              ),
            ],
          ),
          if (s.failure.retryable)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const Key('downloadRetry'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => _start(context, ref),
                child: const Text(AppStrings.retryDownload),
              ),
            ),
        ],
      ),
      _ => defaultButton(),
    };
    return Padding(padding: const EdgeInsets.only(bottom: 16), child: child);
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.percent, required this.onCancel});
  final int? percent;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = Theme.of(context).extension<AppColors>()!;
    final p = percent;
    // تُعلن النسبة لقارئ الشاشة كل 10%.
    final announced = p == null ? null : (p ~/ 10) * 10;
    return Container(
      key: const Key('downloadProgress'),
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsetsDirectional.only(start: 12, top: 4, bottom: 4),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.primary, width: 1.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              label: AppStrings.downloadingLabel,
              value: announced == null
                  ? AppStrings.downloadPreparing
                  : AppStrings.downloadProgress(announced),
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    p == null
                        ? AppStrings.downloadPreparing
                        : '${AppStrings.downloadingLabel} ${AppStrings.downloadProgress(p)}',
                    style: const TextStyle(fontSize: 14),
                  ),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    key: const Key('downloadBar'),
                    value: p == null ? null : p / 100,
                    backgroundColor: colors.secondaryText.withValues(
                      alpha: 0.24,
                    ),
                    color: scheme.primary,
                  ),
                ],
              ),
            ),
          ),
          Semantics(
            button: true,
            label: AppStrings.cancelDownload,
            excludeSemantics: true,
            child: TextButton(
              key: const Key('downloadCancel'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: onCancel,
              child: const Text(AppStrings.cancel),
            ),
          ),
        ],
      ),
    );
  }
}
