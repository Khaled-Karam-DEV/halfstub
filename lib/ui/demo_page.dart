import 'dart:math';

import 'package:flutter/material.dart';

import '../data/demo_hall.dart';
import '../data/desk.dart';
import '../domain/night.dart';
import 'door_phone.dart';
import 'look.dart';
import 'parts.dart';
import 'words.dart';

/// An invented evening. Wide: both doors, and one ticket between them. Narrow: one door at a time.
class DemoPage extends StatefulWidget {
  const DemoPage({this.hall, this.onLeave, super.key});
  final Future<DemoHall>? hall;
  final VoidCallback? onLeave;
  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  DemoHall? _hall;
  final _front = GlobalKey<DoorPhoneState>(), _side = GlobalKey<DoorPhoneState>();
  bool _atSide = false;

  @override
  void initState() {
    super.initState();
    (widget.hall ?? DemoHall.open()).then((h) => mounted ? setState(() => _hall = h) : h.dispose());
  }

  @override
  void dispose() {
    _hall?.dispose();
    super.dispose();
  }

  void _holdUp({required bool side}) => (side ? _side : _front).currentState?.scan(_hall!.held.ticket.code);

  @override
  Widget build(BuildContext context) {
    final hall = _hall;
    if (hall == null) return const Scaffold();
    return LayoutBuilder(
      builder: (context, size) =>
          size.maxWidth >= 960 && size.maxHeight >= 560 ? _wide(context, hall, size.biggest) : _narrow(context, hall),
    );
  }

  Widget _phone(DemoHall hall, {required bool side, required bool wide}) {
    final desk = side ? hall.side : hall.front;
    return DoorPhone(
      key: side ? _side : _front,
      desk: desk,
      onLeave: wide ? null : widget.onLeave,
      window: (context, _) => _Outside(
        hall,
        desk: desk,
        onHold: () => _holdUp(side: side),
        small: wide,
      ),
      doors: (context) => _DemoDoors(hall, desk: desk),
    );
  }

