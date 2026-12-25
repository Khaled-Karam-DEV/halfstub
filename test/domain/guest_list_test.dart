import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/domain/glance.dart';
import 'package:halfstub/domain/guest_list.dart';

void main() {
  List<String> names(String s) => [for (final g in GuestList.read(s).guests) '${g.name}/${g.seat}'];

  test('reads what people paste', () {
    expect(names('Noor Haddad, C14\r\n\r\n  Zoë Quill ;C15\nOnly A Name'), [
      'Noor Haddad/C14',
      'Zoë Quill/C15',
      'Only A Name/',
    ]);
    expect(names('Name\tSeat\nNoor, the drummer\tC14'), ['Noor, the drummer/C14']);
    expect(names('"Haddad, Noor",C14,extra'), ['Haddad, Noor/C14']);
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
    expect(g.isNew('A', at(5100)), isTrue);
    expect(g.isNew('A', at(6200)), isTrue, reason: 'it was away');
  });
}
