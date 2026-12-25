import 'package:flutter/material.dart';

/// The room, the card and the print. The only home of colours, type and space.
abstract final class Paints {
  static const ground = Color(0xFF1F3FA8), dusk = Color(0xFF14183A), ink = Color(0xFF14183A);
  static const print = Color(0xFFFFF4EC), core = Color(0xFFFFF4EC), white = Color(0xFFFFFFFF);
  static const quiet = Color(0xFFC9D4FF), line = Color(0xFF4A66C4), alarm = Color(0xFFFFC53D);
}

/// Each evening has its own roll, so a ticket from another night is the wrong colour at a glance.
const rolls = <String, Color>{
  'red': Color(0xFFF4523B),
  'green': Color(0xFF35B37E),
  'yellow': Color(0xFFF5B82E),
  'violet': Color(0xFFB48CF2),
};
Color rollColour(String name) => rolls[name] ?? rolls['red']!;

/// The big word is pale on a strong roll and dark on a light one.
Color wordColour(Color roll) => contrast(Paints.print, roll) >= 3 ? Paints.print : Paints.ink;

/// One family: wide says the answer, narrow says the details.
TextStyle type(
  double size, {
  double width = 80,
  double weight = 600,
  Color colour = Paints.ink,
  double height = 1.15,
}) => TextStyle(
  fontFamily: 'Anybody',
  fontSize: size,
  height: height,
  letterSpacing: 0,
  color: colour,
  fontVariations: [FontVariation('wdth', width), FontVariation('wght', weight)],
  fontFeatures: const [FontFeature.tabularFigures()],
);

abstract final class Gap {
  static const page = 16.0, card = 20.0;
}

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (x > y ? x + .05 : y + .05) / (x > y ? y + .05 : x + .05);
}
