@Tags(['database'])
library;

import 'dart:convert';

import 'package:halfstub/data/cloud.dart';
import 'package:halfstub/data/cupboard.dart';
import 'package:halfstub/data/desk.dart';
import 'package:halfstub/data/shelf.dart';
import 'package:halfstub/domain/night.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'rules_test.dart' show Phone, aNight, fresh;

/// The app's own words to the real functions, by name, as the server's API does it.
class PostgresCloud implements Cloud {
  PostgresCloud(this.phone);
  final Phone phone;
  @override
  Future<Object?> ask(String function, Map<String, Object?> args) => phone.ask(
    'public.$function(${args.entries.map((e) => '${e.key} => @${e.key}${e.value is Map || e.value is List ? '::jsonb' : ''}').join(', ')})',
    {for (final e in args.entries) e.key: e.value is Map || e.value is List ? jsonEncode(e.value) : e.value},
  );
}

void main() {
  test('removing: gone when it is mine, harmless when it is not there, and said when it is not mine', () async {
    final night = Night.read(aNight(3).json)!, mine = PostgresCloud(await Phone.open());
    await removeNight(mine, night.id);
    await newDoorCode(mine, night, 'Front', sure: () async => false);
    final other = PostgresCloud(await Phone.open());
    await expectLater(removeNight(other, night.id), throwsA(isA<NotTheMaker>()));
    expect((await mine.ask('open_night', {'night_id': night.id}))! as Map, contains('night'));
    await removeNight(mine, night.id);
    expect(await mine.ask('open_night', {'night_id': night.id}), {'no': 'not_yours'});
  });

  test('three boxes in three places, racing for the same tickets, end up the same', () async {
    final n = aNight(60), night = Night.read(n.json)!;
    final organiser = PostgresCloud(await Phone.open());
    final code = (await newDoorCode(organiser, night, 'Front', sure: () async => false))!;
    final desks = [await KeeperDesk.open(night: night, door: 'Front', shelf: MemoryShelf())];
    final syncs = [CloudSync(desks.first, organiser, maker: true, every: const Duration(milliseconds: 40))];
    for (final door in ['Side', 'Back']) {
      final c = PostgresCloud(await Phone.open());
      final kept = await joinByCode(c, code, door, MemoryCupboard());
      expect(kept.night.tickets.length, 60);
      final d = await KeeperDesk.open(night: kept.night, door: door, shelf: MemoryShelf());
      desks.add(d);
      syncs.add(CloudSync(d, c, maker: false, every: const Duration(milliseconds: 40)));
    }
    for (final s in syncs) {
      addTearDown(s.dispose);
      s.start();
    }
    await Future.wait([
      for (final d in desks)
        () async {
          for (final t in [...night.tickets]..shuffle()) {
            await d.scan(t.code);
            await Future<void>.delayed(const Duration(milliseconds: 2));
          }
        }(),
    ]);
    String all(KeeperDesk d) => ([
      for (final t in d.box.tears) '${t.ticket} ${t.id}',
      for (final c in d.box.clashes) 'x ${c.extra.id}',
    ]..sort()).join('\n');
    for (var i = 0; i < 200 && (syncs.any((s) => s.waiting > 0) || {for (final d in desks) all(d)}.length > 1); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect({for (final d in desks) all(d)}, hasLength(1));
    expect(desks.first.box.count, 60);
    expect(desks.first.box.clashes, isNotEmpty, reason: 'otherwise nobody raced');
  });

  test('news is only for the doors of the night, and only what is new', () async {
    final p = await Phone.open(), other = await Phone.open(), n = aNight();
    await p.make(n.json);
    Future<Map<String, Object?>> news(Phone who, int after) =>
        who.ask('public.news(@n, @a, 0)', {'n': n.id, 'a': TypedValue(Type.bigInteger, after)});
    expect(await news(other, 0), {'no': 'not_yours'});
    await p.putAll(n.id, [
      {
        'id': fresh(),
        'ticket': n.tickets[0],
        'door': 'Front',
        'at': DateTime.now().toUtc().toIso8601String(),
        'alone': false,
      },
    ]);
    final first = await news(p, 0);
    expect(first['tears'], hasLength(1));
    expect((await news(p, (first['tearsAt']! as num).toInt()))['tears'], isEmpty);
  });
}
