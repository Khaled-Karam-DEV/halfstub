import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/domain/glance.dart';
import 'package:halfstub/domain/guest_list.dart';
import 'package:halfstub/domain/night.dart';

void main() {
  List<String> names(String s) => [for (final g in GuestList.read(s).guests) '${g.name}/${g.seat}'];

  test('reads what people paste', () {
    expect(names('Noor Haddad, C14\r\n\r\n  Zoë Quill ;C15\nOnly A Name'), [
      'Noor Haddad/C14',
      'Zoë Quill/C15',
      'Only A Name/',
    ]);
    expect(names('Name\tSeat\nNoor, the drummer\tC14'), ['Noor, the drummer/C14']);
    expect(names('"Haddad, Noor",C14,,'), ['Haddad, Noor/C14']);
    expect(names(''), isEmpty);
    expect(names('Same Name\nSame Name'), hasLength(2), reason: 'two people can have one name');
  });

  test('says what is wrong, and where', () {
    final l = GuestList.read('Ann, A1\n, A2\nBen, a1\n${'x' * 81}, A3\nCy, ${'y' * 13}');
    expect(l.guests, hasLength(1));
    expect(l.problems, hasLength(4));
    expect(l.problems[0], 'Line 2 has no name');
    expect(l.problems[1], 'Line 3: seat a1 is already on line 1');
    expect(l.problems[2], startsWith('Line 4'));
    expect(GuestList.read(List.generate(3000, (i) => 'G $i').join('\n')).problems.single, contains('2000 is the most'));
  });

  test('columns that do not fit are said, never dropped', () {
    final l = GuestList.read('First name,Last name,Seat\nNoor,Haddad,C14\nTobias Brandt,C15');
    expect(l.guests, [(name: 'Tobias Brandt', seat: 'C15')]);
    expect(l.problems.single, 'Line 2: only a name and a seat fit, and “C14” is a third thing');
    expect(GuestList.read('Ann,,C14').problems, hasLength(1));
  });

  test('a name is as long here as it is in the database, and is never cut through a letter', () {
    const far = '\u{20BB7}'; // one letter, two units in Dart
    expect(GuestList.read('${far * 80}, ${far * 12}').problems, isEmpty);
    expect(GuestList.read(far * 81).problems, hasLength(1));
    expect(GuestList.read('A, ${far * 13}').problems.single, contains('“${far * 12}…”'));
    Map<String, Object?> ticket(int n) => {'id': 'a', 'code': 'AAAA', 'guest': far * n, 'seat': ''};
    expect(Ticket.read(ticket(80)), isNotNull);
    expect(Ticket.read(ticket(81)), isNull);
    final tear = Tear(id: 'x', ticket: 't', door: far * 20, at: DateTime.utc(2027)).toJson();
    expect(Tear.read(tear)!.door, far * 20);
  });

  test('2,000 codes, none twice, in letters that can be read aloud', () {
    final l = GuestList.read(List.generate(2000, (i) => 'G $i').join('\n'));
    var n = 0;
    final t = l.tickets(id: () => '${n++}');
    expect({for (final x in t) x.code}.length, 2000);
    expect(t.every((x) => RegExp(r'^[2-9A-HJKMNP-TV-Z]{6}$').hasMatch(x.code)), isTrue);
  });

  test('a ticket in front of the camera is one ticket', () {
    final g = Glance(), start = DateTime(2027);
    DateTime at(int ms) => start.add(Duration(milliseconds: ms));
    expect(g.isNew('A', at(0)), isTrue);
    for (var ms = 100; ms < 5000; ms += 900) {
      expect(g.isNew('A', at(ms)), isFalse);
    }
    expect(g.isNew('B', at(5000)), isTrue);
    expect(g.isNew('A', at(5100)), isFalse, reason: 'two tickets in the picture are read by turns');
    expect(g.isNew('B', at(5200)), isFalse);
    expect(g.isNew('a-', at(5300)), isFalse, reason: 'typed or scanned, it is one code');
    expect(g.isNew('A', at(6400)), isTrue, reason: 'it was away');
  });
}
