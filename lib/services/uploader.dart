import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'app_store.dart';
import 'error_logger.dart';

/// نتيجة الرفع
class UploadResult {
  final bool ok;
  final String? url;
  final String? error;
  final String? serviceName;
  UploadResult.ok(this.url, this.serviceName)
      : ok = true,
        error = null;
  UploadResult.fail(this.error)
      : ok = false,
        url = null,
        serviceName = null;
}

/// رافع ملفات مع بدائل مرتبة ومهلة 30 ثانية لكل خدمة
class Uploader {
  static const Duration timeout = Duration(seconds: 30);

  static Future<UploadResult> upload(File file, String filename) async {
    final services = await AppStore.I.uploadServices;
    final bytes = await file.readAsBytes();
    Object? lastError;

    for (final s in services) {
      try {
        final result = await _tryService(s, bytes, filename);
        if (result != null) {
          return UploadResult.ok(result, s.name);
        }
      } catch (e) {
        lastError = e;
        await ErrorLogger.I.log('uploader', 'network',
            'فشل الرفع عبر ${s.name}: $e', 'الخدمة: ${s.url}');
      }
    }
    return UploadResult.fail(
        'فشلت كل خدمات الرفع (${services.length} خدمة). آخر خطأ: $lastError');
  }

  static Future<String?> _tryService(
      UploadService s, List<int> bytes, String filename) async {
    if (s.method == 'PUT') {
      final base = s.url.endsWith('/') ? s.url.substring(0, s.url.length - 1) : s.url;
      final uri = s.name.contains('transfer.sh')
          ? Uri.parse('$base/$filename')
          : Uri.parse(s.url);
      final req = http.Request('PUT', uri)
        ..headers['Content-Type'] = 'application/octet-stream'
        ..bodyBytes = bytes;
      final resp = await http.Client().send(req).timeout(timeout);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final body = await resp.stream.bytesToString();
        final link = body.trim().split('\n').first.trim();
        if (link.startsWith('http')) return link;
      }
      throw Exception('HTTP ${resp.statusCode}');
    } else {
      // POST multipart (file.io)
      final req = http.MultipartRequest('POST', Uri.parse(s.url))
        ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
      final resp = await req.send().timeout(timeout);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final body = await resp.stream.bytesToString();
        try {
          final j = jsonDecode(body) as Map<String, dynamic>;
          final link = (j['link'] ?? j['url'] ?? j['download'] ?? '') as String;
          if (link.startsWith('http')) return link;
        } catch (_) {}
      }
      throw Exception('HTTP ${resp.statusCode}');
    }
  }
}

/// فحص حالة رابط (HEAD سريع)
class LinkChecker {
  static Future<String> check(String url) async {
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);
      final req = await client.headUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 12));
      final resp = await req.close().timeout(const Duration(seconds: 12));
      if (resp.statusCode == 404 || resp.statusCode == 530) {
        return 'انتهت الجلسة (${resp.statusCode})';
      }
      if (resp.statusCode >= 200 && resp.statusCode < 400) return 'يعمل ✅';
      return 'حالة غير مؤكدة (${resp.statusCode})';
    } on TimeoutException {
      return 'منقطع (مهلة)';
    } on SocketException catch (e) {
      await ErrorLogger.I.log('link_checker', 'network', 'فحص الرابط فشل', e.message);
      return 'منقطع (شبكة)';
    } catch (e) {
      return 'خطأ: $e';
    }
  }
}
