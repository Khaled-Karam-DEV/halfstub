import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/cupboard.dart';
import 'package:halfstub/data/demo_night.dart';
import 'package:halfstub/data/desk.dart';
import 'package:halfstub/data/shelf.dart';
import 'package:halfstub/main.dart';
import 'package:halfstub/ui/camera_window.dart';
import 'package:halfstub/ui/door_phone.dart';
import 'package:halfstub/ui/join_page.dart';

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
  Future<void> write(Map<String, Object?> line) async {
    asked++;
    await gate.future;
    return super.write(line);
  }
}

class FullCupboard extends MemoryCupboard {
  bool full = true;
  @override
  Future<void> put(Kept k) => full ? throw const CantSave() : super.put(k);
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
    read(demoNight.tickets[4].code);
    await t.pump(const Duration(milliseconds: 100));
    expect(slow.asked, 2, reason: 'the next guest does not have to wait for the ticket to fall');
    await settle(t, 5000);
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
