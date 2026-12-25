import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/cloud.dart';
import '../data/cupboard.dart';
import '../data/open_door.dart';
import 'demo_page.dart';
import 'look.dart';
import 'parts.dart';
import 'real_door_page.dart';
import 'start_page.dart';
import 'words.dart';

/// All tickets of one evening, to hand out.
class TicketsPage extends StatefulWidget {
  const TicketsPage({required this.kept, required this.cupboard, this.cloud, super.key});
  final Kept kept;
  final Cupboard cupboard;
  final Cloud? cloud;
  @override
  State<TicketsPage> createState() => _TicketsPageState();
}

class _TicketsPageState extends State<TicketsPage> {
  bool _copied = false, _busy = false;
  String? _far;

  /// The server, when this phone may decide there about the evening.
  Cloud? get _mine => widget.kept.isKeeper && !widget.kept.visitor ? widget.cloud : null;

  Future<void> _copy() async {
    final n = widget.kept.night;
    await Clipboard.setData(
      ClipboardData(
        text: ['Name\tSeat\tCode', for (final t in n.tickets) '${t.guest}\t${t.seat}\t${t.code}'].join('\n'),
      ),
    );
    if (mounted) setState(() => _copied = true);
  }

  /// Each time a new one: the old code stops working.
  Future<void> _doorCode() async {
    final night = widget.kept.night;
    setState(() => _far = 'Asking the server');
    String said;
    try {
      final code = await newDoorCode(_mine!, night, widget.kept.door);
      said =
          'Door code: ${spaced(code)}. It lets a phone anywhere see the guests and tear tickets. Older codes no longer work.';
    } on CloudSaysNo {
      said = 'Only the phone that made this evening can make a door code.';
    } on Exception {
      said = 'No internet. A door code needs it.';
    }
    if (mounted) setState(() => _far = said);
  }

  Future<void> _openDoor() async {
    if (_busy) return;
    _busy = true;
    // The port may have changed since this page was opened.
    final now = (await widget.cupboard.all()).where((k) => k.night.id == widget.kept.night.id).firstOrNull;
    final door = await OpenDoor.open(now ?? widget.kept, widget.cupboard, link: !kIsWeb, cloud: widget.cloud);
    _busy = false;
    if (!mounted) return door.close();
    await Navigator.of(context).pushReplacement(up<void>(RealDoorPage(door: door)));
  }

  Future<void> _remove() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Paints.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        title: Text('Remove this evening?', style: type(24, width: 85, weight: 800)),
        content: Text(
          'The names, the tickets and who came in are deleted from this phone${_mine == null ? '' : ' and from the server'}. This can’t be undone.',
          style: type(17, weight: 450, height: 1.35),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Keep it', style: type(17, weight: 700)),
          ),
          CardButton('Remove', dark: true, onPressed: () => Navigator.of(context).pop(true)),
        ],
      ),
    );
    if (sure != true) return;
    try {
      if (_mine case final Cloud c) await c.ask('remove_night', {'night_id': widget.kept.night.id});
    } on Exception {
      if (mounted) setState(() => _far = 'No internet, so it can’t be removed from the server. Try again later.');
      return;
    }
    await widget.cupboard.remove(widget.kept.night.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final night = widget.kept.night;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(4, 8, Gap.page, 16),
                  sliver: SliverList.list(
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          tooltip: 'Back',
                          color: Paints.white,
                          icon: const Icon(Icons.arrow_back),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              night.title,
                              style: type(34, width: 85, weight: 850, colour: Paints.white, height: 1.05),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${nightLine(night)}. ${many(night.tickets.length, 'ticket')}.',
                              style: type(16.5, colour: Paints.quiet, weight: 450, height: 1.3),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                CardButton('Open the door', onPressed: _openDoor),
                                CardButton(_copied ? 'Copied' : 'Copy names and codes', quiet: true, onPressed: _copy),
                                if (_mine != null)
                                  CardButton('Door code for a phone elsewhere', quiet: true, onPressed: _doorCode),
                                CardButton('Remove', quiet: true, onPressed: _remove),
                              ],
                            ),
                            if (_far != null) ...[
                              const SizedBox(height: 12),
                              Semantics(
                                liveRegion: true,
                                child: SelectableText(
                                  _far!,
                                  style: type(17, colour: Paints.white, weight: 600, height: 1.35),
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            Text(
                              'Send each guest a picture of their ticket, or only the code. A printed code works too.',
                              style: type(16, colour: Paints.quiet, weight: 450, height: 1.35),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, 32),
                  sliver: SliverLayoutBuilder(
                    builder: (context, size) {
                      final across = max(1, (size.crossAxisExtent + 12) ~/ 232),
                          wide = (size.crossAxisExtent + 12) / across - 12;
                      final text = MediaQuery.textScalerOf(context).scale(16) / 16;
                      return SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: across,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          mainAxisExtent: min(wide, 300) + 96 * text,
                        ),
                        itemCount: night.tickets.length,
                        itemBuilder: (_, i) => Center(
                          child: SizedBox(
                            width: min(wide, 300),
                            child: HeldTicket((night: night, ticket: night.tickets[i])),
                          ),
                        ),
                      );
                    },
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
