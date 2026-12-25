import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/cupboard.dart';
import 'package:halfstub/data/demo_night.dart';
import 'package:halfstub/data/desk.dart';
import 'package:halfstub/data/open_door.dart';
import 'package:halfstub/data/shelf.dart';
import 'package:halfstub/domain/night.dart';
import 'package:halfstub/main.dart';
import 'package:halfstub/ui/demo_page.dart';
import 'package:halfstub/ui/door_phone.dart';
import 'package:halfstub/ui/join_page.dart';
import 'package:halfstub/ui/look.dart';
import 'package:halfstub/ui/new_evening_page.dart';
import 'package:halfstub/ui/parts.dart';
import 'package:halfstub/ui/start_page.dart';
import 'package:halfstub/ui/ticket_card.dart';
import 'package:halfstub/ui/tickets_page.dart';

import 'demo_test.dart' show leave;
import 'kit.dart';
import 'pages_test.dart' show SlowShelf, settle;

const widths = [320.0, 375.0, 600.0, 768.0, 820.0, 1024.0, 1280.0, 1440.0];

/// The names people really have.
final names = [
  'نور الحداد عبد الرحمن',
  '王小明',
  'Þórbjörg Guðmundsdóttir',
  'X',
  '👩‍🚀 Ada',
  'Wolfeschlegelsteinhausenbergerdorffwelchevoralternwaren Hubert Blaine the Third  ', //
];
final hard = Night(
  id: 'hard',
  title: 'ليلة الموسيقى',
  venue: 'A venue with quite a long name, upstairs on the left side of it',
  startsAt: DateTime.utc(2027, 1, 16, 19, 30),
  roll: 'violet',
  tickets: [
    for (final (i, n) in names.indexed)
      Ticket(id: 'h$i', code: 'HARD${i + 2}', guest: n.trim(), seat: i == 3 ? '' : 'BALCONY 12$i'),
  ],
);

/// A cupboard that counts, and takes a moment as a real disk does.
class SlowCupboard extends MemoryCupboard {
  int puts = 0;
  @override
  Future<void> put(Kept k) async {
    puts++;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return super.put(k);
  }
}

Widget app(Widget page) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: ThemeData(fontFamily: 'Anybody', scaffoldBackgroundColor: Paints.ground),
  home: page,
);

