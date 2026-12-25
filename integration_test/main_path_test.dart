import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/cupboard.dart';
import 'package:halfstub/main.dart';
import 'package:halfstub/ui/tear_painter.dart';
import 'package:integration_test/integration_test.dart';

/// The demo in a real browser. A browser draws with another engine than the unit tests.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized(), clock = Stopwatch()..start();
  final notes = <String>[];
  binding.reportData = {'notes': notes};

  // The finder for spoken words needs a debug build, so this looks at what the widget says.
  Finder says(String start) =>
      find.byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').startsWith(start));

  Future<void> until(WidgetTester t, Finder f) async {
    final end = DateTime.now().add(const Duration(seconds: 40));
    while (f.evaluate().isEmpty && DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 50));
    }
    final words = [for (final e in find.byType(Text).hitTestable().evaluate()) (e.widget as Text).data];
    notes.add('${clock.elapsedMilliseconds} ms: $f, $words');
    expect(f, findsWidgets);
  }

  // The stub was once gone after its first frame, and only in a browser.
  testWidgets('the stub is drawn on every frame, not only on the first', (t) async {
    const size = Size(300, 420);
    final halves = TicketHalves(
      size: size,
      perf: 290,
      core: const Color(0xFFFFFFFF),
      seed: 7,
      scale: 1,
      face: (c, s, perf) => c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFFF0000)),
    );
    for (var frame = 1; frame <= 4; frame++) {
      final recorder = ui.PictureRecorder();
      halves.paintStub(Canvas(recorder), tear: 0, fall: 0, drop: 0);
      final picture = recorder.endRecording(), image = await picture.toImage(300, 420);
      final d = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!, i = (360 * 300 + 150) * 4;
      expect((d.getUint8(i) > 200, d.getUint8(i + 3)), (true, 255), reason: 'frame $frame');
      image.dispose();
      picture.dispose();
    }
    halves.dispose();
  });

  testWidgets('in at one door, used at the other', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 860));
    await t.pumpWidget(Halfstub(cupboard: MemoryCupboard(), demoFirst: true));
    await until(t, find.text('Scan').hitTestable());
    await t.tap(find.text('Scan').hitTestable());
    await until(t, says('In. '));
    await t.tap(find.text('Side door').hitTestable());
    await until(t, find.text('Scan').hitTestable());
    await t.tap(find.text('Scan').hitTestable());
    await until(t, says('Used. '));
    expect(t.takeException(), isNull);
  });
}
