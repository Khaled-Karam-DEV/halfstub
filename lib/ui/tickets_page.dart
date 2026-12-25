import 'dart:io' show FileSystemException;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/cloud.dart';
import '../data/cupboard.dart';
import '../data/desk.dart';
import '../data/open_door.dart';
import '../domain/box.dart';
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
    if (_busy) return;
    final night = widget.kept.night;
    setState(() {
      _busy = true;
      _far = 'Asking the server';
    });
    String? said;
    try {
      final code = await newDoorCode(
        _mine!,
        night,
        widget.kept.door,
        sure: () async =>
            mounted &&
            await ask(
              context,
              'Make a new door code?',
              'This cuts off every phone that joined with an older code. It has to join again with the new one.',
              yes: 'New code',
              no: 'Leave it',
            ),
      );
      said = code == null
          ? null
          : 'Door code: ${spaced(code)}. It lets a phone anywhere see the guests and tear tickets. Older codes no longer work.';
    } on CloudSaysNo catch (e) {
      said = switch (e.why) {
        'not_yours' => 'Only the phone that made this evening can make a door code.',
        'too_many' => 'The server has as many evenings of yours as it can keep. Remove an old one first.',
        _ => 'The server does not take this evening.',
      };
    } on Object {
      said = 'No internet. A door code needs it.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _far = said;
    });
  }

  Future<void> _openDoor() async {
    if (_busy) return;
    _busy = true;
    final OpenDoor door;
    try {
      // The port may have changed since this page was opened.
      final now = (await widget.cupboard.all()).where((k) => k.night.id == widget.kept.night.id).firstOrNull;
      door = await OpenDoor.open(now ?? widget.kept, widget.cupboard, link: !kIsWeb, cloud: widget.cloud);
    } on Object {
      if (mounted) setState(() => _far = 'This evening could not be opened. Close the app and open it again.');
      return;
    } finally {
      _busy = false;
    }
    if (!mounted) return door.close();
    await Navigator.of(context).pushReplacement(up<void>(RealDoorPage(door: door)));
  }

  /// Tickets this door tore while it was alone. Nobody else has them.
  /// A far phone has a box of its own, so there the server has to say what it has. Without an answer: the ones of this door.
  Future<({int count, bool sure})> _onlyHere() async {
    final k = widget.kept, box = StubBox(k.night);
    if (k.isKeeper && !k.visitor) return (count: 0, sure: true);
    final mine = Desk.restore(box, await widget.cupboard.shelf(k.night.id).read());
    if (!k.isKeeper) return (count: mine.length, sure: true);
    final cloud = widget.cloud,
        n = cloud == null ? null : await unsent(cloud, box).timeout(const Duration(seconds: 3), onTimeout: () => null);
    return n == null ? (count: box.tears.where((t) => t.door == k.door).length, sure: false) : (count: n, sure: true);
  }

  Future<void> _remove() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      if (widget.kept.visitor) _far = 'Asking the server what it has';
    });
    final (:count, :sure) = await _onlyHere().whenComplete(() => _busy = false);
    if (!mounted) return;
    if (widget.kept.visitor) setState(() => _far = null);
    final lost = switch ((count, sure)) {
      (0, _) => '',
      (_, true) =>
        '${many(count, 'ticket')} torn here ${count == 1 ? 'is' : 'are'} not shared with the other doors yet, and would be lost. ',
      _ => 'The other doors may not know ${many(count, 'ticket')} torn here yet, and that would be lost. ',
    };
    final yes = await ask(
      context,
      'Remove this evening?',
      '$lost'
          'The names, the tickets and who came in are deleted from this phone${_mine == null ? '' : ' and from the server'}. This can’t be undone.',
      yes: 'Remove',
      no: 'Keep it',
    );
    if (!yes || _busy) return;
    _busy = true;
    try {
      if (_mine case final Cloud c) await removeNight(c, widget.kept.night.id);
      await widget.cupboard.remove(widget.kept.night.id);
      if (mounted) Navigator.of(context).pop();
    } on NotTheMaker {
      if (!mounted) return;
      final here = await ask(
        context,
        'Remove it only here?',
        'The server does not know this phone as the maker any more, so the names there can’t be removed from here.',
        yes: 'Only here',
        no: 'Keep it',
      );
      if (!here) return;
      await widget.cupboard.remove(widget.kept.night.id);
      if (mounted) Navigator.of(context).pop();
    } on CloudSaysNo {
      if (mounted) setState(() => _far = 'The server did not accept this, so the evening is still here and there.');
    } on FileSystemException {
      if (mounted) setState(() => _far = 'This phone could not delete it. Try again.');
    } on Object {
      if (mounted) setState(() => _far = 'No internet, so it can’t be removed from the server. Try again later.');
    } finally {
      _busy = false;
    }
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
                            Heading(night.title),
                            const SizedBox(height: 6),
                            Text(
                              '${nightLine(night.poster)}. ${many(night.tickets.length, 'ticket')}.',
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
