import 'dart:async';

typedef Message = Map<String, Object?>;

/// A private conversation with one other phone, or with the other half of the demo.
abstract interface class Line {
  /// Ends when the other side is gone. Never gives an error: a broken line is an ended line.
  Stream<Message> get incoming;
  void send(Message m);
  Future<void> close();
}

/// Two ends in one app, for the demo and for tests. Messages take a moment, as they do in life.
class MemoryLine implements Line {
  MemoryLine._(this._delay);
  static (MemoryLine, MemoryLine) pair({Duration delay = const Duration(milliseconds: 40)}) {
    final a = MemoryLine._(delay), b = MemoryLine._(delay);
    a._other = b;
    b._other = a;
    return (a, b);
  }

  final Duration _delay;
  late final MemoryLine _other;
  // ignore: close_sinks, closed by close()
  final _in = StreamController<Message>();
  bool _open = true;

  @override
  Stream<Message> get incoming => _in.stream;

  @override
  void send(Message m) {
    if (!_open) return;
    Timer(_delay, () => _other._open ? _other._in.add(m) : null);
  }

  @override
  Future<void> close() async {
    for (final end in [this, _other]) {
      if (!end._open) continue;
      end._open = false;
      unawaited(end._in.close());
    }
  }
}
