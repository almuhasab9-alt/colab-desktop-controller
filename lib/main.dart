import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'screens/home_screen.dart';
import 'services/app_store.dart';
import 'services/error_logger.dart';
import 'services/keepalive_service.dart';

void main() {
  // التقاط شامل بلا استثناء
  FlutterError.onError = (details) {
    ErrorLogger.I.log(
      'flutter',
      'dart_error',
      details.exceptionAsString(),
      details.stack?.toString() ?? '',
    );
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    ErrorLogger.I.log('flutter', 'platform_error', '$error', '$stack');
    return true;
  };

  runZonedApp();
}

void runZonedApp() {
  WidgetsFlutterBinding.ensureInitialized();

  // تهيئة غير حاجبة — لا تجميد UI
  _initAsync();

  runApp(const ColabApp());
}

Future<void> _initAsync() async {
  try {
    await ErrorLogger.I.init();
    await initLocalNotifications();
    await KeepAliveService.init();

    // إصلاح ذاتي: إعادة تشغيل الخدمة الأمامية إن كانت مفعّلة وتوقفت
    final store = AppStore.I;
    final enabled = await store.keepAliveEnabled;
    if (enabled) {
      final session = await store.activeSession;
      await KeepAliveService.restartIfEnabled(
        enabled,
        session?.name ?? 'جلسة كولاب',
      );
    }
  } catch (e, st) {
    if (kDebugMode) debugPrint('init error: $e');
    try {
      await ErrorLogger.I.log('app', 'init_error', '$e', '$st');
    } catch (_) {}
  }
}
