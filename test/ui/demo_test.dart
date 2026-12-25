import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/ui/demo_page.dart';
import 'package:halfstub/ui/look.dart';

import 'kit.dart';

Widget app() => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: ThemeData(fontFamily: 'Anybody', scaffoldBackgroundColor: Paints.ground),
  home: const DemoPage(),
);

Future<void> settle(WidgetTester t, [int ms = 1000]) async {
  for (var i = 0; i < ms; i += 50) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Timers of the doors stop with the page.
Future<void> leave(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await settle(t, 6000);
}

void main() {
  testWidgets('wide: in at one door, used at the other, twice when cut, and found out later', (t) async {
    await show(t, app(), size: const Size(1440, 900));
    await settle(t);
    expect(find.text('41'), findsNWidgets(2));
    await shot(t, 'wide-start');
    await t.tap(find.text('Front door').last);
    await settle(t, 300);
    await shot(t, 'wide-tearing');
    await settle(t, 700);
    expect(find.bySemanticsLabel(RegExp('^In. ')), findsOneWidget);
    await t.tap(find.text('Side door').last);
    await settle(t);
    expect(find.bySemanticsLabel(RegExp('^Used. ')), findsOneWidget);
    await shot(t, 'wide-used');

    await t.tap(find.text('Another guest'));
    await t.tap(find.text('Cut the line'));
    await settle(t);
    expect(find.textContaining('This door is alone'), findsOneWidget);
    await t.tap(find.text('Front door').last);
    await t.tap(find.text('Side door').last);
    await settle(t);
    expect(find.bySemanticsLabel(RegExp('^In. ')), findsNWidgets(2));
    await shot(t, 'wide-cut');
    await t.tap(find.text('Join the line'));
    await settle(t);
    expect(find.text('Tonight 1'), findsNothing, reason: 'the answers cover the tabs');
    await settle(t, 4000);
    expect(find.text('Tonight 1'), findsNWidgets(2), reason: 'both doors know');
    await t.tap(find.text('Tonight 1').first);
    await settle(t, 300);
    expect(find.text('Let in twice'), findsOneWidget);
    await shot(t, 'wide-twice');
    await leave(t);
  });

  testWidgets('narrow: every tab, a guest without a ticket, and a wrong code', (t) async {
    await show(t, app());
    await settle(t);
    await shot(t, 'door');
    await t.tap(find.text('Scan').hitTestable());
    await settle(t, 1000);
    await shot(t, 'in');
    await t.tap(find.text('Next guest').hitTestable());
    await settle(t, 200);
    await t.enterText(find.byType(TextField).hitTestable(), 'nope');
    await t.tap(find.text('Check').hitTestable());
    await settle(t, 300);
    await shot(t, 'unknown');
    await t.tap(find.text('Next guest').hitTestable());
    await settle(t, 200);
    await t.tap(find.text('Guests').hitTestable());
    await settle(t, 200);
    await shot(t, 'guests');
    await t.enterText(find.byType(TextField).hitTestable(), 'pel');
    await settle(t, 200);
    final outside = find.text('Outside').hitTestable();
    await t.tap(outside.first);
    await settle(t, 200);
    await shot(t, 'opened');
    expect(find.text('Tear this ticket').hitTestable(), findsOneWidget);
    await t.tap(find.text('Tear this ticket').hitTestable());
    await settle(t);
    expect(find.bySemanticsLabel(RegExp('^In. ')), findsOneWidget);
    await settle(t, 4000);
    await t.tap(find.text('Tonight').hitTestable());
    await settle(t, 200);
    expect(find.text('43').hitTestable(), findsOneWidget);
    await shot(t, 'tonight');
    await t.tap(find.text('Doors').hitTestable());
    await settle(t, 200);
    await shot(t, 'doors');
    await t.tap(find.text('Cut the line').hitTestable());
    await settle(t, 300);
    await t.tap(find.text('Door').hitTestable());
    await settle(t, 100);
    await t.tap(find.text('Another guest').hitTestable());
    await settle(t, 100);
    await t.tap(find.text('Scan').hitTestable());
    await settle(t);
    await t.tap(find.text('Side door').hitTestable());
    await settle(t, 200);
    await shot(t, 'alone');
    await t.tap(find.text('Scan').hitTestable());
    await settle(t);
    await shot(t, 'alone-used');
    await t.tap(find.text('Next guest').hitTestable());
    await settle(t, 100);
    await t.tap(find.text('Another guest').hitTestable());
    await t.pump();
    await t.tap(find.text('Another guest').hitTestable());
    await settle(t, 100);
    await t.tap(find.text('Scan').hitTestable());
    await settle(t);
    await shot(t, 'friday-alone');
    expect(find.textContaining('this door is alone and can’t ask'), findsOneWidget);
    await t.tap(find.text('Next guest').hitTestable());
    await settle(t, 100);
    await t.tap(find.text('Doors').hitTestable());
    await settle(t, 200);
    await t.tap(find.text('Join the line').hitTestable());
    await settle(t);
    await t.tap(find.text('Door').hitTestable());
    await settle(t, 100);
    await t.tap(find.text('Scan').hitTestable());
    await settle(t);
    await shot(t, 'friday');
    expect(find.bySemanticsLabel(RegExp('^Not tonight. This ticket is for Salt and Rope')), findsOneWidget);
    await leave(t);
  });
}
