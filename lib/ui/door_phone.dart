import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../data/cloud.dart';
import '../data/desk.dart';
import '../domain/box.dart';
import '../domain/glance.dart';
import '../domain/night.dart';
import 'guests_view.dart';
import 'look.dart';
import 'parts.dart';
import 'ticket_card.dart';
import 'tonight_view.dart';
import 'words.dart';

/// What sits in the window of the waiting ticket: the camera, or the queue of the demo.
typedef Window = Widget Function(BuildContext context, ValueChanged<String> onRead);

/// One phone at one door. The screen is the ticket: whole while it waits, torn when somebody is in.
class DoorPhone extends StatefulWidget {
  const DoorPhone({
    required this.desk,
    required this.window,
    required this.doors,
    this.onLeave,
    this.onBack,
    this.server,
    super.key,
  });
  final CloudSync? server;
  final Desk desk;
  final Window window;

  /// The page about the other doors. A real phone and the demo link up in different ways.
  final WidgetBuilder doors;
  final VoidCallback? onLeave;

  /// The back button of the phone, when nothing is open that it could close. Without this the page just goes.
  final VoidCallback? onBack;

  @override
  State<DoorPhone> createState() => DoorPhoneState();
}

class DoorPhoneState extends State<DoorPhone> {
  final _glance = Glance();
  int _tab = 0, _turn = 0;
  Answer? _answer;
  Ticket? _opened;
  bool _asking = false, _slow = false, _justIn = false;
  Timer? _close, _look;

  Desk get _desk => widget.desk;

  @override
  void dispose() {
    _close?.cancel();
    _look?.cancel();
    super.dispose();
  }

  /// From the camera: many times a second for one ticket.
  void read(String code) {
    final now = DateTime.now();
    // A refusal stays until a person has seen it, and IN for a second. Otherwise the answer for one guest is
    // gone when two tickets are held side by side. The other ticket has its turn right after.
    if (_asking || _justIn || (_answer != null && _answer is! LetIn)) {
      _glance.still(code, now);
      return;
    }
    if (_glance.isNew(code, now)) unawaited(scan(code));
  }

  Future<void> scan(String code) async {
    if (_asking || code.trim().isEmpty) return;
    _glance.saw(code, DateTime.now());
    _close?.cancel();
    setState(() => _asking = true);
    final slow = Timer(const Duration(milliseconds: 250), () => mounted ? setState(() => _slow = true) : null);
    final answer = await _desk.scan(code);
    slow.cancel();
    _glance.saw(code, DateTime.now());
    if (!mounted) return;
    setState(() {
      _asking = _slow = false;
      _opened = null;
      _answer = answer;
      _turn++;
    });
    unawaited(answer is LetIn ? HapticFeedback.lightImpact() : HapticFeedback.heavyImpact());
    unawaited(SemanticsService.sendAnnouncement(View.of(context), spoken(answer), TextDirection.ltr));
    _look?.cancel();
    if (_justIn = answer is LetIn) _look = Timer(const Duration(seconds: 1), () => _justIn = false);
    // Good news leaves by itself, so that the next guest can come. Everything else waits for a person.
    if (answer is LetIn && !MediaQuery.accessibleNavigationOf(context)) {
      _close = Timer(const Duration(seconds: 4), next);
    }
  }

  void next() {
    _close?.cancel();
    _look?.cancel();
    _justIn = false;
    if (!mounted) return;
    setState(() {
      _answer = null;
      _opened = null;
    });
  }

  void _go(int tab) => setState(() => _tab = tab);

