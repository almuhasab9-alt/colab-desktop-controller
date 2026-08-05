import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'app_store.dart';
import 'error_logger.dart';

/// نص نبض Web Worker (العمال لا يُخنقون في الخلفية)
const String kHeartbeatWorkerJs = '''
// نبض بقاء الجلسة — داخل Web Worker
const PULSE_MS = 60000;
const COLAB_HINTS = [
  "/_/hi", "/tun/m/", "/"
];
async function pulse() {
  for (const p of COLAB_HINTS) {
    try { await fetch(p, {method: "HEAD", credentials: "include", cache: "no-store"}); }
    catch (e) {}
  }
  self.postMessage({ts: Date.now(), ok: true});
}
setInterval(pulse, PULSE_MS);
pulse();
''';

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

/// صفحة كولاب الخلفية المخفية (Headless WebView) مع حقن نبض العامل
class ColabPageService {
  ColabPageService._();
  static final ColabPageService I = ColabPageService._();

  HeadlessInAppWebView? _headless;
  InAppWebViewController? _controller;
  bool running = false;
  String? currentUrl;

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
        thirdPartyCookiesEnabled: true,
      ),
      onWebViewCreated: (c) => _controller = c,
      onLoadStop: (c, url) async {
        await _injectWorker();
      },
      onConsoleMessage: (c, msg) {
        final line = '[${msg.messageLevel}] ${msg.message}';
        ColabConsoleLog.I.add(line);
        if (msg.messageLevel == ConsoleMessageLevel.ERROR) {
          ErrorLogger.I.log('colab_page', 'console_error', msg.message);
        }
      },
      onReceivedError: (c, request, error) {
        if (request.isForMainFrame ?? true) {
          ErrorLogger.I.log('colab_page', 'web_error',
              error.description, request.url.toString());
        }
      },
    );
    await _headless!.run();
    running = true;
  }

  Future<void> _injectWorker() async {
    final c = _controller;
    if (c == null) return;
    try {
      final src = jsonEncode(kHeartbeatWorkerJs);
      await c.evaluateJavascript(source: '''
(function(){
  try {
    if (window.__colabKeepAlive) return 'already';
    var blob = new Blob([$src], {type: "application/javascript"});
    window.__colabKeepAlive = new Worker(URL.createObjectURL(blob));
    return 'started';
  } catch(e) { return 'err:' + e; }
})();
''');
    } catch (e) {
      await ErrorLogger.I.log('colab_page', 'worker_inject', '$e');
    }
  }

  Future<void> stop() async {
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
      warning = 'تحذير: القالب لا يحوي {{SCRIPT_URL}} — لن يُدرج رابط الملف تلقائيًّا!';
    }
    var out = template
        .replaceAll('{{SCRIPT_URL}}', scriptUrl)
        .replaceAll('{{SCRIPT_NAME}}', scriptName)
        .replaceAll('{{DIAG_BLOCK}}', diagEnabled ? kDiagBlock : '');
    return (out, warning);
  }
}
