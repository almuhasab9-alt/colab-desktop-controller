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
  UploadResult.ok(this.url, this.serviceName) : ok = true, error = null;
  UploadResult.fail(this.error) : ok = false, url = null, serviceName = null;
}

/// عميل HTTP يتتبّع التحويلات دائمًا (إصلاح 1أ)
final http.Client _client = http.Client();

http.StreamedRequest _redirectable(String method, Uri uri) {
  final req = http.StreamedRequest(method, uri)
    ..followRedirects = true
    ..maxRedirects = 5;
  return req;
}

/// تصنيف نوع الفشل بصدق: dns / http_<code> / timeout / parse (إصلاح 1ج)
String classifyError(Object e) {
  final s = e.toString();
  if (e is SocketException || s.contains('Failed host lookup')) return 'dns';
  if (e is TimeoutException || s.contains('Timeout')) return 'timeout';
  if (s.startsWith('HTTP ')) return 'http_${s.substring(5)}';
  if (s.contains('parse')) return 'parse';
  return 'unknown';
}

/// رافع ملفات مع بدائل مرتبة ومهلة 30 ثانية لكل خدمة
class Uploader {
  static const Duration timeout = Duration(seconds: 30);

  static Future<UploadResult> upload(File file, String filename) async {
    final services = await AppStore.I.uploadServices;
    // إصلاح 4ب: قائمة فارغة ← رسالة واضحة بدل No element
    if (services.isEmpty) {
      const msg = 'لا خدمات رفع مفعّلة — أضف خدمة من الإعدادات';
      await ErrorLogger.I.log('uploader', 'no_services', msg);
      return UploadResult.fail(msg);
    }

    final bytes = await file.readAsBytes();
    final failures = <String>[];

    for (final s in services) {
      try {
        final result = await _tryService(s, bytes, filename);
        if (result != null) return UploadResult.ok(result, s.name);
        failures.add('parse');
        await ErrorLogger.I.log('uploader', 'parse',
            '${s.name}: ردّ ناجح لكن بلا رابط صالح', s.url);
      } catch (e) {
        final kind = classifyError(e);
        failures.add(kind);
        await ErrorLogger.I.log('uploader', kind,
            'فشل الرفع عبر ${s.name}: $e', 'الخدمة: ${s.url}');
      }
    }

    // إن كانت كل الإخفاقات DNS ← رسالة شبكة صريحة (إصلاح 1ج)
    final allDns = failures.isNotEmpty && failures.every((f) => f == 'dns');
    if (allDns) {
      return UploadResult.fail(
          'الشبكة تحجب خدمات الرفع أو DNS معطّل — جرّب شبكة أخرى أو VPN');
    }
    return UploadResult.fail(
        'فشلت كل خدمات الرفع (${services.length}) — الأنواع: ${failures.join('، ')}');
  }

  static Future<String?> _tryService(
      UploadService s, List<int> bytes, String filename) async {
    switch (s.method) {
      case 'CATBOX':
        return _catbox(s, bytes, filename);
      case 'TMPFILES':
        return _tmpfiles(s, bytes, filename);
      case 'POST':
        return _postMultipart(s, bytes, filename);
      default:
        return _put(s, bytes, filename);
    }
  }

  /// PUT (0x0.st / transfer.sh) مع تتبّع التحويلات
  static Future<String?> _put(
      UploadService s, List<int> bytes, String filename) async {
    final base =
        s.url.endsWith('/') ? s.url.substring(0, s.url.length - 1) : s.url;
    final uri = s.name.contains('transfer.sh')
        ? Uri.parse('$base/$filename')
        : Uri.parse(s.url);
    final req = _redirectable('PUT', uri)
      ..headers['Content-Type'] = 'application/octet-stream'
      ..contentLength = bytes.length;
    req.sink.add(bytes);
    await req.sink.close();
    final resp = await _client.send(req).timeout(timeout);
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      final body = await resp.stream.bytesToString();
      final lines = body.trim().split('\n');
      final link = lines.isNotEmpty ? lines.first.trim() : '';
      if (link.startsWith('http')) return link;
      throw Exception('parse: ردّ بلا رابط');
    }
    throw Exception('HTTP ${resp.statusCode}');
  }

  /// catbox.moe — multipart: reqtype=fileupload + fileToUpload
  static Future<String?> _catbox(
      UploadService s, List<int> bytes, String filename) async {
    final req = http.MultipartRequest('POST', Uri.parse(s.url))
      ..followRedirects = true
      ..maxRedirects = 5
      ..fields['reqtype'] = 'fileupload'
      ..files.add(http.MultipartFile.fromBytes('fileToUpload', bytes,
          filename: filename));
    final resp = await _client.send(req).timeout(timeout);
    if (resp.statusCode == 200) {
      final body = (await resp.stream.bytesToString()).trim();
      if (body.startsWith('http')) return body;
      throw Exception(
          'parse: ${body.length > 60 ? body.substring(0, 60) : body}');
    }
    throw Exception('HTTP ${resp.statusCode}');
  }

  /// tmpfiles.org — JSON: data.url + تحويله لرابط مباشر /dl/
  static Future<String?> _tmpfiles(
      UploadService s, List<int> bytes, String filename) async {
    final req = http.MultipartRequest('POST', Uri.parse(s.url))
      ..followRedirects = true
      ..maxRedirects = 5
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    final resp = await _client.send(req).timeout(timeout);
    if (resp.statusCode == 200) {
      final body = await resp.stream.bytesToString();
      try {
        final j = jsonDecode(body) as Map<String, dynamic>;
        final data = j['data'] as Map<String, dynamic>?;
        final pageUrl = data != null ? data['url'] as String? : null;
        if (pageUrl != null && pageUrl.startsWith('http')) {
          return pageUrl.replaceAll('tmpfiles.org/', 'tmpfiles.org/dl/');
        }
      } catch (_) {}
      throw Exception('parse: JSON بلا data.url');
    }
    throw Exception('HTTP ${resp.statusCode}');
  }

  /// POST multipart عام (file.io) مع تتبّع التحويلات
  static Future<String?> _postMultipart(
      UploadService s, List<int> bytes, String filename) async {
    final req = http.MultipartRequest('POST', Uri.parse(s.url))
      ..followRedirects = true
      ..maxRedirects = 5
      ..files.add(
          http.MultipartFile.fromBytes('file', bytes, filename: filename));
    final resp = await _client.send(req).timeout(timeout);
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      final body = await resp.stream.bytesToString();
      try {
        final j = jsonDecode(body) as Map<String, dynamic>;
        final link = (j['link'] ?? j['url'] ?? j['download'] ?? '') as String;
        if (link.startsWith('http')) return link;
      } catch (_) {}
      throw Exception('parse: JSON بلا link');
    }
    throw Exception('HTTP ${resp.statusCode}');
  }
}

/// فحص حالة رابط (HEAD سريع)
class LinkChecker {
  static Future<String> check(String url) async {
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);
      final req = await client
          .headUrl(Uri.parse(url))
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
      await ErrorLogger.I.log(
          'link_checker', 'network', 'فحص الرابط فشل', e.message);
      return 'منقطع (شبكة)';
    } catch (e) {
      return 'خطأ: $e';
    }
  }
}
