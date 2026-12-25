import 'dart:math';

import 'package:flutter/material.dart';

import '../data/cloud.dart';
import '../data/desk.dart';
import '../domain/box.dart';
import '../domain/night.dart';
import 'look.dart';
import 'parts.dart';
import 'words.dart';

/// The whole roll at a glance, who let how many in, and what somebody has to look at.
class TonightView extends StatelessWidget {
  const TonightView({required this.desk, required this.onOpen, this.server, super.key});
  final CloudSync? server;
  final Desk desk;
  final ValueChanged<Ticket> onOpen;

  @override
  Widget build(BuildContext context) {
    final box = desk.box, all = box.night.tickets.length, clashes = box.clashes;
    final by = <String, int>{};
    for (final t in box.tears) {
      by[t.door] = (by[t.door] ?? 0) + 1;
    }
    final doors = by.keys.toList()..sort((a, b) => by[b]!.compareTo(by[a]!));
    TextStyle words([double weight = 450]) => type(17, colour: Paints.white, weight: weight, height: 1.3);
    return ListView(
      padding: const EdgeInsets.fromLTRB(Gap.page + 4, 20, Gap.page + 4, 24),
      children: [
        Semantics(
          label: '${box.count} of $all guests are in',
          excludeSemantics: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: FittedBox(
                  child: Text(
                    '${box.count}',
                    style: type(112, width: 110, weight: 850, colour: Paints.white, height: 1),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text('of $all are in', style: type(20, width: 80, colour: Paints.white)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ExcludeSemantics(child: RollPicture(box)),
        const SizedBox(height: 20),
        if (box.count == 0) Text('Nobody is in yet. The first torn ticket shows up here.', style: words()),
        for (final d in doors)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(child: Text(doorName(d), style: words())),
                Text('${by[d]}', style: words(750)),
              ],
            ),
          ),
        if (desk.unshared > 0) ...[
          const SizedBox(height: 12),
          Text(
            '${many(desk.unshared, 'ticket')} torn here ${desk.unshared == 1 ? 'is' : 'are'} not shared with the other doors yet.',
            style: words(600),
          ),
        ],
        if (server case final CloudSync server) ...[
          const SizedBox(height: 12),
          Text(_onServer(server), style: words(600)),
        ],
        if ((server?.unwanted ?? 0) > 0) ...[
          const SizedBox(height: 12),
          Text('${many(server!.unwanted, 'torn ticket')} could not be put on the server.', style: words(600)),
        ],
        if (box.night.skipped > 0) ...[
          const SizedBox(height: 12),
          Text(
            '${many(box.night.skipped, 'ticket')} on the list could not be read, and will not be found at the door.',
            style: words(600),
          ),
        ],
        if (clashes.isNotEmpty) ...[
          const SizedBox(height: 28),
          Text('Let in twice', style: type(26, width: 85, weight: 800, colour: Paints.alarm)),
          const SizedBox(height: 4),
          Text(
            'Two doors tore the same ticket while they could not hear each other. One of the two guests has no seat.',
            style: words(),
          ),
          const SizedBox(height: 8),
          for (final c in clashes) _ClashRow(c, box.night, onOpen),
        ],
      ],
    );
  }
}

/// Two things look the same from here: another code, and no evening any more.
const doorClosed = 'The door code was changed or the evening was removed. Ask for the new code.';

String _onServer(CloudSync s) => switch (s.state) {
  CloudState.asking => 'Asking the server.',
  CloudState.closed => '$doorClosed This phone goes on without the server.',
  CloudState.refused => 'The server does not take this evening. This phone goes on without it.',
  CloudState.away when s.waiting > 0 =>
    'No internet. ${many(s.waiting, 'ticket')} will go to the server when it is back.',
  CloudState.away => 'No internet. The door does not need it.',
  CloudState.fine when s.waiting > 0 => 'Sending ${many(s.waiting, 'ticket')} to the server.',
  CloudState.fine => 'The server has every torn ticket.',
};

class _ClashRow extends StatelessWidget {
  const _ClashRow(this.clash, this.night, this.onOpen);
  final Clash clash;
  final Night night;
  final ValueChanged<Ticket> onOpen;

  @override
  Widget build(BuildContext context) {
    final t = night.withId(clash.kept.ticket)!;
    String at(Tear x) => '${doorName(x.door)} ${clock(x.at)}';
    return TextButton(
      onPressed: () => onOpen(t),
      style: ButtonStyle(
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 10)),
        overlayColor: WidgetStatePropertyAll(Paints.white.withValues(alpha: .08)),
        shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
        alignment: Alignment.centerLeft,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 76,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Seat(t.seat, style: type(22, width: 85, weight: 850, colour: Paints.alarm)),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.guest, style: type(18, weight: 650, colour: Paints.white)),
                Text(
                  '${at(clash.kept)}, and ${at(clash.extra)}',
                  style: type(15, weight: 450, colour: Paints.quiet, height: 1.3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Every ticket of the evening as a small one. Torn ones have lost their stub.
class RollPicture extends StatelessWidget {
  const RollPicture(this.box, {super.key});
  final StubBox box;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final n = box.night.tickets.length, w = size.maxWidth;
      // As large as they can be in less than 170 points of height.
      var across = 12;
      while (across < 80 && (n / across).ceil() * (w / across) * 1.35 > 170) {
        across++;
      }
      final cell = w / across, rows = (n / across).ceil();
      return RepaintBoundary(
        child: CustomPaint(
          size: Size(w, rows * cell * 1.35),
          painter: _RollPainter(
            [for (final t in box.night.tickets) box.tearOf(t.id) != null],
            {for (final c in box.clashes) box.night.tickets.indexWhere((t) => t.id == c.kept.ticket)},
            rollColour(box.night.roll),
            across,
          ),
        ),
      );
    },
  );
}

class _RollPainter extends CustomPainter {
  const _RollPainter(this.torn, this.twice, this.roll, this.across);
  final List<bool> torn;
  final Set<int> twice;
  final Color roll;
  final int across;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / across, tall = cell * 1.35, gap = max(1.0, cell * .12);
    final card = Paint()..color = roll, alarm = Paint()..color = Paints.alarm;
    final wait = Paint()..color = Paints.line;
    for (final (i, isIn) in torn.indexed) {
      final x = i % across * cell, y = i ~/ across * tall, w = cell - gap, h = tall - gap * 1.4;
      if (!isIn) {
        canvas.drawRect(Rect.fromLTWH(x, y, w, h), wait);
        continue;
      }
      final cut = h * .66, p = Path()..moveTo(x, y);
      p
        ..lineTo(x + w, y)
        ..lineTo(x + w, y + cut);
      for (var k = 5; k >= 0; k--) {
        p.lineTo(x + w * k / 6, y + cut + (k.isEven ? 0 : h * .07) * (1 + sin(i * 3.1 + k) * .6));
      }
      canvas.drawPath(p..close(), twice.contains(i) ? alarm : card);
    }
  }

  @override
  bool shouldRepaint(_RollPainter old) =>
      old.roll != roll ||
      old.across != across ||
      old.twice.length != twice.length ||
      old.torn.where((t) => t).length != torn.where((t) => t).length;
}
