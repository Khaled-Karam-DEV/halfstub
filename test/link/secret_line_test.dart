import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/link/box_server.dart';
import 'package:halfstub/link/invite.dart';
import 'package:halfstub/link/line.dart';
import 'package:halfstub/link/secret_line.dart';

final here = InternetAddress.loopbackIPv4;

void main() {
  late BoxServer server;
  late StreamController<Line> lines;
  final key = randomBytes(32);
  setUp(() async {
    lines = StreamController.broadcast();
    server = await BoxServer.open(key: key, onLine: lines.add, on: here);
  });
  tearDown(() async {
    await server.close();
    await lines.close();
  });
  Invite invite([Uint8List? k]) => Invite(addresses: ['127.0.0.1'], port: server.port, key: k ?? key);

  test('both ways, in order, small and large', () async {
    final boxSide = lines.stream.first;
    final door = await callBox(invite()), box = await boxSide;
    final large = 'ü' * 300000;
    door
      ..send({'n': 1})
      ..send({'n': 2, 'x': large});
    // Not take() or first: to stop listening is to hang up.
    final atBox = StreamIterator(box.incoming), atDoor = StreamIterator(door.incoming);
    expect(await atBox.moveNext(), isTrue);
    expect(atBox.current, {'n': 1});
    expect(await atBox.moveNext(), isTrue);
    expect(atBox.current, {'n': 2, 'x': large});
    box.send({'back': true});
    expect(await atDoor.moveNext(), isTrue);
    expect(atDoor.current, {'back': true});
    await door.close();
    expect(await atBox.moveNext(), isFalse, reason: 'hanging up ends the other side');
  });

  test('the wrong key gets nothing, and the box goes on', () async {
    var came = 0;
    final sub = lines.stream.listen((_) => came++);
    await expectLater(callBox(invite(randomBytes(32))), throwsA(anything));
    expect(came, 0);
    final good = await callBox(invite());
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(came, 1);
    await good.close();
    await sub.cancel();
  });

  test('rubbish, a huge size and silence do no harm', () async {
    var came = 0;
    final sub = lines.stream.listen((_) => came++);
    final rude = <Socket>[];
    for (final bytes in <List<int>>[
      'GET / HTTP/1.1\r\n\r\n'.codeUnits,
      [0x48, 0x53, 0x54, 1, ...List.filled(16, 7), 0xFF, 0xFF, 0xFF, 0xFF, 1, 2, 3],
      [0x48, 0x53, 0x54, 1, ...List.filled(16, 7), 0, 0, 0, 20, ...List.filled(20, 9)],
      [],
    ]) {
      rude.add(
        await Socket.connect(here, server.port)
          ..add(bytes),
      );
      unawaited(rude.last.drain<void>().catchError((Object _) {}));
    }
    final good = await callBox(invite());
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(came, 1);
    await good.close();
    for (final s in rude) {
      s.destroy();
    }
    await sub.cancel();
  });

  test('one silent stranger does not keep the doors out', () async {
    final rude = [for (var i = 0; i < 40; i++) await Socket.connect(here, server.port, sourceAddress: '127.0.0.2')];
    for (final s in rude) {
      unawaited(s.drain<void>().catchError((Object _) {}));
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final good = await callBox(invite());
    await good.close();
    for (final s in rude) {
      s.destroy();
    }
  });

  test('whoever is still shaking hands when the box closes is not let in', () async {
    var came = 0;
    final sub = lines.stream.listen((_) => came++);
    // ignore: close_sinks, the server hangs up, which is what this is about
    final slow = await Socket.connect(here, server.port), over = slow.drain<void>().catchError((Object _) {});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await server.close();
    await over.timeout(const Duration(seconds: 1), onTimeout: () => fail('it still waits'));
    expect(came, 0);
    await sub.cancel();
  });

  test('a recorded talk can not be played again, and equal words look different', () async {
    // A listener in the middle that writes down what the door says.
    final heard = <List<int>>[];
    final spy = await ServerSocket.bind(here, 0);
    spy.listen((s) async {
      final on = await Socket.connect(here, server.port), said = <int>[];
      heard.add(said);
      s.listen(
        (d) {
          said.addAll(d);
          on.add(d);
        },
        onDone: on.destroy,
        onError: (Object _) {},
      );
      on.listen(s.add, onDone: s.destroy, onError: (Object _) {});
    });
    final got = <Message>[];
    final sub = lines.stream.listen((l) => l.incoming.listen(got.add));
    for (var i = 0; i < 2; i++) {
      final d = await callBox(Invite(addresses: ['127.0.0.1'], port: spy.port, key: key));
      d.send({'claim': 'same words'});
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await d.close();
    }
    expect(got.length, 2);
    expect(heard[0].length, heard[1].length);
    expect(heard[0].sublist(20), isNot(heard[1].sublist(20)));

    final replay = await Socket.connect(here, server.port);
    unawaited(replay.drain<void>().catchError((Object _) {}));
    replay.add(heard[0]);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(got.length, 2);
    replay.destroy();
    await sub.cancel();
    await spy.close();
  });

  test('within one talk too: the same words never look the same, and a repeated message ends the line', () async {
    final said = <int>[];
    late Socket toBox;
    final spy = await ServerSocket.bind(here, 0);
    spy.listen((s) async {
      toBox = await Socket.connect(here, server.port);
      s.listen(
        (d) {
          said.addAll(d);
          toBox.add(d);
        },
        onDone: toBox.destroy,
        onError: (Object _) {},
      );
      toBox.listen(s.add, onDone: s.destroy, onError: (Object _) {});
    });
    final got = <Message>[], over = Completer<void>();
    final sub = lines.stream.listen((l) => l.incoming.listen(got.add, onDone: over.complete));
    final door = await callBox(Invite(addresses: ['127.0.0.1'], port: spy.port, key: key));
    const words = {'claim': 'same words'};
    door
      ..send(words)
      ..send(words);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(got, [words, words]);
    // Four bytes for the size, the words, and sixteen that prove them.
    final one = 4 + jsonEncode(words).length + 16, last = said.sublist(said.length - one);
    expect(last.sublist(4), isNot(said.sublist(said.length - 2 * one + 4, said.length - one)));
    toBox.add(last);
    await over.future.timeout(const Duration(seconds: 2));
    expect(got.length, 2, reason: 'played again, it is not heard');
    await door.close();
    await sub.cancel();
    await spy.close();
  });

  test('a changed byte ends the line', () async {
    final boxSide = lines.stream.first;
    final spy = await ServerSocket.bind(here, 0);
    spy.listen((s) async {
      final on = await Socket.connect(here, server.port);
      var seen = 0;
      s.listen(
        (d) {
          final copy = Uint8List.fromList(d);
          if ((seen += d.length) > 60) copy[copy.length - 1] ^= 1; // after both have proved the key
          on.add(copy);
        },
        onDone: on.destroy,
        onError: (Object _) {},
      );
      on.listen(s.add, onDone: s.destroy, onError: (Object _) {});
    });
    final door = await callBox(Invite(addresses: ['127.0.0.1'], port: spy.port, key: key));
    door.send({'claim': 'a'});
    expect(await (await boxSide).incoming.toList(), isEmpty);
    await door.close();
    await spy.close();
  });

  test('comes back on the same port, or on another when that is taken', () async {
    final port = server.port;
    final other = await BoxServer.open(key: key, onLine: (_) {}, port: port, on: here);
    expect(other.port, isNot(port));
    await other.close();
    await server.close();
    server = await BoxServer.open(key: key, onLine: lines.add, port: port, on: here);
    expect(server.port, port);
  });

  test('an invite survives the QR code, and only leads to phones nearby', () {
    final i = Invite(addresses: ['192.168.1.7', '10.0.0.2'], port: 47911, key: key), r = Invite.read('$i')!;
    expect(r.addresses, i.addresses);
    expect(r.port, i.port);
    expect(r.key, i.key);
    final k = '$i'.split(':').last;
    for (final bad in [
      '', 'K7QM2X', 'HALFSTUB1:8.8.8.8:47911:$k', 'HALFSTUB1:192.168.1.7:80:$k', 'HALFSTUB1:192.168.1.7:47911:short',
      'HALFSTUB1:192.168.1.7:47911:%%%', 'HALFSTUB1:192.168.1.999:47911:$k', 'HALFSTUB1:evil.example:47911:$k', //
    ]) {
      expect(Invite.read(bad), isNull, reason: bad);
    }
  });
}
