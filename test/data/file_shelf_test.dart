import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/desk.dart';
import 'package:halfstub/data/file_shelf.dart';
import 'package:halfstub/data/shelf.dart';
import 'package:halfstub/domain/box.dart';
import 'package:halfstub/domain/night.dart';

/// A disk that is full at the very last step: the line is in the file, and "is it safe?" is answered with no.
class _FullAtFlush implements RandomAccessFile {
  _FullAtFlush(this._f);
  final RandomAccessFile _f;
  @override
  Future<int> length() => _f.length();
  @override
  Future<RandomAccessFile> writeFrom(List<int> b, [int start = 0, int? end]) => _f.writeFrom(b, start, end);
  @override
  Future<RandomAccessFile> flush() async => throw const FileSystemException('disk full');
  @override
  Future<RandomAccessFile> truncate(int n) => _f.truncate(n);
  @override
  Future<void> close() => _f.close();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FullFile implements File {
  _FullFile(this._f);
  final File _f;
  @override
  Directory get parent => _f.parent;
  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async => _FullAtFlush(await _f.open(mode: mode));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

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

  test('a save that fails at the last step leaves nothing behind', () async {
    final f = File('${dir.path}/night.jsonl');
    await FileShelf(f).write({'n': 1});
    await expectLater(FileShelf(_FullFile(f)).write({'n': 2}), throwsA(isA<CantSave>()));
    expect(await FileShelf(f).read(), [
      {'n': 1},
    ], reason: 'the guest was turned away, so nobody may be found here after a restart');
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
