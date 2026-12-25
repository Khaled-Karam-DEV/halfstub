import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/cloud.dart';
import '../data/cupboard.dart';
import '../data/desk.dart';
import '../data/open_door.dart';
import '../data/shelf.dart';
import '../domain/night.dart';
import '../link/invite.dart';
import 'camera_window.dart';
import 'look.dart';
import 'parts.dart';
import 'sheet.dart';

/// Reads the code on the box phone. With [again] the same evening is found at a new place.
class JoinPage extends StatefulWidget {
  const JoinPage({required this.cupboard, this.cloud, this.again, this.window, this.join = OpenDoor.join, super.key});
  final Cupboard cupboard;
  final Cloud? cloud;
  final OpenDoor? again;

  /// For tests: something else than the camera.
  final Widget Function(ValueChanged<String> onRead)? window;
  final Future<OpenDoor> Function(Invite invite, String door, Cupboard cupboard) join;
  @override
  State<JoinPage> createState() => _JoinPageState();
}

class _JoinPageState extends State<JoinPage> {
  final _door = TextEditingController(text: 'Side'), _code = TextEditingController();
  bool _busy = false;
  String? _said;

  /// Read already, and only waiting for a name that is free. The camera would join with half a name.
  Invite? _held;

  @override
  void dispose() {
    _door.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (!mounted) return;
    text == null || text.isEmpty ? setState(() => _said = 'Nothing was copied yet.') : _read(text, fresh: true);
  }

  void _read(String code, {bool fresh = false}) {
    if (_busy || (_held != null && !fresh)) return;
    final invite = Invite.read(code.trim());
    if (invite == null) {
      setState(() => _said = 'That is not the code of a door. On the first phone open the evening, then Doors.');
      return;
    }
    if (_door.text.trim().isEmpty) {
      setState(() => _said = 'Give this door a name first.');
      return;
    }
    unawaited(_join(invite));
  }

  /// For a phone far away from the first one: over the internet, with the door code.
  Future<void> _joinFar() async {
    if (_code.text.trim().isEmpty || _door.text.trim().isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _said = null;
    });
    OpenDoor? door;
    String? said;
    try {
      final kept = await joinByCode(widget.cloud!, _code.text, _door.text.trim(), widget.cupboard);
      door = await OpenDoor.open(kept, widget.cupboard, cloud: widget.cloud);
    } on CloudSaysNo catch (e) {
      said = switch (e.why) {
        'code' => 'No evening has this door code. Codes change when the organiser makes a new one.',
        'wait' => 'Too many wrong codes. Try again in an hour.',
        'full' => 'This evening has as many doors as it can have.',
        _ => 'The server did not accept this.',
      };
    } on CantSave {
      said = 'This phone can’t save. Free some space on it, or use another phone.';
    } on Object {
      said = 'No internet. A phone next to the first one can join without it, with the code above.';
    }
    if (!mounted) return unawaited(door?.close());
    if (door != null) return Navigator.of(context).pop(door);
    setState(() {
      _busy = false;
      _said = said;
    });
  }

  Future<void> _join(Invite invite) async {
    setState(() {
      _busy = true;
      _said = null;
    });
    OpenDoor? door;
    String? said;
    Invite? again;
    try {
      if (widget.again case final OpenDoor old) {
        await old.joinAgain(invite);
        if (mounted) Navigator.of(context).pop();
        return;
      }
      door = await widget.join(invite, _door.text.trim(), widget.cupboard);
    } on BoxFull {
      said = 'Eight doors is the most, and all eight are there.';
    } on NameTaken {
      final name = _door.text.trim();
      said = 'Another door is called $name already. Give this one its own name.';
      _door.text = nextName(name);
      again = invite;
    } on ThisIsTheBox {
      said = 'This phone already keeps the box of that evening. Open it from the first page.';
    } on CantSave {
      said = 'This phone can’t save. Free some space on it, or use another phone.';
    } on Object {
      said =
          'The other phone did not answer. Both have to be in the same Wi-Fi, and many guest networks keep phones '
          'apart. A hotspot on one of the two always works.';
    }
    if (!mounted) return unawaited(door?.close());
    if (door != null) return Navigator.of(context).pop(door);
    setState(() {
      _busy = false;
      _said = said;
      _held = again;
    });
  }

  @override
  Widget build(BuildContext context) => Sheet(
    title: widget.again == null ? 'Join as another door' : 'Find the box again',
    bottom: CardButton('Paste a copied code', quiet: true, onPressed: _busy ? null : _paste),
    children: [
      Text(
        'On the first phone open the evening, then Doors. Hold this phone over the code there.',
        style: type(17, colour: Paints.white, weight: 450, height: 1.35),
      ),
      const SizedBox(height: 16),
      if (widget.again == null) ...[
        TextField(
          controller: _door,
          inputFormatters: const [Fits(Limits.door)],
          textCapitalization: TextCapitalization.words,
          style: type(18, colour: Paints.white, weight: 600),
          cursorColor: Paints.white,
          decoration: fieldLook('Name of this door'),
        ),
        const SizedBox(height: 16),
      ],
      ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: SizedBox(
          height: 300,
          child: ColoredBox(
            color: Paints.dusk,
            child: _busy
                ? Center(
                    child: Text('Calling the first phone', style: type(18, colour: Paints.white)),
                  )
                : _held != null
                ? Center(
                    child: CardButton(
                      'Join with this name',
                      onPressed: () => _door.text.trim().isEmpty ? null : _join(_held!),
                    ),
                  )
                : (widget.window?.call(_read) ?? CameraWindow(onRead: _read)),
          ),
        ),
      ),
      if (widget.cloud != null && widget.again == null) ...[
        const SizedBox(height: 20),
        Text(
          'Is the first phone somewhere else? Ask the organiser for the door code.',
          style: type(17, colour: Paints.white, weight: 450, height: 1.35),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _code,
                maxLength: 40,
                autocorrect: false,
                textCapitalization: TextCapitalization.characters,
                onSubmitted: (_) => _joinFar(),
                style: type(18, colour: Paints.white, weight: 600),
                cursorColor: Paints.white,
                decoration: fieldLook('Door code'),
              ),
            ),
            const SizedBox(width: 8),
            CardButton('Join', onPressed: _busy ? null : _joinFar),
          ],
        ),
      ],
      if (_said != null) ...[
        const SizedBox(height: 16),
        Semantics(
          liveRegion: true,
          child: Text(_said!, style: type(17, colour: Paints.alarm, weight: 600, height: 1.35)),
        ),
      ],
    ],
  );
}

/// Side, Side 2, Side 3
String nextName(String name) {
  final m = RegExp(r'^(.*) (\d{1,2})$').firstMatch(name), n = m == null ? 2 : int.parse(m[2]!) + 1;
  return '${startOf(m?[1] ?? name, Limits.door - ' $n'.length)} $n';
}
