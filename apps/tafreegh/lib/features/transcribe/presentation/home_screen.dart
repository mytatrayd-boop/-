import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_failure.dart';
import '../../../core/strings.dart';
import '../application/transcribe_controller.dart';
import '../../history/presentation/history_screen.dart';
import 'result_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null && text.trim().isNotEmpty) {
      _controller.text = text.trim();
    }
  }

  void _start() =>
      ref.read(transcribeControllerProvider.notifier).start(_controller.text);

  @override
  Widget build(BuildContext context) {
    ref.listen<TranscribeState>(transcribeControllerProvider, (prev, next) {
      if (next is TranscribeSuccess) {
        final notifier = ref.read(transcribeControllerProvider.notifier);
        Navigator.of(context)
            .push(
              MaterialPageRoute<void>(
                builder: (_) => ResultScreen(result: next.result),
              ),
            )
            .then((_) => notifier.reset());
      }
    });
    final state = ref.watch(transcribeControllerProvider);
    final loading = state is TranscribeLoading;
    final theme = Theme.of(context);
    final canStart = _controller.text.trim().isNotEmpty && !loading;

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppStrings.appName),
        actions: [
          IconButton(
            tooltip: AppStrings.history,
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const HistoryScreen()),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _controller,
              enabled: !loading,
              minLines: 1,
              maxLines: 3,
              keyboardType: TextInputType.url,
              style: const TextStyle(fontSize: 18),
              decoration: InputDecoration(
                hintText: AppStrings.urlHint,
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_controller.text.isNotEmpty && !loading)
                      IconButton(
                        tooltip: AppStrings.clear,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        icon: const Icon(Icons.close),
                        onPressed: _controller.clear,
                      ),
                    TextButton.icon(
                      onPressed: loading ? null : _paste,
                      icon: const Icon(Icons.content_paste),
                      label: const Text(AppStrings.paste),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: canStart ? _start : null,
              child: const Text(AppStrings.start),
            ),
            const SizedBox(height: 16),
            if (loading)
              _LoadingCard(
                onCancel: () {
                  ref.read(transcribeControllerProvider.notifier).cancel();
                },
              ),
            if (state is TranscribeError)
              _ErrorCard(
                failure: state.failure,
                onRetry: state.failure.retryable ? _start : null,
              ),
            if (!loading && state is! TranscribeError)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  AppStrings.quranSourceCredit,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 14),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard({required this.onCancel});
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: AppStrings.loading,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(AppStrings.loading, style: TextStyle(fontSize: 18)),
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              TextButton(
                onPressed: onCancel,
                child: const Text(AppStrings.cancel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.failure, this.onRetry});
  final AppFailure failure;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return Semantics(
      liveRegion: true,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline, color: color),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      failure.message,
                      style: TextStyle(color: color, fontSize: 16),
                    ),
                  ),
                ],
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: onRetry,
                  child: const Text(AppStrings.retry),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
