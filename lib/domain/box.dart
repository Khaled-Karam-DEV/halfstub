import 'night.dart';

/// What the volunteer is told about one code.
sealed class Answer {
  const Answer();
}

class LetIn extends Answer {
  const LetIn(this.ticket, this.tear);
  final Ticket ticket;
  final Tear tear;
}

class AlreadyIn extends Answer {
  const AlreadyIn(this.ticket, this.first);
  final Ticket ticket;
  final Tear first;
}

/// A real ticket, for another evening this phone knows about.
class NotTonight extends Answer {
  const NotTonight(this.ticket, this.night);
  final Ticket ticket;
  final Night night;
}

class NoSuchTicket extends Answer {
  const NoSuchTicket(this.code);
  final String code;
}

enum Put {
  /// The ticket was whole, and is torn now.
  torn,

  /// This very tear is already in the box.
  again,

  /// Another tear of the same ticket came first.
  clash,

  /// No such ticket tonight.
  stranger,
}

/// The box of stubs. **The one rule of the product lives here: one ticket, one entry.**
/// The database repeats it with a primary key, and both are tested with the same cases.
class StubBox {
  StubBox(this.night, {this.others = const []});
  final Night night;
  final List<Night> others;

  final _torn = <String, Tear>{};
  final _clashes = <String, Clash>{};

  /// In the order they came.
  Iterable<Tear> get tears => _torn.values;
  Iterable<Clash> get clashes => _clashes.values;
  int get count => _torn.length;
  Tear? tearOf(String ticket) => _torn[ticket];

  /// Null means the ticket is good and still whole.
  Answer? check(String raw) {
    final ticket = night.withCode(raw);
    if (ticket == null) {
      for (final n in others) {
        if (n.withCode(raw) case final Ticket t) return NotTonight(t, n);
      }
      return NoSuchTicket(tidyCode(raw));
    }
    final first = _torn[ticket.id];
    return first == null ? null : AlreadyIn(ticket, first);
  }

  /// Says what would happen, and changes nothing. So a phone can save first.
  Put wouldPut(Tear t) {
    if (night.withId(t.ticket) == null) return Put.stranger;
    final first = _torn[t.ticket];
    if (first == null) return Put.torn;
    return first.id == t.id || _clashes.containsKey(t.id) ? Put.again : Put.clash;
  }

  Put put(Tear t) {
    final what = wouldPut(t);
    if (what == Put.torn) _torn[t.ticket] = t;
    if (what == Put.clash) _clashes[t.id] = Clash(kept: _torn[t.ticket]!, extra: t);
    return what;
  }

  /// The box phone has spoken: this tear counts, whatever this door thought.
  /// A different tear of ours for the same ticket becomes the clash.
  void accept(Tear kept) {
    if (night.withId(kept.ticket) == null) return;
    final ours = _torn[kept.ticket];
    _torn[kept.ticket] = kept;
    _clashes.remove(kept.id);
    if (ours != null && ours.id != kept.id) _clashes[ours.id] = Clash(kept: kept, extra: ours);
  }

  void acceptClash(Clash c) {
    if (night.withId(c.kept.ticket) == null) return;
    _torn[c.kept.ticket] = c.kept;
    _clashes[c.extra.id] = c;
  }
}
