// Films the real app at 60 pictures a second, without a camera:
//   FFMPEG=path/to/ffmpeg FOOTAGE=folder flutter test film/shoot.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halfstub/data/cupboard.dart';
import 'package:halfstub/data/demo_hall.dart';
import 'package:halfstub/data/demo_night.dart';
import 'package:halfstub/data/desk.dart';
import 'package:halfstub/data/shelf.dart';
import 'package:halfstub/domain/night.dart';
import 'package:halfstub/ui/demo_page.dart';
import 'package:halfstub/ui/door_phone.dart';
import 'package:halfstub/ui/guests_view.dart';
import 'package:halfstub/ui/look.dart';
import 'package:halfstub/ui/new_evening_page.dart';
import 'package:halfstub/ui/tear_painter.dart';
import 'package:halfstub/ui/ticket_card.dart';

import '../test/ui/kit.dart';

const _frame = Duration(microseconds: 16667);
final _env = Platform.environment;

/// Writes every picture of the app straight into a film, and which picture was an important one.
class Film {
  Film(this.t, this.name, this.ratio);
  final WidgetTester t;
  final String name;
  final double ratio;
  late final Process _ffmpeg;
  int n = 0;
  final marks = <String, int>{};

  Future<void> roll() => t.runAsync(() async {
    final s = t.view.physicalSize / t.view.devicePixelRatio * ratio;
    _ffmpeg = await Process.start(_env['FFMPEG']!, [
      ...'-v error -y -f rawvideo -pix_fmt rgba'.split(' '),
      ...['-s', '${s.width.ceil()}x${s.height.ceil()}'],
      ...'-r 60 -i - -vf'.split(' '),
      'pad=ceil(iw/2)*2:ceil(ih/2)*2,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p',
      ...'-colorspace bt709 -color_primaries bt709 -color_trc bt709'.split(' '),
      ...'-c:v libx264 -preset fast -crf 12 -g 10'.split(' '),
      '${_env['FOOTAGE']}/$name.mp4',
    ]);
    unawaited(_ffmpeg.stderr.transform(utf8.decoder).forEach(stdout.write));
  });

  Future<void> shoot(int pictures) async {
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(whole));
    for (var i = 0; i < pictures; i++) {
      await t.pump(_frame);
      await t.runAsync(() async {
        final im = await b.toImage(pixelRatio: ratio), d = await im.toByteData();
        im.dispose();
        _ffmpeg.stdin.add(d!.buffer.asUint8List());
        if (n % 8 == 0) await _ffmpeg.stdin.flush();
      });
      n++;
    }
  }

  void mark(String what) => marks[what] = n;

  Future<void> done() => t.runAsync(() async {
    await _ffmpeg.stdin.close();
    if (await _ffmpeg.exitCode != 0) throw StateError('ffmpeg stopped');
    File('${_env['FOOTAGE']}/$name.json').writeAsStringSync(jsonEncode({'frames': n, 'marks': marks}));
  });
}

Future<void> settle(WidgetTester t, [int ms = 600]) async {
  for (var i = 0; i < ms; i += 20) {
    await t.pump(const Duration(milliseconds: 20));
  }
}

/// What the camera of a phone sees: a dim room, and a ticket that comes up from below.
class _Camera extends StatefulWidget {
  const _Camera(this.held, {super.key});
  final ({Night night, Ticket ticket}) held;
  @override
  State<_Camera> createState() => _CameraState();
}

class _CameraState extends State<_Camera> with SingleTickerProviderStateMixin {
  late final up = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  @override
  void dispose() {
    up.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: ColoredBox(
      color: Paints.dusk,
      child: LayoutBuilder(
        builder: (context, box) => AnimatedBuilder(
          animation: up,
          builder: (context, child) {
            final v = Curves.easeOutCubic.transform(up.value);
            return Transform.translate(
              offset: Offset(12 * (1 - v), box.maxHeight * 1.1 * (1 - v)),
              child: Transform.rotate(angle: .16 - .2 * v, child: child),
            );
          },
          child: Center(
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: HeldTicket(widget.held)),
          ),
        ),
      ),
    ),
  );
}

final _afterwards = <VoidCallback>[];
final _door = GlobalKey<DoorPhoneState>(), _camera = GlobalKey<_CameraState>();

Widget _app(Widget page) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: ThemeData(
    fontFamily: 'Anybody',
    scaffoldBackgroundColor: Paints.ground,
    splashFactory: NoSplash.splashFactory,
    colorScheme: ColorScheme.fromSeed(seedColor: Paints.ground, brightness: Brightness.dark, surface: Paints.dusk),
  ),
  home: page,
);