  bool get _home => _answer == null && _opened == null && _tab == 0;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _home && widget.onBack == null,
    onPopInvokedWithResult: (gone, _) {
      if (gone) return;
      if (_home) return widget.onBack?.call();
      _answer != null || _opened != null ? next() : _go(0);
    },
    child: ListenableBuilder(
      listenable: Listenable.merge([_desk, widget.server]),
      builder: (context, _) {
        final alone = _desk.standing == Standing.alone;
        return Material(
          color: _answer is AlreadyIn ? Paints.dusk : Paints.ground,
          child: SafeArea(
            child: Padding(
              // The keyboard lies over the page, and the field for the code is at the bottom.
              padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (alone) Band(_aloneWords) else if (_farWords case final String words) Band(words),
                  Expanded(
                    // On a wide window a door is still held like a card, not like a banner.
                    child: Center(
                      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: _body(context)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  String get _aloneWords => switch (_desk) {
    DoorDesk(refused: Refused.otherNight) =>
      'The box phone has another evening open. This door goes on alone with ${_desk.box.night.title}.',
    DoorDesk(refused: Refused.full) => 'Eight doors is the most, so this door is alone.',
    _ => 'This door is alone. It lets guests in from its own list, and checks with the others later.',
  };

  /// A far door has nobody but the server to ask. The phone that made the evening has its doors beside it.
  String? get _farWords => switch (widget.server) {
    CloudSync(maker: false, state: CloudState.away) =>
      'No internet, so this door is alone. It lets guests in from its own list, and checks with the others later.',
    CloudSync(maker: false, state: CloudState.closed) => 'This door is alone. $doorClosed',
    CloudSync(maker: false, state: CloudState.refused) => 'This door is alone. The server does not take its tickets.',
    _ => null,
  };

  /// The door stays under an answer, so that its camera can already read the next ticket.
  Widget _body(BuildContext context) {
    final answer = _answer, opened = _opened;
    final over = answer != null
        ? _AnswerView(answer, desk: _desk, server: widget.server, onNext: next, key: ValueKey(_turn))
        : (opened != null ? _opened_(opened) : null);
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: over != null,
          child: ExcludeFocus(excluding: over != null, child: _pages(context)),
        ),
        ?over,
      ],
    );
  }

  Widget _pages(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: switch (_tab) {
          0 => _WaitingTicket(
            desk: _desk,
            slow: _slow,
            window: widget.window(context, read),
            onCode: scan,
            busy: _asking,
            onLeave: widget.onLeave,
          ),
          1 => GuestsView(desk: _desk, onOpen: (t) => setState(() => _opened = t)),
          2 => TonightView(desk: _desk, server: widget.server, onOpen: (t) => setState(() => _opened = t)),
          _ => widget.doors(context),
        },
      ),
      _Tabs(at: _tab, clashes: _desk.box.clashes.length, onGo: _go),
    ],
  );

  /// Found by name. Opening is not tearing: that needs a second, separate touch.
  Widget _opened_(Ticket t) {
    final night = _desk.box.night, said = _desk.box.check(t.code);
    if (said != null && !_desk.owes(t)) {
      return _AnswerView(said, desk: _desk, server: widget.server, onNext: next, next: 'Back');
    }
    return Padding(
      padding: const EdgeInsets.all(Gap.page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Semantics(
              container: true,
              label: 'Ticket of ${who(t)}. Still outside',
              child: TicketCard(
                state: CardState.whole,
                print: printOf(night, t, word: 'WAIT', note: 'Still outside', stub: _desk.door),
              ),
            ),
          ),
          const SizedBox(height: 16),
          CardButton(_asking ? 'Asking the box' : 'Tear this ticket', onPressed: _asking ? null : () => scan(t.code)),
          const SizedBox(height: 8),
          CardButton('Back', quiet: true, onPressed: next),
        ],
      ),
    );
  }
}

class _WaitingTicket extends StatefulWidget {
  const _WaitingTicket({
    required this.desk,
    required this.slow,
    required this.window,
    required this.onCode,
    required this.busy,
    this.onLeave,
  });
  final Desk desk;
  final bool slow, busy;
  final Widget window;
  final ValueChanged<String> onCode;
  final VoidCallback? onLeave;

  @override
  State<_WaitingTicket> createState() => _WaitingTicketState();
}

class _WaitingTicketState extends State<_WaitingTicket> {
  final _code = TextEditingController();

