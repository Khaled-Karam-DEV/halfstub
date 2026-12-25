import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/cloud.dart';
import 'package:halfstub/data/cupboard.dart';
import 'package:halfstub/data/demo_night.dart';
import 'package:halfstub/ui/demo_page.dart';
import 'package:halfstub/ui/join_page.dart';
import 'package:halfstub/ui/look.dart';
import 'package:halfstub/ui/new_evening_page.dart';
import 'package:halfstub/ui/start_page.dart';
import 'package:halfstub/ui/tickets_page.dart';

import 'demo_test.dart' show leave, settle;
import 'kit.dart';

class NoCloud implements Cloud {
  @override
  Future<Object?> ask(String function, Map<String, Object?> args) => throw Exception('no internet');
}

/// A small phone, twice the text size, and no movement. An overflow fails the test by itself.
void main() {
  final cupboard = MemoryCupboard();
  final kept = newKept(demoNight, 'Front');
  final pages = <String, Widget Function()>{
    'start': () => StartPage(cupboard: cupboard, cloud: NoCloud()),
    'new': () => NewEveningPage(cupboard: cupboard, cloud: NoCloud()),
    'tickets': () => TicketsPage(kept: kept, cupboard: cupboard, cloud: NoCloud()),
    'join': () => JoinPage(cupboard: cupboard, cloud: NoCloud(), window: (_) => const SizedBox()),
  };
  Widget app(Widget page) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(fontFamily: 'Anybody', scaffoldBackgroundColor: Paints.ground),
    home: page,
  );

  for (final MapEntry(:key, :value) in pages.entries) {
    testWidgets('$key fits on a small phone with the largest text, and lying down', (t) async {
      await cupboard.put(kept);
      await show(t, app(value()), size: const Size(320, 568), text: 2, still: true);
      await settle(t, 400);
      await shot(t, 'tight-$key');
      t.view.physicalSize = const Size(1280, 640);
      await settle(t, 200);
      await shot(t, 'flat-$key');
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('the door fits on a small phone with the largest text, and lying down', (t) async {
    await show(t, app(const DemoPage()), size: const Size(320, 568), text: 2, still: true);
    await settle(t, 400);
    await shot(t, 'tight-door');
    for (final tab in ['Guests', 'Tonight', 'Doors', 'Door']) {
      await t.tap(find.text(tab).hitTestable());
      await settle(t, 200);
      await shot(t, 'tight-$tab');
    }
    t.view.physicalSize = const Size(1280, 640);
    await settle(t, 200);
    await shot(t, 'flat-door');
    t.view.physicalSize = const Size(640, 1136);
    await settle(t, 200);
    final scan = find.text('Scan');
    await t.ensureVisible(scan.first);
    await settle(t, 100);
    await shot(t, 'tight-scan');
    await t.tap(scan.hitTestable());
    await settle(t, 300);
    await shot(t, 'tight-in');
    expect(find.bySemanticsLabel(RegExp('^In. ')), findsOneWidget, reason: 'without movement it is there at once');
    await leave(t);
  });

  testWidgets('with the keyboard open the code can be typed and sent', (t) async {
    await show(t, app(const DemoPage()), size: const Size(360, 740));
    await settle(t, 400);
    await t.tap(find.byType(TextField).hitTestable());
    await t.pump();
    final camera = find.text('Scan', skipOffstage: false).evaluate().first;
    t.view.viewInsets = const FakeViewPadding(bottom: 600);
    await settle(t, 200);
    await shot(t, 'keyboard');
    // The keyboard lies over the page. The page itself does not get smaller.
    expect(t.getRect(find.byType(TextField).hitTestable()).bottom, lessThan(740 - 300));
    expect(t.testTextInput.isVisible, isTrue, reason: 'the page changes its shape, and the field must live on');
    expect(camera.mounted, isTrue, reason: 'a camera that starts again takes seconds');
    await t.enterText(find.byType(TextField).hitTestable(), demoNight.tickets.first.code);
    await t.tap(find.text('Check').hitTestable());
    await settle(t);
    expect(find.text('Next guest').hitTestable(), findsOneWidget);
    await leave(t);
  });
}
