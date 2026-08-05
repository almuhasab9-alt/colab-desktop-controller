import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../models/entries.dart';
import '../services/app_store.dart';
import '../services/error_logger.dart';
import '../widgets/status_chip.dart';
import 'code_editor_screen.dart';

/// خزنة ملفات التشغيل
class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key});

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  List<ScriptEntry> _scripts = [];
  Directory? _vaultDir;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final docs = await getApplicationDocumentsDirectory();
    _vaultDir = Directory('${docs.path}/vault');
    if (!await _vaultDir!.exists()) await _vaultDir!.create(recursive: true);
    await _reload();
  }

  Future<void> _reload() async {
    _scripts = await AppStore.I.scripts;
    if (mounted) setState(() {});
  }

  Future<void> _save() => AppStore.I.saveScripts(_scripts);

  Future<ScriptEntry> _createEntry(
    String name,
    String content, {
    String tag = '',
  }) async {
    final id = const Uuid().v4();
    final file = File('${_vaultDir!.path}/$id.py');
    await file.writeAsString(content);
    final e = ScriptEntry(
      id: id,
      name: name,
      path: file.path,
      tag: tag,
      size: content.length,
      addedAt: DateTime.now().millisecondsSinceEpoch,
      modifiedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _scripts.add(e);
    await _save();
    return e;
  }

  Future<void> _importFromFile() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['py', 'sh', 'txt'],
    );
    final f = res?.files.first;
    if (f?.path == null) return;
    final content = await File(f!.path!).readAsString();
    final e = await _createEntry(
      f.name.replaceAll(RegExp(r'\.\w+$'), ''),
      content,
    );
    await _setActive(e, silent: true);
    _reload();
  }

  Future<void> _pasteText() async {
    final nameCtrl = TextEditingController();
    final textCtrl = TextEditingController();
    final clip = await Clipboard.getData('text/plain');
    if (clip?.text != null) textCtrl.text = clip!.text!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('لصق نص سكربت'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'الاسم'),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 200,
              child: TextField(
                controller: textCtrl,
                maxLines: null,
                expands: true,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: const InputDecoration(
                  labelText: 'نص السكربت',
                  border: OutlineInputBorder(),
                ),
              ),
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
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (ok == true && textCtrl.text.trim().isNotEmpty) {
      final name = nameCtrl.text.trim().isEmpty
          ? 'سكربت-${_scripts.length + 1}'
          : nameCtrl.text.trim();
      final e = await _createEntry(name, textCtrl.text);
      await _setActive(e, silent: true);
      _reload();
    }
  }

  Future<void> _downloadFromUrl() async {
    final ctrl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('تنزيل من رابط'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(hintText: 'https://...'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, ctrl.text.trim()),
            child: const Text('تنزيل'),
          ),
        ],
      ),
    );
    if (url == null || !url.startsWith('http')) return;
    try {
      final resp = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 30));
      if (resp.statusCode == 200) {
        final segments = url.split('/');
        final lastSeg = segments.isNotEmpty ? segments.last : '';
        final nameParts = lastSeg.split('?');
        final name = nameParts.isNotEmpty ? nameParts.first : '';
        final e = await _createEntry(
          name.isEmpty ? 'سكربت-${_scripts.length + 1}' : name,
          utf8.decode(resp.bodyBytes),
        );
        await _setActive(e, silent: true);
        _reload();
      } else {
        throw Exception('HTTP ${resp.statusCode}');
      }
    } catch (e) {
      await ErrorLogger.I.log('vault', 'download', '$e', url);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('فشل التنزيل: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _setActive(ScriptEntry e, {bool silent = false}) async {
    for (final s in _scripts) {
      s.isActive = s.id == e.id;
    }
    await _save();
    if (!silent && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('الملف النشط: ${e.name}'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    _reload();
  }

  Future<void> _duplicate(ScriptEntry e) async {
    final content = await File(e.path).readAsString();
    await _createEntry('${e.name} (نسخة)', content, tag: e.tag);
    _reload();
  }

  Future<void> _rename(ScriptEntry e) async {
    final ctrl = TextEditingController(text: e.name);
    final tagCtrl = TextEditingController(text: e.tag);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إعادة تسمية'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(labelText: 'الاسم'),
            ),
            TextField(
              controller: tagCtrl,
              decoration: const InputDecoration(
                labelText: 'وسم (اختياري مثل v178)',
              ),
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
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      e.name = ctrl.text.trim();
      e.tag = tagCtrl.text.trim();
      await _save();
      _reload();
    }
  }

  Future<void> _delete(ScriptEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف الملف؟'),
        content: Text(e.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await File(e.path).delete();
        // احذف نسخه التاريخية
        final hist = Directory('${_vaultDir!.path}/history/${e.id}');
        if (await hist.exists()) await hist.delete(recursive: true);
      } catch (_) {}
      _scripts.removeWhere((s) => s.id == e.id);
      await _save();
      _reload();
    }
  }

  Future<void> _share(ScriptEntry e) async {
    final content = await File(e.path).readAsString();
    await Share.share(content, subject: e.name);
  }

  Future<void> _edit(ScriptEntry e) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CodeEditorScreen(script: e, vaultDir: _vaultDir!),
      ),
    );
    _reload();
  }

  String _fmtSize(int bytes) {
    if (bytes < 1024) return '$bytes بايت';
    return '${(bytes / 1024).toStringAsFixed(1)} ك.ب';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('خزنة ملفات التشغيل')),
      body: _scripts.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'لا ملفات تشغيل بعد.\nأضف ملفًا من الأزرار بالأسفل —\nولن تبحث عن ملفات في هاتفك بعد اليوم.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white38),
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _scripts.length,
              itemBuilder: (_, i) {
                final e = _scripts[i];
                return Card(
                  child: ListTile(
                    leading: IconButton(
                      icon: Icon(
                        e.isActive
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: e.isActive ? Colors.tealAccent : Colors.white38,
                      ),
                      tooltip: 'تعيين نشطًا',
                      onPressed: () => _setActive(e),
                    ),
                    title: Row(
                      children: [
                        Expanded(child: Text(e.name)),
                        if (e.isActive) StatusChip.ok('نشط'),
                        if (e.tag.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: StatusChip(
                              label: e.tag,
                              color: Colors.blueAccent,
                            ),
                          ),
                      ],
                    ),
                    subtitle: Text(
                      '$_fmtSize(e.size) • عُدّل ${DateTime.fromMillisecondsSinceEpoch(e.modifiedAt).toString().substring(0, 16)}'
                          .replaceFirst('_fmtSize(e.size)', _fmtSize(e.size)),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white54,
                      ),
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) {
                        switch (v) {
                          case 'edit':
                            _edit(e);
                          case 'dup':
                            _duplicate(e);
                          case 'rename':
                            _rename(e);
                          case 'share':
                            _share(e);
                          case 'delete':
                            _delete(e);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'edit',
                          child: Text('تحرير في المحرر'),
                        ),
                        PopupMenuItem(value: 'dup', child: Text('تكرار')),
                        PopupMenuItem(
                          value: 'rename',
                          child: Text('إعادة تسمية/وسم'),
                        ),
                        PopupMenuItem(
                          value: 'share',
                          child: Text('مشاركة النص'),
                        ),
                        PopupMenuItem(value: 'delete', child: Text('حذف')),
                      ],
                    ),
                    onTap: () => _edit(e),
                  ),
                );
              },
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _importFromFile,
                  icon: const Icon(Icons.file_open, size: 18),
                  label: const Text('استيراد ملف'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pasteText,
                  icon: const Icon(Icons.content_paste, size: 18),
                  label: const Text('لصق نص'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _downloadFromUrl,
                  icon: const Icon(Icons.download, size: 18),
                  label: const Text('من رابط'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
