import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/strings.dart';
import '../../downloads/presentation/download_row.dart';
import '../../history/application/history_providers.dart';
import '../../history/presentation/history_screen.dart';
import '../../../theme/app_theme.dart';
import '../application/share_service.dart';
import '../application/transcribe_controller.dart';
import '../domain/export_text.dart';
import '../domain/transcript_line.dart';

class ResultScreen extends ConsumerWidget {
  const ResultScreen({super.key, required this.result});
  final TranscriptResult result;

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action, {
    String? success,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    String msg;
    try {
      await action();
      msg = success ?? '';
    } catch (_) {
      msg = AppStrings.actionFailed;
    }
    if (msg.isNotEmpty) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final export = ref.read(exportServiceProvider);
    final text = exportText(result.lines);
    final badge = result.isAuto ? AppStrings.badgeAuto : AppStrings.badgeManual;
    final badgeColor = result.isAuto
        ? colors.warnText
        : Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: Text(result.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        leading: const BackButton(),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (result.isAuto) ...[
                    Container(
                      key: const Key('autoWarning'),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: colors.warnBackground,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            color: colors.warnText,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              AppStrings.autoWarning,
                              style: TextStyle(
                                color: colors.warnText,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    badge,
                    key: const Key('sourceBadge'),
                    style: TextStyle(
                      color: badgeColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DownloadRow(
                    videoId: result.videoId,
                    title: result.title,
                    onView: () {
                      ref.read(historyTabProvider.notifier).select(1);
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const HistoryScreen(),
                        ),
                      );
                    },
                  ),
                  for (final line in result.lines) _LineView(line: line),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _run(
                        context,
                        () => export.copy(text),
                        success: AppStrings.copied,
                      ),
                      icon: const Icon(Icons.copy),
                      label: const Text(AppStrings.copy),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _run(context, () => export.share(text)),
                      icon: const Icon(Icons.share),
                      label: const Text(AppStrings.share),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LineView extends StatelessWidget {
  const _LineView({required this.line});
  final TranscriptLine line;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    if (line.kind == LineKind.ayah) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Container(
          key: const Key('ayahBlock'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.ayahBackground,
            borderRadius: BorderRadius.circular(12),
            border: BorderDirectional(
              start: BorderSide(color: colors.ayahBar, width: 4),
            ),
          ),
          child: SelectableText(
            line.rendered,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: quranFont,
              fontSize: 22,
              height: 2.2,
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SelectableText(
        line.rendered,
        style: const TextStyle(fontSize: 18, height: 1.9),
      ),
    );
  }
}
