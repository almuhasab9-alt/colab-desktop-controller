import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:uuid/uuid.dart';

import '../models/entries.dart';
import '../services/app_store.dart';
import '../services/colab_page_service.dart';
import '../services/error_logger.dart';
import '../services/uploader.dart';
import '../widgets/status_chip.dart';
import 'sessions_screen.dart';

/// شاشة التشغيل بنقرة واحدة + فتح دفتر كولاب + حقن/لصق الخلية
class LaunchScreen extends StatefulWidget {
  const LaunchScreen({super.key});

  @override
  State<LaunchScreen> createState() => _LaunchScreenState();
}

class _LaunchScreenState extends State<LaunchScreen> {
  InAppWebViewController? _web;
  String _status = 'جاهز';
  bool _busy = false;
  bool _launched = false;
  String _cell = '';
  String? _warning;
  ColabSession? _session;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _loadSession();
  }

  Future<void> _loadSession() async {
    _session = await AppStore.I.activeSession;
    if (mounted) setState(() {});
  }

  /// التدفق الكامل للتشغيل بنقرة واحدة
  Future<void> _launch() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _progress = 0.05;
      _status = 'فحص الملف النشط...';
      _warning = null;
    });

    // 1) الملف النشط من الخزنة (بلا منتقي ملفات)
    final script = await AppStore.I.activeScript;
    if (script == null) {
      setState(() {
        _busy = false;
        _status = '❌ لا يوجد ملف نشط في الخزنة — أضف ملفًا أولًا';
      });
      return;
    }

    // 2) الجلسة: تذكّر الاختيار أو اعرض شاشة الاختيار
    ColabSession? session = _session;
    final remember = await AppStore.I.rememberSessionChoice;
    if (session == null || !remember) {
      final picked = await Navigator.push<ColabSession>(
        context,
        MaterialPageRoute(
          builder: (_) => const SessionsScreen(pickerMode: true),
        ),
      );
      if (picked == null) {
        setState(() {
          _busy = false;
          _status = 'أُلغي الاختيار';
        });
        return;
      }
      session = picked;
      _session = picked;
    }

    // 3) رفع الملف مع بدائل مرتبة
    setState(() {
      _progress = 0.2;
      _status = 'رفع «${script.name}» لخدمة النقل...';
    });
    final result = await Uploader.upload(
      File(script.path),
      '${script.name}.py',
    );
    if (!result.ok) {
      await ErrorLogger.I.log('launch', 'upload_failed', result.error!);
      setState(() {
        _busy = false;
        _status = '❌ ${result.error}';
      });
      return;
    }

    // 4) توليد الخلية
    setState(() {
      _progress = 0.5;
      _status = 'توليد الخلية من القالب...';
    });
    final template = await AppStore.I.cellTemplate;
    final diag = await AppStore.I.diagEnabled;
    final (cell, warning) = CellComposer.compose(
      template: template,
      scriptUrl: result.url!,
      scriptName: script.name,
      diagEnabled: diag,
    );
    _cell = cell;
    _warning = warning;

    // 5) نسخ للحافظة + حفظ سجل التشغيل
    await Clipboard.setData(ClipboardData(text: cell));
    await AppStore.I.addLaunchRecord(
      LaunchRecord(
        id: const Uuid().v4(),
        scriptName: script.name,
        scriptUrl: result.url!,
        sessionName: session.name,
        ts: DateTime.now().millisecondsSinceEpoch,
      ),
    );

    // 6) فتح دفتر الجلسة نفسه داخل WebView
    setState(() {
      _progress = 0.7;
      _status = 'فتح دفتر «${session!.name}» — الخلية في الحافظة 📋';
      _launched = true;
    });
    await _web?.loadUrl(
      urlRequest: URLRequest(url: WebUri(session.notebookUrl)),
    );

    // 7) محاولة حقن الخلية بعد تحميل الصفحة (تُنفَّذ في onLoadStop)
  }

  /// حقن الخلية في محرر كولاب عبر JavaScript (محاولة بذل قصوى)
  Future<void> _tryInjectCell() async {
    if (_cell.isEmpty || _web == null) return;
    await Future.delayed(
      const Duration(seconds: 4),
    ); // انتظار تهيئة واجهة كولاب
    final js =
        '''
(function(){
  try {
    var cellText = ${jsonEncode(_cell)};
    // افتح حقل إدراج خلية: استخدم أول خلية كود موجودة
    var lines = document.querySelectorAll('.view-line');
    if (!lines || lines.length === 0) return 'no-editor';
    var editor = document.querySelector('.monaco-editor') || document.querySelector('colab-cell');
    if (!editor) return 'no-editor';
    editor.click();
    document.execCommand('selectAll', false, null);
    document.execCommand('insertText', false, cellText);
    return 'injected';
  } catch(e) { return 'err:' + e; }
})();
''';
    try {
      // إصلاح 3ب: نتيجة evaluateJavascript تُفحَص كنوع لا تُفترَض
      final res = await _web!.evaluateJavascript(source: js);
      final resStr = (res is String) ? res : 'unknown';
      if (resStr != 'injected') {
        await ErrorLogger.I.log(
          'launch',
          'cell_inject',
          'فشل الحقن ($resStr) — رجوع صامت لمسار الحافظة',
        );
      }
      if (mounted) {
        setState(() {
          _progress = 1;
          _status = resStr == 'injected'
              ? '✅ حُقنت الخلية في المحرر — اضغط تشغيل في كولاب'
              : '📋 الخلية في الحافظة — المس خلية واضغط زر «لصق الخلية»';
        });
      }
    } catch (e) {
      await ErrorLogger.I.log('launch', 'cell_inject', '$e');
    }
  }

  Future<void> _pasteCell() async {
    await Clipboard.setData(ClipboardData(text: _cell));
    try {
      await _web?.evaluateJavascript(
        source: '''
(function(){
  document.execCommand('paste');
  var el = document.activeElement;
  if (el) { el.focus(); el.click(); }
})();
''',
      );
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'الخلية في الحافظة — الصقها في الخلية التي تختارها (Ctrl+V أو لصق)',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تشغيل في كولاب')),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: const Color(0xFF121A2A),
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (_session != null)
                      StatusChip.ok('الجلسة: ${_session!.name}')
                    else
                      StatusChip.warn('لا جلسة نشطة'),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _status,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: Colors.white70),
                ),
                if (_busy || _progress > 0) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: _progress),
                ],
                if (_warning != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _warning!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.orangeAccent,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: _busy ? null : _launch,
                      icon: const Icon(Icons.rocket_launch),
                      label: const Text('تشغيل في كولاب'),
                    ),
                    const SizedBox(width: 8),
                    if (_launched)
                      OutlinedButton.icon(
                        onPressed: _pasteCell,
                        icon: const Icon(Icons.content_paste),
                        label: const Text('لصق الخلية'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: _session == null
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'اضغط «تشغيل في كولاب» لاختيار جلسة\n(قديمة من قائمتك أو إنشاء صريح)',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white38),
                      ),
                    ),
                  )
                : InAppWebView(
                    initialUrlRequest: URLRequest(
                      url: WebUri(_session!.notebookUrl),
                    ),
                    initialSettings: InAppWebViewSettings(
                      javaScriptEnabled: true,
                      domStorageEnabled: true,
                      incognito: false,
                      cacheEnabled: true,
                      thirdPartyCookiesEnabled: true,
                      supportZoom: true,
                      useWideViewPort: true,
                      loadWithOverviewMode: true,
                    ),
                    onWebViewCreated: (c) => _web = c,
                    onLoadStop: (c, url) {
                      if (_launched && _cell.isNotEmpty) _tryInjectCell();
                    },
                    onConsoleMessage: (c, msg) {
                      // التقاط مخرجات كولاب النصية لتبويب سجل الجلسة
                      ColabConsoleLog.I.add(
                        '[${msg.messageLevel}] ${msg.message}',
                      );
                    },
                    onReceivedError: (c, request, error) {
                      if (request.isForMainFrame ?? true) {
                        ErrorLogger.I.log(
                          'launch',
                          'web_error',
                          error.description,
                          request.url.toString(),
                        );
                      }
                    },
                  ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _web?.dispose();
    super.dispose();
  }
}