Future<void> _open(WidgetTester t, Widget page) async {
  await t.runAsync(
    () => (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load(),
  );
  await show(t, _app(page));
  t.view.devicePixelRatio = 3;
  t.view.physicalSize = const Size(393, 852) * 3;
  t.view.padding = t.view.viewPadding = const FakeViewPadding(top: 50 * 3, bottom: 20 * 3);
  await settle(t);
}

Future<void> _phone(WidgetTester t, Desk desk, ({Night night, Ticket ticket}) held) => _open(
  t,
  DoorPhone(
    key: _door,
    desk: desk,
    window: (_, _) => _Camera(held, key: _camera),
    doors: (_) => const SizedBox(),
  ),
);

/// The ticket comes up, the camera reads it, and the door answers.
Future<void> _holdUp(Film f, ({Night night, Ticket ticket}) held) async {
  f.mark('up');
  unawaited(_camera.currentState!.up.forward(from: 0));
  await f.shoot(38);
  f.mark('read');
  unawaited(_door.currentState!.scan(held.ticket.code));
}

Future<DemoHall> _hall(WidgetTester t) async {
  late DemoHall hall;
  unawaited(DemoHall.open().then((h) => hall = h));
  await settle(t);
  _afterwards.add(hall.dispose);
  return hall;
}

void main() {
  void film(String name, Future<void> Function(WidgetTester t, Film f) act, {double ratio = 2.5}) =>
      testWidgets(name, (t) async {
        await act(t, Film(t, name, ratio));
        // The clocks of the app may finish what they are doing.
        await t.pumpWidget(const SizedBox());
        for (final close in _afterwards) {
          close();
        }
        _afterwards.clear();
        await settle(t, 6000);
      }, timeout: const Timeout(Duration(minutes: 9)));

  film('in', (t, f) async {
    final hall = await _hall(t), held = hall.held;
    await _phone(t, hall.front, held);
    await f.roll();
    await f.shoot(40);
    await _holdUp(f, held);
    await f.shoot(200);
    await f.done();
  }, ratio: 3);

  film('used', (t, f) async {
    final hall = await _hall(t), held = hall.held;
    unawaited(hall.front.scan(held.ticket.code));
    await settle(t);
    await _phone(t, hall.side, held);
    await f.roll();
    await f.shoot(60);
    await _holdUp(f, held);
    await f.shoot(200);
    await f.done();
  }, ratio: 3);

  // The line is cut, and both doors let the same ticket in.
  film('alone', (t, f) async {
    final hall = await _hall(t), held = hall.held;
    await _phone(t, hall.side, held);
    await f.roll();
    await f.shoot(60);
    f.mark('cut');
    hall.cut(off: true);
    await f.shoot(70);
    await _holdUp(f, held);
    await f.shoot(190);
    await f.done();
  });

  // The other half of the same minute: the front door tears it too.
  film('front', (t, f) async {
    final hall = await _hall(t), held = hall.held;
    hall.cut(off: true);
    await settle(t);
    await _phone(t, hall.front, held);
    await f.roll();
    await f.shoot(30);
    await _holdUp(f, held);
    await f.shoot(190);
    await f.done();
  });

  // The line is joined again, and the box finds the double entry.
  film('join', (t, f) async {
    final hall = await _hall(t), held = hall.held;
    hall.cut(off: true);
    await settle(t);
    unawaited(hall.side.scan(held.ticket.code));
    unawaited(hall.front.scan(held.ticket.code));
    await settle(t);
    await _phone(t, hall.front, held);
    await t.tap(find.text('Tonight'));
    await settle(t);
    await f.roll();
    await f.shoot(70);
    f.mark('join');
    hall.cut(off: false);
    await f.shoot(230);
    await f.done();
  }, ratio: 3);

  film('guests', (t, f) async {
    final hall = await _hall(t), held = hall.held;
    await _phone(t, hall.front, held);
    await t.tap(find.text('Guests'));
    await settle(t);
    await f.roll();
    await f.shoot(40);
    final name = held.ticket.guest;
    for (var i = 1; i <= 5; i++) {
      await t.enterText(find.byType(TextField), name.substring(0, i));
      await f.shoot(9);
    }
    await f.shoot(24);
    f.mark('open');
    await t.tap(find.widgetWithText(GuestRow, name));
    await f.shoot(50);
    f.mark('tear');
    await t.tap(find.text('Tear this ticket'));
    await f.shoot(110);
    await f.done();
  });

  film('make', (t, f) async {
    await _open(t, NewEveningPage(cupboard: MemoryCupboard()));
    final fields = find.byType(TextField);
    await t.enterText(fields.at(0), 'Salt and Rope');
    await t.enterText(fields.at(1), demoVenue);
    await settle(t);
    await f.roll();
    await f.shoot(20);
    final lines = [for (final x in demoOther.tickets.take(7)) '${x.guest}, ${x.seat}'];
    for (var i = 1; i <= lines.length; i++) {
      await t.enterText(fields.at(2), lines.take(i).join('\n'));
      await f.shoot(12);
    }
    await f.shoot(120);
    await f.done();
  });

  for (final (roll, title) in [('green', 'Salt and Rope'), ('yellow', 'The Tin Orchestra'), ('violet', 'Slow Comet')]) {
    film(roll, (t, f) async {
      final night = Night(
        id: roll,
        title: title,
        venue: demoVenue,
        startsAt: demoOther.startsAt,
        roll: roll,
        tickets: demoOther.tickets,
      );
      final desk = await KeeperDesk.open(night: night, door: 'Front', shelf: MemoryShelf());
      _afterwards.add(desk.dispose);
      final held = (night: night, ticket: night.tickets[roll.length * 7]);
      await _phone(t, desk, held);
      await f.roll();
      await f.shoot(20);
      await _holdUp(f, held);
      await f.shoot(150);
      await f.done();
    });
  }

  // The paper ticket alone, for the first two seconds.
  testWidgets('paper', (t) async {
    final held = (night: demoNight, ticket: demoNight.tickets[(41 * 37 + 5) % demoNight.tickets.length]);
    await show(
      t,
      _app(
        Material(
          child: Center(child: SizedBox(width: 300, child: HeldTicket(held))),
        ),
      ),
      size: const Size(300, 420),
    );
    await settle(t);
    final box = t.getRect(find.byType(HeldTicket)), b = t.renderObject<RenderRepaintBoundary>(find.byKey(whole));
    await t.runAsync(() async {
      final im = await (b.debugLayer! as OffsetLayer).toImage(box, pixelRatio: 4);
      final d = await im.toByteData(format: ui.ImageByteFormat.png);
      File('${_env['FOOTAGE']}/paper.png').writeAsBytesSync(d!.buffer.asUint8List());
    });
  });

  // The signature moment: the app's own tear, slower, in perspective, and as large as the picture.
  film('rip', (t, f) async {
    final n = ValueNotifier(0);
    await show(
      t,
      RepaintBoundary(child: CustomPaint(painter: _Rip(n))),
      size: const Size(360, 640),
    );
    await settle(t, 100);
    f.marks.addAll(_Rip.marks);
    await f.roll();
    for (var i = 0; i < 330; i++) {
      n.value = i;
      await f.shoot(1);
    }
    await f.done();
  }, ratio: 3);
}

class _Rip extends CustomPainter {
  _Rip(this.n) : super(repaint: n);
  final ValueNotifier<int> n;
  static const marks = {'rip': 42, 'off': 176, 'fall': 186, 'gone': 246};
  static const _size = Size(300, 470);

  static final _halves = TicketHalves(
    size: _size,
    perf: 318,
    core: Paints.core,
    seed: 7,
    scale: 4,
    face: (c, s, perf) => printTicket(
      c,
      s,
      perf,
      const Print(
        word: 'IN',
        title: 'The Lighthouse Keepers',
        when: 'Saturday 16 January, 7.30',
        guest: 'Magnus Mistry',
        note: 'Front door, 7.12',
        seat: 'H2',
        stub: 'Front door',
        stubNote: 'The door keeps this half',
        number: 'No. 42',
        roll: 'red',
        seed: 7,
      ),
      1,
    ),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final i = n.value;
    double part(String a, String b, Curve c) =>
        c.transform(((i - marks[a]!) / (marks[b]! - marks[a]!)).clamp(0.0, 1.0));
    final tear = part('rip', 'off', Curves.easeInOutSine), fall = part('fall', 'gone', Curves.easeInQuad);
    final slow = Curves.easeInOutSine.transform(i / 330);
    canvas.drawRect(Offset.zero & size, Paint()..color = Paints.ground);
    final look = Matrix4.identity()
      ..setEntry(3, 2, .0011)
      ..rotateX(-.34 + .22 * slow)
      ..rotateY(.42 - .62 * slow)
      ..rotateZ(-.07 + .1 * slow)
      ..scaleByDouble(1 + .1 * slow, 1 + .1 * slow, 1, 1);
    canvas
      ..translate(size.width / 2, size.height * .57)
      ..transform(look.storage)
      ..translate(-_size.width / 2, -_size.height / 2);
    final shade = Paint()
      ..color = Paints.ink.withValues(alpha: .42 * (1 - fall * .35))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16);
    final low = _size.height + (_halves.perf - _size.height) * min(1, fall * 3);
    canvas.drawRect(Rect.fromLTWH(14, 26, _size.width, low), shade);
    // Card has a thickness: the same outline again, a little further back and darker.
    for (var k = 4; k > 0; k--) {
      canvas
        ..save()
        ..translate(k * .5, k * .6);
      _halves.paintKept(canvas, Paint()..colorFilter = const ColorFilter.mode(Color(0xFFA83022), BlendMode.srcIn));
      canvas.restore();
    }
    _halves.paintKept(canvas);
    // It comes towards the viewer while it drops.
    canvas
      ..save()
      ..translate(_size.width / 2, _halves.perf)
      ..scale(1 + .75 * fall)
      ..translate(-_size.width / 2, -_halves.perf);
    _halves.paintStub(canvas, tear: tear, fall: min(fall, .999), drop: 360);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Rip old) => false;
}
