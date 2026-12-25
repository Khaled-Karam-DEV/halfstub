import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../domain/night.dart';
import '../link/invite.dart';
import '../link/line.dart';
import '../link/secret_line.dart';
import 'desk.dart';
import 'file_shelf.dart';
import 'shelf.dart';

/// One evening on this phone, and the part this phone has in it.
class Kept {
  const Kept({
    required this.night,
    required this.door,
    this.others = const [],
    this.key,
    this.port = 0,
    this.invite,
    this.visitor = false,
  });
  final Night night;
  final List<Night> others;
  final String door;

  /// Only on the phone that keeps the box: the key for the other doors, and where they find it.
  final Uint8List? key;
  final int port;

  /// Only on the other phones: how to reach the box.
  final Invite? invite;
  bool get isKeeper => key != null;

  /// This phone got the evening with a door code. It is not this phone's to put on the server, or to take off it.
  final bool visitor;

  Kept copy({int? port, Invite? invite, String? door}) => Kept(
    night: night,
    door: door ?? this.door,
    others: others,
    key: key,
    port: port ?? this.port,
    invite: invite ?? this.invite,
    visitor: visitor,
  );

  Message toJson() => {
    'night': night.toJson(),
    'others': [for (final n in others) n.toJson()],
    'door': door,
    if (key != null) 'key': base64Url.encode(key!),
    'port': port,
    if (invite != null) 'invite': '$invite',
    if (visitor) 'visitor': true,
  };

  static Kept? read(Object? j) {
    if (j case {'night': final Object night, 'door': final String door, 'port': final int port}) {
      final n = Night.read(night), others = j['others'], key = j['key'], invite = j['invite'];
      final box = key is String ? base64Url.decode(key) : null, to = invite is String ? Invite.read(invite) : null;
      if (n == null || (box == null && to == null)) return null;
      return Kept(
        night: n,
        door: door,
        others: [
          if (others is List<Object?>)
            for (final o in others) ?Night.read(o),
        ],
        key: box,
        port: port,
        invite: to,
        visitor: j['visitor'] == true,
      );
    }
    return null;
  }
}

/// What this phone remembers after it was switched off.
abstract interface class Cupboard {
  /// False in a browser: there everything is gone with the page, and the screens say so.
  bool get remembers;
  Future<List<Kept>> all();
  Future<void> put(Kept k);
  Future<void> remove(String night);
  Shelf shelf(String night);

  /// The same for ever on one phone, so that the box knows it when it calls again.
  Future<String> phone();
}

class MemoryCupboard implements Cupboard {
  final _all = <String, Kept>{};
  final _shelves = <String, MemoryShelf>{};
  final _phone = newId();
  @override
  bool get remembers => false;
  @override
  Future<List<Kept>> all() async => [..._all.values];
  @override
  Future<void> put(Kept k) async => _all[k.night.id] = k;
  @override
  Future<void> remove(String night) async {
    _all.remove(night);
    _shelves.remove(night);
  }

  @override
  Shelf shelf(String night) => _shelves[night] ??= MemoryShelf();
  @override
  Future<String> phone() async => _phone;
}

/// A folder for each evening: night.json, and the tears next to it.
class FileCupboard implements Cupboard {
  FileCupboard(this.root);
  final Directory root;
  final _shelves = <String, FileShelf>{};

  @override
  bool get remembers => true;

  /// The name of an evening can come from another phone. As a folder it must not lead anywhere else.
  Directory _folder(String night) =>
      Directory('${root.path}/${[for (final b in utf8.encode(night)) b.toRadixString(16).padLeft(2, '0')].join()}');

  @override
  Future<List<Kept>> all() async {
    if (!root.existsSync()) return [];
    final out = <Kept>[];
    for (final d in root.listSync().whereType<Directory>()) {
      try {
        if (Kept.read(jsonDecode(await File('${d.path}/night.json').readAsString())) case final Kept k) out.add(k);
      } on Exception {
        // One broken evening must not hide the others.
        continue;
      }
    }
    return out..sort((a, b) => a.night.startsAt.compareTo(b.night.startsAt));
  }

  @override
  Future<void> put(Kept k) => _write(File('${_folder(k.night.id).path}/night.json'), jsonEncode(k.toJson()));

  /// First next to the old one, then in its place. A phone that dies in between still has one of the two.
  Future<void> _write(File f, String text) async {
    try {
      await f.parent.create(recursive: true);
      final fresh = File('${f.path}.new');
      await fresh.writeAsString(text, flush: true);
      await fresh.rename(f.path);
    } on FileSystemException {
      throw const CantSave();
    }
  }

  @override
  Future<void> remove(String night) async {
    _shelves.remove(night);
    final d = _folder(night);
    if (d.existsSync()) await d.delete(recursive: true);
  }

  @override
  Shelf shelf(String night) => _shelves[night] ??= FileShelf(File('${_folder(night).path}/tears.jsonl'));

  @override
  Future<String> phone() async {
    final f = File('${root.path}/phone');
    if (f.existsSync()) return f.readAsStringSync();
    final id = newId();
    await _write(f, id);
    return id;
  }
}

/// A new evening on this phone, with the box here.
Kept newKept(Night night, String door, {List<Night> others = const [], bool visitor = false}) =>
    Kept(night: night, door: door, others: others, key: randomBytes(32), visitor: visitor);