  Widget _narrow(BuildContext context, DemoHall hall) => Material(
    color: Paints.dusk,
    child: SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: Row(
              children: [
                for (final s in [false, true])
                  Expanded(
                    child: Semantics(
                      selected: s == _atSide,
                      child: TextButton(
                        onPressed: () => setState(() => _atSide = s),
                        style: ButtonStyle(
                          minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
                          backgroundColor: WidgetStatePropertyAll(s == _atSide ? Paints.ground : Colors.transparent),
                          shape: const WidgetStatePropertyAll(
                            RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(4))),
                          ),
                        ),
                        child: Text(
                          s ? 'Side door' : 'Front door',
                          style: type(
                            16,
                            weight: s == _atSide ? 750 : 500,
                            colour: s == _atSide ? Paints.white : Paints.quiet,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: IndexedStack(
                index: _atSide ? 1 : 0,
                sizing: StackFit.expand,
                children: [
                  for (final s in [false, true])
                    ExcludeFocus(
                      excluding: s != _atSide,
                      child: _phone(hall, side: s, wide: false),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _wide(BuildContext context, DemoHall hall, Size size) {
    final tall = min(size.height - 48, 860.0), across = min(tall * .485, (size.width - 48 * 2 - 300) / 2);
    Widget phone({required bool side}) => SizedBox(
      width: across,
      height: tall,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: const Color(0xFF070A1C), width: 8),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(size: Size(across - 16, tall - 16), padding: EdgeInsets.zero),
              child: _phone(hall, side: side, wide: true),
            ),
          ),
        ),
      ),
    );
    return Material(
      color: Paints.dusk,
      child: Center(
        child: SizedBox(
          width: min(size.width, across * 2 + 420),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                children: [
                  Semantics(container: true, label: 'Phone at the front door', child: phone(side: false)),
                  Expanded(
                    child: _Between(hall, tall: tall, onHold: _holdUp, onOwn: widget.onLeave),
                  ),
                  Semantics(container: true, label: 'Phone at the side door', child: phone(side: true)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The table between the two doors.
class _Between extends StatelessWidget {
  const _Between(this.hall, {required this.tall, required this.onHold, this.onOwn});
  final VoidCallback? onOwn;
  final DemoHall hall;
  final double tall;
  final void Function({required bool side}) onHold;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: tall,
    child: ListenableBuilder(
      listenable: Listenable.merge([hall, hall.front, hall.side]),
      builder: (context, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            Text('Halfstub', style: type(40, width: 110, weight: 850, colour: Paints.white, height: 1)),
            const SizedBox(height: 8),
            Text(
              'One ticket, two doors. Hold it up at one, then at the other. The evening and its guests are invented.',
              style: type(16, colour: Paints.quiet, weight: 450, height: 1.35),
            ),
            if (onOwn != null) ...[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextLink('Make your own evening', onPressed: onOwn!),
              ),
            ],
            const Spacer(),
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 250, maxHeight: tall * .42),
                child: HeldTicket(hall.held),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: CardButton('Front door', onPressed: () => onHold(side: false))),
                const SizedBox(width: 8),
                Expanded(child: CardButton('Side door', onPressed: () => onHold(side: true))),
              ],
            ),
            const SizedBox(height: 8),
            CardButton('Another guest', quiet: true, onPressed: hall.nextGuest),
            const Spacer(),
            SizedBox(
              height: 60 + 92,
              child: Column(
                children: [
                  SizedBox(
                    height: 60,
                    width: double.infinity,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        Positioned(
                          left: -32,
                          right: -32,
                          top: 0,
                          bottom: 0,
                          child: CustomPaint(painter: _CablePainter(cut: hall.isCut)),
                        ),
                        CutSwitch(hall),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    hall.isCut
                        ? 'The doors can’t hear each other. Try the same ticket at both, then join the line again.'
                        : 'The doors hear each other, without internet.',
                    textAlign: TextAlign.center,
                    style: type(15, colour: Paints.quiet, weight: 450, height: 1.3),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class CutSwitch extends StatelessWidget {
  const CutSwitch(this.hall, {super.key});
  final DemoHall hall;
  @override
  Widget build(BuildContext context) =>
      CardButton(hall.isCut ? 'Join the line' : 'Cut the line', onPressed: () => hall.cut(off: !hall.isCut));
}

class _CablePainter extends CustomPainter {
  const _CablePainter({required this.cut});
  final bool cut;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = cut ? Paints.alarm : Paints.quiet
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    final y = size.height / 2, w = size.width, end = w / 2 - 84;
    if (!cut) {
      canvas.drawLine(Offset(0, y), Offset(w, y), p);
      return;
    }
    // Both ends hang down where the line was cut.
    for (final (from, way) in [(0.0, 1.0), (w, -1.0)]) {
      canvas.drawPath(
        Path()
          ..moveTo(from, y)
          ..cubicTo(from + end * .5 * way, y, from + end * .8 * way, y, from + end * .82 * way, y + 30),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_CablePainter old) => old.cut != cut;
}

/// The paper ticket in the hand of a guest.
class HeldTicket extends StatelessWidget {
  const HeldTicket(this.held, {super.key});
  final ({Night night, Ticket ticket}) held;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: ColoredBox(
      color: Paints.white,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: rollColour(held.night.roll),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(
                '${weekday(held.night.startsAt)}, ${clock(held.night.startsAt)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type(15, width: 80, weight: 700),
              ),
            ),
          ),
          Flexible(
            child: Center(heightFactor: 1, child: QrPicture(held.ticket.code, label: 'Code ${held.ticket.code}')),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        held.ticket.guest,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type(17, width: 80, weight: 700),
                      ),
                      Text(spaced(held.ticket.code), maxLines: 1, style: type(14, width: 90, weight: 500)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 130),
                  child: Seat(held.ticket.seat, style: type(22, width: 85, weight: 850)),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Four corners the size of a ticket: this is where to hold it.
class _AimPainter extends CustomPainter {
  const _AimPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final w = min(size.width - 48, (size.height - 48) * .78), h = min(size.height - 48, w * 1.28);
    if (w < 60) return;
    final box = Rect.fromCenter(center: size.center(Offset.zero), width: w, height: h);
    final p = Paint()
      ..color = Paints.line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    for (final (corner, x, y) in [
      (box.topLeft, 1, 1),
      (box.topRight, -1, 1),
      (box.bottomLeft, 1, -1),
      (box.bottomRight, -1, -1),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(corner.dx, corner.dy + 36 * y)
          ..lineTo(corner.dx, corner.dy)
          ..lineTo(corner.dx + 36 * x, corner.dy),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_AimPainter old) => false;
}

/// What the camera of a demo phone sees.
class _Outside extends StatelessWidget {
  const _Outside(this.hall, {required this.desk, required this.onHold, required this.small});
  final DemoHall hall;
  final Desk desk;
  final VoidCallback onHold;
  final bool small;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([hall, desk]),
    builder: (context, _) {
      if (small) {
        return CustomPaint(
          painter: const _AimPainter(),
          child: Center(
            child: Text(
              'Hold a ticket\nup here',
              textAlign: TextAlign.center,
              style: type(20, colour: Paints.quiet, weight: 550),
            ),
          ),
        );
      }
      final large = MediaQuery.textScalerOf(context).scale(16) > 21;
      final scan = CardButton('Scan', onPressed: onHold);
      final other = CardButton('Another guest', quiet: true, onPressed: hall.nextGuest);
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Center(
                // Paper does not follow the settings of the phone, so it is only fitted in.
                child: large
                    ? FittedBox(
                        child: SizedBox(width: 260, child: MediaQuery.withNoTextScaling(child: HeldTicket(hall.held))),
                      )
                    : ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: HeldTicket(hall.held)),
              ),
            ),
            const SizedBox(height: 10),
            if (large) ...[
              scan,
              const SizedBox(height: 8),
              other,
            ] else
              Row(
                children: [
                  // As wide as its word at least: on a narrow phone a third of the row broke it in two.
                  ConstrainedBox(
                    constraints: BoxConstraints(minWidth: MediaQuery.sizeOf(context).width * .24),
                    child: scan,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: other),
                ],
              ),
          ],
        ),
      );
    },
  );
}

class _DemoDoors extends StatelessWidget {
  const _DemoDoors(this.hall, {required this.desk});
  final DemoHall hall;
  final Desk desk;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([hall, desk]),
    builder: (context, _) => ListView(
      padding: const EdgeInsets.fromLTRB(Gap.page + 4, 24, Gap.page + 4, 24),
      children: [
        DoorList(desk),
        const SizedBox(height: 24),
        Text(
          'In the demo both doors are in this window. In the Android app a second phone joins by reading a code from the first one, over Wi-Fi or a hotspot.',
          style: type(17, colour: Paints.white, weight: 450, height: 1.35),
        ),
        const SizedBox(height: 20),
        CutSwitch(hall),
      ],
    ),
  );
}

/// The doors that hear each other now.
class DoorList extends StatelessWidget {
  const DoorList(this.desk, {super.key});
  final Desk desk;
  @override
  Widget build(BuildContext context) {
    final doors = desk.doors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Heading(doors.length == 1 ? 'This door is on its own' : '${doors.length} doors agree'),
        const SizedBox(height: 12),
        for (final (i, d) in doors.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Text(doorName(d), style: type(18, colour: Paints.white, weight: 650)),
                  Text(
                    [
                      if (d == desk.door) 'This phone',
                      if (i == 0 && desk.standing != Standing.alone) 'keeps the box',
                    ].join(', '),
                    style: type(15, colour: Paints.quiet, weight: 450),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
