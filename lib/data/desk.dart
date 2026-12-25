import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../domain/box.dart';
import '../domain/night.dart';
import '../link/line.dart';
import 'shelf.dart';

typedef Dial = Future<Line> Function();

/// What this phone may truly say about the other doors, at this moment.
enum Standing {
  /// This phone keeps the box and decides.
  keeper,

  /// The box answers.
  joined,

  /// The box does not answer. This phone decides with what it knows, and says so.
  alone,
}

class DeskTimes {
  const DeskTimes({
    this.answer = const Duration(milliseconds: 1500),
    this.ping = const Duration(seconds: 2),
    this.silence = const Duration(seconds: 5),
    this.redial = const Duration(seconds: 2),
  });
  final Duration answer, ping, silence, redial;
}

String newId() {
  final r = Random.secure();
  return [for (var i = 0; i < 16; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
}

/// One door of tonight: its copy of the box, and its line to the others. Screens look only at this.
sealed class Desk extends ChangeNotifier {
  Desk._(this.box, this.door, this._shelf, this._times, this._now);

  final StubBox box;
  final String door;
  final Shelf _shelf;
  final DeskTimes _times;
  final DateTime Function() _now;
  bool _gone = false;

  /// Tears that no other phone has yet.
  final _unshared = <String, Tear>{};
  int get unshared => _unshared.length;
  bool isShared(Tear t) => !_unshared.containsKey(t.id);

  Standing get standing;

  /// The doors that can hear each other now, this one too.
  List<String> get doors;

  /// The box has torn this ticket for a guest at this door, but its answer got lost and the guest still waits.
  bool owes(Ticket t) => false;

  /// A guest holds up a ticket.
  Future<Answer> scan(String code);

  Tear _tear(Ticket t, {bool alone = false, String? id}) =>
      Tear(id: id ?? newId(), ticket: t.id, door: door, at: _now().toUtc(), alone: alone);

  Answer _answer(Ticket ticket, String id) {
    final kept = box.tearOf(ticket.id)!;
    return kept.id == id ? LetIn(ticket, kept) : AlreadyIn(ticket, kept);
  }

  void _changed() {
    if (!_gone) notifyListeners();
  }

  /// What the shelf holds, put back in the box. Returns the tears nobody else has.
  static Map<String, Tear> restore(StubBox box, List<Message> lines) {
    final mine = <String, Tear>{};
    final untrue = {
      for (final l in lines)
        if (l['void'] case final String id) id,
    };
    for (final l in lines) {
      switch (l) {
        case {'tear': final Object j, 'shared': final bool shared}:
          final t = Tear.read(j);
          if (t == null || untrue.contains(t.id)) continue;
          box.put(t);
          if (!shared) mine[t.id] = t;
        case {'kept': final Object j}:
          final t = Tear.read(j);
          if (t != null) box.accept(t);
        case {'clash': final Object j}:
          final c = Clash.read(j);
          if (c != null) box.acceptClash(c);
        case {'settled': final List<Object?> ids}:
          ids.forEach(mine.remove);
      }
    }
    return mine;
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

/// The phone with the box. Everything that could tear a ticket goes through [_turn], one after another.
class KeeperDesk extends Desk {
  KeeperDesk._(super.box, super.door, super._shelf, super._times, super._now) : super._();

  static Future<KeeperDesk> open({
    required Night night,
    List<Night> others = const [],
    required String door,
    required Shelf shelf,
    DeskTimes times = const DeskTimes(),
    DateTime Function() now = DateTime.now,
  }) async {
    final box = StubBox(night, others: others);
    Desk.restore(box, await shelf.read());
    return KeeperDesk._(box, door, shelf, times, now);
  }

  final _guests = <_Guest>[];
  Future<void> _last = Future.value();

  Future<T> _turn<T>(Future<T> Function() work) {
    final done = _last.then((_) => work());
    _last = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  @override
  Standing get standing => Standing.keeper;
  @override
  List<String> get doors => [door, for (final g in _guests) ?g.door];

  @override
  Future<Answer> scan(String code) => _turn(() async {
    if (_gone) return const CouldNotSave();
    final said = box.check(code);
    if (said != null) return said;
    final ticket = box.night.withCode(code)!, tear = _tear(ticket);
    try {
      await _put(tear);
    } on CantSave {
      return const CouldNotSave();
    }
    return _answer(ticket, tear.id);
  });

  /// Saves first, then believes it, then tells everybody.
  Future<Put> _put(Tear t) async {
    final what = box.wouldPut(t);
    if (what == Put.stranger || what == Put.again) return what;
    await _shelf.write({'tear': t.toJson(), 'shared': true});
    box.put(t);
    final kept = box.tearOf(t.ticket)!;
    _tellAll(what == Put.torn ? {'kept': t.toJson()} : {'clash': Clash(kept: kept, extra: t).toJson()});
    _changed();
    return what;
  }

  /// Something above this box has spoken, such as the server where two boxes meet. Its word counts here too.
  /// Saved in one go, because the next guest is waiting for the box.
  Future<void> learn(List<Tear> tears, List<Clash> clashes) => _turn(() async {
    if (_gone) return;
    final newTears = [
      for (final t in tears)
        if (box.wouldPut(t) != Put.stranger && box.tearOf(t.ticket)?.id != t.id) t,
    ];
    final newClashes = [
      for (final c in clashes)
        if (box.wouldPut(c.extra) != Put.again || box.tearOf(c.kept.ticket)?.id != c.kept.id) c,
    ];
    if (newTears.isEmpty && newClashes.isEmpty) return;
    final news = <Message>[
      for (final t in newTears) {'kept': t.toJson()},
      for (final c in newClashes) {'clash': c.toJson()},
    ];
    await _shelf.writeAll(news);
    newTears.forEach(box.accept);
    newClashes.forEach(box.acceptClash);
    news.forEach(_tellAll);
    _changed();
  });

  /// "Side" and "Side door" are the same words on the screens.
  static String _sound(String door) => door.trim().toLowerCase().replaceFirst(RegExp(r'\s+door$'), '');

  void _tellAll(Message m) {
    for (final g in _guests) {
      if (g.door != null) g.line.send(m);
    }
  }

  /// Another phone has called. It is over when [line] ends.
  void attach(Line line) {
    // It was still shaking hands when this box was closed. Answered here, it would tear tickets in a box
    // nobody looks at any more, while the same evening is open again beside it.
    if (_gone) return unawaited(line.close());
    final g = _Guest(line);
    _guests.add(g);
    void heard() {
      g.quiet?.cancel();
      g.quiet = Timer(_times.silence * 1.6, line.close);
    }

    heard();
    line.incoming.listen(
      (m) {
        heard();
        final late = m['late'] is List<Object?>;
        unawaited(
          (late ? _hearLate(g, m) : _turn(() => _hear(g, m))).catchError((Object _) => unawaited(line.close())),
        );
      },
      onDone: () {
        g.quiet?.cancel();
        _guests.remove(g);
        _tellDoors();
      },
    );
  }

  void _tellDoors() {
    _tellAll({'doors': doors});
    _changed();
  }

  /// What a door tore while it was alone. Each tear takes its own turn, so that a guest at this door gets one between.
  Future<void> _hearLate(_Guest g, Message m) async {
    // After everything it said before, its name for one.
    await _turn(() async {});
    final clock = m['sent'] is String ? readTime(m['sent']! as String) : null, done = <String>[];
    if (clock == null || g.door == null) return;
    final off = _now().toUtc().difference(clock);
    for (final j in m['late']! as List<Object?>) {
      final t = Tear.read(j);
      if (t == null) continue;
      await _turn(() async => _gone ? throw const LineLost() : await _put(t.moved(off)));
      done.add(t.id);
    }
    g.line.send({'settled': done});
  }

  Future<void> _hear(_Guest g, Message m) async {
    if (_gone) return;
    switch (m) {
      case {'ping': final int n}:
        g.line.send({'pong': n});
      case {'hello': final String name, 'phone': final String phone} when g.door == null:
        if (name.trim().isEmpty || sizeOf(name) > Limits.door) return g.line.close();
        // The same phone calls again before its old line was missed.
        for (final old in [..._guests]) {
          if (old != g && old.phone == phone) unawaited(old.line.close());
        }
        if (_guests.where((x) => x.door != null && x.phone != phone).length >= Limits.doors - 1) {
          g.line.send({'no': 'full'});
          return;
        }
        // Two doors called "Side" could not be told apart afterwards. A door that was here before keeps its name.
        final taken = {
          door,
          for (final x in _guests)
            if (x.phone != phone) ?x.door,
        }.map(_sound);
        if (m['has'] == null && taken.contains(_sound(name))) {
          g.line.send({'no': 'name'});
          return;
        }
        g
          ..door = name.trim()
          ..phone = phone;
        g.line.send({
          'night': m['has'] == box.night.id ? box.night.id : box.night.toJson(),
          'tears': [for (final t in box.tears) t.toJson()],
          'clashes': [for (final c in box.clashes) c.toJson()],
        });
        _tellDoors();
      case {'claim': final Object j} when g.door != null:
        final t = Tear.read(j);
        if (t == null || t.alone) return;
        // The time of the box counts. Two phones never agree about it.
        final now = Tear(id: t.id, ticket: t.ticket, door: g.door!, at: _now().toUtc());
        try {
          // Too late is an answer here, not a clash: that guest is still outside.
          if (box.wouldPut(now) == Put.torn) await _put(now);
          g.line.send({'answer': t.id, 'kept': box.tearOf(t.ticket)?.toJson()});
        } on CantSave {
          g.line.send({'answer': t.id, 'full': true});
        }
      case {'what': final String code} when g.door != null:
        // Only the outside of the other evening, and only for somebody who holds a ticket for it.
        final said = box.check(code);
        g.line.send({'is': code, if (said is NotTonight) 'poster': said.night.toJson()});
    }
  }

  @override
  void dispose() {
    for (final g in [..._guests]) {
      g.quiet?.cancel();
      unawaited(g.line.close());
    }
    super.dispose();
  }
}

class _Guest {
  _Guest(this.line);
  final Line line;
  String? door, phone;
  Timer? quiet;
}

/// Why the box phone does not want this phone, in a word the screens can explain.
enum Refused { full, otherNight }

/// A phone that asks the box. Without an answer it goes on alone, and settles it later.
class DoorDesk extends Desk {
  DoorDesk._(super.box, super.door, super._shelf, super._times, super._now, this._phone, this._dial) : super._();

  final String _phone;
  Dial _dial;
  Line? _line;
  bool _welcome = false;
  Timer? _again, _ping;
  DateTime _heard = DateTime(0);
  final _asked = <String, Completer<Message>>{};
  List<String> _doors = const [];
  Refused? refused;

  /// What the box has and this phone could not write down yet.
  final _owed = <Message>[];
  bool _writing = false;

  /// Calls the box for the first time and gets the night from it. Nothing is known before that.
  static Future<DoorDesk> join({
    required Dial dial,
    required String door,
    required String phone,
    required Future<Shelf> Function(Night night) shelf,
    DeskTimes times = const DeskTimes(),
    DateTime Function() now = DateTime.now,
  }) async {
    final line = await dial();
    final first = Completer<Message>();
    line.send({'hello': door, 'phone': phone});
    late final StreamSubscription<Message> sub;
    DoorDesk? desk;
    final early = <Message>[];
    sub = line.incoming.listen(
      (m) {
        if (!first.isCompleted) return first.complete(m);
        desk == null ? early.add(m) : desk._hear(line, m);
      },
      onDone: () {
        if (!first.isCompleted) first.completeError(const LineLost());
        desk?._lost(line);
      },
    );
    try {
      final m = await first.future.timeout(times.silence);
      if (m['no'] != null) throw m['no'] == 'name' ? const NameTaken() : const BoxFull();
      final night = Night.read(m['night']);
      if (night == null) throw const LineLost();
      final box = StubBox(night);
      final keep = await shelf(night);
      final mine = Desk.restore(box, await keep.read());
      desk = DoorDesk._(box, door, keep, times, now, phone, dial)
        .._unshared.addAll(mine)
        .._line = line;
      desk._hear(line, m);
      for (final m in early) {
        desk._hear(line, m);
      }
      desk._startPing();
      return desk;
    } on Object {
      await sub.cancel();
      await line.close();
      rethrow;
    }
  }

  /// After the app was closed: the night is on the shelf, and the box is called in the background.
  static Future<DoorDesk> reopen({
    required Night night,
    required Dial dial,
    required String door,
    required String phone,
    required Shelf shelf,
    DeskTimes times = const DeskTimes(),
    DateTime Function() now = DateTime.now,
  }) async {
    final box = StubBox(night), mine = Desk.restore(box, await shelf.read());
    final desk = DoorDesk._(box, door, shelf, times, now, phone, dial).._unshared.addAll(mine);
    unawaited(desk._call());
    return desk;
  }

  @override
  Standing get standing => _welcome ? Standing.joined : Standing.alone;
  @override
  List<String> get doors => _welcome ? _doors : [door];

  /// The box phone has another address now, and its code was scanned again.
  void dialThis(Dial dial) {
    _dial = dial;
    refused = null;
    final old = _line;
    _line = null;
    _welcome = false;
    unawaited(old?.close());
    _again?.cancel();
    unawaited(_call());
    _changed();
  }

  /// Does not wait for the next try.
  void callNow() {
    _again?.cancel();
    unawaited(_call());
  }

  Future<void> _call() async {
    if (_gone || _line != null || refused != null) return;
    final dial = _dial;
    final Line line;
    try {
      line = await dial();
    } on Object {
      if (identical(dial, _dial)) _callAgain();
      return;
    }
    if (_gone || _line != null || !identical(dial, _dial)) return line.close();
    _line = line;
    _heard = DateTime.now();
    line.incoming.listen((m) => _hear(line, m), onDone: () => _lost(line));
    line.send({'hello': door, 'phone': _phone, 'has': box.night.id});
    _startPing();
  }

  void _callAgain() {
    _again?.cancel();
    if (!_gone && refused == null) _again = Timer(_times.redial, _call);
  }

  void _startPing() {
    _heard = DateTime.now();
    _ping?.cancel();
    var n = 0;
    _ping = Timer.periodic(_times.ping, (_) {
      if (DateTime.now().difference(_heard) > _times.silence) {
        final line = _line;
        if (line != null) unawaited(_drop(line));
      } else {
        _line?.send({'ping': n++});
      }
    });
  }

  Future<void> _drop(Line line) async {
    _lost(line);
    await line.close();
  }

  void _lost(Line line) {
    if (_line != line) return;
    _line = null;
    _welcome = false;
    _ping?.cancel();
    for (final a in _asked.values.toList()) {
      if (!a.isCompleted) a.complete(const {});
    }
    _callAgain();
    _changed();
  }

  void _hear(Line line, Message m) {
    if (_line != line || _gone) return;
    _heard = DateTime.now();
    if (_owed.isNotEmpty) unawaited(_payUp());
    switch (m) {
      case {'no': _}:
        refused = Refused.full;
        unawaited(_drop(line));
      case {'night': final Object night, 'tears': final List<Object?> tears, 'clashes': final List<Object?> clashes}:
        final id = night is String ? night : (night is Map ? night['id'] : null);
        if (id != box.night.id) {
          refused = Refused.otherNight;
          unawaited(_drop(line));
          return;
        }
        for (final j in tears) {
          if (Tear.read(j) case final Tear t) _learn(t);
        }
        for (final j in clashes) {
          if (Clash.read(j) case final Clash c) _learnClash(c);
        }
        _welcome = true;
        _sendLate();
        _changed();
      case {'doors': final List<Object?> names}:
        _doors = [
          for (final n in names)
            if (n is String) n,
        ];
        _changed();
      case {'answer': final String id} || {'is': final String id}:
        _asked.remove(id)?.complete(m);
      case {'kept': final Object j}:
        if (Tear.read(j) case final Tear t) _learn(t);
        _changed();
      case {'clash': final Object j}:
        if (Clash.read(j) case final Clash c) _learnClash(c);
        _changed();
      case {'settled': final List<Object?> ids}:
        ids.forEach(_unshared.remove);
        _note({'settled': ids});
        _changed();
    }
  }

  void _learn(Tear t) {
    if (box.tearOf(t.ticket)?.id == t.id && isShared(t)) return;
    box.accept(t);
    _note({'kept': t.toJson()});
  }

  void _learnClash(Clash c) {
    if (box.wouldPut(c.extra) == Put.again && box.tearOf(c.kept.ticket)?.id == c.kept.id) return;
    box.acceptClash(c);
    _note({'clash': c.toJson()});
  }

  /// The box has these already, so no guest waits for this. But without them this phone would let the same
  /// ticket in again after a restart, if it is alone then. So it goes on trying, each time the box says something.
  void _note(Message m) {
    _owed.add(m);
    unawaited(_payUp());
  }

  Future<void> _payUp() async {
    if (_writing) return;
    _writing = true;
    try {
      while (_owed.isNotEmpty) {
        final n = _owed.length;
        await _shelf.writeAll(_owed.sublist(0, n));
        _owed.removeRange(0, n);
      }
    } on CantSave {
      // Later.
    } finally {
      _writing = false;
    }
  }

  void _sendLate() {
    if (_unshared.isEmpty) return;
    _line?.send({
      'late': [for (final t in _unshared.values) t.toJson()],
      'sent': _now().toUtc().toIso8601String(),
    });
  }

  Future<void> _own = Future.value();

  /// Ticket and tear: the box was asked, its answer got lost, and this phone could not save either. The box may have
  /// torn the ticket for this very guest, so the next try asks with the same tear.
  final _unanswered = <String, String>{};
  @override
  bool owes(Ticket t) => _unanswered.containsKey(t.id) && _unanswered[t.id] == box.tearOf(t.id)?.id;

  @override
  Future<Answer> scan(String code) {
    // One guest after another at this door too.
    final done = _own.then((_) => _scan(code));
    _own = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  /// This phone has only the tickets of tonight. The box may know which evening another one is for.
  Future<Answer> _about(NoSuchTicket said) async {
    final line = _line;
    if (!_welcome || line == null || said.code.isEmpty || _asked.containsKey(said.code)) return said;
    final asked = _asked[said.code] = Completer<Message>();
    line.send({'what': said.code});
    final m = await asked.future.timeout(_times.answer, onTimeout: () => const {});
    _asked.remove(said.code);
    final other = Poster.read(m['poster']);
    return other == null ? said : NotTonight(said.code, other);
  }

  Future<Answer> _scan(String code) async {
    if (_gone) return const CouldNotSave();
    final said = box.check(code);
    if (said is NoSuchTicket) return _about(said);
    if (said case AlreadyIn(:final ticket, :final first)) {
      return _unanswered.remove(ticket.id) == first.id ? LetIn(ticket, first) : said;
    }
    if (said != null) return said;
    final ticket = box.night.withCode(code)!, tear = _tear(ticket, id: _unanswered[ticket.id]), line = _line;
    if (_welcome && line != null) {
      final asked = _asked[tear.id] = Completer<Message>();
      _unanswered[ticket.id] = tear.id;
      line.send({'claim': tear.toJson()});
      final m = await asked.future.timeout(_times.answer, onTimeout: () => const {});
      _asked.remove(tear.id);
      if (m['full'] == true) {
        _unanswered.remove(ticket.id);
        return const CouldNotSave();
      }
      if (Tear.read(m['kept']) case final Tear kept when kept.ticket == ticket.id) {
        _unanswered.remove(ticket.id);
        _learn(kept);
        _changed();
        return _answer(ticket, tear.id);
      }
      // No answer is not a no. The same tear goes on alone, so it counts once if the box did hear it.
      await _drop(line);
      final heard = box.tearOf(ticket.id);
      if (heard != null) {
        _unanswered.remove(ticket.id);
        return _answer(ticket, tear.id);
      }
    }
    if (_gone) return const CouldNotSave();
    final alone = _tear(ticket, alone: true, id: tear.id);
    try {
      await _shelf.write({'tear': alone.toJson(), 'shared': false});
    } on CantSave {
      return CouldNotSave(unsure: _unanswered.containsKey(ticket.id));
    }
    _unanswered.remove(ticket.id);
    // The box came back while this was being written, and somebody else is in with this ticket. This guest is refused,
    // so what was written is not true.
    if (box.tearOf(ticket.id) case final Tear first when first.id != alone.id) {
      _note({'void': alone.id});
      return AlreadyIn(ticket, first);
    }
    box.put(alone);
    _unshared[alone.id] = alone;
    // Or it came back and does not know of this one.
    if (_welcome) _sendLate();
    _changed();
    return _answer(ticket, alone.id);
  }

  @override
  void dispose() {
    _again?.cancel();
    _ping?.cancel();
    final line = _line;
    _line = null;
    unawaited(line?.close());
    super.dispose();
  }
}

class LineLost implements Exception {
  const LineLost();
}

/// Another door has this name already.
class NameTaken implements Exception {
  const NameTaken();
}

class BoxFull implements Exception {
  const BoxFull();
}
