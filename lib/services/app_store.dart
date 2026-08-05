import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/entries.dart';

/// قالب خلية التشغيل الافتراضي (إلزامي نصيًّا)
const String kDefaultCellTemplate =
    '''# ===== خلية تشغيل سطح المكتب — مولّدة من تطبيق Colab Desktop =====
# الملف: {{SCRIPT_NAME}}
import subprocess, os
URL = "{{SCRIPT_URL}}"
subprocess.run(["bash", "-c",
    "curl -fsSL '" + URL + "' -o /content/desktop_launch.py"
    " || wget -q '" + URL + "' -O /content/desktop_launch.py"], check=True)
print("تنزيل ملف التشغيل اكتمل — يبدأ التشغيل...")
try:
    get_ipython().run_line_magic("run", '-i "/content/desktop_launch.py"')
except SystemExit:
    print("(السكربت أنهى بـ sys.exit)")
{{DIAG_BLOCK}}''';

/// كتلة التقرير التشخيصي الاختيارية
const String kDiagBlock = '''
# ===== تقرير تشخيصي =====
import platform, shutil, subprocess as _sp
print("نظام:", platform.platform())
print("بايثون:", platform.python_version())
print("مساحة /content:", shutil.disk_usage('/content'))
_sp.run(["bash", "-c", "ps aux | grep -E 'kasm|vnc|cloudflared' | grep -v grep | head -5"], check=False)
''';

class UploadService {
  final String name;
  final String url;
  final String method; // PUT أو POST
  UploadService(this.name, this.url, this.method);
  Map<String, dynamic> toJson() => {'name': name, 'url': url, 'method': method};
  factory UploadService.fromJson(Map<String, dynamic> j) =>
      UploadService(j['name'], j['url'], j['method']);
}

/// مخزن الإعدادات والبيانات عبر SharedPreferences (JSON)
class AppStore {
  AppStore._();
  static final AppStore I = AppStore._();

  SharedPreferences? _p;
  Future<SharedPreferences> get p async =>
      _p ??= await SharedPreferences.getInstance();

  // ---------- الإعدادات ----------
  Future<int> get pulseInterval async =>
      (await p).getInt('pulseInterval') ?? 60;
  Future<void> setPulseInterval(int v) async =>
      (await p).setInt('pulseInterval', v);

  Future<bool> get keepAliveEnabled async =>
      (await p).getBool('keepAliveEnabled') ?? true;
  Future<void> setKeepAliveEnabled(bool v) async =>
      (await p).setBool('keepAliveEnabled', v);

  Future<bool> get vibrateOnDrop async =>
      (await p).getBool('vibrateOnDrop') ?? true;
  Future<void> setVibrateOnDrop(bool v) async =>
      (await p).setBool('vibrateOnDrop', v);

  Future<bool> get diagEnabled async =>
      (await p).getBool('diagEnabled') ?? false;
  Future<void> setDiagEnabled(bool v) async =>
      (await p).setBool('diagEnabled', v);

  Future<bool> get autoOpenActiveLink async =>
      (await p).getBool('autoOpenActiveLink') ?? true;
  Future<void> setAutoOpenActiveLink(bool v) async =>
      (await p).setBool('autoOpenActiveLink', v);

  Future<bool> get rememberSessionChoice async =>
      (await p).getBool('rememberSessionChoice') ?? false;
  Future<void> setRememberSessionChoice(bool v) async =>
      (await p).setBool('rememberSessionChoice', v);

  // ---------- القالب ----------
  Future<String> get cellTemplate async =>
      (await p).getString('cellTemplate') ?? kDefaultCellTemplate;
  Future<void> setCellTemplate(String v) async =>
      (await p).setString('cellTemplate', v);
  Future<void> resetCellTemplate() async =>
      (await p).setString('cellTemplate', kDefaultCellTemplate);

  // ---------- خدمات الرفع ----------
  // إصلاح 1ب: قائمة مرنة للشبكات المقيّدة
  static final defaultServices = [
    UploadService('catbox.moe', 'https://catbox.moe/user/api.php', 'CATBOX'),
    UploadService(
      'tmpfiles.org',
      'https://tmpfiles.org/api/v1/upload',
      'TMPFILES',
    ),
    UploadService('0x0.st', 'https://0x0.st', 'PUT'),
    UploadService('transfer.sh', 'https://transfer.sh', 'PUT'),
  ];

