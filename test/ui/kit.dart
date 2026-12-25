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
