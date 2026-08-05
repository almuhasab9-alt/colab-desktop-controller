import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// مهمة الخدمة الأمامية — نبض دوري خفيف
@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(KeepAliveTaskHandler());
}

class KeepAliveTaskHandler extends TaskHandler {
  int _beat = 0;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {
    _beat++;
    FlutterForegroundTask.updateService(
      notificationTitle: 'سطح المكتب كولاب — الجلسة نشطة',
      notificationText:
          'نبض البقاء #$_beat — ${timestamp.hour}:${timestamp.minute.toString().padLeft(2, '0')}',
    );
    // أرسل نبضة إلى الواجهة لتحديث حالة الرصد
    FlutterForegroundTask.sendDataToMain({
      'beat': _beat,
      'ts': timestamp.millisecondsSinceEpoch,
    });
  }

  @override
  Future<void> onDestroy(DateTime timestamp) async {}

  @override
  void onReceiveData(Object data) {}
}

/// غلاف إدارة الخدمة الأمامية
class KeepAliveService {
  static Future<void> init() async {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'colab_keepalive',
        channelName: 'خدمة بقاء الجلسة',
        channelDescription: 'تبقي جلسة كولاب حيّة في الخلفية',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(60000),
        autoRunOnBoot: true,
        allowWakeLock: false,
        allowWifiLock: false,
      ),
    );
  }

  static Future<bool> get isRunning => FlutterForegroundTask.isRunningService;

  static Future<void> start(String sessionName) async {
    if (await isRunning) {
      await FlutterForegroundTask.updateService(
        notificationTitle: 'سطح المكتب كولاب — الجلسة نشطة',
        notificationText: 'الجلسة: $sessionName',
      );
      return;
    }
    await FlutterForegroundTask.startService(
      serviceId: 256,
      notificationTitle: 'سطح المكتب كولاب — الجلسة نشطة',
      notificationText: 'الجلسة: $sessionName — نبض البقاء يعمل',
      callback: startCallback,
    );
  }

  static Future<void> stop() async {
    if (await isRunning) await FlutterForegroundTask.stopService();
  }

  static Future<void> restartIfEnabled(bool enabled, String sessionName) async {
    if (!enabled) return;
    final running = await isRunning;
    if (!running) await start(sessionName);
  }
}