  Future<List<UploadService>> get uploadServices async {
    final raw = (await p).getString('uploadServices');
    final version = (await p).getInt('uploadServicesVersion') ?? 0;
    // ترقية تلقائية للقائمة الافتراضية الجديدة عند الإصدار 2
    if (raw == null || version < 2) {
      await (await p).setInt('uploadServicesVersion', 2);
      await setUploadServices(defaultServices);
      return defaultServices;
    }
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => UploadService.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return defaultServices;
    }
  }

  Future<void> setUploadServices(List<UploadService> s) async =>
      (await p).setString(
        'uploadServices',
        jsonEncode(s.map((e) => e.toJson()).toList()),
      );

  // ---------- الروابط ----------
  Future<List<LinkEntry>> get links async {
    final raw = (await p).getString('links');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => LinkEntry.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveLinks(List<LinkEntry> l) async => (await p).setString(
    'links',
    jsonEncode(l.map((e) => e.toJson()).toList()),
  );

  Future<LinkEntry?> get activeLink async {
    final l = await links;
    for (final e in l) {
      if (e.isActive) return e;
    }
    return null;
  }

  // ---------- الجلسات ----------
  Future<List<ColabSession>> get sessions async {
    final raw = (await p).getString('sessions');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => ColabSession.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveSessions(List<ColabSession> s) async => (await p).setString(
    'sessions',
    jsonEncode(s.map((e) => e.toJson()).toList()),
  );

  Future<String?> get activeSessionId async =>
      (await p).getString('activeSessionId');
  Future<void> setActiveSessionId(String id) async =>
      (await p).setString('activeSessionId', id);

  Future<ColabSession?> get activeSession async {
    final id = await activeSessionId;
    if (id == null) return null;
    final s = await sessions;
    for (final e in s) {
      if (e.id == id) return e;
    }
    return null;
  }

  // ---------- الخزنة ----------
  Future<List<ScriptEntry>> get scripts async {
    final raw = (await p).getString('scripts');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => ScriptEntry.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveScripts(List<ScriptEntry> s) async => (await p).setString(
    'scripts',
    jsonEncode(s.map((e) => e.toJson()).toList()),
  );

  Future<ScriptEntry?> get activeScript async {
    final s = await scripts;
    for (final e in s) {
      if (e.isActive) return e;
    }
    return null;
  }

  // ---------- سجل التشغيل ----------
  Future<List<LaunchRecord>> get launchHistory async {
    final raw = (await p).getString('launchHistory');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => LaunchRecord.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> addLaunchRecord(LaunchRecord r) async {
    final list = await launchHistory;
    list.insert(0, r);
    if (list.length > 10) list.removeRange(10, list.length);
    (await p).setString(
      'launchHistory',
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
  }

  // ---------- تصدير/استيراد ----------
  Future<Map<String, dynamic>> exportAll() async {
    return {
      'version': 1,
      'links': (await links).map((e) => e.toJson()).toList(),
      'sessions': (await sessions).map((e) => e.toJson()).toList(),
      'activeSessionId': await activeSessionId,
      'scripts': (await scripts).map((e) => e.toJson()).toList(),
      'cellTemplate': await cellTemplate,
      'launchHistory': (await launchHistory).map((e) => e.toJson()).toList(),
      'settings': {
        'pulseInterval': await pulseInterval,
        'keepAliveEnabled': await keepAliveEnabled,
        'vibrateOnDrop': await vibrateOnDrop,
        'diagEnabled': await diagEnabled,
        'autoOpenActiveLink': await autoOpenActiveLink,
        'rememberSessionChoice': await rememberSessionChoice,
        'uploadServices': (await uploadServices)
            .map((e) => e.toJson())
            .toList(),
      },
    };
  }

  Future<void> importAll(Map<String, dynamic> j) async {
    if (j['links'] != null) {
      await saveLinks(
        (j['links'] as List)
            .map((e) => LinkEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
    }
    if (j['sessions'] != null) {
      await saveSessions(
        (j['sessions'] as List)
            .map((e) => ColabSession.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
    }
    if (j['activeSessionId'] != null) {
      await setActiveSessionId(j['activeSessionId'] as String);
    }
    if (j['scripts'] != null) {
      await saveScripts(
        (j['scripts'] as List)
            .map((e) => ScriptEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
    }
    if (j['cellTemplate'] != null)
      await setCellTemplate(j['cellTemplate'] as String);
    if (j['launchHistory'] != null) {
      (await p).setString('launchHistory', jsonEncode(j['launchHistory']));
    }
    final s = j['settings'] as Map<String, dynamic>?;
    if (s != null) {
      if (s['pulseInterval'] != null)
        await setPulseInterval(s['pulseInterval'] as int);
      if (s['keepAliveEnabled'] != null)
        await setKeepAliveEnabled(s['keepAliveEnabled'] as bool);
      if (s['vibrateOnDrop'] != null)
        await setVibrateOnDrop(s['vibrateOnDrop'] as bool);
      if (s['diagEnabled'] != null)
        await setDiagEnabled(s['diagEnabled'] as bool);
      if (s['autoOpenActiveLink'] != null)
        await setAutoOpenActiveLink(s['autoOpenActiveLink'] as bool);
      if (s['rememberSessionChoice'] != null)
        await setRememberSessionChoice(s['rememberSessionChoice'] as bool);
      if (s['uploadServices'] != null) {
        await setUploadServices(
          (s['uploadServices'] as List)
              .map((e) => UploadService.fromJson(e as Map<String, dynamic>))
              .toList(),
        );
      }
    }
  }
}
