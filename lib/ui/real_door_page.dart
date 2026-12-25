import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/desk.dart';
import '../data/open_door.dart';
import '../link/invite.dart';
import 'camera_window.dart';
import 'demo_page.dart';
import 'door_phone.dart';
import 'join_page.dart';
import 'look.dart';
import 'parts.dart';
import 'start_page.dart';

/// An evening for real: the camera, and other phones.
class RealDoorPage extends StatefulWidget {
  const RealDoorPage({required this.door, super.key});
  final OpenDoor door;
  @override
  State<RealDoorPage> createState() => _RealDoorPageState();
}

class _RealDoorPageState extends State<RealDoorPage> {
  @override
  void dispose() {
    unawaited(widget.door.close());
    super.dispose();
  }

  /// Without the box every other door is alone, and that is easily done by a hand that only wanted to go back.
  Future<void> _leave() async {
    final desk = widget.door.desk, others = desk is KeeperDesk ? desk.doors.length - 1 : 0;
    if (others > 0) {
      final sure = await ask(
        context,
        'Close the box?',
        others == 1
            ? 'Another door asks this phone about every ticket. It is alone until you open this evening again.'
            : '$others other doors ask this phone about every ticket. Each is alone until you open this evening again.',
        yes: 'Close it',
        no: 'Stay open',
      );
      if (!sure) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Paints.ground,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: DoorPhone(
          desk: widget.door.desk,
          server: widget.door.server,
          onLeave: _leave,
          onBack: _leave,
          window: (_, onRead) => CameraWindow(onRead: onRead),
          doors: (_) => _Doors(widget.door),
        ),
      ),
    ),
  );
}

class _Doors extends StatefulWidget {
  const _Doors(this.door);
  final OpenDoor door;
  @override
  State<_Doors> createState() => _DoorsState();
}

class _DoorsState extends State<_Doors> {
  Invite? _invite;
  bool _looked = false, _copied = false;
  Timer? _again;

  bool get _keeper => widget.door.desk is KeeperDesk;

  @override
  void initState() {
    super.initState();
    if (!_keeper || kIsWeb) return;
    unawaited(_look());
    // A hotspot may be switched on while somebody looks at this page.
    _again = Timer.periodic(const Duration(seconds: 3), (_) => _look());
  }

  Future<void> _look() async {
    final i = await widget.door.invite();
    if (!mounted || (_looked && '$i' == '$_invite')) return;
    setState(() {
      _invite = i;
      _looked = true;
      _copied = false;
    });
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final words = type(17, colour: Paints.white, weight: 450, height: 1.35), invite = _invite;
    return ListenableBuilder(
      listenable: widget.door.desk,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(Gap.page + 4, 24, Gap.page + 4, 24),
        children: [
          DoorList(widget.door.desk),
          const SizedBox(height: 24),
          if (kIsWeb)
            Text('Phones join each other in the Android app. A browser can’t be called by a phone.', style: words)
          else if (!_keeper) ...[
            Text(switch (widget.door.desk) {
              DoorDesk(refused: Refused.full) =>
                'Eight doors is the most, and the box has eight. When one has left, read the code again.',
              DoorDesk(refused: Refused.otherNight) =>
                'The box phone has another evening open. When this one is open there again, read its code again.',
              Desk(standing: Standing.joined) => 'Every ticket is asked at the phone that keeps the box.',
              _ =>
                'The phone that keeps the box does not answer. When it is back, this door joins it by itself. '
                    'If it is in another network now, read its code again.',
            }, style: words),
            const SizedBox(height: 20),
            CardButton(
              'Read the code again',
              quiet: true,
              onPressed: () =>
                  Navigator.of(context).push(up<void>(JoinPage(cupboard: widget.door.cupboard, again: widget.door))),
            ),
          ] else if (!_looked)
            Text('Making the code', style: words)
          else if (invite == null)
            Text(
              'This phone is in no Wi-Fi, so no other phone can find it. Join one, or switch on a hotspot. '
              'It does not need internet.',
              style: words,
            )
          else ...[
            Text('On the second phone choose “Join as another door”, and hold it over this code.', style: words),
            const SizedBox(height: 16),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: QrPicture('$invite', label: 'Code for another door'),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Whoever has this code can see the guests and tear tickets. Show it only to your own people.',
              style: type(15.5, colour: Paints.quiet, weight: 450, height: 1.35),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: TextLink(
                _copied ? 'Copied' : 'Copy the code',
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: '$invite'));
                  if (mounted) setState(() => _copied = true);
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}
