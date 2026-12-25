import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/cloud.dart';
import 'package:halfstub/data/cupboard.dart';
import 'package:halfstub/data/demo_night.dart';
import 'package:halfstub/data/desk.dart';
import 'package:halfstub/data/shelf.dart';
import 'package:halfstub/data/supabase_cloud.dart';
import 'package:halfstub/domain/box.dart';
import 'package:halfstub/domain/night.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;

/// The rules of the database in a few lines. The real ones are tried in test/database.
class FakeCloud implements Cloud {
  Night? night;
  bool broken = false, closed = false, nonsense = false;

  bool tooMany = false;

  /// Keeps everybody waiting until it is switched off.
  bool silent = false;

  /// The answer to everything, when it is set.
  String? no;
  final asked = <String>[];
  final tears = <Tear>[], clashes = <Clash>[];

  @override
  Future<Object?> ask(String function, Map<String, Object?> args) async {
    asked.add(function);
    await Future<void>.delayed(Duration.zero);
    while (silent) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (broken) throw TimeoutException('no internet');
    if (nonsense) return {'tears': 4};
    if (no != null) return {'no': no};
    if (function == 'make_night') {
      if (night != null) return {'no': 'exists'};
      final list = (args['night']! as Map)['tickets'] as List;
      final twins = {for (final t in list) (t as Map)['code']}.length < list.length;
      if (twins) return {'no': tooMany ? 'too_many' : 'double'};
      night = Night.read(args['night']);
      return {'code': 'ABCD23456789'};
    }
    if (night == null) return {'no': function == 'join_night' ? 'code' : 'not_yours'};
    if (closed) return {'no': 'not_yours'};
    return switch (function) {
      'join_night' => {'night': night!.id},
      'open_night' => {
        'night': night!.toJson(),
        'tears': [for (final t in tears) t.toJson()],
        'clashes': [for (final c in clashes) c.toJson()],
      },
      'remove_night' => () {
        night = null;
        return <String, Object?>{};
      }(),
      'new_door_code' => {'code': 'NEWCODE23456'},
      'news' => {
        'tears': [for (final t in tears.skip(args['tears_after']! as int)) t.toJson()],
        'clashes': [for (final c in clashes.skip(args['clashes_after']! as int)) c.toJson()],
        'tearsAt': tears.length,
        'clashesAt': clashes.length,
      },
      'put_tears' => {
        'answers': [for (final j in args['list']! as List<Object?>) _put(Tear.read(j)!)],
      },
      _ => {'no': 'broken'},
    };
  }

  bool strange = false;
  String _put(Tear t) {
    if (strange) return 'stranger';
    if (tears.any((x) => x.id == t.id) || clashes.any((c) => c.extra.id == t.id)) return 'again';
    for (final x in tears) {
      if (x.ticket != t.ticket) continue;
      clashes.add(Clash(kept: x, extra: t));
      return 'clash';
    }
    tears.add(t);
    return 'torn';
  }
}

