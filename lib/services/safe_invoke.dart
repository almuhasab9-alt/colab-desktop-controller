import 'package:flutter/services.dart';

import 'error_logger.dart';

/// إصلاح 3ج: غلاف آمن لكل استدعاءات قنوات المنصة
/// يسجّل الخطأ بسياقه (القناة/الطريقة) ويعيد null بدل كسر السلسلة
Future<T?> safeInvoke<T>(
  MethodChannel channel,
  String method, [
  dynamic arguments,
]) async {
  try {
    final r = await channel.invokeMethod<dynamic>(method, arguments);
    if (r is T) return r;
    // نوع غير متوقع — سجّل ولا تكسر
    await ErrorLogger.I.log(
      'platform',
      'type_mismatch',
      'القناة ${channel.name}.$method أعادت ${r.runtimeType} بدل $T',
    );
    return null;
  } catch (e) {
    await ErrorLogger.I.log(
      'platform',
      'invoke_error',
      '${channel.name}.$method: $e',
    );
    return null;
  }
}

/// تحويل آمن لنتائج evaluateJavascript (dynamic دائمًا)
String jsResultToString(dynamic r, [String fallback = '']) {
  if (r is String) return r;
  if (r == null) return fallback;
  return r.toString();
}
