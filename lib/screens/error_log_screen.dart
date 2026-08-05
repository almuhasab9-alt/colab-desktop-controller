import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../services/error_logger.dart';

/// شاشة سجل الأخطاء
class ErrorLogScreen extends StatefulWidget {
  const ErrorLogScreen({super.key});

  @override
  State<ErrorLogScreen> createState() => _ErrorLogScreenState();
}

class _ErrorLogScreenState extends State<ErrorLogScreen> {
  List<Map<String, dynamic>> _entries = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _entries = await ErrorLogger.I.readAll();
    if (mounted) setState(() {});
  }

  Color _colorFor(String type) {
    if (type.contains('error') ||
        type.contains('failed') ||
        type.contains('down')) {
      return Colors.redAccent;
    }
    if (type.contains('network')) return Colors.orangeAccent;
    return Colors.white70;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل الأخطاء'),
        actions: [
          IconButton(
            icon: const Icon(Icons.copy),
            tooltip: 'نسخ كامل مع معلومات الجهاز',
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(text: await ErrorLogger.I.exportText()),
              );
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('نُسخ ✅'),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () async =>
                Share.share(await ErrorLogger.I.exportText()),
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep),
            onPressed: () async {
              await ErrorLogger.I.clear();
              _load();
            },
          ),
        ],
      ),
      body: _entries.isEmpty
          ? const Center(
              child: Text(
                'لا أخطاء مسجلة 🎉',
                style: TextStyle(color: Colors.white38),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: _entries.length,
              itemBuilder: (_, i) {
                final e = _entries[i];
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '${e['source']} / ${e['type']}',
                              style: TextStyle(
                                fontSize: 11,
                                color: _colorFor(e['type'] as String),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              (e['ts'] as String)
                                  .replaceAll('T', ' ')
                                  .substring(0, 19),
                              style: const TextStyle(
                                fontSize: 10,
                                color: Colors.white38,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          e['message'] as String,
                          style: const TextStyle(fontSize: 12),
                        ),
                        if ((e['context'] as String?)?.isNotEmpty == true)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              e['context'] as String,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                color: Colors.white38,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
