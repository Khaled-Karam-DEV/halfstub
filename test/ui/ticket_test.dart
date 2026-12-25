import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/demo_night.dart';
import 'package:halfstub/domain/night.dart';
import 'package:halfstub/main.dart';
import 'package:halfstub/ui/tear_painter.dart';

import 'kit.dart';

void main() {
  testWidgets('starts with no settings, tears, and says so aloud', (t) async {
    await show(t, const Halfstub());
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
    await t.tap(find.bySemanticsLabel(RegExp('Tear the ticket')));
    await t.pump();
    expect(t.hasRunningAnimations, isFalse);
    await shot(t, 'small');
    await t.pumpWidget(const SizedBox());
    expect(t.takeException(), isNull);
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
