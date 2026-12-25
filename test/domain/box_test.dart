import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/domain/box.dart';
import 'package:halfstub/domain/night.dart';

import 'cases.dart';

final at = DateTime.utc(2027, 1, 16, 19, 12);
Ticket ticket(String id, [String? code]) =>
    Ticket(id: id, code: code ?? 'CODE$id'.toUpperCase(), guest: 'G', seat: 'A1');
Night night(String id, List<Ticket> t) =>
    Night(id: id, title: 'N $id', venue: 'V', startsAt: at, roll: 'red', tickets: t);
Tear tear(String id, String ticket, {String door = 'Front', bool alone = false}) =>
    Tear(id: id, ticket: ticket, door: door, at: at, alone: alone);

void main() {
  late StubBox box;
  setUp(
    () => box = StubBox(
      night('sat', [ticket('t1', 'K7QM2X'), ticket('t2')]),
      others: [
        night('fri', [ticket('f1', 'FRY2')]),
      ],
    ),
  );

  test('the shared story', () {
    for (final (i, s) in story.indexed) {
      expect(box.put(tear(s.tear, s.ticket, door: s.door)).name, s.expect, reason: 'step $i');
    }
    expect({for (final t in box.tears) t.ticket: t.id}, storyTorn);
    expect({for (final c in box.clashes) c.extra.id}, storyClashes);
    expect(box.clashes.every((c) => c.kept.id == 'a'), isTrue);
  });

  test('wouldPut changes nothing', () {
    expect(box.wouldPut(tear('a', 't1')), Put.torn);
    expect(box.count, 0);
  });

  test('says who was in, when and where', () {
    expect(box.check('K7QM2X'), isNull);
    box.put(tear('a', 't1', door: 'Side'));
    final a = box.check('k7q-m2x ')! as AlreadyIn;
    expect((a.first.door, a.first.at), ('Side', at));
  });

  test('another evening is not the same as an unknown code', () {
    expect((box.check('FRY2')! as NotTonight).night.id, 'fri');
    expect((box.check(' zz-9 ')! as NoSuchTicket).code, 'ZZ9');
    expect((box.check('')! as NoSuchTicket).code, '');
  });

  test('the box phone wins over what a lonely door did', () {
    box.put(tear('mine', 't1', door: 'Side', alone: true));
    box.accept(tear('theirs', 't1'));
    expect(box.tearOf('t1')!.id, 'theirs');
    expect(box.clashes.single.extra.id, 'mine');
    box.accept(tear('theirs', 't1')); // said twice
    expect(box.clashes.length, 1);
    expect(box.wouldPut(tear('mine', 't1')), Put.again);
  });

  test('our own tear, confirmed, is no clash', () {
    box.put(tear('mine', 't1', alone: true));
    box.accept(tear('mine', 't1', alone: true));
    expect(box.clashes, isEmpty);
  });

  test('reads what it wrote, and leaves out only what is broken', () {
    final n = night('sat', [ticket('t1'), ticket('t2')]), j = n.toJson();
    expect(Night.read(j)!.toJson(), j);
    (j['tickets']! as List<Object?>).add({'id': 7});
    expect(Night.read(j)!.tickets.length, 2);
    expect(Night.read({'id': 'x'}), isNull);
    expect(Night.read({...j, 'startsAt': 'soon'}), isNull);
    final c = Clash(kept: tear('a', 't1'), extra: tear('b', 't1', alone: true));
    expect(Clash.read(c.toJson())!.toJson(), c.toJson());
    expect(Clash.read(Clash(kept: tear('a', 't1'), extra: tear('b', 't2')).toJson()), isNull);
    expect(Tear.read({...tear('a', 't1').toJson(), 'at': 'later'}), isNull);
  });
}
