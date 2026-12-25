import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final whole = GlobalKey();

/// A phone of any size around [app], with the real font.
Future<void> show(
  WidgetTester t,
  Widget app, {
  Size size = const Size(393, 852),
  double text = 1,
  bool still = false,
}) async {
  await t.runAsync(() async {
    final font = ByteData.sublistView(File('assets/fonts/Anybody.ttf').readAsBytesSync());
    await (FontLoader('Anybody')..addFont(Future.value(font))).load();
  });
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = size * 2;
  t.platformDispatcher.textScaleFactorTestValue = text;
  t.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: still);
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  await t.pumpWidget(RepaintBoundary(key: whole, child: app));
}

/// Pictures only when somebody asks for them: SHOTS=folder flutter test
Future<void> shot(WidgetTester t, String name) async {
  final dir = Platform.environment['SHOTS'];
  if (dir == null) return;
  final b = whole.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final i = await b.toImage(pixelRatio: 2), d = await i.toByteData(format: ui.ImageByteFormat.png);
    i.dispose();
    File('$dir/$name.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(d!.buffer.asUint8List());
  });
}

/// How much of the screen has this colour, 0 to 1. Proves that something was really painted.
Future<double> share(WidgetTester t, Color colour) async {
  final b = whole.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await t.runAsync(() async {
    final i = await b.toImage(), d = (await i.toByteData())!;
    i.dispose();
    var hits = 0;
    final want = [(colour.r * 255).round(), (colour.g * 255).round(), (colour.b * 255).round()];
    for (var k = 0; k < d.lengthInBytes; k += 4) {
      if ([0, 1, 2].every((c) => (d.getUint8(k + c) - want[c]).abs() < 12)) hits++;
    }
    return hits * 4 / d.lengthInBytes;
  }))!;
}
