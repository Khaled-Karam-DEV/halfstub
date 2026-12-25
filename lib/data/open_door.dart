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

  static Future<OpenDoor> open(Kept kept, Cupboard cupboard, {bool link = true, Cloud? cloud}) async {
    if (!kept.isKeeper) {
      final desk = await DoorDesk.reopen(
        night: kept.night,
        others: kept.others,
        dial: () => callBox(kept.invite!),
        door: kept.door,
        phone: await cupboard.phone(),
        shelf: cupboard.shelf(kept.night.id),
      );
      return OpenDoor._(desk, kept, cupboard, null);
    }
    final desk = await KeeperDesk.open(
      night: kept.night,
      others: kept.others,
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
    final mine = {for (final k in await cupboard.all()) k.night.id: k};
    final desk = await DoorDesk.join(
      dial: () => callBox(invite),
      door: door,
      phone: await cupboard.phone(),
      shelf: (Night night, List<Night> others) async {
        if (mine[night.id]?.isKeeper ?? false) throw const ThisIsTheBox();
        kept = Kept(night: night, door: door, others: others, invite: invite);
        await cupboard.put(kept);
        return cupboard.shelf(night.id);
      },
    );
    return OpenDoor._(desk, kept, cupboard, null);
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

  Future<void> close() async {
    server?.dispose();
    desk.dispose();
    await _server?.close();
  }
}

class ThisIsTheBox implements Exception {
  const ThisIsTheBox();
}
