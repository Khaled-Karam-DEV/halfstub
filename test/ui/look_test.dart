import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/ui/look.dart';

void main() {
  test('everything printed can be read', () {
    for (final MapEntry(:key, :value) in rolls.entries) {
      expect(contrast(Paints.ink, value), greaterThan(4.5), reason: 'ink on $key');
      expect(contrast(wordColour(value), value), greaterThan(3), reason: 'the big word on $key');
    }
    for (final c in [Paints.white, Paints.quiet, Paints.alarm]) {
      expect(contrast(c, Paints.ground), greaterThan(4.5));
      expect(contrast(c, Paints.dusk), greaterThan(4.5));
    }
    expect(contrast(Paints.ink, Paints.core), greaterThan(4.5));
    expect(contrast(Paints.ink, Paints.alarm), greaterThan(4.5));
  });

  test('the web never has to ask Google for a font', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('family: Roboto'));
  });
}
