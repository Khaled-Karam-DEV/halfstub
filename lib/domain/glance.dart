import 'night.dart';

/// A camera reads the same ticket many times a second, and sometimes two tickets by turns. Each is answered once,
/// and again only after it was out of the picture for a moment. Judged by time, because phones differ in speed.
class Glance {
  Glance({this.away = const Duration(seconds: 1)});
  final Duration away;
  final _seen = <String, DateTime>{};

  bool isNew(String code, DateTime now) {
    final fresh = !still(code, now);
    if (fresh) saw(code, now);
    return fresh;
  }

  /// True while [code] has not left the picture. Also asked while the box thinks: without it, a slow answer
  /// would make the guest who was just let in look like a second one.
  bool still(String code, DateTime now) {
    _seen.removeWhere((_, at) => now.difference(at).abs() >= away);
    final key = tidyCode(code);
    if (!_seen.containsKey(key)) return false;
    _seen[key] = now;
    return true;
  }

  void saw(String code, DateTime now) => _seen[tidyCode(code)] = now;
}
