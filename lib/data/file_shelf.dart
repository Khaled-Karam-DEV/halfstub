import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../link/line.dart';
import 'shelf.dart';

/// One line of JSON for each thing that happened, only ever added to.
class FileShelf extends Shelf {
  FileShelf(this.file);
  final File file;
  Future<void> _last = Future.value();

  /// One after another. Reading waits too, so that an evening opened again sees what was still being written.
  Future<T> _turn<T>(Future<T> Function() work) {
    final done = _last.then((_) => work());
    _last = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  @override
  Future<void> idle() async {
    for (Future<void>? seen; !identical(seen, _last);) {
      await (seen = _last);
      // Whoever waited for that line may have one more.
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// A phone that died while writing leaves half a line. That one is skipped, and what follows is still read.
  @override
  Future<List<Message>> read() => _turn(_read);

  Future<List<Message>> _read() async {
    if (!file.existsSync()) return [];
    final out = <Message>[];
    for (final line in const LineSplitter().convert(utf8.decode(await file.readAsBytes(), allowMalformed: true))) {
      try {
        if (jsonDecode(line) case final Message m) out.add(m);
      } on FormatException {
        continue;
      }
    }
    return out;
  }

  @override
  Future<void> writeAll(List<Message> lines) => _turn(() => _add(lines));

  Future<void> _add(List<Message> lines) async {
    try {
      await file.parent.create(recursive: true);
      final f = await file.open(mode: FileMode.append), before = await f.length();
      try {
        // The new line comes first, so that half a line from before can not spoil this one.
        await f.writeFrom(utf8.encode([for (final l in lines) '\n${jsonEncode(l)}'].join()));
        await f.flush();
      } on FileSystemException {
        // Nobody was let in, so after a restart nobody may be found here.
        await f.truncate(before).then((_) {}, onError: (Object _) {});
        rethrow;
      } finally {
        await f.close();
      }
    } on FileSystemException {
      throw const CantSave();
    }
  }
}
