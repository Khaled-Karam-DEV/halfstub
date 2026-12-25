import 'dart:math';

import 'night.dart';

/// A guest list as people paste it: from a sheet, a mail, or typed by hand. One guest on each line.
/// Nothing is dropped in silence: what can't be used is said, with its line.
class GuestList {
  const GuestList(this.guests, this.problems);
  final List<({String name, String seat})> guests;
  final List<String> problems;

  static GuestList read(String text) {
    final guests = <({String name, String seat})>[], problems = <String>[], taken = <String, int>{};
    var line = 0;
    for (final raw in text.split(RegExp(r'\r\n|\r|\n'))) {
      line++;
      if (raw.trim().isEmpty) continue;
      final parts = _split(raw), name = parts.first, seat = parts.length > 1 ? parts[1] : '';
      if (guests.isEmpty && line == 1 && _heads.contains(name.toLowerCase())) continue;
      final more = parts.skip(2).where((p) => p.isNotEmpty);
      if (name.isEmpty) {
        problems.add('Line $line has no name');
      } else if (more.isNotEmpty) {
        // With "First, Last, Seat" the last name would be printed as the seat.
        problems.add('Line $line: only a name and a seat fit, and “${startOf(more.first, 20)}” is a third thing');
      } else if (sizeOf(name) > Limits.name) {
        problems.add('Line $line: the name is longer than ${Limits.name} letters');
      } else if (sizeOf(seat) > Limits.seat) {
        problems.add('Line $line: the seat “${startOf(seat, Limits.seat)}…” is longer than ${Limits.seat} letters');
      } else if (seat.isNotEmpty && taken.containsKey(seat.toLowerCase())) {
        problems.add('Line $line: seat $seat is already on line ${taken[seat.toLowerCase()]}');
      } else {
        if (seat.isNotEmpty) taken[seat.toLowerCase()] = line;
        guests.add((name: name, seat: seat));
      }
    }
    if (guests.length > Limits.tickets) {
      problems.add('${guests.length} guests are too many for one evening. ${Limits.tickets} is the most');
    }
    return GuestList(guests, problems);
  }

  static const _heads = {'name', 'guest', 'guest name', 'full name', 'first name', 'firstname', 'first'};

  /// A tab from a sheet, else a semicolon, else a comma. "Haddad, Noor" in quotes is one name.
  static List<String> _split(String raw) {
    final mark = raw.contains('\t') ? '\t' : (raw.contains(';') ? ';' : ',');
    final out = <String>[], now = StringBuffer();
    var quoted = false;
    for (final c in raw.split('')) {
      if (c == '"') {
        quoted = !quoted;
      } else if (c == mark && !quoted) {
        out.add('$now'.trim());
        now.clear();
      } else {
        now.write(c);
      }
    }
    return [...out, '$now'.trim()];
  }

  /// Six letters nobody can guess from another ticket, and none twice.
  List<Ticket> tickets({required String Function() id, Random? random}) {
    final r = random ?? Random.secure(), used = <String>{};
    return [for (final g in guests) Ticket(id: id(), code: _code(r, used), guest: g.name, seat: g.seat)];
  }

  static String _code(Random r, Set<String> used) {
    while (true) {
      final c = [for (var i = 0; i < 6; i++) codeLetters[r.nextInt(codeLetters.length)]].join();
      if (used.add(c)) return c;
    }
  }
}
