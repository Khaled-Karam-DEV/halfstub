import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/night.dart';
import 'cupboard.dart';
import 'desk.dart';

/// The functions of the database, by name. Nothing else can be reached.
abstract interface class Cloud {
  Future<Object?> ask(String function, Map<String, Object?> args);
}

/// The server answered, and the answer is no.
class CloudSaysNo implements Exception {
  const CloudSaysNo(this.why);
  final String why;
}

Future<Map<String, Object?>> _yes(Cloud c, String function, Map<String, Object?> args) async {
  final said = await c.ask(function, args);
  if (said is! Map<String, Object?>) throw const FormatException('not an answer');
  if (said['no'] case final String why) throw CloudSaysNo(why);
  return said;
}

/// Puts the evening on the server when it is not there yet. Safe to do again.
Future<String?> _make(Cloud c, Night night, String door) async {
  try {
    if (await _yes(c, 'make_night', {'night': night.toJson(), 'door_name': door}) case {'code': final String code}) {
      return code;
    }
    throw const FormatException('no code');
  } on CloudSaysNo catch (e) {
    if (e.why == 'exists') return null;
    rethrow;
  }
}

Future<String> newDoorCode(Cloud c, Night night, String door) async {
  final first = await _make(c, night, door);
  return first ?? (await _yes(c, 'new_door_code', {'night_id': night.id}))['code']! as String;
}

/// A phone somewhere else gets the evening over the internet, and keeps a box of its own.
/// The boxes meet on the server.
Future<Kept> joinByCode(Cloud c, String code, String door, Cupboard cupboard) async {
  final id = (await _yes(c, 'join_night', {'door_code': code, 'door_name': door}))['night'];
  final night = Night.read((await _yes(c, 'open_night', {'night_id': id}))['night']);
  if (night == null) throw const FormatException('not a night');
  for (final k in await cupboard.all()) {
    if (k.night.id == night.id && k.isKeeper) return k;
  }
  final kept = newKept(night, door, visitor: true);
  await cupboard.put(kept);
  return kept;
}

enum CloudState { fine, away, closed }

/// Brings the tears of one box to the server and the others back. The door never waits for it.
class CloudSync extends ChangeNotifier {
  CloudSync(
    this._desk,
    this._cloud, {
    required this.maker,
    this.every = const Duration(seconds: 5),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;
  final KeeperDesk _desk;
  final Cloud _cloud;
  final Duration every;

  /// Only the phone that made the evening puts it on the server. Any other would bring back
  /// the names of guests that the organiser has removed.
  final bool maker;
  final DateTime Function() _now;

  final _there = <String>{};
  int _tearsAt = 0, _clashesAt = 0;
  bool _made = false, _running = false, _again = false, _gone = false;
  Timer? _timer;
  CloudState state = CloudState.fine;

  List<Tear> get _missing => [
    for (final t in _desk.box.tears)
      if (!_there.contains(t.id)) t,
    for (final c in _desk.box.clashes)
      if (!_there.contains(c.extra.id)) c.extra,
  ];
  int get waiting => _missing.length;

  void start() {
    _desk.addListener(_look);
    unawaited(run());
  }

  void _look() {
    if (state == CloudState.fine && _missing.isNotEmpty) unawaited(run());
  }

  /// One round: hear what is new, then tell what is missing there. In this order a phone that was
  /// away for an hour first learns who is in already.
  Future<void> run() async {
    if (_gone || state == CloudState.closed) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _timer?.cancel();
    var now = state;
    try {
      do {
        _again = false;
        if (maker && !_made) await _make(_cloud, _desk.box.night, _desk.door);
        _made = true;
        await _hear();
        for (var list = _missing; list.isNotEmpty && !_gone; list = _missing) {
          await _tell(list.take(200).toList());
        }
        now = CloudState.fine;
      } while (_again && !_gone);
    } on CloudSaysNo {
      now = CloudState.closed;
    } on Object {
      // No network, a full disk, or an answer nobody can read: the door goes on, and this tries again.
      now = CloudState.away;
    } finally {
      _running = false;
    }
    if (_gone) return;
    state = now;
    notifyListeners();
    if (state != CloudState.closed) _timer = Timer(every, run);
  }

  Future<void> _hear() async {
    final m = await _yes(_cloud, 'news', {
      'night_id': _desk.box.night.id,
      'tears_after': _tearsAt,
      'clashes_after': _clashesAt,
    });
    final tears = [for (final j in m['tears']! as List<Object?>) ?Tear.read(j)];
    final clashes = [for (final j in m['clashes']! as List<Object?>) ?Clash.read(j)];
    if (_gone) return;
    await _desk.learn(tears, clashes);
    // Only after it is saved here. Otherwise it would never be asked for again.
    _there
      ..addAll(tears.map((t) => t.id))
      ..addAll(clashes.map((c) => c.extra.id));
    _tearsAt = (m['tearsAt']! as num).toInt();
    _clashesAt = (m['clashesAt']! as num).toInt();
  }

  Future<void> _tell(List<Tear> list) async {
    final m = await _yes(_cloud, 'put_tears', {
      'night_id': _desk.box.night.id,
      'list': [for (final t in list) t.toJson()],
      'sent': _now().toUtc().toIso8601String(),
    });
    final said = m['answers']! as List<Object?>;
    if (said.length != list.length) throw const FormatException('answers');
    // Also what the server did not want: asking for ever does not make it better.
    _there.addAll(list.map((t) => t.id));
    if (said.contains('clash')) _again = true;
  }

  @override
  void dispose() {
    _gone = true;
    _timer?.cancel();
    _desk.removeListener(_look);
    super.dispose();
  }
}
