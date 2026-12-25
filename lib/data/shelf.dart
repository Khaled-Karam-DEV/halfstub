import '../link/line.dart';

/// The phone could not keep what it was told to keep.
class CantSave implements Exception {
  const CantSave();
}

/// Where one door writes what happened. A line is only written when it is really there: otherwise [CantSave].
abstract interface class Shelf {
  /// Everything written before, oldest first.
  Future<List<Message>> read();
  Future<void> write(Message line);
}

/// For the web demo, which keeps nothing on purpose, and for tests.
class MemoryShelf implements Shelf {
  final lines = <Message>[];
  bool full = false;
  @override
  Future<List<Message>> read() async => [...lines];
  @override
  Future<void> write(Message line) async => full ? throw const CantSave() : lines.add(line);
}
