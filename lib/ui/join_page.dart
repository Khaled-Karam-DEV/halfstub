import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  const JoinPage({required this.cupboard, this.again, this.window, super.key});
  final Cupboard cupboard;
  final OpenDoor? again;

  /// For tests: something else than the camera.
  final Widget Function(ValueChanged<String> onRead)? window;
  @override
  State<JoinPage> createState() => _JoinPageState();
}

class _JoinPageState extends State<JoinPage> {
  final _door = TextEditingController(text: 'Side');
  bool _busy = false;
  String? _said;

  @override
  void dispose() {
    _door.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (!mounted) return;
    text == null || text.isEmpty ? setState(() => _said = 'Nothing was copied yet.') : _read(text);
  }

  void _read(String code) {
    if (_busy) return;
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

  Future<void> _join(Invite invite) async {
    setState(() {
      _busy = true;
      _said = null;
    });
    OpenDoor? door;
    String? said;
    try {
      if (widget.again case final OpenDoor old) {
        await old.joinAgain(invite);
        if (mounted) Navigator.of(context).pop();
        return;
      }
      door = await OpenDoor.join(invite, _door.text.trim(), widget.cupboard);
    } on BoxFull {
      said = 'Eight doors is the most, and all eight are there.';
    } on ThisIsTheBox {
      said = 'This phone already keeps the box of that evening. Open it from the first page.';
    } on CantSave {
      said = 'This phone can’t save. Free some space on it, or use another phone.';
    } on Exception {
      said =
          'The other phone did not answer. Both have to be in the same Wi-Fi, and many guest networks keep phones '
          'apart. A hotspot on one of the two always works.';
    }
    if (!mounted) return unawaited(door?.close());
    if (door != null) return Navigator.of(context).pop(door);
    setState(() {
      _busy = false;
      _said = said;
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
          maxLength: Limits.door,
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
                : (widget.window?.call(_read) ?? CameraWindow(onRead: _read)),
          ),
        ),
      ),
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
