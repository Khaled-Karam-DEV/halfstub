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
    expect((box.check('fry-2')! as NotTonight).night.title, 'N fri');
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

  test('no tear is ever lost, in any order of what the box phone says', () {
    final a = tear('a', 't1'), b = tear('b', 't1'), mine = tear('mine', 't1');
    final said = <void Function(StubBox)>[
      (x) => x.put(mine),
      (x) => x.accept(a),
      (x) => x.acceptClash(Clash(kept: a, extra: b)),
      (x) => x.acceptClash(Clash(kept: a, extra: mine)),
    ];
    void orders(List<int> done) {
      if (done.length == said.length) {
        final x = StubBox(box.night);
        for (final i in done) {
          said[i](x);
        }
        expect(x.tearOf('t1')!.id, 'a', reason: '$done');
        expect({for (final c in x.clashes) c.extra.id}, {'b', 'mine'}, reason: '$done');
        expect(x.clashes.every((c) => c.kept.id == 'a'), isTrue, reason: '$done');
        return;
      }
      for (var i = 0; i < said.length; i++) {
        if (!done.contains(i)) orders([...done, i]);
      }
    }

    orders([]);
  });

  test('the box may change its mind, and nothing contradicts itself', () {
    box
      ..put(tear('a', 't1'))
      ..put(tear('b', 't1'))
      ..acceptClash(Clash(kept: tear('b', 't1'), extra: tear('a', 't1')));
    expect((box.tearOf('t1')!.id, box.clashes.single.extra.id), ('b', 'a'));
    box.accept(tear('c', 't1'));
    expect({for (final c in box.clashes) (c.kept.id, c.extra.id)}, {('c', 'a'), ('c', 'b')});
  });

  test('one tear can not belong to two tickets', () {
    box
      ..put(tear('a', 't1'))
      ..put(tear('b', 't1'));
    expect(box.put(tear('a', 't2')), Put.stranger);
    expect(box.put(tear('b', 't2')), Put.stranger);
    box.accept(tear('a', 't2'));
    expect(box.tearOf('t2'), isNull);
  });

  test('a night that would turn guests away is read with care', () {
    Map<String, Object?> j(List<Object?> tickets, {String title = 'T', String at = '2027-01-16T19:30:00.000Z'}) => {
      'id': 'x',
      'title': title,
      'venue': 'V',
      'startsAt': at,
      'roll': 'red',
      'tickets': tickets,
    };
    Map<String, Object?> t(String id, String code, [String guest = 'G']) => {
      'id': id,
      'code': code,
      'guest': guest,
      'seat': 'A1',
    };
    final n = Night.read(
      j([t('1', 'ab-12'), t('2', 'AB12'), t('1', 'ZZZZ'), t('4', 'QQQQ', 'x' * 81), t('5', ' - ')]),
    )!;
    expect((n.withCode('ab 12')!.id, n.tickets.length, n.skipped), ('1', 1, 4));
    expect(Night.read(j([], title: 'x' * 61)), isNull);
    expect(Night.read(j([], at: '2027-01-16T19:30:00')), isNull);
    expect(Night.read(j([], at: '2027-13-45T19:30:00Z')), isNull);
    expect(Night.read(j([], at: '2027-01-16T19:30:00Z')), isNotNull);
  });

  test('times as phones, Postgres and people write them', () {
    final want = DateTime.utc(2027, 1, 16, 19, 30);
    for (final ok in [
      '2027-01-16T19:30:00Z', '2027-01-16T19:30:00.000Z', '2027-01-16T19:30:00+00:00', '2027-01-16 19:30:00+00',
      '2027-01-16T21:30:00+02:00', '2027-01-16T14:00:00-0530', '2027-01-16T19:30:00.000000+00:00', //
    ]) {
      expect(readTime(ok), want, reason: ok);
      expect(readTime(ok)!.isUtc, isTrue);
    }
    for (final bad in [
      '', 'soon', '2027-01-16', '2027-01-16T19:30:00', '2027-02-30T19:30:00Z', '2027-01-16T24:01:00Z',
      '2027-01-16T19:60:00Z', 'infinity', '2027-01-16T19:30:00Z ', '2027-01-16T19:30:00+99:99', //
    ]) {
      expect(readTime(bad), isNull, reason: bad);
    }
  });

  test('how many tickets were left out is not forgotten', () {
    final j = night('x', [ticket('1'), ticket('1')]).toJson();
    expect(Night.read(Night.read(j)!.toJson())!.skipped, 1);
    for (final odd in <Object>[-5, 1 << 40, 'x']) {
      expect(Night.read({...j, 'skipped': odd})!.skipped, 0);
    }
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