  /// The page changes its shape when the keyboard opens. With these the field keeps its focus and the camera goes on.
  final _field = GlobalKey(), _eye = GlobalKey();
  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _send() {
    final code = _code.text;
    // What was typed while the box is asked stays in the field.
    if (code.trim().isEmpty || widget.busy) return;
    _code.clear();
    widget.onCode(code);
  }

  @override
  Widget build(BuildContext context) {
    final box = widget.desk.box, night = box.night, roll = rollColour(night.roll);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.page, Gap.page, Gap.page, 4),
      child: LayoutBuilder(
        builder: (context, size) {
          final text = MediaQuery.textScalerOf(context).scale(16) / 16, tight = size.maxHeight < 330 + 130 * text;
          final typing = View.of(context).viewInsets.bottom > 0;
          final head = Padding(
            padding: const EdgeInsets.fromLTRB(Gap.card, 14, 8, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        night.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type(22, width: 75, weight: 700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${doorName(widget.desk.door)}, ${day(night.startsAt)}, ${clock(night.startsAt)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: type(14.5, width: 75, weight: 550),
                      ),
                    ],
                  ),
                ),
                if (widget.onLeave != null)
                  IconButton(
                    tooltip: 'All evenings',
                    onPressed: widget.onLeave,
                    color: Paints.ink,
                    icon: const Icon(Icons.close, size: 24),
                  ),
              ],
            ),
          );
          final window = Padding(
            key: _eye,
            padding: const EdgeInsets.symmetric(horizontal: Gap.card),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: ColoredBox(color: Paints.dusk, child: widget.window),
            ),
          );
          final rest = Padding(
            key: _field,
            padding: const EdgeInsets.fromLTRB(Gap.card, 8, Gap.card, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  label: '${box.count} of ${night.tickets.length} guests are in',
                  excludeSemantics: true,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: FittedBox(
                          child: Text('${box.count}', style: type(64, width: 100, weight: 850, height: 1.05)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          widget.slow ? 'Asking the box' : 'in, ${night.tickets.length - box.count} to come',
                          style: type(17, width: 80, weight: 600),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _code,
                        onSubmitted: (_) => _send(),
                        textCapitalization: TextCapitalization.characters,
                        autocorrect: false,
                        enableSuggestions: false,
                        maxLength: 40,
                        textInputAction: TextInputAction.go,
                        cursorColor: Paints.ink,
                        style: type(19, width: 90, weight: 700),
                        decoration: fieldLook('Type a code', onCard: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    CardButton('Check', dark: true, onPressed: _send),
                  ],
                ),
              ],
            ),
          );
          return ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: ColoredBox(
              color: roll,
              child: !tight
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        head,
                        Expanded(child: window),
                        const SizedBox(height: 16),
                        const Holes(),
                        rest,
                      ],
                    )
                  // With the keyboard open the window gives way. With very large letters it stays, and the ticket scrolls.
                  : SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!typing) head,
                          Offstage(
                            offstage: typing,
                            child: SizedBox(height: max(320, size.maxHeight * .7), child: window),
                          ),
                          if (!typing) ...[const SizedBox(height: 16), const Holes()],
                          rest,
                        ],
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}

class _AnswerView extends StatelessWidget {
  const _AnswerView(
    this.answer, {
    required this.desk,
    required this.onNext,
    this.server,
    this.next = 'Next guest',
    super.key,
  });
  final CloudSync? server;
  final Answer answer;
  final Desk desk;
  final VoidCallback onNext;
  final String next;

  String get _below => switch (answer) {
    LetIn(:final tear) when !desk.isShared(tear) => 'Only this phone knows it yet. The other doors hear of it later.',
    LetIn(:final tear) => switch (server) {
      CloudSync(maker: false, state: != CloudState.fine) =>
        'Only this phone knows it yet. The other doors hear of it later.',
      final CloudSync s when !s.knows(tear) => 'Saved on this phone. Doors elsewhere hear of it through the server.',
      // What the box could tell the others is not known here.
      _ when desk is DoorDesk => 'The box has it',
      // A door that is alone now is not among them.
      _ when desk.doors.length > 1 => 'The connected doors know it',
      _ => server != null ? 'The server has it' : 'Saved on this phone',
    },
    AlreadyIn(:final first) => 'This ticket was torn at ${clock(first.at)}, ${doorName(first.door)}.',
    _ => '',
  };

