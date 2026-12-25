import 'dart:math';

import 'package:flutter/material.dart';

import 'look.dart';
import 'tear_painter.dart';

/// What is printed on the ticket that fills the screen.
@immutable
class Print {
  const Print({
    required this.word,
    required this.title,
    required this.when,
    required this.guest,
    required this.note,
    required this.seat,
    required this.stub,
    required this.stubNote,
    required this.number,
    required this.roll,
    required this.seed,
  });

  /// The answer, as large as the card: IN, USED.
  final String word;
  final String title, when, guest, note, seat, stub, stubNote, number, roll;

  /// Makes this ticket's own torn edge.
  final int seed;

  List<Object> get _all => [word, title, when, guest, note, seat, stub, stubNote, number, roll, seed];
  @override
  bool operator ==(Object other) => other is Print && other._all.join('\n') == _all.join('\n');
  @override
  int get hashCode => Object.hashAll(_all);
}

/// [whole] waits, [tear] is the moment itself, [torn] was torn before.
enum CardState { whole, tear, torn }

class TicketCard extends StatefulWidget {
  const TicketCard({required this.print, required this.state, this.onDone, super.key});
  final Print print;
  final CardState state;
  final VoidCallback? onDone;

  static const time = Duration(milliseconds: 760), landing = Duration(milliseconds: 260);
  @override
  State<TicketCard> createState() => _TicketCardState();
}

class _TicketCardState extends State<TicketCard> with SingleTickerProviderStateMixin {
  late final AnimationController _run;
  TicketHalves? _halves;
  Object? _drawnFor;

  @override
  void initState() {
    super.initState();
    _run = AnimationController(vsync: this)
      ..addStatusListener((s) => s.isCompleted && !_still ? widget.onDone?.call() : null);
  }

  bool _started = false, _still = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) _start();
    _started = true;
  }

  @override
  void didUpdateWidget(TicketCard old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state || old.print != widget.print) _start();
  }

  void _start() {
    final whole = widget.state == CardState.whole;
    _still = whole || MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _run.value = whole ? 0 : 1;
      // Told later, because this runs while the page is being built.
      if (!whole) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? widget.onDone?.call() : null);
      return;
    }
    _run.duration = widget.state == CardState.tear ? TicketCard.time : TicketCard.landing;
    _run.forward(from: 0);
  }

  @override
  void dispose() {
    _run.dispose();
    _halves?.dispose();
    super.dispose();
  }

  TicketHalves _draw(Size size, double text) {
    final scale = min(MediaQuery.devicePixelRatioOf(context), 3.0), key = (widget.print, size, text, scale);
    if (_drawnFor != key) {
      final old = _halves;
      _halves = TicketHalves(
        size: size,
        perf: (size.height * .69).roundToDouble(),
        core: Paints.core,
        seed: widget.print.seed,
        scale: scale,
        face: (c, s, perf) => printTicket(c, s, perf, widget.print, text),
      );
      _drawnFor = key;
      old?.dispose();
    }
    return _halves!;
  }

  @override
  Widget build(BuildContext context) {
    final text = MediaQuery.textScalerOf(context).scale(100) / 100;
    return LayoutBuilder(
      builder: (context, box) {
        // Nothing can be drawn on nothing, or without an end.
        if (!box.biggest.isFinite || box.biggest.shortestSide < 40) return const SizedBox.shrink();
        final halves = _draw(box.biggest, text.clamp(1, 1.5));
        return CustomPaint(painter: _CardPainter(halves, widget.state, _run), size: box.biggest);
      },
    );
  }
}

class _CardPainter extends CustomPainter {
  _CardPainter(this.halves, this.state, this.run) : super(repaint: run);
  final TicketHalves halves;
  final CardState state;
  final Animation<double> run;

  @override
  void paint(Canvas canvas, Size size) {
    final ms = run.value * TicketCard.time.inMilliseconds;
    double part(double from, double to, Curve curve) => curve.transform(((ms - from) / (to - from)).clamp(0, 1));
    switch (state) {
      case CardState.whole:
        halves
          ..paintKept(canvas)
          ..paintStub(canvas, tear: 0, fall: 0, drop: 0);
      case CardState.tear:
        canvas.translate(0, size.height * .5 * (1 - part(0, 120, Curves.easeOutCubic)));
        halves
          ..paintKept(canvas)
          ..paintStub(
            canvas,
            tear: part(110, 380, Curves.easeInOutSine),
            fall: part(360, 760, Curves.easeInQuad),
            drop: size.height * .62,
          );
      case CardState.torn:
        // It lands from above and gives a little, like card on a table.
        final t = run.value, down = Curves.easeInQuad.transform((t / .6).clamp(0, 1));
        final knock = t > .6 ? sin((t - .6) / .4 * pi) * 5 : 0.0;
        canvas.translate(0, -size.height * .5 * (1 - down) + knock);
        halves.paintKept(canvas);
    }
  }

