import '../domain/night.dart';

/// Saltmarsh Hall and everybody in it are invented.
const demoVenue = 'Saltmarsh Hall';

const _first = [
  'Noor', 'Tobias', 'Wren', 'Ines', 'Callum', 'Priya', 'Magnus', 'Odile', 'Rafferty', 'Salma', 'Bertil', 'Juno', 'Kofi',
  'Marguerite', 'Dev', 'Astrid', 'Yusuf', 'Hester', 'Leif', 'Anouk', 'Perran', 'Zadie', 'Emeka', //
];
const _last = [
  'Haddad', 'Brandt', 'Okafor', 'Pellow', 'Lindqvist', 'Trevanion', 'Castellane', 'Mistry', 'Quill', 'Ferreira',
  'Holloway', 'Nakagawa', 'Penrose', 'Abara', 'Vance', 'Sundby', 'Tregear', //
];

const _rows = 'ABCDEFGH', _perRow = 15, _seats = 118;

/// The same six letters every time for the same seat, and not in any order a person would guess.
String _code(int n, int salt) {
  var x = (n + 1) * 48271 + salt * 69621;
  final out = StringBuffer();
  for (var i = 0; i < 6; i++) {
    x = (x * 48271 + 11) % 2147483647;
    out.write(codeLetters[x % codeLetters.length]);
  }
  return out.toString();
}

Night _night(String id, String title, DateTime at, String roll, int salt) => Night(
  id: id,
  title: title,
  venue: demoVenue,
  startsAt: at,
  roll: roll,
  tickets: [
    for (var n = 0; n < _seats; n++)
      Ticket(
        id: '$id-$n',
        code: _code(n, salt),
        guest: '${_first[(n * 7) % _first.length]} ${_last[(n * 5 + n ~/ 23) % _last.length]}',
        seat: '${_rows[n ~/ _perRow]}${n % _perRow + 1}',
      ),
  ],
);

final demoNight = _night('sat', 'The Lighthouse Keepers', DateTime(2027, 1, 16, 19, 30), 'red', 1);

/// Last night's roll was green.
final demoOther = _night('fri', 'Salt and Rope, a folk evening', DateTime(2027, 1, 15, 20), 'green', 2);
