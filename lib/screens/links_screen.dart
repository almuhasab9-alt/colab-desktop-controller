import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../models/entries.dart';
import '../services/app_store.dart';
import '../services/uploader.dart';
import '../widgets/status_chip.dart';

/// شاشة إدارة روابط سطح المكتب
class LinksScreen extends StatefulWidget {
  const LinksScreen({super.key});

  @override
  State<LinksScreen> createState() => _LinksScreenState();
}

class _LinksScreenState extends State<LinksScreen> {
  List<LinkEntry> _links = [];
  String? _clipboardLink;
  final Map<String, String> _checkResults = {};
  final Map<String, bool> _checking = {};

  @override
  void initState() {
    super.initState();
    _reload();
    _scanClipboard();
  }

  Future<void> _reload() async {
    _links = await AppStore.I.links;
    if (mounted) setState(() {});
  }

  Future<void> _scanClipboard() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text ?? '';
    if (text.contains('trycloudflare.com') || text.contains('vnc')) {
      final existing = _links.any((l) => l.url == text.trim());
      if (!existing && mounted) setState(() => _clipboardLink = text.trim());
    }
  }

  Future<void> _save() async => AppStore.I.saveLinks(_links);

  Future<void> _addLink(String url, [String? name]) async {
    final ctrl = TextEditingController(text: name ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('اسم الرابط'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'مثال: جلسة الثلاثاء'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, ctrl.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (result == null || result.isEmpty) return;
    _links.add(
      LinkEntry(
        id: const Uuid().v4(),
        name: result,
        url: url.trim(),
        addedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await _save();
    _scanClipboard();
    _reload();
  }

  Future<void> _setActive(LinkEntry e) async {
    for (final l in _links) {
      l.isActive = l.id == e.id;
      if (l.isActive) l.lastUsedAt = DateTime.now().millisecondsSinceEpoch;
    }
    await _save();
    _reload();
  }

  Future<void> _delete(LinkEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف الرابط؟'),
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
      _links.removeWhere((l) => l.id == e.id);
      await _save();
      _reload();
    }
  }

  Future<void> _check(LinkEntry e) async {
    setState(() => _checking[e.id] = true);
    final r = await LinkChecker.check(e.url);
    setState(() {
      _checking[e.id] = false;
      _checkResults[e.id] = r;
    });
  }

  Future<void> _pasteNew() async {
    final ctrl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إضافة رابط'),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'https://xyz.trycloudflare.com/...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, ctrl.text.trim()),
            child: const Text('التالي'),
          ),
        ],
      ),
    );
    if (url != null && url.startsWith('http')) _addLink(url);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('روابط سطح المكتب'),
        actions: [
          IconButton(icon: const Icon(Icons.add_link), onPressed: _pasteNew),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_clipboardLink != null)
            Card(
              color: Colors.teal.withValues(alpha: 0.12),
              child: ListTile(
                leading: const Icon(
                  Icons.content_paste_go,
                  color: Colors.tealAccent,
                ),
                title: const Text('رابط مكتشف في الحافظة'),
                subtitle: Text(
                  _clipboardLink!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: FilledButton(
                  onPressed: () => _addLink(_clipboardLink!),
                  child: const Text('استيراد'),
                ),
              ),
            ),
          if (_links.isEmpty)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(
                child: Text(
                  'لا روابط محفوظة بعد',
                  style: TextStyle(color: Colors.white38),
                ),
              ),
            ),
          ..._links.map(
            (e) => Card(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: IconButton(
                        icon: Icon(
                          e.isActive
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          color: e.isActive
                              ? Colors.tealAccent
                              : Colors.white38,
                        ),
                        tooltip: 'تعيين نشطًا',
                        onPressed: () => _setActive(e),
                      ),
                      title: Text(e.name),
                      subtitle: Text(
                        e.url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (e.isActive) StatusChip.ok('نشط'),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 20),
                            onPressed: () => _delete(e),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      children: [
                        TextButton.icon(
                          icon: _checking[e.id] == true
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.network_check, size: 16),
                          label: const Text('فحص الرابط'),
                          onPressed: () => _check(e),
                        ),
                        if (_checkResults[e.id] != null)
                          Expanded(
                            child: Text(
                              _checkResults[e.id]!,
                              style: TextStyle(
                                fontSize: 12,
                                color: _checkResults[e.id]!.startsWith('يعمل')
                                    ? Colors.greenAccent
                                    : Colors.orangeAccent,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
