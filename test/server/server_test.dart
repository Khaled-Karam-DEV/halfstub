@Tags(['database'])
library;

import 'dart:io';

import 'package:halfstub/data/cloud.dart';
import 'package:halfstub/data/cupboard.dart';
import 'package:halfstub/data/desk.dart';
import 'package:halfstub/data/shelf.dart';
import 'package:halfstub/data/supabase_cloud.dart';
import 'package:halfstub/domain/box.dart';
import 'package:halfstub/domain/night.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:test/test.dart';

import '../database/rules_test.dart' show aNight;

/// The app's own client against a whole Supabase: real accounts, the real API, real roles.
SupabaseCloud phone() => SupabaseCloud(
  SupabaseClient(
    Platform.environment['TEST_SUPABASE_URL']!,
    Platform.environment['TEST_SUPABASE_KEY']!,
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  ),
);

void main() {
  test('two far doors, one ticket, the same moment: one is in, the other is a clash that both see', () async {
    final night = Night.read(aNight(30).json)!, maker = phone(), far = phone();
    final box = await KeeperDesk.open(night: night, door: 'Front', shelf: MemoryShelf());
    final code = await newDoorCode(maker, night, 'Front', sure: () async => false);
    final opened = await joinByCode(far, code!, 'Back', MemoryCupboard());
    expect(opened.night.tickets.length, 30);
    final back = await KeeperDesk.open(night: opened.night, door: 'Back', shelf: MemoryShelf());

    for (final t in night.tickets.take(10)) {
      expect(await box.scan(t.code), isA<LetIn>());
      expect(await back.scan(t.code), isA<LetIn>(), reason: 'neither can hear the other yet');
    }
    final a = CloudSync(box, maker, maker: true), b = CloudSync(back, far, maker: false);
    await Future.wait([a.run(), b.run()]);
    await Future.wait([a.run(), b.run()]);
    await a.run();
    expect((a.state, b.state), (CloudState.fine, CloudState.fine));
    expect((box.box.count, back.box.count), (10, 10));
    expect((box.box.clashes.length, back.box.clashes.length), (10, 10));
    for (final t in night.tickets.take(10)) {
      expect(box.box.tearOf(t.id)?.id, back.box.tearOf(t.id)?.id, reason: 'both believe the same door');
    }
  });

  test('a stranger with a real account gets nothing: no table, no evening, no list of codes', () async {
    final night = Night.read(aNight(3).json)!, maker = phone(), stranger = phone();
    await newDoorCode(maker, night, 'Front', sure: () async => false);
    expect(await stranger.ask('open_night', {'night_id': night.id}), {'no': 'not_yours'});
    for (final table in ['nights', 'tickets', 'tears', 'doors', 'clashes']) {
      for (final c in [stranger.client, maker.client]) {
        await expectLater(c.from(table).select(), throwsA(isA<PostgrestException>()), reason: table);
        await expectLater(c.from(table).delete().neq('id', '0'), throwsA(isA<PostgrestException>()), reason: table);
      }
    }
    await expectLater(removeNight(stranger, night.id), throwsA(isA<NotTheMaker>()));
  });

  test('without an account nothing can be called at all', () async {
    final c = phone().client;
    for (final f in ['open_night', 'remove_night']) {
      await expectLater(c.rpc<Object?>(f, params: {'night_id': 'x'}), throwsA(isA<PostgrestException>()), reason: f);
    }
  });
}
