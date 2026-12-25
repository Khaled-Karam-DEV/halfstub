import 'package:flutter/material.dart';

import '../data/cloud.dart';
import '../data/cupboard.dart';
import '../data/desk.dart';
import '../domain/guest_list.dart';
import '../domain/night.dart';
import 'look.dart';
import 'parts.dart';
import 'sheet.dart';
import 'start_page.dart';
import 'tickets_page.dart';
import 'words.dart';

class NewEveningPage extends StatefulWidget {
  const NewEveningPage({required this.cupboard, this.cloud, super.key});
  final Cupboard cupboard;
  final Cloud? cloud;
  @override
  State<NewEveningPage> createState() => _NewEveningPageState();
}

class _NewEveningPageState extends State<NewEveningPage> {
  final _title = TextEditingController(), _venue = TextEditingController(), _guests = TextEditingController();
  late DateTime _at = _tonight();
  String _roll = 'red';
  GuestList _list = GuestList.read('');
  bool _tried = false, _busy = false;
  String? _failed;

  static DateTime _tonight() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day, 19, 30);
  }

  /// Starts with another colour than the last evening has.
  @override
  void initState() {
    super.initState();
    widget.cupboard.all().then((all) {
      if (!mounted || all.isEmpty) return;
      final names = rolls.keys.toList(), last = names.indexOf(all.last.night.roll);
      setState(() => _roll = names[(last + 1) % names.length]);
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _title.dispose();
    _venue.dispose();
    _guests.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: DateTime(now.year + 3),
    );
    if (d != null && mounted) setState(() => _at = DateTime(d.year, d.month, d.day, _at.hour, _at.minute));
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (t != null && mounted) setState(() => _at = DateTime(_at.year, _at.month, _at.day, t.hour, t.minute));
  }

  String? _wrong(TextEditingController c, int most, String empty) {
    final n = sizeOf(c.text.trim());
    return !_tried ? null : (n == 0 ? empty : (n > most ? 'Longer than $most letters' : null));
  }

  bool get _good =>
      _title.text.trim().isNotEmpty &&
      _venue.text.trim().isNotEmpty &&
      sizeOf(_title.text.trim()) <= Limits.title &&
      sizeOf(_venue.text.trim()) <= Limits.venue &&
      _list.guests.isNotEmpty &&
      _list.problems.isEmpty;

  Future<void> _make() async {
    setState(() => _tried = true);
    if (!_good || _busy) return;
    setState(() {
      _busy = true;
      _failed = null;
    });
    final kept = newKept(
      Night(
        id: newId(),
        title: _title.text.trim(),
        venue: _venue.text.trim(),
        startsAt: _at.toUtc(),
        roll: _roll,
        tickets: _list.tickets(id: newId),
      ),
      'Front',
    );
    try {
      await widget.cupboard.put(kept);
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = 'This phone can’t save. Free some space and try again. What you typed is still here.';
        });
      }
      return;
    }
    if (!mounted) return;
    await Navigator.of(
      context,
    ).pushReplacement(up<void>(TicketsPage(kept: kept, cupboard: widget.cupboard, cloud: widget.cloud)));
  }

  @override
  Widget build(BuildContext context) {
    TextStyle on([double w = 600]) => type(18, colour: Paints.white, weight: w);
    final empty = _guests.text.trim().isEmpty, n = _list.guests.length;
    return PopScope(
      canPop: _busy || [_title, _venue, _guests].every((c) => c.text.trim().isEmpty),
      onPopInvokedWithResult: (gone, _) async {
        if (gone) return;
        final sure = await ask(
          context,
          'Leave without tickets?',
          'What you typed is not kept.',
          yes: 'Leave',
          no: 'Go on',
        );
        if (sure && context.mounted) Navigator.of(context).pop();
      },
      child: Sheet(
        title: 'New evening',
        bottom: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_failed != null) ...[
              Text(_failed!, style: type(16, colour: Paints.alarm, weight: 600, height: 1.3)),
              const SizedBox(height: 8),
            ],
            CardButton(n == 0 ? 'Make the tickets' : 'Make ${many(n, 'ticket')}', onPressed: _busy ? null : _make),
          ],
        ),
        children: [
          TextField(
            controller: _title,
            inputFormatters: const [Fits(Limits.title)],
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            style: on(),
            cursorColor: Paints.white,
            decoration: fieldLook('What is on', error: _wrong(_title, Limits.title, 'This is printed on every ticket')),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _venue,
            inputFormatters: const [Fits(Limits.venue)],
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            style: on(),
            cursorColor: Paints.white,
            decoration: fieldLook('Where', error: _wrong(_venue, Limits.venue, 'The guests have to find it')),
          ),
          const SizedBox(height: 14),
          if (MediaQuery.textScalerOf(context).scale(16) > 21) ...[
            CardButton(day(_at), quiet: true, onPressed: _pickDay),
            const SizedBox(height: 8),
            CardButton(clock(_at), quiet: true, onPressed: _pickTime),
          ] else
            Row(
              children: [
                Expanded(flex: 2, child: CardButton(day(_at), quiet: true, onPressed: _pickDay)),
                const SizedBox(width: 8),
                Expanded(child: CardButton(clock(_at), quiet: true, onPressed: _pickTime)),
              ],
            ),
          const SizedBox(height: 22),
          Text('The colour of the roll', style: on()),
          const SizedBox(height: 2),
          Text(
            'Take another one than last night. A wrong ticket is then seen from far away.',
            style: type(15.5, colour: Paints.quiet, weight: 450, height: 1.3),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final (i, r) in rolls.keys.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: r == _roll,
                    label: r,
                    child: InkWell(
                      onTap: () => setState(() => _roll = r),
                      child: Container(
                        height: 52,
                        decoration: BoxDecoration(
                          color: rollColour(r),
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: r == _roll ? Paints.white : Colors.transparent, width: 4),
                        ),
                        child: r == _roll ? const Icon(Icons.check, color: Paints.ink, size: 26) : null,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 22),
          TextField(
            controller: _guests,
            onChanged: (s) => setState(() => _list = GuestList.read(s)),
            minLines: 6,
            maxLines: 12,
            keyboardType: TextInputType.multiline,
            style: type(17, colour: Paints.white, weight: 500, height: 1.4),
            cursorColor: Paints.white,
            decoration: fieldLook(
              'Guests, one on each line',
              hint: 'Noor Haddad, C14\nTobias Brandt, C15',
              error: _tried && empty ? 'Paste or type at least one guest' : null,
            ).copyWith(alignLabelWithHint: true, floatingLabelBehavior: FloatingLabelBehavior.always),
          ),
          const SizedBox(height: 10),
          if (_list.problems.isEmpty)
            Text(
              empty ? 'A name, a comma, and a seat. Without seats, only names.' : many(n, 'guest'),
              style: type(16, colour: Paints.quiet, weight: 500),
            )
          else
            Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final p in _list.problems.take(8))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(p, style: type(16, colour: Paints.alarm, weight: 600, height: 1.3)),
                    ),
                  if (_list.problems.length > 8)
                    Text(
                      'and ${many(_list.problems.length - 8, 'more line')}',
                      style: type(16, colour: Paints.alarm, weight: 600),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
