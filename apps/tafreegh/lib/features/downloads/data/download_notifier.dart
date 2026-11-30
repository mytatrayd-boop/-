import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../../core/strings.dart';

/// الخدمة الأمامية وإشعار التقدم. واجهة ليسهل الاستبدال في الاختبار.
/// فشلها (مثل رفض الإشعارات) لا يوقف التنزيل.
abstract interface class DownloadNotifier {
  /// يطلب صلاحية الإشعارات (إن لزم) ويبدأ الخدمة الأمامية.
  Future<void> start(String title);
  Future<void> progress(String title, int percent);
  Future<void> stop();

  /// يُستدعى عند ضغط "إلغاء" في الإشعار.
  set onCancel(void Function()? cb);
}

const _cancelPortName = 'tafreegh_download_cancel';
const _notificationId = 7001;
const _channelId = 'audio_download';

/// يعمل في عزلة خلفية؛ يمرّر الإلغاء إلى العزلة الرئيسية.
@pragma('vm:entry-point')
void downloadNotificationBackground(NotificationResponse r) {
  if (r.actionId == 'cancel') {
    IsolateNameServer.lookupPortByName(_cancelPortName)?.send('cancel');
  }
}

class LocalDownloadNotifier implements DownloadNotifier {
  LocalDownloadNotifier([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();
  final FlutterLocalNotificationsPlugin _plugin;
  bool _inited = false;
  ReceivePort? _port;
  int _lastPercent = -1;
  int _lastMs = 0;

  @override
  void Function()? onCancel;

  AndroidNotificationDetails _details(int? percent) =>
      AndroidNotificationDetails(
        _channelId,
        AppStrings.notificationChannelName,
        importance: Importance.low,
        priority: Priority.low,
        ongoing: true,
        onlyAlertOnce: true,
        showProgress: true,
        maxProgress: 100,
        progress: percent ?? 0,
        indeterminate: percent == null,
        actions: const [
          AndroidNotificationAction(
            'cancel',
            AppStrings.cancel,
            cancelNotification: false,
          ),
        ],
      );

  Future<void> _init() async {
    if (_inited) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (r) {
        if (r.actionId == 'cancel') onCancel?.call();
      },
      onDidReceiveBackgroundNotificationResponse:
          downloadNotificationBackground,
    );
    IsolateNameServer.removePortNameMapping(_cancelPortName);
    _port = ReceivePort()..listen((_) => onCancel?.call());
    IsolateNameServer.registerPortWithName(_port!.sendPort, _cancelPortName);
    _inited = true;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> start(String title) async {
    try {
      await _init();
      await _android?.requestNotificationsPermission();
      _lastPercent = -1;
      await _android?.startForegroundService(
        id: _notificationId,
        title: AppStrings.notificationTitle,
        body: title,
        notificationDetails: _details(null),
        startType: AndroidServiceStartType.startNotSticky,
        foregroundServiceTypes: {
          AndroidServiceForegroundType.foregroundServiceTypeDataSync,
        },
      );
    } catch (e) {
      debugPrint('download notification start failed: $e');
    }
  }

  @override
  Future<void> progress(String title, int percent) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (percent == _lastPercent || (percent < 100 && now - _lastMs < 700)) {
      return;
    }
    _lastPercent = percent;
    _lastMs = now;
    try {
      await _plugin.show(
        id: _notificationId,
        title: AppStrings.notificationTitle,
        body: '$title · ${AppStrings.downloadProgress(percent)}',
        notificationDetails: NotificationDetails(android: _details(percent)),
      );
    } catch (e) {
      debugPrint('download notification update failed: $e');
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _android?.stopForegroundService();
      await _plugin.cancel(id: _notificationId);
    } catch (e) {
      debugPrint('download notification stop failed: $e');
    }
  }
}