  @override
  bool shouldRepaint(_CardPainter old) => old.halves != halves || old.state != state;
}

void _line(Canvas c, String s, Offset at, TextStyle style, double room, {bool right = false}) {
  if (s.isEmpty || room <= 0) return;
  final p = TextPainter(
    text: TextSpan(text: s, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout();
  // A long name gets narrower first, as a printer would do it. What is still too long ends in dots.
  if (room / p.width < .42) p.layout(maxWidth: room / .42);
  final squeeze = min(1.0, room / p.width);
  c
    ..save()
    ..translate(right ? at.dx - p.width * squeeze : at.dx, at.dy + p.height * (1 - max(squeeze, .6)) / 2)
    ..scale(squeeze, max(squeeze, .6));
  p.paint(c, Offset.zero);
  c.restore();
  p.dispose();
}

/// How a seat is printed, and how wide it gets. A long one is smaller, never cut.
(TextStyle, double) seatType(String seat, double size, double room) {
  TextStyle at(double s) => type(s, width: 80, weight: 850, height: 1);
  final p = TextPainter(
    text: TextSpan(text: seat, style: at(size)),
    textDirection: TextDirection.ltr,
  )..layout();
  final wide = p.width;
  p.dispose();
  return wide <= room ? (at(size), wide) : (at(size * room / wide), room);
}

void printTicket(Canvas c, Size s, double perf, Print p, double text) {
  final roll = rollColour(p.roll), room = s.width - Gap.card * 2, right = s.width - Gap.card;
  c.drawRRect(RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(3)), Paint()..color = roll);
  final speck = Random(p.seed), dot = Paint();
  for (var i = 0; i < s.width * s.height / 70; i++) {
    dot.color = (speck.nextBool() ? Paints.white : Paints.ink).withValues(alpha: .07 * speck.nextDouble());
    c.drawRect(Rect.fromLTWH(speck.nextDouble() * s.width, speck.nextDouble() * s.height, 1.2, .8), dot);
  }
  // On a very short screen the answer stays, and the title goes.
  final nameTop = perf - 26 - 58 * text, tight = nameTop - 80 - 62 * text < 0, top = tight ? 14.0 : 18 + 62 * text;
  if (!tight) {
    _line(c, p.title, const Offset(Gap.card, 18), type(22 * text, width: 75, weight: 700), room);
    _line(c, p.when, Offset(Gap.card, 18 + 28 * text), type(14.5 * text, width: 75, weight: 550), room);
  }
  _word(c, p.word, Rect.fromLTWH(Gap.card, top, room, max(24, nameTop - 18 - top)), wordColour(roll));

  final (seat, seatWide) = seatType(p.seat, 56 * min(text, 1.2), room * .45);
  final nameRoom = room - seatWide - 16;
  _line(c, p.guest, Offset(Gap.card, nameTop), type(31 * text, width: 90, weight: 750), nameRoom);
  _line(c, p.note, Offset(Gap.card, nameTop + 37 * text), type(16.5 * text, width: 75), nameRoom);
  _line(c, p.seat, Offset(right, perf - 26 - seat.fontSize! * .96), seat, room * .45 + 1, right: true);

  final low = s.height - perf;
  _line(
    c,
    p.stub,
    Offset(Gap.card, perf + low * .14),
    type(min(84, low * .42), width: 80, weight: 850, height: 1),
    room,
  );
  _line(c, p.stubNote, Offset(Gap.card, s.height - 20 - 22 * text), type(16 * text, width: 75), room * .72);
  _line(c, p.number, Offset(right, s.height - 20 - 22 * text), type(16 * text, width: 75), room * .26, right: true);
}

/// The one word that has to be read from two metres away. It fills its space, whatever its length.
void _word(Canvas c, String word, Rect box, Color colour) {
  final wide = word.length <= 2
      ? 118.0
      : word.length <= 4
      ? 78.0
      : 56.0;
  final p = TextPainter(
    text: TextSpan(
      text: word,
      style: type(200, width: wide, weight: 900, colour: colour, height: 1),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  // Capitals of this face stand from 14% to 86% of the line.
  const head = .142, tall = .716;
  final sx = box.width / p.width, sy = min(box.height / (p.height * tall), sx * 1.7);
  c
    ..save()
    ..translate(box.left, box.top + (box.height - p.height * tall * sy) / 2 - p.height * head * sy)
    ..scale(sx, sy);
  p.paint(c, Offset.zero);
  c.restore();
  p.dispose();
}
