import '../link/line.dart';

/// The phone could not keep what it was told to keep.
class CantSave implements Exception {
  const CantSave();
}

/// Where one door writes what happened. A line is only written when it is really there: otherwise [CantSave].
abstract class Shelf {
  /// Everything written before, oldest first.
  Future<List<Message>> read();
  Future<void> write(Message line) => writeAll([line]);

  /// All of them or none, in the time one takes.
  Future<void> writeAll(List<Message> lines);

  /// Nothing is being written any more.
  Future<void> idle() async {}
}

/// For the web demo, which keeps nothing on purpose, and for tests.
class MemoryShelf extends Shelf {
  final lines = <Message>[];
  bool full = false;
  @override
  Future<List<Message>> read() async => [...lines];
  @override
  Future<void> writeAll(List<Message> lines) async => full ? throw const CantSave() : this.lines.addAll(lines);
}
