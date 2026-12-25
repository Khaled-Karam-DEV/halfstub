/// A camera reads the same ticket many times a second. It is answered once, and again only
/// after it was out of the picture for a moment. Judged by time, because phones differ in speed.
class Glance {
  Glance({this.away = const Duration(seconds: 1)});
  final Duration away;
  String? _code;
  DateTime _seen = DateTime(0);

  bool isNew(String code, DateTime now) {
    final same = code == _code && now.difference(_seen).abs() < away;
    _code = code;
    _seen = now;
    return !same;
  }

  /// Still looking at the same ticket while the box is being asked. Without this, a slow answer
  /// would make the guest who was just let in look like a second one.
  void still(DateTime now) => _seen = now;
}