void main() {
  for (final w in widths) {
    testWidgets('$w wide: no page is cut off or scrolls sideways', (t) async {
      final c = MemoryCupboard();
      await c.put(newKept(demoNight, 'Front'));
      await c.put(newKept(hard, 'Front'));
      final desk = await KeeperDesk.open(night: hard, door: 'Front', shelf: MemoryShelf());
      final pages = {
        'start': StartPage(cupboard: c),
        'new': NewEveningPage(cupboard: c),
        'tickets': TicketsPage(kept: newKept(hard, 'Front'), cupboard: c),
        'join': JoinPage(cupboard: c, window: (_) => const SizedBox()),
        'door': DoorPhone(desk: desk, doors: (_) => const SizedBox(), window: (_, _) => const SizedBox()),
        'demo': const DemoPage(),
      };
      for (final MapEntry(:key, :value) in pages.entries) {
        await show(
          t,
          app(KeyedSubtree(key: ValueKey(key), child: value)),
          size: Size(w, w < 700 ? 800 : 900),
        );
        await settle(t, 400);
        await shot(t, 'w${w.toInt()}-$key');
        expect(t.takeException(), isNull, reason: key);
        for (final s in t.widgetList<Scrollable>(find.byType(Scrollable))) {
          // The one line of a text field may move sideways. A page may not.
          if (s.restorationId == 'editable') continue;
          expect(axisDirectionToAxis(s.axisDirection), Axis.vertical, reason: key);
        }
        for (final p in t.renderObjectList<RenderParagraph>(find.byType(RichText))) {
          final words = p.text.toPlainText();
          for (final m in RegExp(r'[A-Za-z]{2,12}').allMatches(words)) {
            final lines = {
              for (final b in p.getBoxesForSelection(TextSelection(baseOffset: m.start, extentOffset: m.end)))
                b.top.round(),
            };
            expect(lines.length, lessThan(2), reason: '$key: "${m[0]}" is broken in two');
          }
          if (words.startsWith('BALCONY')) expect(p.didExceedMaxLines, isFalse, reason: '$key: $words is cut');
        }
        for (final e in find.byType(Text).evaluate()) {
          final box = e.renderObject! as RenderBox;
          if (!box.attached || !box.hasSize) continue;
          final left = box.localToGlobal(Offset.zero).dx, right = box.localToGlobal(Offset(box.size.width, 0)).dx;
          expect(
            left >= -1 && right <= w + 1,
            isTrue,
            reason: '$key: "${(e.widget as Text).data}" from $left to $right',
          );
        }
      }
      await leave(t);
    });
  }

  testWidgets('a long seat is never cut: on the card, among the guests and in the list of tonight', (t) async {
    for (final seat in ['A1', 'BALCONY 120', 'WWWWWWWWWWWW']) {
      for (final room in [120.0, 160.0, 300.0]) {
        final (style, wide) = seatType(seat, 56, room);
        final p = TextPainter(
          text: TextSpan(text: seat, style: style),
          textDirection: TextDirection.ltr,
        )..layout();
        expect(p.width, lessThanOrEqualTo(room + 1), reason: '$seat in $room');
        expect(p.width, closeTo(wide, 2));
        p.dispose();
      }
    }
    final desk = await KeeperDesk.open(night: hard, door: 'Front', shelf: MemoryShelf());
    await desk.scan('HARD2');
    desk.box.put(Tear(id: 'other', ticket: 'h0', door: 'Side', at: DateTime.now().toUtc()));
    await show(t, app(DoorPhone(desk: desk, doors: (_) => const SizedBox(), window: (_, _) => const SizedBox())));
    for (final (tab, seat) in [('Guests', 'BALCONY 121'), ('Tonight', 'BALCONY 120')]) {
      await t.tap(find.textContaining(tab));
      await settle(t, 200);
      await shot(t, 'seat-$tab');
      final text = find.text(seat).hitTestable();
      expect(text, findsWidgets, reason: tab);
      expect(
        t
            .renderObject<RenderParagraph>(find.descendant(of: text.first, matching: find.byType(RichText)))
            .didExceedMaxLines,
        isFalse,
      );
      expect(
        t.renderObject<RenderParagraph>(find.descendant(of: text.first, matching: find.byType(RichText))).size.width,
        greaterThan(90),
        reason: 'the whole seat, made smaller afterwards',
      );
    }
  });

  testWidgets('every name can be found, opened and let in', (t) async {
    final desk = await KeeperDesk.open(night: hard, door: 'Front', shelf: MemoryShelf());
    await show(t, app(DoorPhone(desk: desk, doors: (_) => const SizedBox(), window: (_, _) => const SizedBox())));
    for (final (i, ticket) in hard.tickets.indexed) {
      await t.enterText(find.byType(TextField), ticket.code.toLowerCase());
      await t.tap(find.text('Check'));
      await settle(t);
      await shot(t, 'name-$i');
      expect(find.bySemanticsLabel(RegExp('^In. ${RegExp.escape(ticket.guest)}')), findsOneWidget);
      await t.tap(find.text('Next guest'));
      await settle(t, 100);
    }
    expect(desk.box.count, names.length);
    expect(t.takeException(), isNull);
  });

  testWidgets('a very long seat is whole on the ticket to hand out as well', (t) async {
    final n = demoNight, was = n.tickets.first;
    await show(
      t,
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 220,
            child: HeldTicket((
              night: n,
              ticket: Ticket(id: was.id, code: was.code, guest: was.guest, seat: 'WWWWWWWWWWWW'),
            )),
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expect(t.getRect(find.byType(Seat)).right, lessThanOrEqualTo(t.getRect(find.byType(HeldTicket)).right));
  });

  testWidgets('another address while the app is open changes nothing', (t) async {
    await show(t, Halfstub(cupboard: MemoryCupboard()));
    await t.tap(find.text('New evening'));
    await settle(t);
    await t.binding.handlePushRoute('/nothing/here?x=1');
    await settle(t);
    expect(t.takeException(), isNull);
    expect(find.byType(NewEveningPage), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.byType(NewEveningPage), findsNothing, reason: 'and Back still works');
  });

  testWidgets('ten taps in a moment make one evening, open one door and tear one ticket', (t) async {
    final c = SlowCupboard();
    await show(t, Halfstub(cupboard: c));
    await settle(t);
    Future<void> hammer(Finder f) async {
      final at = t.getCenter(f);
      for (var i = 0; i < 10; i++) {
        await t.tapAt(at);
        await t.pump(const Duration(milliseconds: 15));
      }
    }

    await hammer(find.text('New evening'));
    await settle(t);
    expect(find.byType(NewEveningPage, skipOffstage: false), findsOneWidget);
    final f = find.byType(TextField, skipOffstage: false);
    await t.enterText(f.at(0), 'Choir');
    await t.enterText(f.at(1), 'Loft');
    await t.enterText(f.at(2), 'Ann, A1');
    await settle(t, 100);
    await hammer(find.text('Make 1 ticket'));
    await settle(t);
    expect((c.puts, (await c.all()).length), (1, 1));
    expect(find.byType(TicketsPage, skipOffstage: false), findsOneWidget);

    final slow = SlowShelf(), desk = await KeeperDesk.open(night: demoNight, door: 'Front', shelf: slow);
    await show(t, app(DoorPhone(desk: desk, doors: (_) => const SizedBox(), window: (_, _) => const SizedBox())));
    await t.tap(find.text('Guests'));
    await settle(t, 200);
    final seen = demoNight.tickets
        .map((g) => find.text(g.guest).hitTestable())
        .firstWhere((f) => f.evaluate().isNotEmpty);
    await t.tap(seen.first);
    await settle(t, 200);
    var buzzes = 0;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') buzzes++;
      return null;
    });
    await hammer(find.text('Tear this ticket'));
    slow.gate.complete();
    await settle(t, 1500);
    expect((slow.asked, desk.box.count, desk.box.clashes.length), (1, 1, 0));
    expect(buzzes, 1, reason: 'one answer, not ten');
    expect(find.bySemanticsLabel(RegExp('^In. ')), findsOneWidget);
    await settle(t, 5000);
  });

  testWidgets('back in the middle of tearing, saving and joining leaves nothing broken', (t) async {
    final c = SlowCupboard();
    await show(t, Halfstub(cupboard: c));
    await settle(t);
    await t.tap(find.text('New evening'));
    await settle(t);
    final f = find.byType(TextField, skipOffstage: false);
    await t.enterText(f.at(0), 'Choir');
    await t.enterText(f.at(1), 'Loft');
    await t.enterText(f.at(2), 'Ann, A1');
    await settle(t, 100);
    await t.tap(find.text('Make 1 ticket'));
    await t.pump(const Duration(milliseconds: 50));
    await t.binding.handlePopRoute();
    await settle(t, 1500);
    expect(t.takeException(), isNull);
    expect(await c.all(), hasLength(1));
    expect(find.text('Choir'), findsWidgets, reason: 'it was made, so it is there');

    final slow = SlowShelf(), desk = await KeeperDesk.open(night: demoNight, door: 'Front', shelf: slow);
    final nav = GlobalKey<NavigatorState>();
    await show(t, MaterialApp(navigatorKey: nav, home: const Text('home')));
    unawaited(
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => DoorPhone(desk: desk, doors: (_) => const SizedBox(), window: (_, _) => const SizedBox()),
        ),
      ),
    );
    await settle(t);
    await t.enterText(find.byType(TextField), demoNight.tickets.first.code);
    await t.tap(find.text('Check'));
    await t.pump(const Duration(milliseconds: 20));
    await t.binding.handlePopRoute();
    await settle(t);
    slow.gate.complete();
    await settle(t, 5000);
    expect(t.takeException(), isNull);
    expect(find.text('home'), findsOneWidget);
    expect(desk.box.count, 1, reason: 'what was asked is still written down');

    final late = Completer<OpenDoor>();
    late ValueChanged<String> read;
    unawaited(
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => JoinPage(
            cupboard: MemoryCupboard(),
            join: (_, _, _) => late.future,
            window: (r) {
              read = r;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    await settle(t);
    read('HALFSTUB1:10.0.0.1:5000:${'A' * 43}=');
    await t.pump(const Duration(milliseconds: 20));
    await t.binding.handlePopRoute();
    await settle(t);
    final box = MemoryCupboard();
    await box.put(newKept(demoNight, 'Front'));
    final door = await OpenDoor.open((await box.all()).single, box, link: false);
    late.complete(door);
    await settle(t);
    expect(t.takeException(), isNull);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('with only a keyboard: check a code, go on, open a tab, and ask a question', (t) async {
    final desk = await KeeperDesk.open(night: demoNight, door: 'Front', shelf: MemoryShelf());
    await show(t, app(DoorPhone(desk: desk, doors: (_) => const SizedBox(), window: (_, _) => const SizedBox())));
    Future<void> key(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      await t.pump(const Duration(milliseconds: 50));
    }

    String? on() {
      final c = FocusManager.instance.primaryFocus?.context;
      if (c == null) return null;
      String? found;
      void look(Element e) {
        if (found != null) return;
        if (e.widget case Text(:final data?)) found = data;
        e.visitChildren(look);
      }

      (c as Element).visitChildren(look);
      return found;
    }

    Future<void> tabTo(String words) async {
      final seen = <String?>[];
      for (var i = 0; i < 40; i++) {
        await key(LogicalKeyboardKey.tab);
        seen.add(on());
        if (on() != words) continue;
        await settle(t, 300);
        final b = t.widget<TextButton>(find.ancestor(of: find.text(words), matching: find.byType(TextButton)).first);
        expect(b.style?.side?.resolve({WidgetState.focused})?.width, 3, reason: '"$words" shows that it has the focus');
        return;
      }
      fail('Tab never reaches "$words": $seen');
    }

    await t.enterText(find.byType(TextField), demoNight.tickets.first.code);
    await t.testTextInput.receiveAction(TextInputAction.go);
    await settle(t);
    expect(find.bySemanticsLabel(RegExp('^In. ')), findsOneWidget);
    await tabTo('Next guest');
    await key(LogicalKeyboardKey.enter);
    await settle(t, 200);
    expect(find.text('Next guest').hitTestable(), findsNothing);
    await tabTo('Tonight');
    await shot(t, 'focus-tab');
    await key(LogicalKeyboardKey.enter);
    await settle(t, 200);
    expect(find.textContaining('of 118 are in').hitTestable(), findsOneWidget);

    final c = MemoryCupboard();
    await c.put(newKept(demoNight, 'Front'));
    await show(t, app(TicketsPage(kept: (await c.all()).single, cupboard: c)));
    await settle(t, 200);
    await tabTo('Remove');
    await key(LogicalKeyboardKey.enter);
    await settle(t);
    await tabTo('Keep it');
    await shot(t, 'focus-dialog');
    await key(LogicalKeyboardKey.enter);
    await settle(t);
    expect(on(), 'Remove', reason: 'the focus is back on the button that asked');
    expect(await c.all(), hasLength(1));
  });
}
