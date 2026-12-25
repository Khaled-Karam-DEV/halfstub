import 'package:flutter/material.dart';

import '../data/desk.dart';
import '../domain/night.dart';
import 'look.dart';
import 'parts.dart';
import 'words.dart';

/// For the guest who left the ticket at home.
class GuestsView extends StatefulWidget {
  const GuestsView({required this.desk, required this.onOpen, super.key});
  final Desk desk;
  final ValueChanged<Ticket> onOpen;
  @override
  State<GuestsView> createState() => _GuestsViewState();
}

class _GuestsViewState extends State<GuestsView> {
  final _find = TextEditingController();
  late final List<Ticket> _all = [...widget.desk.box.night.tickets]
    ..sort((a, b) => plain(a.guest).compareTo(plain(b.guest)));

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final words = plain(_find.text).split(' ').where((w) => w.isNotEmpty).toList();
    final found = [
      for (final t in _all)
        if (words.every((w) => '${plain(t.guest)} ${plain(t.seat)} ${plain(t.code)}'.contains(w))) t,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.page, Gap.page, Gap.page, 8),
          child: TextField(
            controller: _find,
            onChanged: (_) => setState(() {}),
            autocorrect: false,
            maxLength: 80,
            cursorColor: Paints.white,
            style: type(18, colour: Paints.white, weight: 600),
            decoration: fieldLook('Name or seat').copyWith(
              suffixIcon: _find.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      color: Paints.white,
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(_find.clear),
                    ),
            ),
          ),
        ),
        Expanded(
          child: found.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(Gap.page + 8),
                  child: Text(
                    'Nobody called “${_find.text.trim()}” has a ticket for tonight. Try only the last name.',
                    style: type(19, colour: Paints.white, weight: 450, height: 1.35),
                  ),
                )
              : ListView.builder(
                  itemCount: found.length,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  itemBuilder: (context, i) => GuestRow(found[i], desk: widget.desk, onOpen: widget.onOpen),
                ),
        ),
      ],
    );
  }
}

/// Without marks, so that "zoe" finds Zoë.
String plain(String s) {
  const from = 'àáâãäåæçèéêëìíîïñòóôõöøùúûüýÿšžčćđłśźżğışțșřěůąęőű';
  const to = 'aaaaaaaceeeeiiiinoooooouuuuyyszccdlszzgistsreuaeou';
  final out = StringBuffer();
  for (final r in s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim().split('')) {
    final i = from.indexOf(r);
    out.write(i < 0 ? r : to[i]);
  }
  return '$out';
}

class GuestRow extends StatelessWidget {
  const GuestRow(this.ticket, {required this.desk, required this.onOpen, super.key});
  final Ticket ticket;
  final Desk desk;
  final ValueChanged<Ticket> onOpen;

  @override
  Widget build(BuildContext context) {
    final tear = desk.box.tearOf(ticket.id), roll = rollColour(desk.box.night.roll);
    final state = tear == null ? 'Outside' : '${doorName(tear.door)}, ${clock(tear.at)}';
    return TextButton(
      onPressed: () => onOpen(ticket),
      style: ButtonStyle(
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: Gap.page, vertical: 8)),
        overlayColor: WidgetStatePropertyAll(Paints.white.withValues(alpha: .08)),
        shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
        side: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.focused) ? const BorderSide(color: Paints.alarm, width: 3) : null,
        ),
      ),
      child: Row(
        children: [
          // The colour of the roll means in, here and on the page of tonight.
          CustomPaint(
            painter: SmallTicket(roll, torn: tear != null),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 68, minHeight: 44, maxWidth: 110),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    ticket.seat,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type(17, width: 85, weight: 800, colour: tear == null ? Paints.white : Paints.ink),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ticket.guest,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type(18, weight: 650, colour: Paints.white),
                ),
                Text(state, style: type(14.5, weight: 450, colour: Paints.quiet)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// In: a torn ticket in the colour of the roll. Still outside: only its outline.
class SmallTicket extends CustomPainter {
  const SmallTicket(this.roll, {required this.torn});
  final Color roll;
  final bool torn;

  @override
  void paint(Canvas canvas, Size size) {
    if (!torn) {
      canvas.drawRRect(
        RRect.fromRectAndRadius((Offset.zero & size).deflate(.75), const Radius.circular(2)),
        Paint()
          ..color = Paints.quiet
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      return;
    }
    final p = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0);
    for (var x = size.width, i = 0; x > 0; x -= 5, i++) {
      p.lineTo(x, size.height - (i.isEven ? 0 : 3 + i % 3));
    }
    canvas.drawPath(
      p
        ..lineTo(0, size.height)
        ..close(),
      Paint()..color = roll,
    );
  }

  @override
  bool shouldRepaint(SmallTicket old) => old.roll != roll || old.torn != torn;
}
