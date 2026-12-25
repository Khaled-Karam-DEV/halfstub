import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../domain/night.dart';
import '../link/box_server.dart';
import '../link/invite.dart';
import 'cloud.dart';
import 'cupboard.dart';
import 'desk.dart';

/// An evening that is open on a real phone: its desk, and the way in for other phones.
class OpenDoor {
  OpenDoor._(this.desk, this._kept, this.cupboard, this._server, [this.server]);

  /// Where boxes meet that can't reach each other. Null without a server.
  final CloudSync? server;
  final Desk desk;
  final Cupboard cupboard;
  final BoxServer? _server;
  Kept _kept;

  /// The key of the box, on the phone that keeps it.
  Uint8List? get key => _kept.key;

  /// One evening has one desk. Two at a time would each let a ticket in.
  static final _open = <(Cupboard, String), OpenDoor>{};
  (Cupboard, String) get _at => (cupboard, _kept.night.id);

  static Future<OpenDoor> open(Kept kept, Cupboard cupboard, {bool link = true, Cloud? cloud}) async {
    final done = _last.then((_) async {
      // Its page may still be on the way out. Waiting also frees the port, so that the other doors find this phone.
      await _open[(cupboard, kept.night.id)]?.close();
      return _open[(cupboard, kept.night.id)] = await _make(kept, cupboard, link: link, cloud: cloud);
    });
    _last = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  static Future<void> _last = Future.value();

  static Future<OpenDoor> _make(Kept kept, Cupboard cupboard, {required bool link, Cloud? cloud}) async {
    if (!kept.isKeeper) {
      final desk = await DoorDesk.reopen(
        night: kept.night,
        dial: () => callBox(kept.invite!),
        door: kept.door,
        phone: await cupboard.phone(),
        shelf: cupboard.shelf(kept.night.id),
      );
      return OpenDoor._(desk, kept, cupboard, null);
    }
    final desk = await KeeperDesk.open(
      night: kept.night,
      // Looked up each time: an evening made later counts, and a removed one is gone.
      others: [
        for (final k in await cupboard.all())
          if (k.isKeeper && k.night.id != kept.night.id) k.night,
      ],
      door: kept.door,
      shelf: cupboard.shelf(kept.night.id),
    );
    BoxServer? server;
    if (link) {
      try {
        server = await BoxServer.open(key: kept.key!, port: kept.port, onLine: desk.attach);
        // The same place next time, so that the doors find this phone again.
        if (server.port != kept.port) await cupboard.put(kept.copy(port: server.port));
      } on Exception {
        // Without a network there is still a door. The page about the doors says what is missing.
      }
    }
    return OpenDoor._(
      desk,
      kept,
      cupboard,
      server,
      cloud == null ? null : (CloudSync(desk, cloud, maker: !kept.visitor)..start()),
    );
  }

  /// Reads the code of the box phone, gets the evening from it, and keeps it here.
  static Future<OpenDoor> join(Invite invite, String door, Cupboard cupboard) async {
    late Kept kept;
    final all = await cupboard.all(), mine = {for (final k in all) k.night.id: k};
    if (all.any((k) => k.isKeeper && '${k.key}' == '${invite.key}')) throw const ThisIsTheBox();
    final desk = await DoorDesk.join(
      dial: () => callBox(invite),
      door: door,
      phone: await cupboard.phone(),
      shelf: (Night night) async {
        if (mine[night.id]?.isKeeper ?? false) throw const ThisIsTheBox();
        await _open[(cupboard, night.id)]?.close();
        kept = Kept(night: night, door: door, invite: invite);
        await cupboard.put(kept);
        return cupboard.shelf(night.id);
      },
    );
    return _open[(cupboard, kept.night.id)] = OpenDoor._(desk, kept, cupboard, null);
  }

  /// The box phone has another address now. Nothing that was torn here is lost.
  Future<void> joinAgain(Invite invite) async {
    if (desk case final DoorDesk d) {
      _kept = _kept.copy(invite: invite);
      await cupboard.put(_kept);
      d.dialThis(() => callBox(invite));
    }
  }

  /// What the other phones have to read. Null when this phone is on no network.
  Future<Invite?> invite() async {
    final server = _server;
    if (server == null) return null;
    try {
      final at = await nearAddresses();
      return at.isEmpty ? null : Invite(addresses: at.take(8).toList(), port: server.port, key: server.key);
    } on SocketException {
      return null;
    }
  }

  /// Safe to do twice.
  Future<void> close() => _closing ??= _close();
  Future<void>? _closing;

  Future<void> _close() async {
    server?.dispose();
    desk.dispose();
    await _server?.close();
    // A line that is written after the evening was removed would bring its folder back.
    await cupboard.shelf(_kept.night.id).idle();
    if (identical(_open[_at], this)) _open.remove(_at);
  }
}

class ThisIsTheBox implements Exception {
  const ThisIsTheBox();
}