  @override
  Widget build(BuildContext context) {
    final card = cardOf(desk.box.night, answer);
    if (card == null) return _plain(context);
    if (card.state == CardState.whole) {
      return Padding(
        padding: const EdgeInsets.all(Gap.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Semantics(
                container: true,
                label: spoken(answer),
                child: TicketCard(state: card.state, print: card.print),
              ),
            ),
            const SizedBox(height: 16),
            CardButton(next, onPressed: onNext),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(Gap.page),
      child: LayoutBuilder(
        builder: (context, size) => Stack(
          children: [
            // Under the stub: it is uncovered when the stub has dropped.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: size.maxHeight * .31 - 14,
              child: SingleChildScrollView(
                reverse: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_below, style: type(17, colour: Paints.white, weight: 500, height: 1.3)),
                    const SizedBox(height: 16),
                    CardButton(next, onPressed: onNext),
                  ],
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: Semantics(
                  container: true,
                  label: spoken(answer),
                  child: TicketCard(state: card.state, print: card.print),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// No ticket to show, so no ticket is shown.
  Widget _plain(BuildContext context) {
    final (big, small) = switch (answer) {
      NoSuchTicket(:final code) => (
        'No such ticket',
        desk.standing == Standing.alone
            ? 'Nobody tonight has the code ${shown(code)}. It may be for another evening: this door is alone and can’t ask.'
            : 'Nobody has the code ${shown(code)}. Read it again, or look the guest up by name.',
      ),
      CouldNotSave(unsure: true) => (
        'Not saved',
        'This phone can’t save, so nobody was let in. The other doors may count this ticket as used now. Free some space, then scan it on this phone again.',
      ),
      _ => ('Not saved', 'This phone can’t save, so nobody was let in. Free some space on it, or use another phone.'),
    };
    return Padding(
      padding: const EdgeInsets.all(Gap.page + 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(big, style: type(56, width: 75, weight: 850, colour: Paints.white, height: 1)),
                    const SizedBox(height: 16),
                    Text(small, style: type(19, colour: Paints.white, weight: 450, height: 1.35)),
                  ],
                ),
              ),
            ),
          ),
          CardButton(next, onPressed: onNext),
        ],
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.at, required this.clashes, required this.onGo});
  final int at, clashes;
  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
    child: Row(
      children: [
        for (final (i, name) in const ['Door', 'Guests', 'Tonight', 'Doors'].indexed)
          Expanded(
            child: Semantics(
              selected: i == at,
              child: TextButton(
                onPressed: () => onGo(i),
                style: ButtonStyle(
                  minimumSize: const WidgetStatePropertyAll(Size(48, 52)),
                  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4)),
                  foregroundColor: WidgetStatePropertyAll(i == at ? Paints.white : Paints.quiet),
                  overlayColor: WidgetStatePropertyAll(Paints.white.withValues(alpha: .1)),
                  side: WidgetStateProperty.resolveWith(
                    (s) => s.contains(WidgetState.focused) ? const BorderSide(color: Paints.alarm, width: 3) : null,
                  ),
                  shape: const WidgetStatePropertyAll(
                    RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(4))),
                  ),
                ),
                child: FittedBox(
                  child: Text(
                    i == 2 && clashes > 0 ? '$name $clashes' : name,
                    semanticsLabel: i == 2 && clashes > 0 ? '$name, $clashes to look at' : null,
                    style: type(16, width: i == at ? 100 : 75, weight: i == at ? 800 : 550, colour: _colour(i)),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Color _colour(int i) => i == 2 && clashes > 0 ? Paints.alarm : (i == at ? Paints.white : Paints.quiet);
}
