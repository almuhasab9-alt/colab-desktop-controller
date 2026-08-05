/// نموذج رابط سطح مكتب محفوظ
class LinkEntry {
  String id;
  String name;
  String url;
  int addedAt;
  int? lastUsedAt;
  bool isActive;

  LinkEntry({
    required this.id,
    required this.name,
    required this.url,
    required this.addedAt,
    this.lastUsedAt,
    this.isActive = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        'addedAt': addedAt,
        'lastUsedAt': lastUsedAt,
        'isActive': isActive,
      };

  factory LinkEntry.fromJson(Map<String, dynamic> j) => LinkEntry(
        id: j['id'] as String,
        name: j['name'] as String,
        url: j['url'] as String,
        addedAt: j['addedAt'] as int,
        lastUsedAt: j['lastUsedAt'] as int?,
        isActive: j['isActive'] as bool? ?? false,
      );
}

/// نموذج جلسة كولاب (دفتر ثابت)
class ColabSession {
  String id;
  String name;
  String notebookUrl;
  int? lastUsedAt;
  String? desktopUrl; // آخر رابط trycloudflare ناتج عنها

  ColabSession({
    required this.id,
    required this.name,
    required this.notebookUrl,
    this.lastUsedAt,
    this.desktopUrl,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'notebookUrl': notebookUrl,
        'lastUsedAt': lastUsedAt,
        'desktopUrl': desktopUrl,
      };

  factory ColabSession.fromJson(Map<String, dynamic> j) => ColabSession(
        id: j['id'] as String,
        name: j['name'] as String,
        notebookUrl: j['notebookUrl'] as String,
        lastUsedAt: j['lastUsedAt'] as int?,
        desktopUrl: j['desktopUrl'] as String?,
      );
}

/// نموذج ملف تشغيل داخل الخزنة
class ScriptEntry {
  String id;
  String name;
  String path; // مسار الملف داخل تخزين التطبيق
  String tag;
  int size;
  int addedAt;
  int modifiedAt;
  bool isActive;

  ScriptEntry({
    required this.id,
    required this.name,
    required this.path,
    this.tag = '',
    required this.size,
    required this.addedAt,
    required this.modifiedAt,
    this.isActive = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'path': path,
        'tag': tag,
        'size': size,
        'addedAt': addedAt,
        'modifiedAt': modifiedAt,
        'isActive': isActive,
      };

  factory ScriptEntry.fromJson(Map<String, dynamic> j) => ScriptEntry(
        id: j['id'] as String,
        name: j['name'] as String,
        path: j['path'] as String,
        tag: j['tag'] as String? ?? '',
        size: j['size'] as int,
        addedAt: j['addedAt'] as int,
        modifiedAt: j['modifiedAt'] as int,
        isActive: j['isActive'] as bool? ?? false,
      );
}

/// سجل تشغيل (آخر 10 روابط مولّدة)
class LaunchRecord {
  String id;
  String scriptName;
  String scriptUrl;
  String sessionName;
  int ts;

  LaunchRecord({
    required this.id,
    required this.scriptName,
    required this.scriptUrl,
    required this.sessionName,
    required this.ts,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'scriptName': scriptName,
        'scriptUrl': scriptUrl,
        'sessionName': sessionName,
        'ts': ts,
      };

  factory LaunchRecord.fromJson(Map<String, dynamic> j) => LaunchRecord(
        id: j['id'] as String,
        scriptName: j['scriptName'] as String,
        scriptUrl: j['scriptUrl'] as String,
        sessionName: j['sessionName'] as String,
        ts: j['ts'] as int,
      );
}
