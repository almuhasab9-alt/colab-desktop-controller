import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/app_store.dart';
import '../services/colab_page_service.dart';
import '../services/error_logger.dart';
import '../services/keepalive_service.dart';
import 'code_editor_screen.dart';
import 'error_log_screen.dart';

/// شاشة الإعدادات
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int _pulse = 60;
  bool _keepAlive = true;
  bool _vibrate = true;
  bool _diag = false;
  bool _autoOpen = true;
  bool _rememberSession = false;
  List<UploadService> _services = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = AppStore.I;
    _pulse = await s.pulseInterval;
    _keepAlive = await s.keepAliveEnabled;
    _vibrate = await s.vibrateOnDrop;
    _diag = await s.diagEnabled;
    _autoOpen = await s.autoOpenActiveLink;
    _rememberSession = await s.rememberSessionChoice;
    _services = await s.uploadServices;
    if (mounted) setState(() {});
  }

  Future<void> _toggleKeepAlive(bool v) async {
    await AppStore.I.setKeepAliveEnabled(v);
    _keepAlive = v;
    if (v) {
      final session = await AppStore.I.activeSession;
      if (session != null) {
        ColabPageService.I.start(session.notebookUrl);
        await KeepAliveService.start(session.name);
      }
    } else {
      await KeepAliveService.stop();
      await ColabPageService.I.stop();
    }
    setState(() {});
  }

  Future<void> _addService() async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    String method = 'PUT';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('إضافة خدمة رفع'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'الاسم'),
              ),
              TextField(
                controller: urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'الرابط https://...',
                ),
              ),
              DropdownButton<String>(
                value: method,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(
                    value: 'PUT',
                    child: Text('PUT (نص الرابط في الجسم)'),
                  ),
                  DropdownMenuItem(
                    value: 'POST',
                    child: Text('POST (multipart حقل file)'),
                  ),
                  DropdownMenuItem(
                    value: 'CATBOX',
                    child: Text('CATBOX (catbox.moe)'),
                  ),
                  DropdownMenuItem(
                    value: 'TMPFILES',
                    child: Text('TMPFILES (tmpfiles.org)'),
                  ),
                ],
                onChanged: (v) => setD(() => method = v!),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
    if (ok == true &&
        nameCtrl.text.isNotEmpty &&
        urlCtrl.text.startsWith('http')) {
      _services.add(
        UploadService(nameCtrl.text.trim(), urlCtrl.text.trim(), method),
      );
      await AppStore.I.setUploadServices(_services);
      setState(() {});
    }
  }

  Future<void> _exportBackup() async {
    final data = await AppStore.I.exportAll();
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/colab_controller_backup.json');
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
    await Share.shareXFiles([
      XFile(file.path),
    ], subject: 'نسخة احتياطية Colab Controller');
  }

  Future<void> _importBackup() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (res?.files.first.path == null) return;
    try {
      final content = await File(res!.files.first.path!).readAsString();
      await AppStore.I.importAll(jsonDecode(content) as Map<String, dynamic>);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم الاستيراد ✅'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      await ErrorLogger.I.log('settings', 'import', '$e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('فشل الاستيراد: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الإعدادات'),
        actions: [
          IconButton(
            icon: const Icon(Icons.receipt_long),
            tooltip: 'سجل الأخطاء',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ErrorLogScreen()),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          const _SectionTitle('البقاء والجلسة'),
          SwitchListTile(
            title: const Text('خدمة البقاء الأمامية'),
            subtitle: const Text('إشعار دائم صامت يبقي الجلسة حيّة'),
            value: _keepAlive,
            onChanged: _toggleKeepAlive,
          ),
          ListTile(
            title: const Text('فترة النبض'),
            subtitle: Text('كل $_pulse ثانية'),
            trailing: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 30, label: Text('30ث')),
                ButtonSegment(value: 60, label: Text('60ث')),
                ButtonSegment(value: 120, label: Text('120ث')),
              ],
              selected: {_pulse},
            onSelectionChanged: (v) async {
              if (v.isEmpty) return;
              _pulse = v.first;
                await AppStore.I.setPulseInterval(_pulse);
                setState(() {});
              },
            ),
          ),
          SwitchListTile(
            title: const Text('اهتزاز عند الانقطاع'),
            value: _vibrate,
            onChanged: (v) async {
              _vibrate = v;
              await AppStore.I.setVibrateOnDrop(v);
              setState(() {});
            },
          ),
          SwitchListTile(
            title: const Text('فتح الرابط النشط تلقائيًّا عند التشغيل'),
            value: _autoOpen,
            onChanged: (v) async {
              _autoOpen = v;
              await AppStore.I.setAutoOpenActiveLink(v);
              setState(() {});
            },
          ),
          SwitchListTile(
            title: const Text('تذكّر اختيار الجلسة ولا تسألني مجددًا'),
            value: _rememberSession,
            onChanged: (v) async {
              _rememberSession = v;
              await AppStore.I.setRememberSessionChoice(v);
              setState(() {});
            },
          ),
          const _SectionTitle('الخلية والقالب'),
          SwitchListTile(
            title: const Text('كتلة التقرير التشخيصي (DIAG_BLOCK)'),
            value: _diag,
            onChanged: (v) async {
              _diag = v;
              await AppStore.I.setDiagEnabled(v);
              setState(() {});
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_note),
            title: const Text('تحرير قالب الخلية'),
            subtitle: const Text(
              'متغيرات: {{SCRIPT_URL}} {{SCRIPT_NAME}} {{DIAG_BLOCK}}',
            ),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const CodeEditorScreen(isTemplate: true),
              ),
            ),
          ),
          const _SectionTitle('خدمات الرفع'),
          ..._services.asMap().entries.map(
            (e) => ListTile(
              dense: true,
              leading: Text('${e.key + 1}'),
              title: Text(e.value.name),
              subtitle: Text(
                '${e.value.url} • ${e.value.method}',
                style: const TextStyle(fontSize: 11),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline, size: 20),
                onPressed: () async {
                  _services.removeAt(e.key);
                  await AppStore.I.setUploadServices(_services);
                  setState(() {});
                },
              ),
            ),
          ),
          TextButton.icon(
            onPressed: _addService,
            icon: const Icon(Icons.add),
            label: const Text('إضافة خدمة'),
          ),
          const _SectionTitle('النسخ الاحتياطي'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _exportBackup,
                    icon: const Icon(Icons.upload, size: 18),
                    label: const Text('تصدير JSON'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _importBackup,
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('استيراد JSON'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'الخصوصية: كل البيانات محلية على الجهاز؛ لا تحليلات طرف ثالث؛ الروابط والرموز لا تغادر الجهاز إلا لخدمة النقل عند التشغيل فقط.',
              style: TextStyle(fontSize: 11, color: Colors.white38),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 4),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.tealAccent,
          fontSize: 13,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
