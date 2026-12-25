import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../link/line.dart';
import 'shelf.dart';

/// One line of JSON for each thing that happened, only ever added to.
class FileShelf implements Shelf {
  FileShelf(this.file);
  final File file;
  Future<void> _last = Future.value();

  /// A phone that died while writing leaves half a line. That one is skipped, and what follows is still read.
  @override
  Future<List<Message>> read() async {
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
  Future<void> write(Message line) {
    final done = _last.then((_) => _add(line));
    _last = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  Future<void> _add(Message line) async {
    try {
      await file.parent.create(recursive: true);
      final f = await file.open(mode: FileMode.append);
      try {
        // The new line comes first, so that half a line from before can not spoil this one.
        await f.writeFrom(utf8.encode('\n${jsonEncode(line)}'));
        await f.flush();
      } finally {
        await f.close();
      }
    } on FileSystemException {
      throw const CantSave();
    }
  }
}
