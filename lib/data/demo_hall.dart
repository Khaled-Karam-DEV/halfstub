import 'package:flutter/foundation.dart';

import '../domain/box.dart';
import '../domain/night.dart';
import '../link/line.dart';
import 'demo_night.dart';
import 'desk.dart';
import 'shelf.dart';

/// Two doors of an invented evening, in one app. Everything behind them is the real thing:
/// the same desks, the same messages. Only the line between them is in memory.
class DemoHall extends ChangeNotifier {
  DemoHall._(this._since, this._start);

  final Stopwatch _since;
  final DateTime _start;
  late final KeeperDesk front;
  late final DoorDesk side;
  Line? _wire;
  bool _cut = false;
  bool get isCut => _cut;

  /// It is always twelve past seven when the visitor comes in.
  DateTime now() => _start.add(_since.elapsed);

  static const _early = 41;

  static Future<DemoHall> open({DeskTimes times = const DeskTimes()}) async {
    final night = demoNight,
        hall = DemoHall._(Stopwatch()..start(), night.startsAt.subtract(const Duration(minutes: 18)));
    final shelf = MemoryShelf();
    for (var i = 0; i < _early; i++) {
      shelf.lines.add({
        'tear': Tear(
          id: 'early $i',
          ticket: night.tickets[_shuffled(i)].id,
          door: i % 3 == 1 ? 'Side' : 'Front',
          at: hall._start.subtract(Duration(seconds: (_early - i) * 29 + i * i % 17)),
        ).toJson(),
        'shared': true,
      });
    }
    hall.front = await KeeperDesk.open(
      night: night,
      others: [demoOther],
      door: 'Front',
      shelf: shelf,
      times: times,
      now: hall.now,
    );
    hall.side = await DoorDesk.join(
      dial: hall._dial,
      door: 'Side',
      phone: 'side',
      shelf: (_, _) async => MemoryShelf(),
      times: times,
      now: hall.now,
    );
    return hall;
  }

  static int _shuffled(int i) => (i * 37 + 5) % demoNight.tickets.length;

  Future<Line> _dial() async {
    if (_cut) throw const LineLost();
    final (a, b) = MemoryLine.pair();
    _wire = a;
    front.attach(a);
    return b;
  }

  void cut({required bool off}) {
    _cut = off;
    if (off) {
      _wire?.close();
      _wire = null;
    } else {
      side.callNow();
    }
    notifyListeners();
  }

  /// Who stands outside, in the order they come. One of them has the wrong evening.
  late final List<({Night night, Ticket ticket})> _queue = [
    for (var i = _early; i < demoNight.tickets.length; i++) (night: demoNight, ticket: demoNight.tickets[_shuffled(i)]),
  ]..insert(3, (night: demoOther, ticket: demoOther.tickets[71]));
  int _next = 0;
  ({Night night, Ticket ticket}) get held => _queue[_next % _queue.length];
  void nextGuest() {
    _next++;
    notifyListeners();
  }

  Answer? stateOf(Desk d) => d.box.check(held.ticket.code);

  @override
  void dispose() {
    side.dispose();
    front.dispose();
    super.dispose();
  }
}
