import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/desk.dart';
import 'package:halfstub/domain/box.dart';
import 'package:halfstub/domain/night.dart';
import 'package:halfstub/link/line.dart';

import 'desk_test.dart' show CountingShelf, night, quick, until, wait;

/// One evening in which everything goes wrong in turn. The seed makes it the same evening each time it is run.
Future<String> longNight(int seed) async {
  const n = 120, names = ['Side', 'Back', 'Stage'];
  final r = Random(seed),
      shelves = {
        // A real disk takes a moment, and that is when things happen.
        for (final d in ['Front', ...names]) d: CountingShelf()..each = const Duration(milliseconds: 4),
      };
  final lines = <Line>[], desks = <String, Desk>{}, let = <String, List<Tear>>{}, asked = <Future<void>>[];
  var cut = false, stop = false;
  final did = <String, int>{};

  Future<Line> dial() async {
    final box = desks['Front'];
    if (cut || box == null) throw const LineLost();
    final (a, b) = MemoryLine.pair(delay: const Duration(milliseconds: 2));
    (box as KeeperDesk).attach(a);
    lines.add(b);
    return b;
  }

  Future<void> hangUp() async {
    for (final l in [...lines]) {
      await l.close();
    }
    lines.clear();
  }

  Future<void> on(String d) async => desks[d] = d == 'Front'
      ? await KeeperDesk.open(night: night(n), door: d, shelf: shelves[d]!, times: quick)
      : shelves[d]!.lines.isEmpty && !cut && desks['Front'] != null
      ? await DoorDesk.join(dial: dial, door: d, phone: 'p$d', times: quick, shelf: (_) async => shelves[d]!)
      : await DoorDesk.reopen(night: night(n), dial: dial, door: d, phone: 'p$d', times: quick, shelf: shelves[d]!);

  Future<void> off(String d) async {
    desks.remove(d)?.dispose();
    // As the app does: it opens an evening again only after the last write.
    await shelves[d]!.idle();
    if (d == 'Front') await hangUp();
  }

  await on('Front');
  for (final d in names) {
    await on(d);
  }

  final guests = () async {
    while (!stop) {
      final d = desks.values.elementAt(r.nextInt(desks.length)), t = r.nextInt(n);
      asked.add(
        d.scan('C$t').then((a) {
          if (a case LetIn(:final tear)) (let['sat-$t'] ??= []).add(tear);
        }),
      );
      await wait(2);
    }
  }();
  final trouble = <String, Future<void> Function()>{
    'line cut': () async {
      cut = true;
      await hangUp();
      await wait(40 + r.nextInt(120));
      cut = false;
    },
    'phone off': () async {
      final d = names[r.nextInt(3)];
      await off(d);
      await wait(r.nextInt(60));
      await on(d);
    },
    'box off': () async {
      await off('Front');
      await wait(r.nextInt(120));
      await on('Front');
    },
    'disk full': () async {
      final s = shelves.values.elementAt(r.nextInt(4))..full = true;
      await wait(30 + r.nextInt(60));
      s.full = false;
    },
  };
  for (var i = 0; i < 24; i++) {
    final what = trouble.keys.elementAt(i < 4 ? i : r.nextInt(4));
    did[what] = (did[what] ?? 0) + 1;
    await trouble[what]!();
    await wait(r.nextInt(60));
  }
  stop = true;
  await guests;
  await Future.wait(asked);

  bool same(Desk d) {
    final box = desks['Front']!.box;
    return d.unshared == 0 &&
        d.box.count == box.count &&
        d.box.clashes.length == box.clashes.length &&
        box.tears.every((t) => d.box.tearOf(t.ticket)?.id == t.id);
  }

  await until(() => desks.values.every(same), 'seed $seed: every phone tells the same story', seconds: 15);
  final box = desks['Front']!.box, written = {for (final t in box.tears) t.id, for (final c in box.clashes) c.extra.id};
  for (final MapEntry(:key, :value) in let.entries) {
    expect(
      written,
      containsAll(value.map((t) => t.id)),
      reason: 'seed $seed, $key: whoever was let in is written down',
    );
    expect(
      value.where((t) => !t.alone).length,
      lessThanOrEqualTo(1),
      reason: 'seed $seed, $key: let in twice by the box',
    );
  }
  // And the other way round: a clash says that two guests came in, so a door must have let the second one in.
  for (final c in box.clashes.where((c) => c.extra.alone)) {
    expect(
      let[c.extra.ticket]?.map((t) => t.id) ?? const <String>[],
      contains(c.extra.id),
      reason: 'seed $seed: a clash about somebody who never got in',
    );
  }
  // After all phones are switched off and on again, the story is still the same.
  final before = (box.count, box.clashes.length);
  for (final d in [...names, 'Front']) {
    await off(d);
  }
  for (final d in ['Front', ...names]) {
    await on(d);
  }
  await until(
    () => desks.values.every(same),
    'seed $seed: the same after switching everything off and on',
    seconds: 15,
  );
  expect((desks['Front']!.box.count, desks['Front']!.box.clashes.length), before);
  for (final d in [...names, 'Front']) {
    await off(d);
  }
  return 'seed $seed: $did, ${before.$1} in, ${before.$2} clashes';
}

void main() {
  // Other evenings, to look for what these six do not find: --dart-define=NIGHTS=100
  const first = int.fromEnvironment('NIGHTS', defaultValue: 1);
  test(
    'long nights: lines cut, phones off, full disks, and in the end one story',
    () async {
      final stories = await Future.wait([for (var seed = first; seed < first + 6; seed++) longNight(seed)]);
      // ignore: avoid_print
      stories.forEach(print);
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );
}
