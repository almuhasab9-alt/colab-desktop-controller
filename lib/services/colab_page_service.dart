import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'app_store.dart';
import 'error_logger.dart';

/// سجل مخرجات وحدة تحكم كولاب (آخر 500 سطر) — مشترك
class ColabConsoleLog {
  ColabConsoleLog._();
  static final ColabConsoleLog I = ColabConsoleLog._();
  final List<String> lines = [];
  final ValueNotifier<int> version = ValueNotifier(0);

  void add(String line) {
    lines.add(line);
    if (lines.length > 500) lines.removeRange(0, lines.length - 500);
    version.value++;
  }

  void clear() {
    lines.clear();
    version.value++;
  }
}

/// صفحة كولاب الخلفية المخفية (Headless WebView)
/// إصلاح 2: النبض يقوده Flutter عبر evaluateJavascript — لا Web Worker ولا
/// إنشاء وسوم script إطلاقًا (تفادي حجب Trusted Types CSP في كولاب)
class ColabPageService {
  ColabPageService._();
  static final ColabPageService I = ColabPageService._();

  HeadlessInAppWebView? _headless;
  InAppWebViewController? _controller;
  bool running = false;
  String? currentUrl;
  Timer? _heartbeatTimer;
  int beatsSent = 0;
  String lastBeatResult = 'لم يبدأ';

  /// نص النبض — fetch خفيف فقط، بلا أي إسناد لبالوعة سكربت
  static const String _pulseJs = '''
(async()=>{
  var ok = false;
  try { await fetch('/_/hi',{method:'HEAD',credentials:'include',cache:'no-store'}); ok = true; } catch(e){}
  try { await fetch(location.href,{method:'HEAD',credentials:'include',cache:'no-store'}); } catch(e){}
  return ok ? 'pulse-ok' : 'pulse-partial';
})()
''';

  Future<void> start(String notebookUrl) async {
    if (running && currentUrl == notebookUrl) return;
    await stop();
    currentUrl = notebookUrl;
    _headless = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(notebookUrl)),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        domStorageEnabled: true,
        incognito: false,
        cacheEnabled: true,
        // إصلاح 5أ: كوكيز الطرف الثالث للصفحة الخلفية
        thirdPartyCookiesEnabled: true,
      ),
      onWebViewCreated: (c) {
        _controller = c;
      },
      onLoadStop: (c, url) async {
        // فحص التوثيق الفعلي (إصلاح 5ب): هل تظهر صفحة دخول؟
        try {
          final r = await c.evaluateJavascript(
            source: '''
(function(){
  var t = document.body ? document.body.innerText.slice(0, 3000) : '';
  return (t.indexOf('Sign in') >= 0 || t.indexOf('تسجيل الدخول') >= 0) ? 'unauthenticated' : 'authenticated';
})()
''',
          );
          if (r == 'unauthenticated') {
            lastBeatResult =
                'الصفحة غير موثّقة — سجّل الدخول من WebView الرئيسية';
          }
        } catch (_) {}
      },
      onConsoleMessage: (c, msg) {
        final text = msg.message;
        // إصلاح 5ج: requestStorageAccess denied تحذير لا خطأ قاتل
        if (text.contains('requestStorageAccess')) {
          ColabConsoleLog.I.add('[WARN] $text');
          ErrorLogger.I.log('colab_page', 'console_warn', text);
          return;
        }
        final line = '[${msg.messageLevel}] $text';
        ColabConsoleLog.I.add(line);
        if (msg.messageLevel == ConsoleMessageLevel.ERROR) {
          ErrorLogger.I.log('colab_page', 'console_error', text);
        }
      },
      onReceivedError: (c, request, error) {
        if (request.isForMainFrame ?? true) {
          ErrorLogger.I.log(
            'colab_page',
            'web_error',
            error.description,
            request.url.toString(),
          );
        }
      },
    );
    await _headless!.run();
    running = true;
    _startHeartbeat();
  }

  /// نبض يقوده Flutter كل الفترة المضبوطة (إصلاح 2ب)
  void _startHeartbeat() {
    _scheduleBeat();
  }

  Future<void> _scheduleBeat() async {
    final interval = await AppStore.I.pulseInterval;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(
      Duration(seconds: interval),
      (_) => _beat(),
    );
    _beat(); // نبضة فورية
  }

  Future<void> _beat() async {
    final c = _controller;
    if (c == null || !running) return;
    try {
      final r = await c.evaluateJavascript(source: _pulseJs);
      beatsSent++;
      lastBeatResult = (r is String) ? r : 'pulse-sent';
      if (r == 'pulse-ok') {
        ColabConsoleLog.I.add('[PULSE] نبض موثّق وصل ✅ (#$beatsSent)');
      }
    } catch (e) {
      lastBeatResult = 'فشل نبض: $e';
      await ErrorLogger.I.log('colab_page', 'heartbeat', '$e');
    }
  }

  Future<void> stop() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    try {
      await _headless?.dispose();
    } catch (_) {}
    _headless = null;
    _controller = null;
    running = false;
  }
}

/// توليد الخلية النهائية من القالب
class CellComposer {
  /// يرجع (الخلية، تحذير إن وُجد)
  static (String, String?) compose({
    required String template,
    required String scriptUrl,
    required String scriptName,
    required bool diagEnabled,
  }) {
    String? warning;
    if (!template.contains('{{SCRIPT_URL}}')) {
      warning =
          'تحذير: القالب لا يحوي {{SCRIPT_URL}} — لن يُدرج رابط الملف تلقائيًّا!';
    }
    var out = template
        .replaceAll('{{SCRIPT_URL}}', scriptUrl)
        .replaceAll('{{SCRIPT_NAME}}', scriptName)
        .replaceAll('{{DIAG_BLOCK}}', diagEnabled ? kDiagBlock : '');
    return (out, warning);
  }
}
