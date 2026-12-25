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
Future<void> until(bool Function() ok, String what) async {
  for (var i = 0; i < 300; i++) {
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
    shelf: (_, _) async => doorShelves[name] ??= MemoryShelf(),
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
      {'claim': Tear(id: 'x', ticket: 'nobody', door: 'S', at: DateTime.utc(2027)).toJson()}, //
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
            dial: () => callBox(invite),
            door: name,
            phone: name,
            times: const DeskTimes(redial: Duration(milliseconds: 20)),
            shelf: (_, _) async => MemoryShelf(),
          ),
        );
      }
      final entries = <String, List<Tear>>{};
      var over = false;
      final r = Random(5);
      final cutter = () async {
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
