import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// سجل أخطاء موحّد: JSON-lines مع تدوير (1MB / آخر 2000 سطر)
class ErrorLogger {
  ErrorLogger._();
  static final ErrorLogger I = ErrorLogger._();

  File? _file;
  static const int maxBytes = 1024 * 1024;
  static const int maxLines = 2000;

  Future<void> init() async {
    final dir = await getApplicationDocumentsDirectory();
    _file = File('${dir.path}/error_log.jsonl');
    if (!await _file!.exists()) await _file!.create();
    await _rotateIfNeeded();
  }

  Future<void> log(
    String source,
    String type,
    String message, [
    String context = '',
  ]) async {
    try {
      final entry = jsonEncode({
        'ts': DateTime.now().toIso8601String(),
        'source': source,
        'type': type,
        'message': message,
        'context': context,
      });
      await _file?.writeAsString(
        '$entry\n',
        mode: FileMode.append,
        flush: true,
      );
      await _rotateIfNeeded();
    } catch (e) {
      if (kDebugMode) debugPrint('ErrorLogger: $e');
    }
  }

  Future<void> _rotateIfNeeded() async {
    final f = _file;
    if (f == null || !await f.exists()) return;
    final len = await f.length();
    if (len < maxBytes) return;
    final lines = await f.readAsLines();
    final kept = lines.length > maxLines
        ? lines.sublist(lines.length - maxLines)
        : lines;
    await f.writeAsString('${kept.join('\n')}\n');
  }

  Future<List<Map<String, dynamic>>> readAll() async {
    final f = _file;
    if (f == null || !await f.exists()) return [];
    final lines = await f.readAsLines();
    final out = <Map<String, dynamic>>[];
    for (final l in lines.reversed) {
      if (l.trim().isEmpty) continue;
      try {
        out.add(jsonDecode(l) as Map<String, dynamic>);
      } catch (_) {}
    }
    return out;
  }

  Future<String> exportText() async {
    final entries = await readAll();
    final buf = StringBuffer()
      ..writeln('=== سجل أخطاء Colab Controller ===')
      ..writeln(
        'الجهاز: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      )
      ..writeln('الوقت: ${DateTime.now().toIso8601String()}')
      ..writeln('عدد الأحداث: ${entries.length}')
      ..writeln('================================');
    for (final e in entries.reversed) {
      buf.writeln('[${e['ts']}] (${e['source']}/${e['type']}) ${e['message']}');
      if ((e['context'] as String?)?.isNotEmpty == true) {
        buf.writeln('  السياق: ${e['context']}');
      }
    }
    return buf.toString();
  }

  Future<int> sizeBytes() async =>
      (await _file?.exists() == true) ? _file!.length() : 0;

  Future<void> clear() async => _file?.writeAsString('');
}
