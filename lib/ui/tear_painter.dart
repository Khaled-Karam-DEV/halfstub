import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

double _hash(int n) {
  final v = sin(n * 127.1 + 311.7) * 43758.5453;
  return v - v.floorToDouble();
}

/// Smooth and always the same for the same seed: a ticket keeps its own torn edge.
double _noise(double x, int seed) {
  final i = x.floor(), f = x - i, u = f * f * (3 - 2 * f);
  return (_hash(i + seed * 57) * (1 - u) + _hash(i + 1 + seed * 57) * u) * 2 - 1;
}

/// The line between ticket and stub: a row of holes, and torn card between them.
class TornEdge {
  const TornEdge(this.width, this.seed);
  final double width;
  final int seed;
  static const pitch = 15.0, hole = 3.6;

  /// Height of the tear at [x], from the middle of the holes. [fibre] pulls the pale core out of the card.
  double at(double x, {required bool stub, double fibre = 0}) {
    final middle = (x / pitch).floorToDouble() * pitch + pitch / 2, d = (x - middle).abs();
    if (d < hole) return sqrt(hole * hole - d * d) * (stub ? 1 : -1);
    final edge = ((d - hole) / (pitch / 2 - hole)).clamp(0.0, 1.0);
    final rough = (_noise(x / 7, seed) * 2.6 + _noise(x / 2.1, seed + 9) * 1.1) * edge;
    final lip = fibre * edge * (2.6 + 2.2 * _noise(x / 4.3, seed + 23) + .7 * _noise(x / 1.3, seed + 31));
    return rough + (stub ? -lip : lip);
  }

  Path half(double height, double perf, {required bool stub, double fibre = 0}) {
    final p = Path()..moveTo(0, stub ? height : 0);
    for (var x = 0.0; x <= width; x += .5) {
      p.lineTo(x, perf + at(x, stub: stub, fibre: fibre));
    }
    return p
      ..lineTo(width, stub ? height : 0)
      ..close();
  }
}

typedef Face = void Function(Canvas canvas, Size size, double perf);

/// Both halves of one ticket, each drawn once into a picture. Moving them is then cheap.
class TicketHalves {
  TicketHalves({
    required this.size,
    required this.perf,
    required Face face,
    required Color core,
    required int seed,
    required this.scale,
  }) {
    final edge = TornEdge(size.width, seed);
    ui.Image half({required bool stub}) {
      final recorder = ui.PictureRecorder(), c = Canvas(recorder)..scale(scale);
      c
        ..save()
        ..clipPath(edge.half(size.height, perf, stub: stub, fibre: stub ? 1 : .5))
        ..drawRect(Rect.fromLTWH(0, perf - 14, size.width, 28), Paint()..color = core)
        ..restore()
        ..clipPath(edge.half(size.height, perf, stub: stub));
      face(c, size, perf);
      final picture = recorder.endRecording();
      final image = picture.toImageSync((size.width * scale).ceil(), (size.height * scale).ceil());
      picture.dispose();
      return image;
    }

    kept = half(stub: false);
    stub = half(stub: true);
    _paint = Paint()
      ..shader = _shader = ImageShader(
        stub,
        TileMode.clamp,
        TileMode.clamp,
        Matrix4.identity().storage,
        filterQuality: FilterQuality.medium,
      );
  }

  final Size size;

  /// Where the holes are, from the top.
  final double perf;
  final double scale;
  late final ui.Image kept, stub;

  /// One for the whole life of the ticket. In a browser the shader takes its image along when it goes,
  /// so a new one for each frame left nothing to draw after the first.
  late final ui.ImageShader _shader;
  late final Paint _paint;

  void dispose() {
    kept.dispose();
    _shader.dispose();
    if (!kIsWeb) stub.dispose();
  }

  void paintKept(Canvas c, [Paint? paint]) => c.drawImageRect(
    kept,
    Rect.fromLTWH(0, 0, kept.width.toDouble(), kept.height.toDouble()),
    Offset.zero & size,
    (paint ?? Paint())..filterQuality = FilterQuality.medium,
  );

  static const _nx = 40, _ny = 12;
  static final Uint16List _triangles = () {
    final out = Uint16List(_nx * _ny * 6);
    var q = 0;
    for (var j = 0; j < _ny; j++) {
      for (var i = 0; i < _nx; i++) {
        final a = j * (_nx + 1) + i;
        for (final v in [a, a + 1, a + _nx + 1, a + 1, a + _nx + 2, a + _nx + 1]) {
          out[q++] = v;
        }
      }
    }
    return out;
  }();

  /// [tear] 0 to 1: how far the rip has run, from left to right. [fall] 0 to 1: the stub turns and drops by [drop].
  void paintStub(Canvas c, {required double tear, required double fall, required double drop}) {
    if (fall >= 1) return;
    const count = (_nx + 1) * (_ny + 1), above = 8.0;
    final position = Float32List(count * 2), texture = Float32List(count * 2), colour = Int32List(count);
    final w = size.width, h = size.height - perf, front = w * tear * 1.02;
    final swing = .115 * tear, turn = -.42 * fall, small = 1 - .1 * fall, tip = cos(fall);
    var k = 0;
    for (var j = 0; j <= _ny; j++) {
      for (var i = 0; i <= _nx; i++) {
        final x = w * i / _nx, y = -above + (h + above) * j / _ny;
        // Right of the rip the stub is still held. Left of it, it hangs and bends.
        final free = max(0, front - x) / w, down = pow(free, 1.55) * w * swing * 3.4;
        var px = x - down * .1 - y * free * swing * 1.15, py = perf + y + down - y * free * free * .05;
        if (fall > 0) {
          final cx = w / 2, cy = perf + h * .45, dx = px - cx, dy = (py - cy) * tip;
          px = cx + (dx * cos(turn) - dy * sin(turn)) * small - 26 * fall;
          py = cy + (dx * sin(turn) + dy * cos(turn)) * small + drop * fall;
        }
        position[k * 2] = px;
        position[k * 2 + 1] = py;
        texture[k * 2] = x * scale;
        texture[k * 2 + 1] = (perf + y) * scale;
        final crease = exp(-pow((x - front) / 46, 2)) * sin(pi * tear);
        final grey = (255 * (1 - .11 * crease - .1 * free * tear)).round();
        colour[k++] = Color.fromARGB(255, grey, grey, grey).toARGB32();
      }
    }
    final mesh = ui.Vertices.raw(
      VertexMode.triangles,
      position,
      textureCoordinates: texture,
      colors: colour,
      indices: _triangles,
    );
    c.drawVertices(mesh, BlendMode.modulate, _paint);
    mesh.dispose();
  }
}
