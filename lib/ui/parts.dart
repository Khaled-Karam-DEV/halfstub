import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr/qr.dart';

import '../domain/night.dart';
import 'look.dart';

/// Buttons are cut from the same card: square, flat, and they get darker when pressed.
class CardButton extends StatelessWidget {
  const CardButton(this.label, {required this.onPressed, this.quiet = false, this.dark = false, super.key});
  final String label;
  final VoidCallback? onPressed;

  /// The second choice next to a main one.
  final bool quiet;

  /// On card instead of on the blue ground.
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final fill = dark ? Paints.ink : Paints.white, text = dark ? Paints.white : Paints.ink;
    final edge = dark ? Paints.ink : Paints.quiet;
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 20, vertical: 12)),
        textStyle: WidgetStatePropertyAll(type(17, width: 85, weight: 700)),
        foregroundColor: WidgetStatePropertyAll(quiet ? edge : text),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) ? fill.withValues(alpha: .45) : (quiet ? Colors.transparent : fill),
        ),
        overlayColor: WidgetStatePropertyAll((quiet ? edge : text).withValues(alpha: .12)),
        side: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.focused)
              ? const BorderSide(color: Paints.alarm, width: 3)
              : (quiet ? BorderSide(color: edge, width: 1.5) : BorderSide.none),
        ),
        shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(4)))),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}

/// A heading. It is large already, so it grows less than the text, and its words stay whole.
class Heading extends StatelessWidget {
  const Heading(this.words, {this.size = 34, this.width = 85, this.oneLine = false, super.key});
  final String words;
  final double size, width;
  final bool oneLine;
  @override
  Widget build(BuildContext context) {
    final text = Text(
      words,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25),
      style: type(size, width: width, weight: 850, colour: Paints.white, height: oneLine ? 1 : 1.05),
    );
    return Semantics(
      header: true,
      child: oneLine ? FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: text) : text,
    );
  }
}

/// A quiet way to another page.
class TextLink extends StatelessWidget {
  const TextLink(this.label, {required this.onPressed, super.key});
  final String label;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      side: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.focused) ? const BorderSide(color: Paints.alarm, width: 3) : null,
      ),
      shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(4)))),
    ),
    child: Text(
      label,
      style: type(
        16,
        colour: Paints.white,
        weight: 600,
      ).copyWith(decoration: TextDecoration.underline, decorationColor: Paints.quiet),
    ),
  );
}

InputDecoration fieldLook(String label, {String? hint, String? error, bool onCard = false}) {
  final ink = onCard ? Paints.ink : Paints.white;
  OutlineInputBorder edge(Color c, double w) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(4),
    borderSide: BorderSide(color: c, width: w),
  );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    errorText: error,
    errorMaxLines: 3,
    counterText: '',
    labelStyle: type(16, colour: ink),
    floatingLabelStyle: type(16, colour: ink, weight: 700),
    hintStyle: type(17, colour: onCard ? Paints.ink : Paints.quiet, weight: 400),
    errorStyle: type(15, colour: onCard ? Paints.ink : Paints.alarm, weight: 600),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    enabledBorder: edge(onCard ? Paints.ink : Paints.quiet, 1.5),
    focusedBorder: edge(ink, 3),
    errorBorder: edge(onCard ? Paints.ink : Paints.alarm, 1.5),
    focusedErrorBorder: edge(onCard ? Paints.ink : Paints.alarm, 3),
  );
}

/// Something is not as it should be, in words, above everything else.
class Band extends StatelessWidget {
  const Band(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: ColoredBox(
      color: Paints.alarm,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page, vertical: 10),
        child: Text(text, style: type(15.5, weight: 600, height: 1.25)),
      ),
    ),
  );
}

/// A question before something that can't be taken back, or that others would notice.
Future<bool> ask(BuildContext context, String title, String text, {required String yes, required String no}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Paints.white,
        scrollable: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        title: Text(title, style: type(24, width: 85, weight: 800)),
        content: Text(text, style: type(17, weight: 450, height: 1.35)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            style: ButtonStyle(
              minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
              side: WidgetStateProperty.resolveWith(
                (s) => s.contains(WidgetState.focused) ? const BorderSide(color: Paints.ink, width: 3) : null,
              ),
              shape: const WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(4))),
              ),
            ),
            child: Text(no, style: type(17, weight: 700)),
          ),
          CardButton(yes, dark: true, onPressed: () => Navigator.of(context).pop(true)),
        ],
      ),
    ) ??
    false;

/// A seat is what the guest is led to, so a long one gets smaller and is never cut.
class Seat extends StatelessWidget {
  const Seat(this.seat, {required this.style, super.key});
  final String seat;
  final TextStyle style;
  @override
  Widget build(BuildContext context) => seat.isEmpty
      ? const SizedBox.shrink()
      : FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(seat, maxLines: 1, style: style),
        );
}

/// Lets in what the database lets in, and never half a letter. It waits while a word is still being put together.
class Fits extends TextInputFormatter {
  const Fits(this.most);
  final int most;
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue now) {
    if (sizeOf(now.text) <= most || now.composing.isValid) return now;
    var text = '', left = most;
    for (final letter in now.text.characters) {
      if ((left -= sizeOf(letter)) < 0) break;
      text += letter;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// A code on white, with the quiet edge that scanners need.
class QrPicture extends StatelessWidget {
  const QrPicture(this.data, {required this.label, super.key});
  final String data, label;
  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: label,
    child: AspectRatio(aspectRatio: 1, child: CustomPaint(painter: _QrPainter(data))),
  );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.data)
    : _image = QrImage(QrCode(payload: QrPayload.fromString(data), errorCorrectLevel: QrErrorCorrectLevel.medium));
  final String data;
  final QrImage _image;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Paints.white);
    final n = _image.moduleCount, step = size.shortestSide / (n + 8), dots = Path();
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (_image.isDark(y, x)) dots.addRect(Rect.fromLTWH((x + 4) * step, (y + 4) * step, step, step));
      }
    }
    // Hard edges: soft ones leave pale lines between the squares.
    canvas.drawPath(
      dots,
      Paint()
        ..color = Paints.ink
        ..isAntiAlias = false,
    );
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.data != data;
}

/// The row of holes between ticket and stub.
class Holes extends StatelessWidget {
  const Holes({this.colour = Paints.ground, super.key});
  final Color colour;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _HolesPainter(colour), size: const Size(double.infinity, 8));
}

class _HolesPainter extends CustomPainter {
  const _HolesPainter(this.colour);
  final Color colour;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = colour;
    for (var x = 7.5; x < size.width; x += 15) {
      canvas.drawCircle(Offset(x, size.height / 2), 3.6, p);
    }
  }

  @override
  bool shouldRepaint(_HolesPainter old) => old.colour != colour;
}
