import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/demo_night.dart';
import 'package:halfstub/domain/night.dart';
import 'package:halfstub/main.dart';
import 'package:halfstub/ui/look.dart';
import 'package:halfstub/ui/tear_painter.dart';
import 'package:halfstub/ui/ticket_card.dart';

import 'kit.dart';

void main() {
  testWidgets('starts with no settings, tears, and says so aloud', (t) async {
    await show(t, const Halfstub());
    await t.pump();
    await shot(t, 'whole');
    await t.tap(find.bySemanticsLabel(RegExp('Tear the ticket')));
    for (final ms in [0, 180, 80, 80, 80, 120, 300]) {
      await t.pump(Duration(milliseconds: ms));
      await shot(t, 'tear-$ms-${t.binding.clock.now().millisecondsSinceEpoch % 100000}');
    }
    expect(find.bySemanticsLabel(RegExp('^In. ')), findsOneWidget);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('a small phone with the largest text, and no movement', (t) async {
    await show(t, const Halfstub(), size: const Size(320, 568), text: 2, still: true);
    await t.pump();
    await t.tap(find.bySemanticsLabel(RegExp('Tear the ticket')));
    await t.pump();
    expect(t.hasRunningAnimations, isFalse);
    await shot(t, 'small');
    await t.pumpWidget(const SizedBox());
    expect(t.takeException(), isNull);
  });

  Print say(String guest, {String word = 'IN', String roll = 'red'}) => Print(
    word: word,
    title: 'The Lighthouse Keepers',
    when: 'Saturday',
    guest: guest,
    note: 'Front door, 7.12',
    seat: 'C14',
    stub: 'Front',
    stubNote: 'n',
    number: '1',
    roll: roll,
    seed: 2, //
  );
  Widget page(Widget child) => MaterialApp(
    home: Scaffold(backgroundColor: Paints.ground, body: child),
  );

  for (final still in [true, false]) {
    testWidgets('tells once per ticket that it is done, ${still ? 'without' : 'with'} movement', (t) async {
      var done = 0;
      late StateSetter again;
      var guest = 'A';
      await show(
        t,
        page(
          StatefulBuilder(
            builder: (_, set) {
              again = set;
              return TicketCard(print: say(guest), state: CardState.tear, onDone: () => set(() => done++));
            },
          ),
        ),
        still: still,
      );
      await t.pumpAndSettle();
      expect(done, 1);
      again(() => guest = 'B');
      await t.pumpAndSettle();
      expect(done, 2);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('any size, also none and endless, and back again', (t) async {
    final card = TicketCard(print: say('Noor'), state: CardState.torn);
    for (final s in [
      const Size(393, 852),
      const Size(30, 30),
      const Size(0, 0),
      const Size(852, 393),
      const Size(393, 852),
    ]) {
      await show(
        t,
        page(
          Center(
            child: SizedBox.fromSize(size: s, child: card),
          ),
        ),
        size: const Size(900, 900),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: '$s');
    }
    await show(t, page(ListView(children: [card])));
    await t.pumpWidget(const SizedBox());
    expect(t.takeException(), isNull);
  });

  testWidgets('pictures: every roll, long names, short screens', (t) async {
    for (final r in rolls.keys) {
      await show(
        t,
        page(
          TicketCard(
            print: say('Noor Haddad', roll: r, word: r == 'red' ? 'USED' : 'IN'),
            state: CardState.whole,
          ),
        ),
      );
      await shot(t, 'roll-$r');
    }
    await show(
      t,
      page(
        TicketCard(
          print: say('Maximiliana Featherstonehaugh-Cholmondeley of Saltmarsh and Upper Slaughter'),
          state: CardState.whole,
        ),
      ),
    );
    await shot(t, 'long');
    await show(
      t,
      page(TicketCard(print: say('Noor Haddad'), state: CardState.whole)),
      size: const Size(852, 393),
      text: 2,
    );
    await shot(t, 'short');
  });

  testWidgets('the answer is printed on every size', (t) async {
    await show(
      t,
      page(TicketCard(print: say('Noor Haddad'), state: CardState.torn)),
      size: const Size(852, 393),
      text: 2,
      still: true,
    );
    await t.pumpAndSettle();
    expect(await share(t, Paints.print), greaterThan(.02));
    await show(
      t,
      page(TicketCard(print: say('Noor Haddad'), state: CardState.torn)),
      size: const Size(320, 568),
      text: 2,
      still: true,
    );
    await t.pumpAndSettle();
    expect(await share(t, Paints.print), greaterThan(.04));
  });

  test('a ticket keeps its own torn edge', () {
    List<double> edge(int seed) => [for (var x = 0.0; x < 300; x++) TornEdge(300, seed).at(x, stub: true)];
    expect(edge(4), edge(4));
    expect(edge(4), isNot(edge(5)));
  });

  test('the invented night is complete', () {
    expect(demoNight.tickets.length, 118);
    for (final n in [demoNight, demoOther]) {
      expect({for (final t in n.tickets) t.code}.length, 118);
      expect({for (final t in n.tickets) t.seat}.length, 118);
      expect(n.tickets.every((t) => t.code.split('').every(codeLetters.contains)), isTrue);
    }
    final both = {for (final t in demoNight.tickets) t.code}.intersection({for (final t in demoOther.tickets) t.code});
    expect(both, isEmpty);
  });
}