void main() {
  Future<KeeperDesk> keeper(String door, [Shelf? shelf]) =>
      KeeperDesk.open(night: demoNight, door: door, shelf: shelf ?? MemoryShelf());
  String code(int i) => demoNight.tickets[i].code;

  CloudSync sync(KeeperDesk d, Cloud c, {bool maker = true}) {
    final s = CloudSync(d, c, maker: maker, every: const Duration(hours: 1));
    addTearDown(s.dispose);
    return s;
  }

  test('two boxes that never see each other meet on the server, and both know the clash', () async {
    final c = FakeCloud(), a = await keeper('Front'), b = await keeper('Side');
    final up = sync(a, c), far = sync(b, c, maker: false);
    await a.scan(code(1));
    await b.scan(code(1));
    await b.scan(code(2));
    expect(far.waiting, 2);
    await up.run();
    await far.run();
    await up.run();
    for (final d in [a, b]) {
      expect(d.box.count, 2);
      expect(d.box.clashes, hasLength(1));
      expect(d.box.clashes.single.kept.door, 'Front');
    }
    expect((up.waiting, far.waiting, up.state, far.state), (0, 0, CloudState.fine, CloudState.fine));
    expect(await a.scan(code(2)), isA<AlreadyIn>());
  });

  test('without internet the door goes on, and nothing is lost', () async {
    final c = FakeCloud()..broken = true, a = await keeper('Front'), s = sync(a, c);
    await s.run();
    expect(await a.scan(code(1)), isA<LetIn>());
    expect((s.state, s.waiting), (CloudState.away, 1));
    c
      ..broken = false
      ..nonsense = true;
    await s.run();
    expect((s.state, s.waiting), (CloudState.away, 1), reason: 'an answer nobody can read is no answer');
    c.nonsense = false;
    await s.run();
    expect((s.state, s.waiting, c.tears.length), (CloudState.fine, 0, 1));
  });

  test('what the server said is saved here, and a full disk makes it ask again', () async {
    final c = FakeCloud(), a = await keeper('Front');
    await a.scan(code(1));
    await sync(a, c).run();
    final shelf = MemoryShelf()..full = true, b = await keeper('Side', shelf), s = sync(b, c, maker: false);
    await s.run();
    expect((s.state, b.box.count), (CloudState.away, 0));
    shelf.full = false;
    await s.run();
    expect((s.state, b.box.count), (CloudState.fine, 1));
    expect((await keeper('Side', shelf)).box.count, 1, reason: 'after a restart too');
  });

  test('an evening the organiser removed is not brought back by another phone', () async {
    final c = FakeCloud(), far = MemoryCupboard();
    await sync(await keeper('Front'), c).run();
    final kept = await joinByCode(c, 'ABCD23456789', 'Side', far);
    expect((kept.isKeeper, kept.visitor), (true, true));
    expect(Kept.read(kept.toJson())!.visitor, isTrue);
    c.night = null;
    final s = sync(await keeper('Side'), c, maker: false);
    await s.run();
    expect(s.state, CloudState.closed);
    expect(c.night, isNull);
    final before = c.asked.length;
    await s.run();
    expect(c.asked.length, before, reason: 'it does not go on asking');
    await expectLater(joinByCode(c, 'ABCD23456789', 'Side', far), throwsA(isA<CloudSaysNo>()));
  });

  test('who was in before a far phone joined is known there at once, also when the internet goes', () async {
    final c = FakeCloud(), a = await keeper('Front'), b = await keeper('Side'), far = MemoryCupboard();
    await a.scan(code(1));
    await b.scan(code(1));
    await a.scan(code(2));
    await sync(a, c).run();
    await sync(b, c, maker: false).run();
    final kept = await joinByCode(c, 'ABCD23456789', 'Back', far);
    c.broken = true;
    final d = await KeeperDesk.open(night: kept.night, door: 'Back', shelf: far.shelf(kept.night.id));
    expect(await d.scan(code(1)), isA<AlreadyIn>());
    expect(await d.scan(code(2)), isA<AlreadyIn>());
    expect(d.box.clashes, hasLength(1));
  });

  test('a new door code cuts others off, so it is asked first, and only then', () async {
    final c = FakeCloud();
    var asked = 0;
    Future<String?> make({required bool yes}) => newDoorCode(
      c,
      demoNight,
      'Front',
      sure: () async {
        asked++;
        return yes;
      },
    );
    expect((await make(yes: false), asked), ('ABCD23456789', 0), reason: 'nobody can have an older one');
    expect((await make(yes: false), asked), (null, 1));
    expect(c.asked, isNot(contains('new_door_code')));
    expect((await make(yes: true), asked), ('NEWCODE23456', 2));
  });

  test('a no is told apart: another code, a refused evening, and no account yet', () async {
    for (final (no, state, more) in [
      ('not_yours', CloudState.closed, 0),
      ('too_many', CloudState.refused, 0),
      ('sign_in', CloudState.away, 1),
    ]) {
      final c = FakeCloud()..no = no, s = sync(await keeper('Front'), c);
      await s.run();
      expect(s.state, state, reason: no);
      final before = c.asked.length;
      await s.run();
      expect(c.asked.length - before, more, reason: no);
    }
  });

  test('a tear the server has no ticket for is counted, not hidden', () async {
    final c = FakeCloud()..strange = true, a = await keeper('Front'), s = sync(a, c);
    await a.scan(code(1));
    await s.run();
    expect((s.state, s.unwanted, s.waiting), (CloudState.fine, 1, 0));
  });

  test('removing from the server reads the answer', () async {
    final c = FakeCloud();
    await removeNight(c, demoNight.id);
    c.tooMany = true;
    await removeNight(c, demoNight.id);
    expect(c.night, isNull, reason: 'it was never there, and asking made nothing');
    expect(c.asked, ['remove_night', 'make_night', 'remove_night', 'make_night']);
    c
      ..night = demoNight
      ..closed = true;
    await expectLater(removeNight(c, demoNight.id), throwsA(isA<NotTheMaker>()));
    expect(c.night!.tickets, hasLength(demoNight.tickets.length));
    c.no = 'sign_in';
    await expectLater(removeNight(c, 'x'), throwsA(isA<CloudSaysNo>()));
  });

  test('what the server lacks is counted, and silence is not zero', () async {
    final c = FakeCloud(), a = await keeper('Front');
    await a.scan(code(1));
    await sync(a, c).run();
    await a.scan(code(2));
    expect(await unsent(c, a.box), 1);
    c.broken = true;
    expect(await unsent(c, a.box), isNull);
  });

  test(
    'the server finds the session too old, but this phone, with a slow clock, does not: it renews it once',
    () async {
      String pass(int n) => [
        '{"alg":"HS256","typ":"JWT"}',
        '{"sub":"u","n":$n,"exp":${DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600}}',
        'x',
      ].map((p) => base64Url.encode(utf8.encode(p)).replaceAll('=', '')).join('.');
      var renewed = 0, asked = 0, never = false;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        await r.drain<void>();
        Object? body;
        if (r.uri.path.startsWith('/auth')) {
          if (r.uri.path.endsWith('/token')) renewed++;
          body = {
            'access_token': pass(renewed),
            'refresh_token': 'r',
            'token_type': 'bearer',
            'expires_in': 3600,
            'user': {'id': 'u', 'aud': 'a', 'created_at': '2027-01-01T00:00:00Z', 'app_metadata': <String, Object?>{}},
          };
        } else {
          asked++;
          final old = never || r.headers.value('authorization') != 'Bearer ${pass(1)}' && renewed == 0;
          r.response.statusCode = old ? 401 : 200;
          body = old ? {'code': 'PGRST303', 'message': 'JWT expired'} : {'fine': true};
        }
        r.response.headers.contentType = ContentType.json;
        r.response.write(jsonEncode(body));
        await r.response.close();
      });
      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'sb_publishable_x',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final cloud = SupabaseCloud(client);
      expect(await Future.wait([cloud.ask('news', {}), cloud.ask('news', {})]), [
        {'fine': true},
        {'fine': true},
      ]);
      expect(renewed, 1, reason: 'two questions, one new session');
      never = true;
      asked = 0;
      await expectLater(cloud.ask('news', {}), throwsA(isA<PostgrestException>()));
      expect((asked, renewed), (2, 2), reason: 'once, not for ever');
      await client.dispose();
      await server.close(force: true);
    },
  );

  test('half a setting stops the app instead of showing invented guests', () {
    expect(serverSettings('', ' '), isNull);
    expect(serverSettings('https://a.example', 'sb_publishable_x')!.url, 'https://a.example');
    String oldKey(String role) => [
      '{"alg":"HS256"}',
      '{"role":"$role"}',
      'x',
    ].map((p) => base64Url.encode(utf8.encode(p)).replaceAll('=', '')).join('.');
    expect(serverSettings('https://a.example', oldKey('anon'))!.key, oldKey('anon'));
    for (final (u, k) in [
      ('https://a.example', ''),
      ('', 'sb_publishable_x'),
      ('a.example', 'sb_publishable_x'),
      (
        'https://a.example',
        'sb_'
            'secret_x',
      ),
      ('https://a.example', oldKey('service_role')),
      ('https://a.example', oldKey('supabase_admin')),
      ('https://a.example', 'a.b.c'),
    ]) {
      expect(() => serverSettings(u, k), throwsFormatException, reason: '$u $k');
    }
  });
}
