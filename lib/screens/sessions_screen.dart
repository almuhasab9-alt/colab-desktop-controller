import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../models/entries.dart';
import '../services/app_store.dart';
import '../services/colab_page_service.dart';
import '../services/keepalive_service.dart';
import '../widgets/status_chip.dart';

/// شاشة إدارة جلسات كولاب
class SessionsScreen extends StatefulWidget {
  /// وضع الاختيار: يرجع الجلسة المختارة
  final bool pickerMode;
  const SessionsScreen({super.key, this.pickerMode = false});

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  List<ColabSession> _sessions = [];
  String? _activeId;
  String? _clipboardNotebook;

  @override
  void initState() {
    super.initState();
    _reload();
    _scanClipboard();
  }

  Future<void> _reload() async {
    _sessions = await AppStore.I.sessions;
    _activeId = await AppStore.I.activeSessionId;
    if (mounted) setState(() {});
  }

  Future<void> _scanClipboard() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text?.trim() ?? '';
    if (text.contains('colab.research.google.com')) {
      final exists = _sessions.any((s) => s.notebookUrl == text);
      if (!exists && mounted) setState(() => _clipboardNotebook = text);
    }
  }

  Future<void> _save() => AppStore.I.saveSessions(_sessions);

  Future<void> _addSession(String url, [String? presetName]) async {
    final ctrl = TextEditingController(
      text: presetName ?? 'جلسة-${_sessions.length + 1}',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('اسم الجلسة'),
        content: TextField(controller: ctrl, autofocus: true),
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
    if (name == null || name.isEmpty) return;
    final s = ColabSession(
      id: const Uuid().v4(),
      name: name,
      notebookUrl: url,
      lastUsedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _sessions.add(s);
    await _save();
    await _activate(s, silent: true);
    _reload();
    if (widget.pickerMode && mounted) Navigator.pop(context, s);
  }

  Future<void> _activate(ColabSession s, {bool silent = false}) async {
    s.lastUsedAt = DateTime.now().millisecondsSinceEpoch;
    await _save();
    await AppStore.I.setActiveSessionId(s.id);
    _activeId = s.id;
    final keepAlive = await AppStore.I.keepAliveEnabled;
    if (keepAlive) {
      ColabPageService.I.start(s.notebookUrl);
      await KeepAliveService.start(s.name);
    }
    if (!silent && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('الجلسة النشطة: ${s.name}'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    if (mounted) setState(() {});
  }

  Future<void> _rename(ColabSession s) async {
    final ctrl = TextEditingController(text: s.name);
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إعادة تسمية'),
        content: TextField(controller: ctrl, autofocus: true),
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
    if (name != null && name.isNotEmpty) {
      s.name = name;
      await _save();
      _reload();
    }
  }

  Future<void> _delete(ColabSession s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف الجلسة؟'),
        content: Text(s.name),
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
      _sessions.removeWhere((e) => e.id == s.id);
      await _save();
      _reload();
    }
  }

  Future<void> _pasteNew() async {
    final ctrl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إضافة جلسة (رابط دفتر كولاب)'),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'https://colab.research.google.com/drive/...',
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
    if (url != null && url.contains('colab.research.google.com')) {
      _addSession(url);
    } else if (url != null && url.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الرابط ليس رابط دفتر كولاب'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.pickerMode ? 'اختر الجلسة' : 'جلسات كولاب'),
        actions: [
          IconButton(icon: const Icon(Icons.add), onPressed: _pasteNew),
        ],
      ),
      body: ReorderableListView(
        padding: const EdgeInsets.all(12),
        header: _clipboardNotebook != null
            ? Card(
                color: Colors.teal.withValues(alpha: 0.12),
                child: ListTile(
                  leading: const Icon(
                    Icons.content_paste_go,
                    color: Colors.tealAccent,
                  ),
                  title: const Text('دفتر كولاب مكتشف في الحافظة'),
                  subtitle: Text(
                    _clipboardNotebook!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: FilledButton(
                    onPressed: () => _addSession(_clipboardNotebook!),
                    child: const Text('استيراد'),
                  ),
                ),
              )
            : (widget.pickerMode
                  ? const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        'اختر جلسة قديمة أو أضف جلسة جديدة — لن يُنشأ دفتر جديد دون علمك',
                        style: TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    )
                  : null),
        footer: _sessions.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(40),
                child: Center(
                  child: Text(
                    'لا جلسات محفوظة بعد',
                    style: TextStyle(color: Colors.white38),
                  ),
                ),
              )
            : null,
        onReorder: (oldI, newI) async {
          if (newI > oldI) newI--;
          final item = _sessions.removeAt(oldI);
          _sessions.insert(newI, item);
          await _save();
          setState(() {});
        },
        children: [
          for (final s in _sessions)
            Card(
              key: ValueKey(s.id),
              child: ListTile(
                leading: Radio<String>(
                  value: s.id,
                  groupValue: _activeId,
                  onChanged: (_) {
                    if (widget.pickerMode) {
                      _activate(s).then((_) {
                        if (mounted) Navigator.pop(context, s);
                      });
                    } else {
                      _activate(s);
                    }
                  },
                ),
                title: Row(
                  children: [
                    Expanded(child: Text(s.name)),
                    if (s.id == _activeId) StatusChip.ok('نشطة'),
                  ],
                ),
                subtitle: Text(
                  s.notebookUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'rename') _rename(s);
                    if (v == 'delete') _delete(s);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'rename', child: Text('إعادة تسمية')),
                    PopupMenuItem(value: 'delete', child: Text('حذف')),
                  ],
                ),
                onTap: widget.pickerMode
                    ? () => _activate(s).then((_) {
                        if (mounted) Navigator.pop(context, s);
                      })
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}
