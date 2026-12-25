import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/desk.dart';
import 'package:halfstub/data/file_shelf.dart';
import 'package:halfstub/data/shelf.dart';
import 'package:halfstub/domain/box.dart';
import 'package:halfstub/domain/night.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('shelf'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('keeps the order, also of lines written at the same moment', () async {
    final f = File('${dir.path}/deep/night.jsonl'), s = FileShelf(f);
    expect(await s.read(), isEmpty);
    await Future.wait([
      for (var i = 0; i < 50; i++) s.write({'n': i, 'who': 'Zoë\n'}),
    ]);
    expect([for (final m in await FileShelf(f).read()) m['n']], List.generate(50, (i) => i));
  });

  test('a phone that died in the middle of a line loses only that line', () async {
    final f = File('${dir.path}/night.jsonl'), s = FileShelf(f);
    await s.write({'n': 1});
    await s.write({'n': 2, 'who': 'Zoë'});
    final all = f.readAsBytesSync();
    for (var cut = 1; cut < 18; cut++) {
      f.writeAsBytesSync(all.sublist(0, all.length - cut));
      await s.write({'n': 3});
      expect([for (final m in await s.read()) m['n']], [1, 3], reason: 'cut $cut');
    }
  });

  test('what can not be written is said, and the next one works', () async {
    final f = File('${dir.path}/night.jsonl');
    Directory(f.path).createSync(); // a folder where the file should be
    final s = FileShelf(f);
    await expectLater(s.write({'n': 1}), throwsA(isA<CantSave>()));
    Directory(f.path).deleteSync();
    await s.write({'n': 2});
    expect((await s.read()).single, {'n': 2});
  });

  test('idle waits for the last line, and for one that comes right after it', () async {
    final f = File('${dir.path}/night.jsonl'), s = FileShelf(f);
    unawaited(s.write({'n': 1}).then((_) => s.write({'n': 2})));
    await s.idle();
    expect(f.readAsLinesSync().where((l) => l.isNotEmpty), hasLength(2));
  });

  test('the box opens again as it was', () async {
    final night = Night(
      id: 'n',
      title: 'T',
      venue: 'V',
      startsAt: DateTime.utc(2027),
      roll: 'red',
      tickets: [const Ticket(id: 'a', code: 'AAAA', guest: 'G', seat: '1')], //
    );
    final f = File('${dir.path}/night.jsonl');
    Future<KeeperDesk> open() => KeeperDesk.open(night: night, door: 'Front', shelf: FileShelf(f));
    final first = await (await open()).scan('aaaa') as LetIn;
    final again = await (await open()).scan('aaaa') as AlreadyIn;
    expect((again.first.id, again.first.at), (first.tear.id, first.tear.at));
  });
}
