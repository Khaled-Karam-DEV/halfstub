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

/// A real ticket, for another evening on the phone that keeps the box. Whose it is stays there.
class NotTonight extends Answer {
  const NotTonight(this.code, this.night);
  final String code;
  final Poster night;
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

  /// No such ticket tonight, or this tear already belongs to another one.
  stranger,
}

/// The box of stubs. **The one rule of the product lives here: one ticket, one entry.**
/// The database repeats it with a primary key, and both are tested with the same cases.
class StubBox {
  StubBox(this.night, {this.others = const []});
  final Night night;

  /// The other evenings on this phone. They are only looked at: never saved with tonight, never sent to a door.
  final List<Night> others;

  final _torn = <String, Tear>{};

  /// Tears that came second. The one that counts is always looked up, so the two can't disagree.
  final _extra = <String, Tear>{};
  final _ticketOf = <String, String>{};

  /// In the order they came.
  Iterable<Tear> get tears => _torn.values;
  List<Clash> get clashes => [for (final t in _extra.values) Clash(kept: _torn[t.ticket]!, extra: t)];
  int get count => _torn.length;
  Tear? tearOf(String ticket) => _torn[ticket];

  /// Null means the ticket is good and still whole.
  Answer? check(String raw) {
    final ticket = night.withCode(raw);
    if (ticket == null) {
      final code = tidyCode(raw);
      for (final n in others) {
        if (n.withCode(code) != null) return NotTonight(code, n.poster);
      }
      return NoSuchTicket(code);
    }
    final first = _torn[ticket.id];
    return first == null ? null : AlreadyIn(ticket, first);
  }

  /// Says what would happen, and changes nothing. So a phone can save first.
  Put wouldPut(Tear t) {
    if (!_fits(t)) return Put.stranger;
    final first = _torn[t.ticket];
    if (first == null) return Put.torn;
    return first.id == t.id || _extra.containsKey(t.id) ? Put.again : Put.clash;
  }

  Put put(Tear t) {
    final what = wouldPut(t);
    if (what == Put.torn) _torn[t.ticket] = t;
    if (what == Put.clash) _extra[t.id] = t;
    if (what != Put.stranger) _ticketOf[t.id] = t.ticket;
    return what;
  }

  /// The box phone has spoken: this tear counts, whatever this door thought.
  /// A different tear of ours for the same ticket stays, as the one that came second.
  void accept(Tear kept) {
    if (!_fits(kept)) return;
    final ours = _torn[kept.ticket];
    if (ours != null && ours.id != kept.id) _extra[ours.id] = ours;
    _extra.remove(kept.id);
    _torn[kept.ticket] = kept;
    _ticketOf[kept.id] = kept.ticket;
  }

  void acceptClash(Clash c) {
    accept(c.kept);
    if (_fits(c.extra) && c.extra.id != _torn[c.extra.ticket]?.id) put(c.extra);
  }

  /// A ticket of tonight, and a tear that was not used for another ticket before.
  bool _fits(Tear t) => night.withId(t.ticket) != null && (_ticketOf[t.id] ?? t.ticket) == t.ticket;
}

/// The phone could not save, so nobody was let in.
class CouldNotSave extends Answer {
  const CouldNotSave({this.unsure = false});

  /// The box was asked and its answer got lost. It may count the ticket as used now, so only this phone,
  /// which asked, can still let the guest in.
  final bool unsure;
}
