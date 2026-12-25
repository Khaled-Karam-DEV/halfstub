@Tags(['database'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:halfstub/domain/box.dart';
import 'package:halfstub/domain/night.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../domain/cases.dart';

String key(Object seed) => seed.hashCode.toUnsigned(32).toRadixString(16).padLeft(32, '0');
var _n = 0;
String fresh() => (++_n + DateTime.now().microsecondsSinceEpoch).toRadixString(16).padLeft(32, '0');

/// One phone with its own connection and account, with the rights the app has and no more.
class Phone {
  Phone(this.db, this.id);
  final Connection db;
  final String id;

  static Future<Connection> admin() => Connection.open(
    Endpoint(
      host: '127.0.0.1',
      port: int.parse(Platform.environment['TEST_DB_PORT'] ?? '55455'),
      database: 'postgres',
      username: 'postgres',
      password: 'test',
    ),
    settings: const ConnectionSettings(sslMode: SslMode.disable),
  );

  static Future<Phone> open() async {
    final db = await admin();
    addTearDown(db.close);
    final id = '${(await db.execute('insert into auth.users default values returning id::text')).single.single}';
    await db.execute("select set_config('request.jwt.claims', '{\"sub\":\"$id\"}', false)");
    await db.execute('set role authenticated');
    return Phone(db, id);
  }

  Future<Map<String, Object?>> ask(String call, [Map<String, Object?> with_ = const {}]) async =>
      (await db.execute(Sql.named('select $call'), parameters: with_)).single.single! as Map<String, Object?>;

  Future<Map<String, Object?>> make(Map<String, Object?> night, [String door = 'Front']) =>
      ask('public.make_night(@n::jsonb, @d)', {'n': jsonEncode(night), 'd': door});
  Future<Map<String, Object?>> open_(String night) => ask('public.open_night(@n)', {'n': night});
  Future<Map<String, Object?>> join(String code, [String door = 'Side']) =>
      ask('public.join_night(@c, @d)', {'c': code, 'd': door});
  Future<Map<String, Object?>> putAll(String night, List<Object?> tears, {String? sent}) => ask(
    'public.put_tears(@n, @l::jsonb, @s)',
    {'n': night, 'l': jsonEncode(tears), 's': sent ?? DateTime.now().toUtc().toIso8601String()},
  );
  Future<Object?> put(String night, Tear t) async =>
      ((await putAll(night, [t.toJson()]))['answers']! as List<Object?>).single;
}

({String id, List<String> tickets, Map<String, Object?> json}) aNight([int n = 3]) {
  final id = fresh(), tickets = [for (var i = 0; i < n; i++) fresh()];
  return (
    id: id,
    tickets: tickets,
    json: {
      'id': id,
      'title': 'The Lighthouse Keepers',
      'venue': 'Saltmarsh Hall',
      'startsAt': '2027-01-16T19:30:00.000Z',
      'roll': 'red',
      'tickets': [
        for (final (i, t) in tickets.indexed)
          {
            'id': t,
            'code': 'QQ${1000 + i}'.replaceAll('0', 'Z').replaceAll('1', 'Y'),
            'guest': 'Guest $i',
            'seat': 'A$i',
          },
      ], //
    },
  );
}

Tear tear(String id, String ticket, {String door = 'Front', DateTime? at, bool alone = false}) =>
    Tear(id: id, ticket: ticket, door: door, at: at ?? DateTime.now().toUtc(), alone: alone);

void main() {
  test('a ticket of another evening tears nothing, even for somebody who has both', () async {
    final p = await Phone.open(), n = aNight(), other = aNight();
    await p.make(n.json);
    await p.make(other.json);
    expect(await p.put(n.id, tear(fresh(), other.tickets[0])), 'stranger');
    expect(await p.put(other.id, tear(fresh(), other.tickets[0])), 'torn');
    expect((await p.open_(n.id))['tears'], isEmpty);
  });

  test('the story: the database says the same as the box in the app', () async {
    final p = await Phone.open(), n = aNight();
    final code = (await p.make(n.json))['code'];
    expect(code, matches(r'^[2-9A-Z]{12}$'));
    final ids = {'t1': n.tickets[0], 't2': n.tickets[1], 'nobody': fresh()};
    final box = StubBox(Night.read((await p.open_(n.id))['night'])!);
    for (final s in story) {
      final t = tear(key('${n.id}${s.tear}'), ids[s.ticket]!, door: s.door);
      expect(await p.put(n.id, t), s.expect, reason: '$s');
      expect(box.put(t).name, s.expect, reason: '$s in the app');
    }
    final all = await p.open_(n.id);
    final tears = [for (final j in all['tears']! as List<Object?>) Tear.read(j)!];
    final clashes = [for (final j in all['clashes']! as List<Object?>) Clash.read(j)!];
    expect(
      {for (final t in tears) t.ticket: t.id},
      {for (final e in storyTorn.entries) ids[e.key]: key('${n.id}${e.value}')},
    );
    expect({for (final c in clashes) c.extra.id}, {for (final c in storyClashes) key('${n.id}$c')});
    expect({for (final c in clashes) c.extra.id}, {for (final c in box.clashes) c.extra.id});
    // What was read builds the same box again.
    final again = StubBox(box.night);
    tears.forEach(again.put);
    clashes.forEach(again.acceptClash);
    expect((again.count, again.clashes.length), (box.count, box.clashes.length));
  });

  test('two doors at the same moment: one torn, one clash, and the names prove who won', () async {
    final front = await Phone.open(), side = await Phone.open(), n = aNight(40);
    final code = (await front.make(n.json))['code']! as String;
    expect((await side.join('${code.substring(0, 4)}-${code.substring(4).toLowerCase()}'))['night'], n.id);
    for (final t in n.tickets) {
      final a = tear(fresh(), t), b = tear(fresh(), t, door: 'Side');
      final said = await Future.wait([front.put(n.id, a), side.put(n.id, b)]);
      expect(said, unorderedEquals(['torn', 'clash']));
      final won = said.first == 'torn' ? a : b;
      final state = await front.open_(n.id);
      expect((state['tears']! as List<Object?>).map((j) => Tear.read(j)!).firstWhere((x) => x.ticket == t).id, won.id);
    }
  });

  test('the ticket is the key: even with a console there is no second tear, and no change', () async {
    final p = await Phone.open(), n = aNight(), root = await Phone.admin();
    addTearDown(root.close);
    await p.make(n.json);
    await p.put(n.id, tear(fresh(), n.tickets[0]));
    Matcher code(String c) => throwsA(isA<ServerException>().having((e) => e.code, 'code', c));
    await expectLater(
      root.execute(
        "insert into public.tears (ticket, night, id, door, at, alone) values ('${n.tickets[0]}', '${n.id}', '${fresh()}', 'X', now(), false)",
      ),
      code('23505'),
    );
    await expectLater(root.execute("update public.tears set door = 'X' where night = '${n.id}'"), code('P0001'));
  });

  test('who may do what', () async {
    final owner = await Phone.open(), door = await Phone.open(), other = await Phone.open(), n = aNight();
    final code = (await owner.make(n.json))['code']! as String;
    await door.join(code);
    for (final who in [other]) {
      expect(await who.open_(n.id), {'no': 'not_yours'});
      expect(await who.putAll(n.id, [tear(fresh(), n.tickets[0]).toJson()]), {'no': 'not_yours'});
    }
    for (final who in [other, door]) {
      expect(await who.ask('public.new_door_code(@n)', {'n': n.id}), {'no': 'not_yours'});
      expect(await who.ask('public.remove_night(@n)', {'n': n.id}), {'no': 'not_yours'});
    }
    expect((await door.open_(n.id))['night'], isNotNull);
    final again = (await owner.ask('public.new_door_code(@n)', {'n': n.id}))['code']! as String;
    expect(await door.open_(n.id), {'no': 'not_yours'}, reason: 'the old code let it in');
    expect(await door.join(code), {'no': 'code'});
    expect((await door.join(again))['night'], n.id);
    expect(await owner.ask('public.remove_night(@n)', {'n': n.id}), isEmpty);
    final root = await Phone.admin();
    addTearDown(root.close);
    for (final t in ['tickets', 'doors', 'tears', 'clashes']) {
      expect(
        (await root.execute("select count(*) from public.$t where night = '${n.id}'")).single.single,
        0,
        reason: t,
      );
    }
  });

  test('tables are closed, and so is everything that comes later', () async {
    final p = await Phone.open(), root = await Phone.admin();
    addTearDown(root.close);
    Matcher refused() => throwsA(isA<ServerException>().having((e) => e.code, 'code', '42501'));
    for (final t in ['nights', 'tickets', 'doors', 'tears', 'clashes']) {
      await expectLater(p.db.execute('select * from public.$t'), refused(), reason: t);
      await expectLater(p.db.execute('delete from public.$t'), refused(), reason: t);
    }
    await expectLater(p.db.execute("select private.night('x')"), refused());
    await root.execute('create function public.later() returns int language sql as \$\$ select 1 \$\$');
    addTearDown(() async {
      final r = await Phone.admin();
      await r.execute('drop function public.later()');
      await r.close();
    });
    for (final role in ['anon', 'authenticated']) {
      expect(
        (await root.execute("select has_function_privilege('$role', 'public.later()', 'execute')")).single.single,
        isFalse,
      );
    }
    expect(
      (await root.execute("""select count(*) from pg_proc p join pg_namespace s on s.oid = p.pronamespace
      where s.nspname in ('public', 'private') and has_function_privilege('anon', p.oid, 'execute')""")).single.single,
      0,
    );
    final bare = await root.execute("""select c.conrelid::regclass::text || ' ' || c.conname from pg_constraint c
      where c.contype = 'f' and c.connamespace = 'public'::regnamespace and not exists (select 1 from pg_index i
        where i.indrelid = c.conrelid and (i.indkey::int2[])[0:cardinality(c.conkey) - 1] @> c.conkey)""");
    expect(bare, isEmpty, reason: 'foreign keys without an index');
  });

  test('guessing door codes stops after ten, also when all come at once', () async {
    final p = await Phone.open(), n = aNight(), owner = await Phone.open();
    final code = (await owner.make(n.json))['code']! as String;
    final more = [for (var i = 0; i < 3; i++) await Phone.admin()];
    for (final c in more) {
      addTearDown(c.close);
      await c.execute("select set_config('request.jwt.claims', '{\"sub\":\"${p.id}\"}', false)");
      await c.execute('set role authenticated');
    }
    final same = [p, for (final c in more) Phone(c, p.id)];
    final said = await Future.wait([for (var i = 0; i < 40; i++) same[i % 4].join('WRNGCDE$i')]);
    expect(said.where((s) => s['no'] == 'code').length, 10);
    expect(await p.join(code), {'no': 'wait'}, reason: 'the right one has to wait too');
    expect((await (await Phone.open()).join(code))['night'], n.id);
  });

  test('a wrong clock, a time in the future, and rubbish', () async {
    final p = await Phone.open(), n = aNight(6);
    await p.make(n.json);
    final now = DateTime.now().toUtc(), ahead = now.add(const Duration(minutes: 28));
    await p.putAll(n.id, [
      tear(fresh(), n.tickets[0], at: ahead.subtract(const Duration(minutes: 5))).toJson(),
    ], sent: ahead.toIso8601String());
    await p.putAll(n.id, [tear(fresh(), n.tickets[1], at: now.add(const Duration(days: 9))).toJson()]);
    final at = {
      for (final j in (await p.open_(n.id))['tears']! as List<Object?>) Tear.read(j)!.ticket: Tear.read(j)!.at,
    };
    expect(at[n.tickets[0]]!.difference(now).inSeconds, closeTo(-300, 5));
    expect(at[n.tickets[1]]!.difference(now).inSeconds, closeTo(0, 5));
    final good = tear(fresh(), n.tickets[2]).toJson();
    final said = await p.putAll(n.id, [
      7,
      null,
      <String, Object?>{},
      {...good, 'at': 'infinity'},
      {...good, 'at': '2027-02-30T10:00:00Z'},
      {...good, 'alone': 'true'},
      {...good, 'id': 'short'}, {...good, 'door': ' '}, {...good, 'door': 'x' * 21}, good, //
    ]);
    expect(said['answers'], [...List.filled(9, 'broken'), 'torn']);
    for (final bad in [await p.putAll(n.id, [], sent: 'now'), await p.putAll(n.id, List.filled(501, good))]) {
      expect(bad, {'no': 'broken'});
    }
  });

  test('a night is made whole or not at all', () async {
    final p = await Phone.open(), n = aNight();
    final tickets = n.json['tickets']! as List<Object?>, first = tickets.first! as Map<String, Object?>;
    for (final (bad, why) in [
      ({...n.json, 'title': ''}, 'broken'),
      ({...n.json, 'startsAt': '2027-01-16'}, 'broken'),
      ({...n.json, 'roll': 'blue'}, 'broken'),
      ({...n.json, 'tickets': <Object?>[]}, 'too_many'), ({...n.json, 'tickets': List.filled(2001, first)}, 'too_many'),
      (
        {
          ...n.json,
          'tickets': [
            first,
            {...first, 'id': fresh()},
          ],
        },
        'double',
      ),
      (
        {
          ...n.json,
          'tickets': [
            first,
            {...first, 'id': fresh(), 'code': 'A'},
          ],
        },
        'broken',
      ), //
    ]) {
      expect(await p.make(bad), {'no': why});
    }
    expect((await p.db.execute('select public.my_nights()')).single.single, isEmpty);
    await p.make(n.json);
    expect(await p.make(n.json), {'no': 'exists'}, reason: 'sent again after a lost answer');
    final mine = (await p.db.execute('select public.my_nights()')).single.single! as List<Object?>;
    expect(mine.single, containsPair('tickets', 3));
  });

  test('2,000 tickets and 500 tears at once are quick enough for a phone', () async {
    final p = await Phone.open(), id = fresh(), tickets = [for (var i = 0; i < 2000; i++) fresh()];
    const l = codeLetters;
    final w = Stopwatch()..start();
    final made = await p.make({
      ...aNight().json, 'id': id,
      'tickets': [
        for (final (i, t) in tickets.indexed)
          {'id': t, 'code': 'QQ${l[i ~/ 900]}${l[i ~/ 30 % 30]}${l[i % 30]}', 'guest': 'G', 'seat': ''},
      ], //
    });
    expect(made['code'], isNotNull);
    await p.putAll(id, [for (final t in tickets.take(500)) tear(fresh(), t).toJson()]);
    final state = await p.open_(id);
    expect((Night.read(state['night'])!.tickets.length, (state['tears']! as List<Object?>).length), (2000, 500));
    // ignore: avoid_print
    print('make, tear 500 and open: ${w.elapsedMilliseconds} ms');
    expect(w.elapsed, lessThan(const Duration(seconds: 8)));
  });
}
