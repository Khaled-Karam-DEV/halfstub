import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/cupboard.dart';
import 'package:halfstub/main.dart';
import 'package:halfstub/ui/look.dart';
import 'package:integration_test/integration_test.dart';

/// The whole demo in a real browser. A browser draws with another engine than the unit tests:
/// there the falling stub was gone after its first frame, and only this could see it.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final all = GlobalKey();

  Future<void> until(WidgetTester t, Finder f) async {
    for (var i = 0; i < 200 && f.evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(f, findsWidgets);
  }

  /// How much of a part of the screen has the colour of the roll.
  Future<double> red(WidgetTester t, Rect where) async {
    final b = all.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await b.toImage(), d = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    var hits = 0, n = 0;
    for (var y = where.top.round(); y < where.bottom && y < image.height; y += 3) {
      for (var x = where.left.round(); x < where.right && x < image.width; x += 3) {
        final i = (y * image.width + x) * 4, r = rollColour('red');
        n++;
        if ((d.getUint8(i) - r.r * 255).abs() < 45 && (d.getUint8(i + 2) - r.b * 255).abs() < 45) hits++;
      }
    }
    image.dispose();
    return hits / n;
  }

  testWidgets('in at one door, used at the other, and the stub is there while it falls', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 860));
    await t.pumpWidget(
      RepaintBoundary(
        key: all,
        child: Halfstub(cupboard: MemoryCupboard(), demoFirst: true),
      ),
    );
    await until(t, find.text('Scan').hitTestable());
    await t.tap(find.text('Scan').hitTestable());
    await until(t, find.text('Next guest').hitTestable());
    var most = 0.0;
    for (var i = 0; i < 14; i++) {
      await t.pump(const Duration(milliseconds: 40));
      most = [most, await red(t, const Rect.fromLTWH(30, 660, 360, 60))].reduce((a, b) => a > b ? a : b);
    }
    expect(most, greaterThan(.5), reason: 'the lower half of the ticket was painted on the way down');
    await t.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel(RegExp('^In. ')), findsOneWidget);

    await t.tap(find.text('Side door').hitTestable());
    await until(t, find.text('Scan').hitTestable());
    await t.tap(find.text('Scan').hitTestable());
    await until(t, find.bySemanticsLabel(RegExp('^Used. ')));
    expect(t.takeException(), isNull);
  });
}
