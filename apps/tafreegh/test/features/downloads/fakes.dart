import 'dart:async';

import 'package:tafreegh/features/downloads/data/audio_source.dart';
import 'package:tafreegh/features/downloads/data/download_notifier.dart';
import 'package:tafreegh/features/downloads/data/media_store_writer.dart';

/// مصدر وهمي: يمرّر مجرى يتحكم به الاختبار.
class FakeAudioSource implements AudioSource {
  FakeAudioSource({this.openError, this.title = 'عنوان الفيديو'});
  Object? openError;
  String title;
  int sizeBytes = 300;
  int? durationMs = 750000;
  Completer<void>? openGate;
  StreamController<List<int>> stream = StreamController<List<int>>();

  @override
  Future<AudioStreamHandle> open(String videoId) async {
    await openGate?.future;
    if (openError != null) throw openError!;
    return AudioStreamHandle(
      title: title,
      durationMs: durationMs,
      sizeBytes: sizeBytes,
      bitrateKbps: 128,
      bytes: stream.stream,
    );
  }
}

class FakeWriter implements MediaStoreWriter {
  int? free = 1 << 30;
  Object? writeError;
  Object? beginError;
  int writesBeforeError = 0;
  final files = <String, List<int>>{}; // مكتمل أو معلّق
  final pending = <String>{};
  final names = <String, String>{};
  final aborted = <String>[];
  bool cleaned = false;
  Future<void> Function()? beforeFinish;
  LaunchResult openResult = LaunchResult.ok;
  LaunchResult shareResult = LaunchResult.ok;
  bool deleteResult = true;
  final opened = <String>[];
  final shared = <String>[];
  int _n = 0;

  @override
  Future<int?> freeBytes() async => free;

  @override
  Future<String> begin(String displayName, String mime) async {
    if (beginError != null) throw beginError!;
    final uri = 'content://media/${++_n}';
    files[uri] = [];
    pending.add(uri);
    names[uri] = displayName;
    return uri;
  }

  @override
  Future<void> write(String uri, List<int> bytes) async {
    if (writeError != null && writesBeforeError-- <= 0) throw writeError!;
    files[uri]!.addAll(bytes);
  }

  @override
  Future<int> finish(String uri) async {
    await beforeFinish?.call();
    pending.remove(uri);
    return files[uri]!.length;
  }

  @override
  Future<void> abort(String uri) async {
    aborted.add(uri);
    files.remove(uri);
    pending.remove(uri);
  }

  @override
  Future<void> cleanupPending() async => cleaned = true;

  @override
  Future<bool> exists(String uri) async =>
      files.containsKey(uri) && !pending.contains(uri);

  @override
  Future<bool> delete(String uri) async {
    if (!deleteResult) return false;
    return files.remove(uri) != null;
  }

  @override
  Future<LaunchResult> open(String uri, String mime) async {
    opened.add(uri);
    return openResult;
  }

  @override
  Future<LaunchResult> share(String uri, String mime) async {
    shared.add(uri);
    return shareResult;
  }

  /// يضيف ملفاً مكتملاً كأنه نُزّل سابقاً.
  String addCompleted(String name, {int size = 100}) {
    final uri = 'content://media/${++_n}';
    files[uri] = List.filled(size, 1);
    names[uri] = name;
    return uri;
  }
}

class FakeNotifier implements DownloadNotifier {
  final events = <String>[];
  @override
  void Function()? onCancel;
  @override
  Future<void> start(String title) async => events.add('start');
  @override
  Future<void> progress(String title, int percent) async =>
      events.add('p$percent');
  @override
  Future<void> stop() async => events.add('stop');
}
