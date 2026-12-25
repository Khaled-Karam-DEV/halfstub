import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/desk.dart';
import 'package:halfstub/data/shelf.dart';
import 'package:halfstub/domain/box.dart';
import 'package:halfstub/domain/night.dart';
import 'package:halfstub/link/box_server.dart';
import 'package:halfstub/link/invite.dart';
import 'package:halfstub/link/line.dart';
import 'package:halfstub/link/secret_line.dart';

const quick = DeskTimes(
  answer: Duration(milliseconds: 150),
  ping: Duration(milliseconds: 50),
  silence: Duration(milliseconds: 250),
  redial: Duration(milliseconds: 40),
);
Night night([int n = 10, String id = 'sat']) => Night(
  id: id,
  title: 'T',
  venue: 'V',
  startsAt: DateTime.utc(2027, 1, 16, 19, 30),
  roll: 'red',
  tickets: [for (var i = 0; i < n; i++) Ticket(id: '$id-$i', code: 'C$i', guest: 'Guest $i', seat: 'A$i')], //
);
Future<void> wait([int ms = 60]) => Future<void>.delayed(Duration(milliseconds: ms));
Future<void> until(bool Function() ok, String what, {int seconds = 3}) async {
  for (var i = 0; i < seconds * 100; i++) {
    if (ok()) return;
    await wait(10);
  }
  fail('never happened: $what');
}

/// A hall with a box phone and any number of doors. The line between them can be cut, or go silent.
class Hall {
  late KeeperDesk box;
  final shelf = MemoryShelf(), doorShelves = <String, MemoryShelf>{};
  final open = <Line>[];
  bool cut = false;
  DateTime Function() boxNow = DateTime.now;

  /// Swallows what the box says, as if the phone went out of reach.
  bool deaf = false;

  Future<void> start([Night? n]) async =>
      box = await KeeperDesk.open(night: n ?? night(), door: 'Front', shelf: shelf, times: quick, now: () => boxNow());

  Future<Line> dial() async {
    if (cut) throw const LineLost();
    final (a, b) = MemoryLine.pair(delay: const Duration(milliseconds: 3));
    box.attach(a);
    final heard = _Deaf(b, () => deaf);
    open.add(heard);
    return heard;
  }

  Future<DoorDesk> door(String name, {DateTime Function() now = DateTime.now}) => DoorDesk.join(
    dial: dial,
    door: name,
    phone: 'phone $name',
    times: quick,
    now: now,
    shelf: (_) async => doorShelves[name] ??= MemoryShelf(),
  );

  Future<void> breakLines() async {
    cut = true;
    for (final l in open) {
      await l.close();
    }
    open.clear();
    await wait(10);
  }
}

class _Heard implements Line {
  _Heard(this._line, this._said);
  final Line _line;
  final List<Message> _said;
  @override
  Stream<Message> get incoming => _line.incoming.map((m) {
    _said.add(m);
    return m;
  });
  @override
  void send(Message m) => _line.send(m);
  @override
  Future<void> close() => _line.close();
}

/// Counts how often the disk had to work, and takes a moment each time, like a real one.
class CountingShelf extends MemoryShelf {
  int times = 0;
  Duration each = Duration.zero;
  final _busy = <Future<void>>{};
  @override
  Future<void> writeAll(List<Message> lines) {
    times++;
    late final Future<void> done;
    done = Future<void>.delayed(each).then((_) => super.writeAll(lines)).whenComplete(() => _busy.remove(done));
    _busy.add(done);
    return done;
  }

  @override
  Future<void> idle() async {
    while (_busy.isNotEmpty) {
      await _busy.first.catchError((Object _) {});
    }
  }
}

class _Deaf implements Line {
  _Deaf(this._line, this._deaf);
  final Line _line;
  final bool Function() _deaf;
  @override
  Stream<Message> get incoming => _line.incoming.where((_) => !_deaf());
  @override
  void send(Message m) => _line.send(m);
  @override
  Future<void> close() => _line.close();
}

