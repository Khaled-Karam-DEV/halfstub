import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/cupboard.dart';
import 'package:halfstub/data/desk.dart';
import 'package:halfstub/data/open_door.dart';
import 'package:halfstub/domain/box.dart';
import 'package:halfstub/domain/night.dart';
import 'package:halfstub/link/invite.dart';

Night evening(String id, {int n = 5}) => Night(
  id: id,
  title: 'T $id',
  venue: 'V',
  startsAt: DateTime.utc(2027, 1, 16, 19, 30),
  roll: 'green',
  tickets: [for (var i = 0; i < n; i++) Ticket(id: '$id-$i', code: 'C$i', guest: 'G$i', seat: '')], //
);

void main() {
  late Directory a, b;
  setUp(() {
    a = Directory.systemTemp.createTempSync('box');
    b = Directory.systemTemp.createTempSync('door');
  });
  tearDown(() {
    a.deleteSync(recursive: true);
    b.deleteSync(recursive: true);
  });

  test('an evening is still there after the phone was off', () async {
    final k = newKept(evening('one'), 'Front');
    await FileCupboard(a).put(k);
    final back = (await FileCupboard(a).all()).single;
    expect(jsonEncode(back.toJson()), jsonEncode(k.toJson()));
    expect((back.isKeeper, back.key!.length), (true, 32));
    expect(await FileCupboard(a).phone(), await FileCupboard(a).phone());
    await FileCupboard(a).remove('one');
    expect(await FileCupboard(a).all(), isEmpty);
  });

  test('one broken evening does not hide the others, and no name leads out of the folder', () async {
    final c = FileCupboard(a);
    await c.put(newKept(evening('../../x'), 'Front'));
    await c.put(newKept(evening('ok'), 'Front'));
    expect(a.listSync().length, 2);
    File('${a.listSync().whereType<Directory>().first.path}/night.json').writeAsStringSync('{"night":');
    expect((await c.all()).length, 1);
  });

  test('a ticket for an evening that was made later is known, and a removed evening is not', () async {
    final c = FileCupboard(a);
    await c.put(newKept(evening('sat'), 'Front'));
    final fri = Night(
      id: 'fri',
      title: 'Friday',
      venue: 'V',
      startsAt: DateTime.utc(2027, 1, 15),
      roll: 'red',
      tickets: const [Ticket(id: 'f', code: 'FR77', guest: 'Secret', seat: '')],
    );
    await c.put(newKept(fri, 'Front'));
    Future<OpenDoor> open() async =>
        OpenDoor.open((await c.all()).firstWhere((k) => k.night.id == 'sat'), c, link: false);
    final first = await open();
    expect((await first.desk.scan('FR77') as NotTonight).night.title, 'Friday');
    await c.remove('fri');
    final again = await open();
    expect(await again.desk.scan('FR77'), isA<NoSuchTicket>());
    expect(await first.desk.scan('C1'), isA<CouldNotSave>(), reason: 'one evening has one desk, the last one');
    expect(await again.desk.scan('C1'), isA<LetIn>());
    await again.close();
    await again.close();
    for (final f in a.listSync(recursive: true).whereType<File>()) {
      expect(f.readAsStringSync(), isNot(contains('Secret')));
    }
  });

  test('an evening that is closed and removed in the middle of a write does not come back', () async {
    for (var i = 0; i < 20; i++) {
      final c = FileCupboard(a);
      await c.put(newKept(evening('sat', n: 40), 'Front'));
      final open = await OpenDoor.open((await c.all()).single, c, link: false);
      final writes = [for (var t = 0; t < 40; t++) open.desk.scan('C$t')];
      await Future<void>.delayed(Duration(microseconds: 300 * i));
      await open.close();
      final file = a
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('tears.jsonl'))
          .firstOrNull;
      final size = file?.lengthSync();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(file?.lengthSync(), size, reason: 'closed is closed');
      await c.remove('sat');
      await Future.wait(writes);
      expect(a.listSync().whereType<Directory>(), isEmpty, reason: 'round $i');
    }
  });

  test('closed and opened again while a door is calling: one ticket, one entry', () async {
    final first = FileCupboard(a), second = FileCupboard(b);
    await first.put(newKept(evening('sat', n: 40), 'Front'));
    var box = await OpenDoor.open((await first.all()).single, first);
    final port = (await first.all()).single.port;
    final side = await OpenDoor.join(Invite(addresses: ['127.0.0.1'], port: port, key: box.key!), 'Side', second);
    for (var i = 0; i < 12; i++) {
      // At another moment of the call each time.
      final closing = box.close();
      (side.desk as DoorDesk).callNow();
      await Future<void>.delayed(Duration(milliseconds: i));
      box = await OpenDoor.open((await first.all()).single, first);
      await closing;
      (side.desk as DoorDesk).callNow();
      await Future<void>.delayed(Duration(milliseconds: 3 * i));
      final here = await box.desk.scan('C$i'), there = await side.desk.scan('C$i');
      expect(here, isA<LetIn>());
      // Alone it may let the guest in as well, but then it says so.
      if (there case LetIn(:final tear)) expect(tear.alone, isTrue, reason: 'round $i');
    }
    expect((await first.all()).single.port, port, reason: 'the door still finds it');
    for (var i = 0; i < 100 && (side.desk.unshared > 0 || side.desk.standing != Standing.joined); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect((side.desk.unshared, box.desk.box.count), (0, 12));
    await side.close();
    await box.close();
  });

  test('two phones for real: join, tear, switch both off, find each other again', () async {
    final first = FileCupboard(a), second = FileCupboard(b);
    await first.put(newKept(evening('sat'), 'Front'));
    var box = await OpenDoor.open((await first.all()).single, first);
    final port = (await first.all()).single.port;
    expect(port, greaterThan(1024));
    Invite here(int port) => Invite(addresses: ['127.0.0.1'], port: port, key: box.key!);
    var side = await OpenDoor.join(here(port), 'Side', second);
    expect(await side.desk.scan('C1'), isA<LetIn>());
    expect(await box.desk.scan('C1'), isA<AlreadyIn>());
    await expectLater(OpenDoor.join(here(port), 'Side', first), throwsA(isA<ThisIsTheBox>()));

    await box.close();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await side.desk.scan('C2'), isA<LetIn>());
    expect(side.desk.unshared, 1);
    await side.close();

    side = await OpenDoor.open((await second.all()).single, second);
    expect((side.desk.box.count, side.desk.unshared), (2, 1));
    box = await OpenDoor.open((await first.all()).single, first);
    expect((await first.all()).single.port, port, reason: 'the box is where it was');
    for (var i = 0; i < 100 && side.desk.unshared > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect((side.desk.unshared, box.desk.box.count, side.desk.standing), (0, 2, Standing.joined));

    // The box moves to another place, and the code is read again.
    await box.close();
    final blocker = await ServerSocket.bind(InternetAddress.anyIPv4, port);
    box = await OpenDoor.open((await first.all()).single, first);
    final moved = (await first.all()).single.port;
    expect(moved, isNot(port));
    expect(await side.desk.scan('C3'), isA<LetIn>());
    await side.joinAgain(here(moved));
    for (var i = 0; i < 100 && side.desk.unshared > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(box.desk.box.count, 3);
    expect((await second.all()).single.invite!.port, moved);
    await side.close();
    await box.close();
    await blocker.close();
  });
}
