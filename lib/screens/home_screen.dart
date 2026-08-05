import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../services/app_store.dart';
import '../services/colab_page_service.dart';
import '../services/error_logger.dart';
import '../services/keepalive_service.dart';
import '../services/safe_invoke.dart';
import '../services/uploader.dart';
import '../widgets/floating_toolbar.dart';
import '../widgets/status_chip.dart';

final FlutterLocalNotificationsPlugin localNotifications =
    FlutterLocalNotificationsPlugin();

Future<void> initLocalNotifications() async {
  const android = AndroidInitializationSettings('@mipmap/ic_launcher');
  await localNotifications.initialize(
    const InitializationSettings(android: android),
  );
  await localNotifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.requestNotificationsPermission();
}

Future<void> showDropNotification(String title, String body) async {
  const details = NotificationDetails(
    android: AndroidNotificationDetails(
      'colab_alerts',
      'تنبيهات الجلسة',
      channelDescription: 'إشعارات انقطاع الجلسة',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );
  await localNotifications.show(1, title, body, details);
}

/// حالة الاتصال
enum ConnState { connected, reconnecting, disconnected }

/// الشاشة الرئيسية — عارض سطح المكتب البعيد
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  InAppWebViewController? _web;
  ConnState _conn = ConnState.disconnected;
  String _statusMsg = 'لا يوجد رابط نشط';
  DateTime? _sessionStart;
  Timer? _clockTimer;
  Timer? _monitorTimer;
  int _failCount = 0;
  int _retryAttempt = 0;
  bool _immersive = false;
  bool _precise = false;
  String? _activeUrl;
  String _sessionName = '';
  final GlobalKey<FloatingToolbarState> _toolbarKey = GlobalKey();

  static const _retryDelays = [5, 15, 45];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_sessionStart != null && mounted) setState(() {});
    });
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final store = AppStore.I;
    final active = await store.activeLink;
    final session = await store.activeSession;
    if (session != null) {
      _sessionName = session.name;
      // صفحة كولاب الخلفية للبقاء
      final keepAlive = await store.keepAliveEnabled;
      if (keepAlive) {
        ColabPageService.I.start(session.notebookUrl);
        await KeepAliveService.restartIfEnabled(true, session.name);
      }
    }
    final autoOpen = await store.autoOpenActiveLink;
    if (active != null && autoOpen) {
      _loadUrl(active.url);
    }
    _startMonitor();
    if (mounted) setState(() {});
  }

  void _startMonitor() {
    _monitorTimer?.cancel();
    _monitorTimer = Timer.periodic(const Duration(seconds: 60), (_) async {
      final url = _activeUrl;
      if (url == null) return;
      final status = await LinkChecker.check(url);
      if (status.startsWith('يعمل') || status.startsWith('حالة')) {
        _failCount = 0;
      } else {
        _failCount++;
        await ErrorLogger.I.log(
          'monitor',
          'link_down',
          'فحص دوري: $status',
          url,
        );
        if (_failCount >= 3) {
          _failCount = 0;
          await showDropNotification(
            'الجلسة انقطعت',
            'أعد تشغيلها من التطبيق — $status',
          );
          final vibrate = await AppStore.I.vibrateOnDrop;
          if (vibrate) HapticFeedback.vibrate();
          if (mounted) {
            setState(() {
              _conn = ConnState.disconnected;
              _statusMsg = 'انقطع الرابط: $status';
            });
          }
        }
      }
    });
  }

  String _normalizeUrl(String url) {
    if (url.contains('vnc.html') && !url.contains('autoconnect')) {
      final sep = url.contains('?') ? '&' : '?';
      return '$url${sep}autoconnect=true&resize=scale&quality=6&compression=2';
    }
    return url;
  }

  Future<void> _loadUrl(String url) async {
    _activeUrl = url;
    _retryAttempt = 0;
    final finalUrl = _normalizeUrl(url);
    setState(() {
      _conn = ConnState.reconnecting;
      _statusMsg = 'جارٍ الاتصال...';
      _sessionStart = DateTime.now();
    });
    await _web?.loadUrl(urlRequest: URLRequest(url: WebUri(finalUrl)));
  }

  /// إعادة اتصال بتراجع أسّي (5ث ← 15ث ← 45ث، حد أقصى 3)
  Future<void> _scheduleReconnect() async {
    if (_retryAttempt >= 3) {
      setState(() {
        _conn = ConnState.disconnected;
        _statusMsg = 'فشلت إعادة الاتصال — اضغط زر إعادة التحميل';
      });
      await showDropNotification(
        'انقطع اتصال سطح المكتب',
        'فشلت 3 محاولات إعادة اتصال',
      );
      await ErrorLogger.I.log(
        'vnc',
        'reconnect_failed',
        'فشلت 3 محاولات إعادة اتصال',
        _activeUrl ?? '',
      );
      return;
    }
    final delay = _retryDelays[_retryAttempt];
    _retryAttempt++;
    setState(() {
      _conn = ConnState.reconnecting;
      _statusMsg = 'إعادة الاتصال خلال $delay ث (محاولة $_retryAttempt/3)';
    });
    await Future.delayed(Duration(seconds: delay));
    if (!mounted || _activeUrl == null) return;
    await _web?.loadUrl(
      urlRequest: URLRequest(url: WebUri(_normalizeUrl(_activeUrl!))),
    );
  }

  /// لصق نص الحافظة في سطح المكتب عبر قناة JS
  Future<void> _pasteIntoDesktop() async {
    try {
      final data = await Clipboard.getData('text/plain');
      final text = data?.text ?? '';
      if (text.isEmpty) {
        _toast('الحافظة فارغة');
        return;
      }
      final js =
          '''
(function(){
  var t = ${jsonEncode(text)};
  // جرّب noVNC clipboard API أولًا
  try {
    if (window.UI && UI.clipboardPasteFrom) { UI.clipboardPasteFrom(t); return 'novnc'; }
  } catch(e){}
  var el = document.activeElement;
  if (el && (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA' || el.isContentEditable)) {
    if (el.isContentEditable) { document.execCommand('insertText', false, t); }
    else {
      var s = el.selectionStart || 0, e = el.selectionEnd || 0;
      el.value = el.value.slice(0,s) + t + el.value.slice(e);
      el.selectionStart = el.selectionEnd = s + t.length;
      el.dispatchEvent(new Event('input', {bubbles:true}));
    }
    return 'field';
  }
  // حقل حافظة noVNC المخفي إن وُجد
  var cb = document.querySelector('#noVNC_clipboard_text') || document.querySelector('textarea');
  if (cb) { cb.value = t; cb.dispatchEvent(new Event('input', {bubbles:true})); return 'hidden'; }
  return 'none';
})();
''';
      final res = await _web?.evaluateJavascript(source: js);
      if (jsResultToString(res) == 'none') {
        _toast('لم يُعثر على هدف للصق — المس سطح المكتب أولًا');
        await ErrorLogger.I.log('vnc', 'paste', 'فشل اللصق: لا هدف نشط');
      } else {
        _toast('تم اللصق ✅');
      }
    } catch (e) {
      await ErrorLogger.I.log('vnc', 'paste', '$e');
      _toast('فشل اللصق');
    }
  }

  Future<void> _sendKey(String jsKey) async {
    await _web?.evaluateJavascript(
      source:
          '''
(function(){
  var keys = $jsKey;
  for (const k of keys) {
    document.dispatchEvent(new KeyboardEvent('keydown', k));
    document.dispatchEvent(new KeyboardEvent('keyup', k));
  }
})();
''',
    );
  }

  void _toggleImmersive() {
    setState(() => _immersive = !_immersive);
    SystemChrome.setEnabledSystemUIMode(
      _immersive ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  /// إصلاح 6هـ: التركيز يبقى على noVNC (لا requestFocus جديد على WebView)
  void _toggleKeyboard() {
    _web?.evaluateJavascript(
      source: '''
(function(){
  var el = document.querySelector('#noVNC_keyboardinput') ||
           document.querySelector('textarea') ||
           document.querySelector('input');
  if (el) { el.focus(); }
})();
''',
    );
    safeInvoke<dynamic>(SystemChannels.textInput, 'TextInput.show');
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String get _elapsed {
    if (_sessionStart == null) return '--:--';
    final d = DateTime.now().difference(_sessionStart!);
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  Widget get _connChip {
    switch (_conn) {
      case ConnState.connected:
        return StatusChip.ok('متصل');
      case ConnState.reconnecting:
        return StatusChip.warn('يعيد الاتصال');
      case ConnState.disconnected:
        return StatusChip.bad('منقطع');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // شريط الحالة العلوي
            Container(
              color: const Color(0xFF121A2A),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                children: [
                  _connChip,
                  const SizedBox(width: 8),
                  if (_sessionName.isNotEmpty)
                    Expanded(
                      child: Text(
                        'الجلسة: $_sessionName',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white70,
                        ),
                      ),
                    )
                  else
                    const Spacer(),
                  Text(
                    _elapsed,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.white70,
                      fontFeatures: [],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.ads_click, size: 20),
                    tooltip: 'اللمس الدقيق',
                    color: _precise ? Colors.tealAccent : Colors.white54,
                    onPressed: () => setState(() => _precise = !_precise),
                  ),
                ],
              ),
            ),
            if (_statusMsg.isNotEmpty && _conn != ConnState.connected)
              Container(
                width: double.infinity,
                color: Colors.orange.withValues(alpha: 0.12),
                padding: const EdgeInsets.all(6),
                child: Text(
                  _statusMsg,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Colors.orangeAccent,
                  ),
                ),
              ),
            // العارض
            Expanded(
              child: Stack(
                children: [
                  _activeUrl == null
                      ? _emptyState()
                      : InAppWebView(
                          initialUrlRequest: URLRequest(
                            url: WebUri(_normalizeUrl(_activeUrl!)),
                          ),
                          initialSettings: InAppWebViewSettings(
                            javaScriptEnabled: true,
                            domStorageEnabled: true,
                            databaseEnabled: true,
                            mediaPlaybackRequiresUserGesture: false,
                            allowsInlineMediaPlayback: true,
                            useWideViewPort: true,
                            loadWithOverviewMode: true,
                            builtInZoomControls: false,
                            supportZoom: true,
                            cacheMode: CacheMode.LOAD_DEFAULT,
                            mixedContentMode: MixedContentMode
                                .MIXED_CONTENT_COMPATIBILITY_MODE,
                            thirdPartyCookiesEnabled: true,
                            incognito: false,
                            cacheEnabled: true,
                          ),
                          onWebViewCreated: (c) => _web = c,
                          onLoadStop: (c, url) {
                            setState(() {
                              _conn = ConnState.connected;
                              _statusMsg = '';
                              _retryAttempt = 0;
                            });
                          },
                          onReceivedError: (c, request, error) {
                            if (request.isForMainFrame ?? true) {
                              ErrorLogger.I.log(
                                'vnc',
                                'web_error',
                                error.description,
                                request.url.toString(),
                              );
                              _scheduleReconnect();
                            }
                          },
                          onReceivedHttpError: (c, request, response) {
                            if ((response.statusCode ?? 0) >= 400 &&
                                (request.isForMainFrame ?? true)) {
                              ErrorLogger.I.log(
                                'vnc',
                                'http_error',
                                'HTTP ${response.statusCode}',
                                request.url.toString(),
                              );
                            }
                          },
                          onConsoleMessage: (c, msg) {
                            if (msg.messageLevel == ConsoleMessageLevel.ERROR) {
                              ErrorLogger.I.log(
                                'vnc',
                                'console_error',
                                msg.message,
                              );
                            }
                          },
                        ),
                  // مؤشر اللمس الدقيق
                  if (_precise && _activeUrl != null)
                    IgnorePointer(
                      child: Center(
                        child: Icon(
                          Icons.add,
                          size: 28,
                          color: Colors.tealAccent.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                  if (_activeUrl != null)
                    // إصلاح 6ج: الشريط يطفو فوق الكيبورد تلقائيًّا
                    AnimatedPadding(
                      duration: const Duration(milliseconds: 150),
                      padding: EdgeInsets.only(
                        bottom: MediaQuery.of(context).viewInsets.bottom,
                      ),
                      child: FloatingToolbar(
                        key: _toolbarKey,
                        onKeyboard: _toggleKeyboard,
                        onEsc: () => _sendKey('[{key:"Escape",keyCode:27}]'),
                        onTab: () => _sendKey('[{key:"Tab",keyCode:9}]'),
                        onCtrlAltDel: () => _sendKey(
                          '[{key:"Control",keyCode:17},{key:"Alt",keyCode:18},{key:"Delete",keyCode:46}]',
                        ),
                        onPaste: _pasteIntoDesktop,
                        onFullscreen: _toggleImmersive,
                        onReload: () {
                          if (_activeUrl != null) _loadUrl(_activeUrl!);
                        },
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

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.desktop_windows_outlined,
              size: 72,
              color: Colors.white24,
            ),
            const SizedBox(height: 16),
            const Text(
              'لا يوجد رابط سطح مكتب نشط',
              style: TextStyle(fontSize: 16, color: Colors.white70),
            ),
            const SizedBox(height: 8),
            const Text(
              'أضف رابط KasmVNC/noVNC من شاشة «الروابط»\nأو الصق رابط trycloudflare وسيُلتقط تلقائيًّا',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Colors.white38),
            ),
          ],
        ),
      ),
    );
  }

  /// واجهة عامة لتحميل رابط من شاشات أخرى
  void openLink(String url) => _loadUrl(url);

  /// إصلاح 6د: مراقب واحد لـ WindowInsets — الخروج المؤقت من الغمر مع الكيبورد
  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final bottom =
        View.of(context).viewInsets.bottom / View.of(context).devicePixelRatio;
    final keyboardOpen = bottom > 100;
    if (keyboardOpen && _immersive) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } else if (!keyboardOpen && _immersive) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clockTimer?.cancel();
    _monitorTimer?.cancel();
    _web?.dispose();
    super.dispose();
  }
}
