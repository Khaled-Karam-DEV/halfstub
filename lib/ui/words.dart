import '../domain/box.dart';
import '../domain/night.dart';
import 'ticket_card.dart';

/// Every sentence with a date, a time or an answer in it.
const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November',
  'December', //
];

String weekday(DateTime t) => _days[t.toLocal().weekday - 1];
String day(DateTime t) => '${weekday(t)} ${t.toLocal().day} ${_months[t.toLocal().month - 1]}';

/// As a venue prints it: 7.30
String clock(DateTime t) {
  final l = t.toLocal();
  return '${l.hour % 12 == 0 ? 12 : l.hour % 12}.${'${l.minute}'.padLeft(2, '0')}';
}

String doorName(String door) => door.toLowerCase().endsWith('door') ? door : '$door door';
String nightLine(Night n) => '${n.venue}, ${day(n.startsAt)}, ${clock(n.startsAt)}';
String many(int n, String one, [String? more]) => '$n ${n == 1 ? one : more ?? '${one}s'}';

/// Room for the eye, in fours: K7QM 2X
String spaced(String code) => code.replaceAllMapped(RegExp('.{4}(?=.)'), (m) => '${m[0]} ');

Print printOf(Night night, Ticket ticket, {required String word, required String note, String? stub}) {
  final at = night.tickets.indexWhere((t) => t.id == ticket.id) + 1;
  return Print(
    word: word,
    title: night.title,
    when: nightLine(night),
    guest: ticket.guest,
    note: note,
    seat: ticket.seat,
    stub: stub ?? 'Stub',
    stubNote: 'The door keeps this half',
    number: '$at'.padLeft(4, '0'),
    roll: night.roll,
    seed: at, //
  );
}

/// An answer as a ticket, or null when there is no ticket to show.
({Print print, CardState state})? cardOf(Night night, Answer a) => switch (a) {
  LetIn(:final ticket, :final tear) => (
    print: printOf(
      night,
      ticket,
      word: 'IN',
      note: '${doorName(tear.door)}, ${clock(tear.at)}',
      stub: tear.door, //
    ),
    state: CardState.tear,
  ),
  AlreadyIn(:final ticket, :final first) => (
    print: printOf(night, ticket, word: 'USED', note: '${doorName(first.door)}, ${clock(first.at)}', stub: first.door),
    state: CardState.torn,
  ),
  NotTonight(:final ticket, night: final other) => (
    print: printOf(
      other,
      ticket,
      word: weekday(other.startsAt).toUpperCase(),
      note: 'Not for tonight',
      stub: 'Not tonight', //
    ),
    state: CardState.whole,
  ),
  NoSuchTicket() || CouldNotSave() => null,
};

/// The same, for ears.
String spoken(Answer a) => switch (a) {
  LetIn(:final ticket, :final tear) =>
    'In. ${ticket.guest}, seat ${ticket.seat}${tear.alone ? '. This door is alone' : ''}',
  AlreadyIn(:final ticket, :final first) =>
    'Used. ${ticket.guest} went in at ${clock(first.at)}, ${doorName(first.door)}',
  NotTonight(:final ticket, :final night) => 'Not tonight. ${ticket.guest} has a ticket for ${day(night.startsAt)}',
  NoSuchTicket(:final code) => 'No ticket has the code ${shown(code)}',
  CouldNotSave() => 'This phone can not save. Nobody was let in',
};

/// A code from a stranger's sticker can be a whole web address.
String shown(String code) => code.length > 24 ? '${code.substring(0, 24)}…' : code;