/// Joins while the box can still be heard, and hears nothing from the next moment on, not even who came in before.
Future<DoorDesk> _joinedButDeaf(Hall hall) async {
  var first = true;
  return DoorDesk.join(
    dial: () async {
      final (a, b) = MemoryLine.pair(delay: Duration.zero);
      if (!first) {
        hall.box.attach(a);
        return _Deaf(b, () => hall.deaf);
      }
      first = false;
      a.incoming.listen((m) {
        if (m['hello'] != null) a.send({'night': night().toJson(), 'tears': <Object?>[], 'clashes': <Object?>[]});
      });
      return b;
    },
    door: 'Late',
    phone: 'phone Late',
    times: quick,
    shelf: (_) async => hall.doorShelves['Late'] ??= MemoryShelf(),
  );
}

void main() {
  late Hall hall;
  setUp(() => (hall = Hall()).start());

  test('two doors agree: in at one, used at the other', () async {
    final side = await hall.door('Side');
    expect(side.standing, Standing.joined);
    expect(await side.scan('C1'), isA<LetIn>());
    final again = await hall.box.scan('c-1');
    expect((again as AlreadyIn).first.door, 'Side');
    expect(await hall.box.scan('C2'), isA<LetIn>());
    await until(() => side.box.count == 2, 'the other door hears of it');
    expect((await side.scan('C2') as AlreadyIn).first.door, 'Front');
    expect(await side.scan('NOPE'), isA<NoSuchTicket>());
    expect(side.doors, ['Front', 'Side']);
    expect(hall.box.doors, ['Front', 'Side']);
  });

  test('the same ticket at the same moment, at three doors: one gets in', () async {
    final side = await hall.door('Side'), back = await hall.door('Back');
    for (var i = 0; i < 10; i++) {
      final all = await Future.wait([side.scan('C$i'), hall.box.scan('C$i'), back.scan('C$i')]);
      expect(all.whereType<LetIn>().length, 1, reason: 'ticket $i');
      expect(all.whereType<AlreadyIn>().length, 2, reason: 'ticket $i');
    }
    expect(hall.box.box.clashes, isEmpty);
  });

  test('cut off: both let the guest in, say they are alone, and the clash is shown everywhere', () async {
    final side = await hall.door('Side');
    await hall.breakLines();
    expect(side.standing, Standing.alone);
    final a = await side.scan('C1') as LetIn;
    expect((a.tear.alone, side.unshared), (true, 1));
    expect(await hall.box.scan('C1'), isA<LetIn>());
    expect(await side.scan('C1'), isA<AlreadyIn>(), reason: 'its own list still counts');
    expect(await side.scan('C2'), isA<LetIn>());
    hall.cut = false;
    await until(() => side.standing == Standing.joined && side.unshared == 0, 'back and settled');
    await until(() => side.box.clashes.length == 1, 'the door knows the clash');
    for (final d in [hall.box, side]) {
      expect(d.box.clashes.single.kept.door, 'Front');
      expect(d.box.clashes.single.extra.id, a.tear.id);
      expect(d.box.count, 2);
    }
  });

  test('the answer gets lost after the box said yes: one tear, no clash', () async {
    final side = await hall.door('Side');
    hall.deaf = true;
    final a = await side.scan('C1');
    expect(a, isA<LetIn>());
    expect((a as LetIn).tear.alone, isTrue);
    expect(hall.box.box.count, 1, reason: 'the box did hear it');
    hall.deaf = false;
    await until(() => side.standing == Standing.joined && side.unshared == 0, 'back');
    expect((hall.box.box.count, hall.box.box.clashes.length, side.box.clashes.length), (1, 0, 0));
  });

  test('a silent line is noticed without anybody scanning', () async {
    final side = await hall.door('Side');
    hall.deaf = true;
    await until(() => side.standing == Standing.alone, 'the door notices');
    await until(() => hall.box.doors.length == 1, 'so does the box');
    hall.deaf = false;
    await until(() => side.standing == Standing.joined, 'and it comes back');
  });

  test('the answer gets lost and the disk is full: the guest who paid still gets in here, once', () async {
    final side = await hall.door('Side');
    hall.deaf = true;
    hall.doorShelves['Side']!.full = true;
    expect(((await side.scan('C1')) as CouldNotSave).unsure, isTrue);
    expect(((await side.scan('C2')) as CouldNotSave).unsure, isFalse, reason: 'alone: nobody was asked about this one');
    expect(hall.box.box.count, 1, reason: 'the box did hear it');
    expect(((await side.scan('C1')) as CouldNotSave).unsure, isTrue, reason: 'still');
    hall.deaf = false;
    hall.doorShelves['Side']!.full = false;
    await until(() => side.standing == Standing.joined && side.box.count == 1, 'back');
    final ticket = night().tickets[1];
    expect(side.owes(ticket), isTrue, reason: 'so the list of guests offers it again as well');
    expect(await side.scan('C1'), isA<LetIn>());
    expect(side.owes(ticket), isFalse);
    expect(await side.scan('C1'), isA<AlreadyIn>());
    expect((hall.box.box.count, hall.box.box.clashes.length), (1, 0));
  });

  test('an unsure no is not a yes for somebody else: another door let the ticket in meanwhile', () async {
    final side = await hall.door('Side');
    await hall.breakLines();
    await hall.box.scan('C1');
    hall
      ..cut = false
      ..deaf = true;
    // It believes that it has joined, and does not know of the entry.
    final fresh = await _joinedButDeaf(hall);
    hall.doorShelves['Late']!.full = true;
    expect(((await fresh.scan('C1')) as CouldNotSave).unsure, isTrue);
    hall.deaf = false;
    hall.doorShelves['Late']!.full = false;
    await until(() => fresh.standing == Standing.joined && fresh.box.count == 1, 'back');
    expect(fresh.owes(night().tickets[1]), isFalse);
    expect(((await fresh.scan('C1')) as AlreadyIn).first.door, 'Front');
    side.dispose();
  });

  test('heard of its own tear while the line dropped: in, and only once', () async {
    final n = night();
    late Line box;
    var calls = 0;
    final side = await DoorDesk.join(
      dial: () async {
        if (calls++ > 0) throw const LineLost();
        final (a, b) = MemoryLine.pair(delay: Duration.zero);
        box = a;
        a.incoming.listen((m) {
          if (m['hello'] != null) a.send({'night': n.toJson(), 'tears': <Object?>[], 'clashes': <Object?>[]});
          // The news of the tear comes, the answer itself does not.
          if (m['claim'] != null) a.send({'kept': m['claim']});
        });
        return b;
      },
      door: 'Side',
      phone: 'p',
      times: quick,
      shelf: (_) async => MemoryShelf(),
    );
    expect(await side.scan('C1'), isA<LetIn>());
    expect(await side.scan('C1'), isA<AlreadyIn>());
    side.dispose();
    await box.close();
  });

  test('the same, and the door is still alone when it can save again: one tear, no clash', () async {
    final side = await hall.door('Side');
    hall.deaf = true;
    hall.doorShelves['Side']!.full = true;
    await side.scan('C1');
    hall.doorShelves['Side']!.full = false;
    expect(await side.scan('C1'), isA<LetIn>());
    hall.deaf = false;
    await until(() => side.standing == Standing.joined && side.unshared == 0, 'back');
    expect((hall.box.box.count, hall.box.box.clashes.length), (1, 0));
  });

  test('the box comes back while an alone door writes: who was refused is no clash, also after a restart', () async {
    final slow = CountingShelf();
    hall.doorShelves['Side'] = slow;
    final side = await hall.door('Side');
    await hall.breakLines();
    await hall.box.scan('C1');
    hall.cut = false;
    slow.each = const Duration(milliseconds: 60);
    final answer = side.scan('C1');
    side.callNow();
    expect(await answer, isA<AlreadyIn>());
    expect(side.unshared, 0);
    await wait(200);
    expect((hall.box.box.clashes.length, side.box.clashes.length), (0, 0));
    final after = StubBox(night());
    expect(Desk.restore(after, await slow.read()), isEmpty);
    expect((after.count, after.clashes.length, after.tearOf('sat-1')?.door), (1, 0, 'Front'));
  });

  test('a tear that was being written when the box came back is told at once, not at the next return', () async {
    final slow = CountingShelf();
    hall.doorShelves['Side'] = slow;
    final side = await hall.door('Side');
    await hall.breakLines();
    hall.cut = false;
    slow.each = const Duration(milliseconds: 60);
    final answer = side.scan('C1');
    side.callNow();
    expect(await answer, isA<LetIn>());
    await until(() => hall.box.box.count == 1 && side.unshared == 0, 'the box has it');
  });

  test('somebody else was faster while the box did not answer: used, even when the disk is full', () async {
    final shelf = MemoryShelf(), n = night();
    late Line box;
    final side = await DoorDesk.join(
      dial: () async {
        final (a, b) = MemoryLine.pair(delay: Duration.zero);
        box = a;
        a.incoming.listen((m) {
          if (m['hello'] != null) a.send({'night': n.toJson(), 'tears': <Object?>[], 'clashes': <Object?>[]});
          if (m['claim'] == null) return;
          // It tells of the other door, and then nothing more.
          a.send({'kept': Tear(id: 'other', ticket: 'sat-1', door: 'Back', at: DateTime.utc(2027)).toJson()});
        });
        return b;
      },
      door: 'Side',
      phone: 'p',
      times: quick,
      shelf: (_) async => shelf,
    );
    shelf.full = true;
    expect(((await side.scan('C1')) as AlreadyIn).first.door, 'Back');
    side.dispose();
    await box.close();
  });

  test('a full disk lets nobody in', () async {
    final side = await hall.door('Side');
    hall.shelf.full = true;
    expect(await hall.box.scan('C1'), isA<CouldNotSave>());
    expect(await side.scan('C1'), isA<CouldNotSave>());
    expect(hall.box.box.count, 0);
    hall.shelf.full = false;
    await hall.breakLines();
    hall.doorShelves['Side']!.full = true;
    expect(await side.scan('C2'), isA<CouldNotSave>());
    expect((side.box.count, side.unshared), (0, 0));
    hall.doorShelves['Side']!.full = false;
    expect(await side.scan('C2'), isA<LetIn>());
  });

  test('both phones are switched off and on again: nothing is forgotten', () async {
    final side = await hall.door('Side');
    await side.scan('C1');
    await hall.breakLines();
    final mine = await side.scan('C3') as LetIn;
    side.dispose();
    hall.box.dispose();
    await hall.start();
    expect(hall.box.box.count, 1);
    final back = await DoorDesk.reopen(
      night: night(),
      dial: hall.dial,
      door: 'Side',
      phone: 'phone Side',
      shelf: hall.doorShelves['Side']!,
      times: quick,
    );
    expect((back.box.count, back.unshared, back.standing), (2, 1, Standing.alone));
    hall.cut = false;
    await until(() => hall.box.box.count == 2 && back.unshared == 0, 'the late tear arrives');
    expect(hall.box.box.tearOf('sat-3')!.id, mine.tear.id);
    back.dispose();
    final third = await DoorDesk.reopen(
      night: night(),
      dial: () => throw const LineLost(),
      door: 'Side',
      phone: 'p',
      shelf: hall.doorShelves['Side']!,
      times: quick,
    );
    expect((third.box.count, third.unshared), (2, 0));
  });

  test('a phone whose clock is 28 minutes ahead', () async {
    DateTime ahead() => DateTime.now().add(const Duration(minutes: 28));
    final side = await hall.door('Side', now: ahead);
    final live = await side.scan('C1') as LetIn;
    await hall.breakLines();
    await side.scan('C2');
    hall.cut = false;
    await until(() => hall.box.box.count == 2, 'late tear');
    for (final t in [live.tear, hall.box.box.tearOf('sat-2')!]) {
      expect(t.at.difference(DateTime.now().toUtc()).inMinutes.abs(), 0);
    }
  });

  test('eight doors, and no more. The same phone may call again', () async {
    final all = [for (var i = 1; i < 8; i++) await hall.door('Door $i')];
    await expectLater(hall.door('One too many'), throwsA(isA<BoxFull>()));
    await until(() => hall.box.doors.length == 8, 'the refused one is gone');
    all.first.dialThis(hall.dial);
    await until(() => all.first.standing == Standing.joined, 'called again');
    await until(() => hall.box.doors.length == 8, 'still eight');
  });

  test('the box phone starts another night: the door stops and says why', () async {
    final side = await hall.door('Side');
    await hall.breakLines();
    hall.box = await KeeperDesk.open(night: night(5, 'sun'), door: 'Front', shelf: MemoryShelf(), times: quick);
    hall.cut = false;
    await until(() => side.refused == Refused.otherNight, 'refused');
    expect(side.box.count, 0);
    expect(await side.scan('C1'), isA<LetIn>(), reason: 'its own night goes on');
  });

  test('a closed box answers nobody any more', () async {
    final side = await hall.door('Side'), old = hall.box;
    await hall.breakLines();
    old.dispose();
    final (a, b) = MemoryLine.pair(delay: Duration.zero);
    old.attach(a);
    b.send({'hello': 'Side', 'phone': 'phone Side', 'has': 'sat'});
    expect(
      await b.incoming.isEmpty.timeout(const Duration(milliseconds: 100), onTimeout: () => false),
      isTrue,
      reason: 'it hangs up at once, without a word',
    );
    expect(await old.scan('C1'), isA<CouldNotSave>());
    await old.learn([Tear(id: 'x', ticket: 'sat-1', door: 'S', at: DateTime.utc(2027))], []);
    expect(hall.shelf.lines, isEmpty, reason: 'the evening may be open again beside it, with the same file');
    side.dispose();
    expect(await side.scan('C1'), isA<CouldNotSave>());
    expect(hall.doorShelves['Side']!.lines, isEmpty);
  });

  test('a thousand tears from the server do not keep a guest waiting', () async {
    final shelf = CountingShelf()..each = const Duration(milliseconds: 5);
    final box = await KeeperDesk.open(night: night(1001), door: 'Front', shelf: shelf);
    final at = DateTime.utc(2027),
        tears = [for (var i = 0; i < 1000; i++) Tear(id: 't$i', ticket: 'sat-$i', door: 'S', at: at)];
    final learned = box.learn(tears, [
      Clash(
        kept: tears[3],
        extra: Tear(id: 'e', ticket: 'sat-3', door: 'F', at: at),
      ),
    ]);
    expect(await box.scan('C1000'), isA<LetIn>());
    await learned;
    expect((shelf.times, box.box.count, box.box.clashes.length), (2, 1001, 1));
    await box.learn(tears, []);
    expect(shelf.times, 2, reason: 'nothing new, nothing to write');
  });

  test('a guest at the box gets in between the late tears of another door', () async {
    final shelf = CountingShelf(), box = await KeeperDesk.open(night: night(101), door: 'Front', shelf: shelf);
    final (a, b) = MemoryLine.pair(delay: Duration.zero);
    final got = <Message>[];
    b.incoming.listen(got.add);
    box.attach(a);
    shelf.each = const Duration(milliseconds: 10);
    b
      ..send({'hello': 'Side', 'phone': 'p'})
      ..send({
        'late': [
          for (var i = 0; i < 100; i++)
            Tear(id: 't$i', ticket: 'sat-$i', door: 'Side', at: DateTime.utc(2027)).toJson(),
        ],
        'sent': DateTime.now().toUtc().toIso8601String(),
      });
    await until(() => shelf.times == 3, 'the late ones are being written');
    expect(await box.scan('C100'), isA<LetIn>());
    expect(box.box.count, lessThan(20));
    await until(() => got.any((m) => m['settled'] != null), 'all settled');
    expect(box.box.count, 101);
  });

  test('what a joined door could not write down is written later', () async {
    final side = await hall.door('Side'), shelf = hall.doorShelves['Side']!..full = true;
    expect(await side.scan('C1'), isA<LetIn>());
    await hall.box.scan('C2');
    await until(() => side.box.count == 2, 'it knows both');
    expect(shelf.lines, isEmpty);
    shelf.full = false;
    await until(() => shelf.lines.length == 2, 'written at the next word of the box');
    await hall.breakLines();
    side.dispose();
    final back = await DoorDesk.reopen(
      night: night(),
      dial: () => throw const LineLost(),
      door: 'Side',
      phone: 'p',
      shelf: shelf,
      times: quick,
    );
    expect(await back.scan('C1'), isA<AlreadyIn>());
  });

  test('another evening: the door asks the box, and no name of that evening ever leaves it', () async {
    final other = Night(
      id: 'fri',
      title: 'Salt and Rope',
      venue: 'V',
      startsAt: DateTime.utc(2027, 1, 15, 20),
      roll: 'green',
      tickets: const [Ticket(id: 'f1', code: 'FR77', guest: 'Secret Guest', seat: 'Z9')], //
    );
    hall.box = await KeeperDesk.open(night: night(), others: [other], door: 'Front', shelf: hall.shelf, times: quick);
    final said = <Message>[];
    final side = await DoorDesk.join(
      dial: () async => _Heard(await hall.dial(), said),
      door: 'Side',
      phone: 'p',
      times: quick,
      shelf: (_) async => MemoryShelf(),
    );
    expect((await side.scan('fr-77') as NotTonight).night.title, 'Salt and Rope');
    expect((await hall.box.scan('FR77') as NotTonight).night.roll, 'green');
    expect(await side.scan('FR78'), isA<NoSuchTicket>());
    expect('$said', allOf(contains('Salt and Rope'), isNot(contains('Secret Guest')), isNot(contains('Z9'))));
    expect('$said'.split('FR77').length, 2, reason: 'only the code that was asked for comes back');
    await hall.breakLines();
    expect(await side.scan('FR77'), isA<NoSuchTicket>(), reason: 'alone it does not know');
  });

  test('two doors can not have one name, but a door that comes back keeps its own', () async {
    final side = await hall.door('Side');
    for (final name in ['side ', 'FRONT', 'Side door']) {
      await expectLater(
        DoorDesk.join(dial: hall.dial, door: name, phone: 'new', times: quick, shelf: (_) async => MemoryShelf()),
        throwsA(isA<NameTaken>()),
        reason: name,
      );
    }
    side.dialThis(hall.dial);
    await until(() => side.standing == Standing.joined, 'the same phone may');
  });

  test('a phone that says nothing any more is let go, so that its place and its name are free', () async {
    final line = await hall.dial();
    line.send({'hello': 'Ghost', 'phone': 'g'});
    await until(() => hall.box.doors.contains('Ghost'), 'it came');
    for (var i = 0; i < 6; i++) {
      await wait(100);
      line.send({'ping': i});
    }
    expect(hall.box.doors, contains('Ghost'), reason: 'it is still talking');
    await until(() => !hall.box.doors.contains('Ghost'), 'it is gone');
  });

  test('strange messages change nothing', () async {
    final line = await hall.dial();
    for (final m in <Message>[
      {'claim': Tear(id: 'x', ticket: 'sat-1', door: 'S', at: DateTime.utc(2027)).toJson()}, // before saying hello
      {'hello': '', 'phone': 'p'},
    ]) {
      line.send(m);
    }
    await wait();
    expect(hall.box.box.count, 0);
    final rude = await hall.dial();
    rude.send({'hello': 'Rude', 'phone': 'r'});
    for (final m in <Message>[
      {},
      {'claim': 7},
      {'late': 'x', 'sent': 'y'},
      {
        'late': [1, null],
        'sent': '2027-01-16T19:30:00Z',
      },
      {'ping': 'x'},
      {'claim': Tear(id: 'x', ticket: 'nobody', door: 'S', at: DateTime.utc(2027)).toJson()},
      // It was torn without asking, so it is told as a late one, and never asked for.
      {'claim': Tear(id: 'y', ticket: 'sat-1', door: 'S', at: DateTime.utc(2027), alone: true).toJson()},
    ]) {
      rude.send(m);
    }
    await wait();
    expect(hall.box.box.count, 0);
    expect(await hall.box.scan('C1'), isA<LetIn>());
  });

  test(
    'real sockets, real encryption: four doors race for 300 tickets while lines are being cut',
    () async {
      const n = 300;
      final box = await KeeperDesk.open(
        night: night(n),
        door: 'Front',
        shelf: MemoryShelf(),
        times: const DeskTimes(redial: Duration(milliseconds: 20)),
      );
      final live = <Line>[];
      var down = false;
      final server = await BoxServer.open(
        key: randomBytes(32),
        on: InternetAddress.loopbackIPv4,
        onLine: (l) {
          live.add(l);
          box.attach(l);
        },
      );
      final invite = Invite(addresses: ['127.0.0.1'], port: server.port, key: server.key);
      final doors = <Desk>[box];
      for (final name in ['Side', 'Back', 'Stage']) {
        doors.add(
          await DoorDesk.join(
            dial: () async => down ? throw const LineLost() : await callBox(invite),
            door: name,
            phone: name,
            times: const DeskTimes(redial: Duration(milliseconds: 20)),
            shelf: (_) async => MemoryShelf(),
          ),
        );
      }
      final entries = <String, List<Tear>>{};
      var over = false;
      final r = Random(5);
      // First nobody hears anybody for a moment, so that some guests are let in twice for sure.
      down = true;
      for (final l in [...live]) {
        await l.close();
      }
      live.clear();
      final cutter = () async {
        await wait(150);
        down = false;
        while (!over) {
          await wait(120);
          if (live.isNotEmpty) await live.removeAt(r.nextInt(live.length)).close();
        }
      }();
      await Future.wait([
        for (final (i, d) in doors.indexed)
          () async {
            for (final t in List.generate(n, (i) => i)..shuffle(Random(i))) {
              if (await d.scan('C$t') case LetIn(:final tear)) (entries['sat-$t'] ??= []).add(tear);
              await wait(1); // the next guest steps up
            }
          }(),
      ]);
      over = true;
      await cutter;
      await until(
        () => doors.every((d) => d.unshared == 0 && (d is KeeperDesk || d.standing == Standing.joined)),
        'all settled',
      );
      await until(() => doors.every((d) => d.box.clashes.length == box.box.clashes.length), 'all know the clashes');
      // Every guest who got in is written down: once as the entry, and each other time as a clash. Nothing is made up.
      final written = {for (final t in box.box.tears) t.id, for (final c in box.box.clashes) c.extra.id};
      expect(written, {for (final l in entries.values) ...l.map((t) => t.id)});
      expect(box.box.count, n);
      for (final l in entries.values) {
        expect(l.where((t) => !t.alone).length, lessThanOrEqualTo(1), reason: 'connected doors never let two in');
      }
      final joined = {for (final l in entries.values) ...l.where((t) => !t.alone).map((t) => t.door)};
      expect(joined.length, 4, reason: 'every door was connected for a part of it');
      expect(box.box.clashes, isNotEmpty, reason: 'and some were cut off');
      // ignore: avoid_print
      print('$n tickets, ${box.box.clashes.length} clashes, all from doors that were cut off');
      for (final d in doors) {
        d.dispose();
      }
      await server.close();
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );
}
