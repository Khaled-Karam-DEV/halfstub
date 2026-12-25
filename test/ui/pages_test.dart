import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/cloud.dart';
import 'package:halfstub/data/cupboard.dart';
import 'package:halfstub/data/demo_night.dart';
import 'package:halfstub/data/desk.dart';
import 'package:halfstub/data/open_door.dart';
import 'package:halfstub/data/shelf.dart';
import 'package:halfstub/domain/box.dart';
import 'package:halfstub/domain/night.dart';
import 'package:halfstub/link/invite.dart';
import 'package:halfstub/link/line.dart';
import 'package:halfstub/link/secret_line.dart';
import 'package:halfstub/main.dart';
import 'package:halfstub/ui/camera_window.dart';
import 'package:halfstub/ui/door_phone.dart';
import 'package:halfstub/ui/guests_view.dart';
import 'package:halfstub/ui/join_page.dart';
import 'package:halfstub/ui/new_evening_page.dart';
import 'package:halfstub/ui/real_door_page.dart';
import 'package:halfstub/ui/tickets_page.dart';
import 'package:halfstub/ui/words.dart';

import '../data/cloud_test.dart' show FakeCloud;
import 'kit.dart';

Future<void> settle(WidgetTester t, [int ms = 600]) async {
  for (var i = 0; i < ms; i += 50) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// A disk that takes its time, so the answer does too.
class SlowShelf extends MemoryShelf {
  Completer<void> gate = Completer();
  int asked = 0;
  @override
  Future<void> writeAll(List<Map<String, Object?>> lines) async {
    asked++;
    await gate.future;
    return super.writeAll(lines);
  }
}

class FullCupboard extends MemoryCupboard {
  bool full = true;
  @override
  Future<void> put(Kept k) => full ? throw const CantSave() : super.put(k);
}

class _Muted implements Line {
  _Muted(this._line, this._muted);
  final Line _line;
  final bool Function() _muted;
  @override
  Stream<Message> get incoming => _line.incoming.where((_) => !_muted());
  @override
  void send(Message m) => _line.send(m);
  @override
  Future<void> close() => _line.close();
}

void main() {
  testWidgets('make an evening, see its tickets, and open its door', (t) async {
    final c = FullCupboard();
    await show(t, Halfstub(cupboard: c));
    await settle(t);
    await shot(t, 'start');
    await t.tap(find.text('New evening'));
    await settle(t);
    await shot(t, 'new');
    await t.tap(find.text('Make the tickets'));
    await settle(t);
    expect(find.text('This is printed on every ticket'), findsOneWidget);
    expect(find.text('Paste or type at least one guest', skipOffstage: false), findsOneWidget);
    final f = find.byType(TextField, skipOffstage: false);
    await t.enterText(f.at(0), 'Harbour Choir');
    await t.enterText(f.at(1), 'Old Net Loft');
    await t.enterText(f.at(2), 'Noor Haddad, C14\nTobias Brandt, C14\n, C15');
    await settle(t);
    await t.ensureVisible(find.textContaining('Line 3 has no name', skipOffstage: false));
    await settle(t);
    await shot(t, 'new-problems');
    await t.tap(find.text('Make 1 ticket'));
    await settle(t);
    expect(find.text('Open the door'), findsNothing, reason: 'not with problems in the list');
    await t.enterText(f.at(2), 'Noor Haddad, C14\nTobias Brandt, C15\nWren Quill');
    await settle(t);
    await t.tap(find.text('Make 3 tickets'));
    await settle(t);
    expect(find.textContaining('can’t save'), findsOneWidget);
    c.full = false;
    await t.tap(find.text('Make 3 tickets'));
    await settle(t);
    expect(find.text('Open the door'), findsOneWidget);
    await shot(t, 'tickets');
    final kept = (await c.all()).single;
    expect((kept.night.title, kept.night.tickets.length), ('Harbour Choir', 3));

    await t.tap(find.text('Remove'));
    await settle(t);
    await shot(t, 'remove');
    await t.tap(find.text('Keep it'));
    await settle(t);
    expect(await c.all(), hasLength(1));
    await t.tap(find.byTooltip('Back'));
    await settle(t);
    expect(find.text('Harbour Choir'), findsOneWidget);
    await shot(t, 'start-with');
    expect(t.takeException(), isNull);
  });

  testWidgets('a slow box and one ticket in front of the camera: one question, and never "used"', (t) async {
    final slow = SlowShelf(), desk = await KeeperDesk.open(night: demoNight, door: 'Front', shelf: slow);
    late ValueChanged<String> read;
    await show(
      t,
      MaterialApp(
        home: DoorPhone(
          desk: desk,
          doors: (_) => const SizedBox(),
          window: (_, r) {
            read = r;
            return const SizedBox();
          },
        ),
      ),
    );
    final code = demoNight.tickets[3].code;
    for (var i = 0; i < 30; i++) {
      read(code);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 45)));
      await t.pump(const Duration(milliseconds: 45));
    }
    expect(slow.asked, 1);
    expect(find.text('Asking the box'), findsOneWidget);
    slow.gate.complete();
    await t.pump();
    for (var i = 0; i < 5; i++) {
      read(code);
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(slow.asked, 1);
    expect(find.bySemanticsLabel(RegExp('^In. ')), findsOneWidget);
    await settle(t, 1000);
    read(demoNight.tickets[4].code);
    await t.pump(const Duration(milliseconds: 100));
    expect(slow.asked, 2, reason: 'the next guest does not have to wait for the ticket to fall');
    await settle(t, 5000);
  });

  testWidgets('two tickets in the picture at once: both guests get in, and neither is "used"', (t) async {
    final desk = await KeeperDesk.open(night: demoNight, door: 'Front', shelf: MemoryShelf());
    late ValueChanged<String> read;
    await show(
      t,
      MaterialApp(
        home: DoorPhone(
          desk: desk,
          doors: (_) => const SizedBox(),
          window: (_, r) {
            read = r;
            return const SizedBox();
          },
        ),
      ),
    );
    for (var i = 0; i < 24; i++) {
      read(demoNight.tickets[3 + i % 2].code);
      await t.pump(const Duration(milliseconds: 100));
      expect(find.bySemanticsLabel(RegExp('^Used')), findsNothing, reason: 'frame $i');
    }
    expect(desk.box.count, 2);
    await settle(t, 5000);
  });

  testWidgets('a used ticket held beside a good one: the refusal stays until somebody has seen it', (t) async {
    final desk = await KeeperDesk.open(night: demoNight, door: 'Front', shelf: MemoryShelf());
    await desk.scan(demoNight.tickets[1].code);
    late ValueChanged<String> read;
    await show(
      t,
      MaterialApp(
        home: DoorPhone(
          desk: desk,
          doors: (_) => const SizedBox(),
          window: (_, r) {
            read = r;
            return const SizedBox();
          },
        ),
      ),
    );
    Future<void> frames(int n) async {
      for (var i = 0; i < n; i++) {
        read(demoNight.tickets[1].code);
        read(demoNight.tickets[2].code);
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await frames(30);
    expect(find.bySemanticsLabel(RegExp('^Used')), findsOneWidget);
    expect(desk.box.count, 1);
    await t.tap(find.text('Next guest'));
    await t.pump();
    await frames(5);
    expect(find.bySemanticsLabel(RegExp('^In. ')), findsOneWidget, reason: 'now the good one has its turn');
    await settle(t, 5000);
  });

  testWidgets('a good ticket read first: its IN can be seen before the used one beside it is refused', (t) async {
    final desk = await KeeperDesk.open(night: demoNight, door: 'Front', shelf: MemoryShelf());
    await desk.scan(demoNight.tickets[1].code);
    late ValueChanged<String> read;
    await show(
      t,
      MaterialApp(
        home: DoorPhone(
          desk: desk,
          doors: (_) => const SizedBox(),
          window: (_, r) {
            read = r;
            return const SizedBox();
          },
        ),
      ),
    );
    var seen = 0;
    for (var i = 0; i < 30; i++) {
      read(demoNight.tickets[2].code);
      read(demoNight.tickets[1].code);
      await t.pump(const Duration(milliseconds: 100));
      if (find.bySemanticsLabel(RegExp('^In. ')).evaluate().isNotEmpty) seen += 100;
    }
    expect(seen, inInclusiveRange(900, 1300));
    expect(find.bySemanticsLabel(RegExp('^Used')), findsOneWidget);
  });

  testWidgets('a far phone that is removed without internet does not look dead', (t) async {
    final c = MemoryCupboard(), cloud = FakeCloud()..silent = true, far = newKept(demoNight, 'Back', visitor: true);
    await c.put(far);
    final tear = Tear(id: 'x', ticket: demoNight.tickets.first.id, door: 'Back', at: DateTime.utc(2027));
    await c.shelf(demoNight.id).write({'tear': tear.toJson(), 'shared': true});
    await show(
      t,
      MaterialApp(
        home: TicketsPage(kept: far, cupboard: c, cloud: cloud),
      ),
    );
    await t.tap(find.text('Remove'));
    await t.pump();
    expect(find.text('Asking the server what it has'), findsOneWidget);
    await settle(t, 3500);
    expect(find.textContaining('may not know 1 ticket'), findsOneWidget);
    cloud.silent = false;
    await t.tap(find.text('Keep it'));
    await settle(t);
  });

  testWidgets('a name that is taken: the camera waits, and one touch joins with the next name', (t) async {
    final box = await KeeperDesk.open(night: demoNight, door: 'Side', shelf: MemoryShelf());
    final called = <String>[];
    late ValueChanged<String> read;
    await show(
      t,
      MaterialApp(
        home: JoinPage(
          cupboard: MemoryCupboard(),
          join: (invite, name, cupboard) async {
            called.add(name);
            if (name == 'Side') throw const NameTaken();
            throw const BoxFull();
          },
          window: (r) {
            read = r;
            return const SizedBox();
          },
        ),
      ),
    );
    final code = '${Invite(addresses: ['10.0.0.1'], port: 5000, key: randomBytes(32))}';
    read(code);
    await settle(t, 200);
    expect(find.textContaining('already'), findsOneWidget);
    expect(find.text('Side 2'), findsOneWidget);
    await shot(t, 'join-name');
    await t.enterText(find.byType(TextField).first, 'Sid');
    read(code);
    await settle(t, 200);
    expect(called, ['Side'], reason: 'not with half a name');
    await t.enterText(find.byType(TextField).first, 'Stage');
    await t.tap(find.text('Join with this name'));
    await settle(t, 200);
    expect(called, ['Side', 'Stage']);
    box.dispose();
    expect([nextName('Side'), nextName('Side 2'), nextName('a' * 20)], ['Side 2', 'Side 3', '${'a' * 18} 2']);
  });

  test('for ears: no seat is not read as an empty one, and an unsure no says where to try again', () {
    final n = demoNight, t = n.tickets.first, tear = Tear(id: 'x', ticket: t.id, door: 'Side', at: n.startsAt);
    final free = Ticket(id: t.id, code: t.code, guest: 'Ann', seat: '');
    expect(spoken(LetIn(free, tear)), 'In. Ann');
    expect(spoken(LetIn(t, tear)), 'In. ${t.guest}, seat ${t.seat}');
    expect(spoken(const CouldNotSave(unsure: true)), contains('on this phone again'));
  });

  testWidgets('what the screen says about who knows it is true', (t) async {
    final shelf = MemoryShelf(), sideShelf = MemoryShelf();
    final box = await KeeperDesk.open(night: demoNight, door: 'Far', shelf: shelf);
    final lines = <Line>[];
    var cut = false;
    Future<Line> dial() async {
      if (cut) throw const LineLost();
      final (a, b) = MemoryLine.pair(delay: Duration.zero);
      box.attach(a);
      lines.add(b);
      return b;
    }

    late DoorDesk side;
    unawaited(DoorDesk.join(dial: dial, door: 'Side', phone: 'p', shelf: (_) async => sideShelf).then((d) => side = d));
    await settle(t, 200);
    Future<void> check(Desk desk, int i) async {
      await show(
        t,
        MaterialApp(
          home: DoorPhone(
            key: UniqueKey(),
            desk: desk,
            doors: (_) => const SizedBox(),
            window: (_, _) => const SizedBox(),
          ),
        ),
      );
      await t.enterText(find.byType(TextField), demoNight.tickets[i].code);
      await t.tap(find.text('Check'));
      await settle(t);
    }

    await check(box, 1);
    expect(find.text('The connected doors know it'), findsOneWidget);
    cut = true;
    for (final l in lines) {
      unawaited(l.close());
    }
    await settle(t, 200);
    await check(side, 2);
    expect(find.textContaining('Only this phone knows it yet'), findsOneWidget);
    await check(box, 3);
    expect(find.text('Saved on this phone'), findsOneWidget);
    sideShelf.full = true;
    await check(side, 4);
    expect(find.textContaining('or use another phone'), findsOneWidget);
    await settle(t, 5000);
    side.dispose();
    box.dispose();
    await settle(t, 100);
  });

  testWidgets('a guest found by name, whose answer got lost, can still be let in here', (t) async {
    final sideShelf = MemoryShelf(), guest = demoNight.tickets[1];
    final box = await KeeperDesk.open(night: demoNight, door: 'Far', shelf: MemoryShelf());
    var deaf = false;
    late DoorDesk side;
    unawaited(
      DoorDesk.join(
        dial: () async {
          if (deaf) throw const LineLost();
          final (a, b) = MemoryLine.pair(delay: Duration.zero);
          box.attach(a);
          return _Muted(b, () => deaf);
        },
        door: 'Side',
        phone: 'p',
        shelf: (_) async => sideShelf,
      ).then((d) => side = d),
    );
    await settle(t, 200);
    await show(
      t,
      MaterialApp(
        home: DoorPhone(desk: side, doors: (_) => const SizedBox(), window: (_, _) => const SizedBox()),
      ),
    );
    Future<void> open() async {
      await t.tap(find.text('Guests'));
      await settle(t);
      await t.enterText(find.byType(TextField), guest.guest);
      await settle(t);
      await t.tap(find.byType(GuestRow).first);
      await settle(t);
    }

    await open();
    deaf = sideShelf.full = true;
    await t.tap(find.text('Tear this ticket'));
    await settle(t, 4000);
    expect(find.textContaining('scan it on this phone again'), findsOneWidget);
    deaf = sideShelf.full = false;
    await settle(t, 9000);
    expect((side.standing, side.box.tearOf(guest.id) != null), (Standing.joined, true));
    await t.tap(find.text('Next guest'));
    await settle(t);
    await open();
    await t.tap(find.text('Tear this ticket'));
    await settle(t);
    expect(find.text('The box has it'), findsOneWidget);
    await settle(t, 5000);
    side.dispose();
    box.dispose();
    await settle(t, 100);
  });

  testWidgets('a door behind a box only says what it knows', (t) async {
    final box = await KeeperDesk.open(night: demoNight, door: 'Far', shelf: MemoryShelf());
    late DoorDesk side;
    unawaited(
      DoorDesk.join(
        dial: () async {
          final (a, b) = MemoryLine.pair(delay: Duration.zero);
          box.attach(a);
          return b;
        },
        door: 'Side',
        phone: 'p',
        shelf: (_) async => MemoryShelf(),
      ).then((d) => side = d),
    );
    await settle(t, 200);
    await show(
      t,
      MaterialApp(
        home: DoorPhone(desk: side, doors: (_) => const SizedBox(), window: (_, _) => const SizedBox()),
      ),
    );
    await t.enterText(find.byType(TextField), demoNight.tickets[1].code);
    await t.tap(find.text('Check'));
    await settle(t);
    expect(find.text('The box has it'), findsOneWidget);
    await settle(t, 5000);
    side.dispose();
    box.dispose();
    await settle(t, 100);
  });

  testWidgets('a far door says when it is alone, why, and what to do', (t) async {
    final desk = await KeeperDesk.open(night: demoNight, door: 'Back', shelf: MemoryShelf()), cloud = FakeCloud();
    cloud.night = demoNight;
    final sync = CloudSync(desk, cloud, maker: false, every: const Duration(hours: 1));
    addTearDown(sync.dispose);
    await show(
      t,
      MaterialApp(
        home: DoorPhone(desk: desk, server: sync, doors: (_) => const SizedBox(), window: (_, _) => const SizedBox()),
      ),
    );
    expect(sync.state, CloudState.asking);
    cloud.silent = true;
    sync.start();
    await settle(t, 2200);
    expect(find.textContaining('No internet, so this door is alone'), findsOneWidget, reason: 'no answer for 2 s');
    cloud.silent = false;
    await settle(t, 1000);
    Future<void> round() async {
      unawaited(sync.run());
      await settle(t, 200);
    }

    await round();
    expect(find.textContaining('alone'), findsNothing);
    cloud.broken = true;
    await round();
    expect(find.textContaining('No internet, so this door is alone'), findsOneWidget);
    await shot(t, 'far-alone');
    await t.enterText(find.byType(TextField), demoNight.tickets[1].code);
    await t.tap(find.text('Check'));
    await settle(t);
    expect(find.text('The server has it'), findsNothing);
    expect(find.textContaining('Only this phone knows it yet'), findsOneWidget);
    cloud.broken = false;
    await round();
    expect(find.text('The server has it'), findsOneWidget);
    await settle(t, 5000);
    cloud.no = 'not_yours';
    await round();
    expect(find.textContaining('Ask for the new code'), findsOneWidget);
    await shot(t, 'far-closed');
  });

  testWidgets('a code typed while the box is asked stays in the field', (t) async {
    final slow = SlowShelf(), desk = await KeeperDesk.open(night: demoNight, door: 'Front', shelf: slow);
    await show(
      t,
      MaterialApp(
        home: DoorPhone(desk: desk, doors: (_) => const SizedBox(), window: (_, _) => const SizedBox()),
      ),
    );
    await t.enterText(find.byType(TextField), demoNight.tickets[1].code);
    await t.tap(find.text('Check'));
    await t.pump();
    await t.enterText(find.byType(TextField), 'NEXT12');
    await t.tap(find.text('Check'));
    await t.pump();
    expect(find.text('NEXT12'), findsOneWidget);
    slow.gate.complete();
    await settle(t, 5000);
    expect(slow.asked, 1);
    expect(find.text('NEXT12'), findsOneWidget);
  });

  testWidgets('going back does not throw away a list, or close a box that others need', (t) async {
    final c = MemoryCupboard();
    await show(t, Halfstub(cupboard: c));
    await settle(t);
    await t.tap(find.text('New evening'));
    await settle(t);
    await t.enterText(find.byType(TextField, skipOffstage: false).at(2), 'Noor Haddad');
    await t.pump();
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.text('Leave without tickets?'), findsOneWidget);
    await shot(t, 'leave-list');
    await t.tap(find.text('Go on'));
    await settle(t);
    expect(find.text('Noor Haddad', skipOffstage: false), findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await settle(t);
    await t.tap(find.text('Leave'));
    await settle(t);
    expect(find.text('Join as another door'), findsOneWidget);

    await c.put(newKept(demoNight, 'Front'));
    final door = await OpenDoor.open((await c.all()).single, c, link: false);
    final (a, b) = MemoryLine.pair(delay: Duration.zero);
    final heard = b.incoming.listen((_) {});
    (door.desk as KeeperDesk).attach(a);
    b.send({'hello': 'Side', 'phone': 'p'});
    unawaited(
      t.state<NavigatorState>(find.byType(Navigator)).push(MaterialPageRoute(builder: (_) => RealDoorPage(door: door))),
    );
    await settle(t);
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.text('Close the box?'), findsOneWidget);
    await shot(t, 'close-box');
    await t.tap(find.text('Stay open'));
    await settle(t);
    expect(find.byType(RealDoorPage), findsOneWidget);
    await b.close();
    await settle(t);
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.byType(RealDoorPage), findsNothing, reason: 'nobody needs it');
    unawaited(heard.cancel());
  });

  testWidgets('removing says what would be lost, and a refusal removes nothing', (t) async {
    final c = MemoryCupboard(), cloud = FakeCloud()..no = 'sign_in';
    final invite = Invite(addresses: ['10.0.0.1'], port: 5000, key: randomBytes(32));
    final side = Kept(night: demoNight, door: 'Side', invite: invite);
    await c.put(side);
    final tear = Tear(id: 'x', ticket: demoNight.tickets.first.id, door: 'Side', at: DateTime.utc(2027), alone: true);
    await c.shelf(demoNight.id).write({'tear': tear.toJson(), 'shared': false});
    await show(
      t,
      MaterialApp(
        home: TicketsPage(kept: side, cupboard: c, cloud: cloud),
      ),
    );
    await t.tap(find.text('Remove'));
    await settle(t);
    expect(find.textContaining('1 ticket torn here is not shared'), findsOneWidget);
    await shot(t, 'remove-alone');
    await t.tap(find.text('Keep it'));
    await settle(t);

    final own = newKept(demoNight, 'Front');
    await c.put(own);
    await t.pumpWidget(
      MaterialApp(
        home: TicketsPage(key: UniqueKey(), kept: own, cupboard: c, cloud: cloud),
      ),
    );
    await t.tap(find.text('Remove'));
    await settle(t);
    await t.tap(find.text('Remove').last);
    await settle(t);
    expect(find.textContaining('did not accept'), findsOneWidget);
    expect(await c.all(), hasLength(1));
  });

  testWidgets('a title that is still too long is said, not refused in silence', (t) async {
    await show(t, MaterialApp(home: NewEveningPage(cupboard: MemoryCupboard())));
    final f = find.byType(TextField, skipOffstage: false);
    await t.showKeyboard(f.at(0));
    t.testTextInput.updateEditingValue(TextEditingValue(text: 'a' * 63, composing: const TextRange(start: 0, end: 63)));
    await t.pump();
    await t.enterText(f.at(1), 'Loft');
    await t.enterText(f.at(2), 'Ann');
    await t.pump();
    await t.tap(find.text('Make 1 ticket'));
    await t.pump();
    expect(find.text('Longer than 60 letters', skipOffstage: false), findsOneWidget);
  });

  testWidgets('a pasted title is cut where the database would cut it, never inside a letter', (t) async {
    await show(t, MaterialApp(home: NewEveningPage(cupboard: MemoryCupboard())));
    await t.enterText(find.byType(TextField, skipOffstage: false).at(0), '${'a' * 59}\u{1F469}\u{200D}\u{1F680}');
    await t.pump();
    expect(find.text('a' * 59), findsOneWidget);
  });

  testWidgets('joining says what went wrong', (t) async {
    late ValueChanged<String> read;
    await show(
      t,
      MaterialApp(
        home: JoinPage(
          cupboard: MemoryCupboard(),
          window: (r) {
            read = r;
            return const SizedBox();
          },
        ),
      ),
    );
    read('K7QM2X');
    await t.pump();
    expect(find.textContaining('not the code of a door'), findsOneWidget);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async => null);
    await t.tap(find.text('Paste a copied code'));
    await settle(t);
    expect(find.text('Nothing was copied yet.'), findsOneWidget);
    await shot(t, 'join');
  });

  testWidgets('no camera: the reason, and typing still works', (t) async {
    var again = 0;
    await show(
      t,
      MaterialApp(
        home: Scaffold(body: CameraOff('This app may not use the camera.', onAgain: () => again++)),
      ),
    );
    await t.tap(find.text('Try the camera again'));
    expect(again, 1);
  });
}
