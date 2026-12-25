import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/cloud.dart';
import '../data/cupboard.dart';
import '../data/open_door.dart';
import 'demo_page.dart';
import 'join_page.dart';
import 'look.dart';
import 'new_evening_page.dart';
import 'parts.dart';
import 'real_door_page.dart';
import 'tickets_page.dart';
import 'words.dart';

/// Pages come like card: they slide up, or are simply there when somebody wants no movement.
Route<T> up<T>(Widget page) => PageRouteBuilder<T>(
  transitionDuration: const Duration(milliseconds: 180),
  reverseTransitionDuration: const Duration(milliseconds: 140),
  pageBuilder: (_, _, _) => page,
  transitionsBuilder: (context, run, _, child) => MediaQuery.disableAnimationsOf(context)
      ? child
      : SlideTransition(
          position: run.drive(
            Tween(begin: const Offset(0, 1), end: Offset.zero).chain(CurveTween(curve: Curves.easeOutCubic)),
          ),
          child: child,
        ),
);

/// The evenings on this phone, each as its ticket.
class StartPage extends StatefulWidget {
  const StartPage({required this.cupboard, this.cloud, super.key});
  final Cupboard cupboard;
  final Cloud? cloud;
  @override
  State<StartPage> createState() => _StartPageState();
}

class _StartPageState extends State<StartPage> {
  List<Kept>? _all;
  bool _failed = false, _opening = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final all = await widget.cupboard.all();
      if (!mounted) return;
      setState(() {
        _all = all;
        _failed = false;
      });
    } on Exception {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _go(Widget page) async {
    await Navigator.of(context).push(up<void>(page));
    if (mounted) await _load();
  }

  Future<void> _open(Kept k) async {
    if (_opening) return;
    _opening = true;
    try {
      final door = await OpenDoor.open(k, widget.cupboard, link: !kIsWeb, cloud: widget.cloud);
      if (!mounted) return unawaited(door.close());
      await _go(RealDoorPage(door: door));
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(Gap.page, 28, Gap.page, 16),
                    children: [
                      const Heading('Halfstub', size: 52, width: 110, oneLine: true),
                      const SizedBox(height: 20),
                      _NightCard(
                        title: 'The Lighthouse Keepers',
                        line: 'An invented evening with two doors, to try things out',
                        roll: 'red',
                        onOpen: () => _go(DemoPage(onLeave: () => Navigator.of(context).pop())),
                      ),
                      if (_failed)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            'The evenings on this phone could not be read. Close the app and open it again.',
                            style: type(17, colour: Paints.alarm, weight: 600, height: 1.35),
                          ),
                        ),
                      for (final k in all ?? const <Kept>[])
                        _NightCard(
                          title: k.night.title,
                          line:
                              '${nightLine(k.night.poster)}\n${doorName(k.door)}, ${many(k.night.tickets.length, 'ticket')}',
                          roll: k.night.roll,
                          onOpen: () => _open(k),
                          onTickets: () => _go(TicketsPage(kept: k, cupboard: widget.cupboard, cloud: widget.cloud)),
                        ),
                      if (!widget.cupboard.remembers) ...[
                        const SizedBox(height: 16),
                        Text(
                          'In a browser nothing is kept. An evening you make here is gone when you close the page.',
                          style: type(16, colour: Paints.quiet, weight: 450, height: 1.35),
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.page),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CardButton(
                        'New evening',
                        onPressed: () => _go(NewEveningPage(cupboard: widget.cupboard, cloud: widget.cloud)),
                      ),
                      if (!kIsWeb) ...[
                        const SizedBox(height: 8),
                        CardButton(
                          'Join as another door',
                          quiet: true,
                          onPressed: () async {
                            final door = await Navigator.of(
                              context,
                            ).push(up<OpenDoor>(JoinPage(cupboard: widget.cupboard, cloud: widget.cloud)));
                            if (door != null && mounted) await _go(RealDoorPage(door: door));
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NightCard extends StatelessWidget {
  const _NightCard({required this.title, required this.line, required this.roll, required this.onOpen, this.onTickets});
  final String title, line, roll;
  final VoidCallback onOpen;
  final VoidCallback? onTickets;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Material(
      color: rollColour(roll),
      borderRadius: BorderRadius.circular(3),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: InkWell(
                onTap: onOpen,
                focusColor: Paints.ink.withValues(alpha: .2),
                child: Padding(
                  padding: const EdgeInsets.all(Gap.card),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: type(24, width: 78, weight: 800),
                      ),
                      const SizedBox(height: 4),
                      Text(line, style: type(15.5, width: 78, weight: 500, height: 1.3)),
                    ],
                  ),
                ),
              ),
            ),
            if (onTickets != null) ...[
              const CustomPaint(painter: _SideHoles(), size: Size(8, double.infinity)),
              InkWell(
                onTap: onTickets,
                focusColor: Paints.ink.withValues(alpha: .2),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Center(child: Text('Tickets', style: type(16, width: 80, weight: 700))),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _SideHoles extends CustomPainter {
  const _SideHoles();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Paints.ground;
    for (var y = 7.5; y < size.height; y += 15) {
      canvas.drawCircle(Offset(size.width / 2, y), 3.6, p);
    }
  }

  @override
  bool shouldRepaint(_SideHoles old) => false;
}
