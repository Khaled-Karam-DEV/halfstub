/// One evening at one venue, and the tickets for it.
library;

abstract final class Limits {
  static const tickets = 2000, name = 80, seat = 12, title = 60, venue = 60, door = 20, doors = 8, code = 16, id = 40;
}

/// As long as the database says it is: one for each code point, so "é" typed as two is two, and a letter
/// outside the first 65,536 is one. The `length` of Dart would count that one twice.
int sizeOf(String s) => s.runes.length;

/// The start of a text, never cut through the middle of a letter.
String startOf(String s, int most) => sizeOf(s) <= most ? s : String.fromCharCodes(s.runes.take(most));

/// Letters that can't be mistaken for each other when somebody reads them aloud.
const codeLetters = '23456789ABCDEFGHJKMNPQRSTVWXYZ';

final _time = RegExp(r'^(\d{4})-(\d\d)-(\d\d)[T ](\d\d):(\d\d):(\d\d)(\.\d{1,9})?(Z|[+-](0\d|1[0-4])(:?[0-5]\d)?)$');

/// A moment that exists, with its zone, as UTC. Dart alone would turn 2027-13-45 into some day in 2028.
DateTime? readTime(String s) {
  final m = _time.firstMatch(s);
  if (m == null) return null;
  final n = [for (var i = 1; i <= 6; i++) int.parse(m[i]!)], t = DateTime.utc(n[0], n[1], n[2], n[3], n[4], n[5]);
  final exists = t.month == n[1] && t.day == n[2] && t.hour == n[3] && t.minute == n[4] && t.second == n[5];
  return exists ? DateTime.tryParse(s)?.toUtc() : null;
}

/// What a scanner or a person gives us, as it is printed: no spaces or dashes, capitals.
String tidyCode(String raw) => raw.trim().toUpperCase().replaceAll(RegExp(r'[\s\-]'), '');

class Ticket {
  const Ticket({required this.id, required this.code, required this.guest, required this.seat});
  final String id, code, guest, seat;

  Map<String, Object?> toJson() => {'id': id, 'code': code, 'guest': guest, 'seat': seat};

  static Ticket? read(Object? j) => switch (j) {
    {'id': final String id, 'code': final String code, 'guest': final String guest, 'seat': final String seat}
        when id.isNotEmpty &&
            id.length <= Limits.id &&
            tidyCode(code).isNotEmpty &&
            sizeOf(code) <= Limits.code &&
            sizeOf(guest) <= Limits.name &&
            sizeOf(seat) <= Limits.seat =>
      Ticket(id: id, code: tidyCode(code), guest: guest, seat: seat),
    _ => null,
  };
}

/// What is printed on the outside of an evening. It names no guest, so any door may hear it.
class Poster {
  const Poster({required this.title, required this.venue, required this.startsAt, required this.roll});
  final String title, venue;
  final DateTime startsAt;

  /// The colour of the roll, by name. The look knows the paint.
  final String roll;

  Map<String, Object?> toJson() => {
    'title': title,
    'venue': venue,
    'startsAt': startsAt.toUtc().toIso8601String(),
    'roll': roll,
  };

  static Poster? read(Object? j) {
    if (j case {
      'title': final String title,
      'venue': final String venue,
      'startsAt': final String at,
      'roll': final String roll,
    } when sizeOf(title) <= Limits.title && sizeOf(venue) <= Limits.venue) {
      final start = readTime(at);
      return start == null ? null : Poster(title: title, venue: venue, startsAt: start, roll: roll);
    }
    return null;
  }
}

class Night {
  Night({
    required this.id,
    required this.title,
    required this.venue,
    required this.startsAt,
    required this.roll,
    required List<Ticket> tickets,
    int skipped = 0,
  }) {
    for (final t in tickets) {
      // Two guests on one code or one id would turn the second one away at the door.
      if (_byCode.containsKey(t.code) || _byId.containsKey(t.id)) continue;
      _byCode[t.code] = t;
      _byId[t.id] = t;
    }
    this.tickets = List.unmodifiable(_byId.values);
    this.skipped = skipped + tickets.length - this.tickets.length;
  }

  final String id, title, venue;
  final DateTime startsAt;

  /// The colour of tonight's roll, by name. The look knows the paint.
  final String roll;
  late final List<Ticket> tickets;

  /// Tickets that could not be used: broken, or a double. Shown to people, never swallowed.
  late final int skipped;
  final _byCode = <String, Ticket>{}, _byId = <String, Ticket>{};

  Poster get poster => Poster(title: title, venue: venue, startsAt: startsAt, roll: roll);

  Ticket? withCode(String raw) => _byCode[tidyCode(raw)];
  Ticket? withId(String id) => _byId[id];

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'venue': venue,
    'startsAt': startsAt.toUtc().toIso8601String(),
    'roll': roll,
    'tickets': [for (final t in tickets) t.toJson()],
    'skipped': skipped,
  };

  /// Null when it is not a night at all. A ticket that can't be read is left out, not the whole night.
  static Night? read(Object? j) {
    if (j
        case {
          'id': final String id,
          'title': final String title,
          'venue': final String venue,
          'startsAt': final String at,
          'roll': final String roll,
          'tickets': final List<Object?> list,
        }
        when id.isNotEmpty &&
            id.length <= Limits.id &&
            sizeOf(title) <= Limits.title &&
            sizeOf(venue) <= Limits.venue &&
            list.length <= Limits.tickets) {
      final start = readTime(at), tickets = [for (final t in list) ?Ticket.read(t)];
      if (start == null) return null;
      return Night(
        id: id,
        title: title,
        venue: venue,
        startsAt: start,
        roll: roll,
        tickets: tickets,
        skipped:
            list.length -
            tickets.length +
            switch (j['skipped']) {
              final int n when n >= 0 && n <= Limits.tickets => n,
              _ => 0,
            },
      );
    }
    return null;
  }
}

/// A ticket torn at a door. It never changes, and nothing puts it back.
class Tear {
  const Tear({required this.id, required this.ticket, required this.door, required this.at, this.alone = false});

  /// Made by the door that tore it, so the same tear sent twice is still one tear.
  final String id;
  final String ticket, door;
  final DateTime at;

  /// The door could not ask the box when it let this guest in.
  final bool alone;

  Tear moved(Duration by) => Tear(id: id, ticket: ticket, door: door, at: at.add(by), alone: alone);

  Map<String, Object?> toJson() => {
    'id': id,
    'ticket': ticket,
    'door': door,
    'at': at.toUtc().toIso8601String(),
    'alone': alone,
  };

  static Tear? read(Object? j) {
    if (j case {
      'id': final String id,
      'ticket': final String ticket,
      'door': final String door,
      'at': final String at,
      'alone': final bool alone,
    } when id.isNotEmpty && ticket.isNotEmpty && sizeOf(door) <= Limits.door) {
      final when = readTime(at);
      return when == null ? null : Tear(id: id, ticket: ticket, door: door, at: when, alone: alone);
    }
    return null;
  }
}

/// Two doors let the same ticket in while they could not reach each other.
class Clash {
  const Clash({required this.kept, required this.extra});

  /// The tear that reached the box first, and the one that came after it.
  final Tear kept, extra;

  Map<String, Object?> toJson() => {'kept': kept.toJson(), 'extra': extra.toJson()};

  static Clash? read(Object? j) {
    if (j case {'kept': final Object kept, 'extra': final Object extra}) {
      final k = Tear.read(kept), e = Tear.read(extra);
      if (k != null && e != null && k.ticket == e.ticket && k.id != e.id) return Clash(kept: k, extra: e);
    }
    return null;
  }
}
