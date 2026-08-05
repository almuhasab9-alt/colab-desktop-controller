import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_code_editor/flutter_code_editor.dart';
import 'package:highlight/languages/python.dart';

import '../models/entries.dart';
import '../services/app_store.dart';

/// محرر كود مدمج بتمييز بنية Python مع تراجع/إعادة وبحث ونسخ تلقائية
class CodeEditorScreen extends StatefulWidget {
  /// ملف من الخزنة (أو null لتحرير قالب الخلية)
  final ScriptEntry? script;
  final Directory? vaultDir;
  final bool isTemplate;

  const CodeEditorScreen({
    super.key,
    this.script,
    this.vaultDir,
    this.isTemplate = false,
  });

  @override
  State<CodeEditorScreen> createState() => _CodeEditorScreenState();
}

class _CodeEditorScreenState extends State<CodeEditorScreen> {
  late CodeController _controller;
  bool _searching = false;
  final _searchCtrl = TextEditingController();
  bool _dirty = false;
  String _original = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String text;
    if (widget.isTemplate) {
      text = await AppStore.I.cellTemplate;
    } else {
      text = await File(widget.script!.path).readAsString();
    }
    _original = text;
    _controller = CodeController(text: text, language: python);
    _controller.addListener(() {
      if (!_dirty && _controller.fullText != _original) {
        setState(() => _dirty = true);
      }
    });
    if (mounted) setState(() {});
  }

  Future<void> _saveToFile() async {
    final text = _controller.fullText;
    if (widget.isTemplate) {
      await AppStore.I.setCellTemplate(text);
    } else {
      final e = widget.script!;
      // نسخة تلقائية قبل الحفظ (آخر 5 نسخ)
      final histDir = Directory('${widget.vaultDir!.path}/history/${e.id}');
      if (!await histDir.exists()) await histDir.create(recursive: true);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final old = await File(e.path).readAsString();
      await File('${histDir.path}/$stamp.py').writeAsString(old);
      // احتفظ بآخر 5 نسخ
      final files = await histDir
          .list()
          .where((f) => f is File)
          .cast<File>()
          .toList();
      files.sort((a, b) => b.path.compareTo(a.path));
      for (var i = 5; i < files.length; i++) {
        await files[i].delete();
      }
      await File(e.path).writeAsString(text);
      e.size = text.length;
      e.modifiedAt = DateTime.now().millisecondsSinceEpoch;
      final scripts = await AppStore.I.scripts;
      final idx = scripts.indexWhere((s) => s.id == e.id);
      if (idx >= 0) {
        scripts[idx] = e;
        await AppStore.I.saveScripts(scripts);
      }
    }
    _original = text;
    setState(() => _dirty = false);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم الحفظ ✅'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _restoreTemplate() async {
    await AppStore.I.resetCellTemplate();
    final text = await AppStore.I.cellTemplate;
    _controller.fullText = text;
    _original = text;
    setState(() => _dirty = false);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('استُعيد القالب الافتراضي'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _search() {
    final q = _searchCtrl.text;
    if (q.isEmpty) return;
    final text = _controller.fullText;
    final idx = text.indexOf(q, _controller.selection.baseOffset + 1);
    final found = idx >= 0 ? idx : text.indexOf(q);
    if (found >= 0) {
      _controller.selection = TextSelection(
        baseOffset: found,
        extentOffset: found + q.length,
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('غير موجود'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_controllerIsReady) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isTemplate
              ? 'مؤلّف خلية كولاب'
              : 'تحرير: ${widget.script!.name}',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () => setState(() => _searching = !_searching),
          ),
          IconButton(
            icon: const Icon(Icons.undo),
            onPressed: () => _controller.historyController.undo(),
          ),
          IconButton(
            icon: const Icon(Icons.redo),
            onPressed: () => _controller.historyController.redo(),
          ),
          if (widget.isTemplate)
            IconButton(
              icon: const Icon(Icons.restore),
              tooltip: 'استعادة القالب الافتراضي',
              onPressed: _restoreTemplate,
            ),
          IconButton(
            icon: Icon(
              Icons.save,
              color: _dirty ? Colors.tealAccent : Colors.white54,
            ),
            onPressed: _saveToFile,
          ),
        ],
        bottom: _searching
            ? PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          autofocus: true,
                          decoration: const InputDecoration(
                            hintText: 'بحث...',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => _search(),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.keyboard_arrow_down),
                        onPressed: _search,
                      ),
                    ],
                  ),
                ),
              )
            : null,
      ),
      body: CodeTheme(
        data: CodeThemeData(styles: const {}),
        child: SingleChildScrollView(
          child: CodeField(
            controller: _controller,
            textStyle: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            expands: false,
          ),
        ),
      ),
    );
  }

  bool get _controllerIsReady {
    try {
      _controller;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    if (_controllerIsReady) _controller.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }
}
