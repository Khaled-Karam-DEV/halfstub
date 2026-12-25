import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/check.dart';

void main() {
  late Directory dir;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('guard');
    await Process.run('git', ['init', '-q'], workingDirectory: dir.path);
  });
  tearDown(() => dir.deleteSync(recursive: true));
  void plant(String name, List<int> bytes) => File('${dir.path}/$name').writeAsBytesSync(bytes);

  // Put together here, so that this file does not look like a leak itself.
  final key =
          'AK'
          'IA${'Q' * 16}',
      home =
          '/ho'
          'me/some-body1/x',
      disk =
          'C:'
          r'\My Files\thing',
      mail =
          'some.body@'
          'gmail.com';

  test('an empty folder is not a pass', () async => expect(await guard(dir.path), isNotEmpty));

  test('finds what is planted, whatever the file is called or written in', () async {
    plant('fine.txt', utf8.encode('nothing here'));
    // A pattern for a time looks like a drive letter.
    plant('time.sql', utf8.encode(r"s !~ '^\d\d:\d\d:\d\d(\.\d+)?'"));
    expect(await guard(dir.path), isEmpty);
    plant('plain.txt', utf8.encode(key));
    plant('é.txt', utf8.encode(key));
    plant('wide.txt', [
      0xFF,
      0xFE,
      for (final c in key.codeUnits) ...[c, 0],
    ]);
    plant('home.md', utf8.encode(home));
    plant('disk.md', utf8.encode(disk));
    plant('mail.md', utf8.encode(mail));
    plant('prod.env', utf8.encode('A='));
    final found = await guard(dir.path);
    for (final f in ['plain.txt', 'é.txt', 'wide.txt', 'home.md', 'disk.md', 'mail.md', 'prod.env']) {
      expect(found.where((x) => x.startsWith('$f:')), hasLength(1), reason: f);
    }
    expect(found.join(), isNot(contains(key)));
  });
}
