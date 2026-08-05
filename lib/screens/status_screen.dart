import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../services/app_store.dart';
import '../services/colab_page_service.dart';
import '../services/error_logger.dart';
import '../services/keepalive_service.dart';
import '../services/uploader.dart';
import '../widgets/status_chip.dart';

/// شاشة الحالة + تبويب سجل الجلسة (مخرجات كولاب)
class StatusScreen extends StatefulWidget {
  const StatusScreen({super.key});

  @override
  State<StatusScreen> createState() => _StatusScreenState();
}

class _StatusScreenState extends State<StatusScreen> {
  bool _serviceRunning = false;
  String _linkStatus = 'لم يُفحص بعد';
  String _sessionName = 'لا توجد';
  int _logSize = 0;
  String _lastUpload = 'لا يوجد';
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    _serviceRunning = await KeepAliveService.isRunning;
    final session = await AppStore.I.activeSession;
    _sessionName = session?.name ?? 'لا توجد';
    _logSize = await ErrorLogger.I.sizeBytes();
    final hist = await AppStore.I.launchHistory;
    _lastUpload = hist.isEmpty
        ? 'لا يوجد'
        : '${hist.first.scriptName} — ${DateTime.fromMillisecondsSinceEpoch(hist.first.ts).toString().substring(0, 16)}';
    if (mounted) setState(() {});
  }

  Future<void> _checkNow() async {
    setState(() => _checking = true);
    final link = await AppStore.I.activeLink;
    if (link == null) {
      _linkStatus = 'لا يوجد رابط نشط';
    } else {
      _linkStatus = await LinkChecker.check(link.url);
    }
    await _refresh();
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _copyErrorLog() async {
    final text = await ErrorLogger.I.exportText();
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('نُسخ سجل الأخطاء للحافظة ✅'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _shareErrorLog() async {
    final text = await ErrorLogger.I.exportText();
    await Share.share(text, subject: 'سجل أخطاء Colab Controller');
  }

  Widget _row(String title, Widget chip, {String? subtitle}) {
    return ListTile(
      dense: true,
      title: Text(title, style: const TextStyle(fontSize: 14)),
      subtitle: subtitle != null
          ? Text(
              subtitle,
              style: const TextStyle(fontSize: 11, color: Colors.white54),
            )
          : null,
      trailing: chip,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colabRunning = ColabPageService.I.running;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الحالة'),
          actions: [
            IconButton(
              icon: _checking
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
              tooltip: 'فحص فوري',
              onPressed: _checkNow,
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'المكونات'),
              Tab(text: 'سجل الجلسة'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // المكونات
            ListView(
              padding: const EdgeInsets.all(8),
              children: [
                _row(
                  'اتصال سطح المكتب',
                  _linkStatus.startsWith('يعمل')
                      ? StatusChip.ok(_linkStatus)
                      : (_linkStatus.contains('لم') ||
                            _linkStatus.contains('لا يوجد'))
                      ? StatusChip.warn(_linkStatus)
                      : StatusChip.bad(_linkStatus),
                ),
                _row(
                  'خدمة البقاء الأمامية',
                  _serviceRunning
                      ? StatusChip.ok('تعمل')
                      : StatusChip.warn('متوقفة'),
                ),
                _row(
                  'صفحة كولاب الخلفية',
                  colabRunning
                      ? StatusChip.ok('تعمل')
                      : StatusChip.warn('متوقفة'),
                  subtitle: 'الجلسة النشطة: $_sessionName',
                ),
                _row(
                  'آخر رفع',
                  StatusChip(label: 'سجل', color: Colors.blueAccent),
                  subtitle: _lastUpload,
                ),
                _row(
                  'حجم سجل الأخطاء',
                  _logSize < 800000
                      ? StatusChip.ok(
                          '${(_logSize / 1024).toStringAsFixed(1)} ك.ب',
                        )
                      : StatusChip.warn(
                          '${(_logSize / 1024).toStringAsFixed(1)} ك.ب',
                        ),
                ),
                const Divider(height: 24),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _copyErrorLog,
                              icon: const Icon(Icons.copy, size: 18),
                              label: const Text('نسخ سجل الأخطاء'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _shareErrorLog,
                              icon: const Icon(Icons.share, size: 18),
                              label: const Text('مشاركة السجل'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.blueGrey.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'ملاحظة صادقة: التطبيق يبقي الاتصال حيًّا وينبض لكولاب ويحذّر فور الانقطاع — لكن إنهاء الجلسة نهائيًّا قرار خوادم Google (حدود الاستخدام المجاني) ولا يُمنع من جهة العميل.',
                          style: TextStyle(fontSize: 12, color: Colors.white60),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            // سجل الجلسة (مخرجات كولاب الملتقطة)
            ValueListenableBuilder<int>(
              valueListenable: ColabConsoleLog.I.version,
              builder: (_, __, ___) {
                final lines = ColabConsoleLog.I.lines;
                return Column(
                  children: [
                    Expanded(
                      child: lines.isEmpty
                          ? const Center(
                              child: Text(
                                'لا مخرجات ملتقطة بعد',
                                style: TextStyle(color: Colors.white38),
                              ),
                            )
                          : ListView.builder(
                              reverse: true,
                              padding: const EdgeInsets.all(8),
                              itemCount: lines.length,
                              itemBuilder: (_, i) {
                                final line = lines[lines.length - 1 - i];
                                final isErr = line.contains('ERROR');
                                return Text(
                                  line,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                    color: isErr
                                        ? Colors.redAccent
                                        : Colors.white70,
                                  ),
                                );
                              },
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: OutlinedButton.icon(
                        onPressed: () => ColabConsoleLog.I.clear(),
                        icon: const Icon(Icons.clear_all, size: 18),
                        label: const Text('مسح السجل'),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
