import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'look.dart';
import 'parts.dart';

/// The camera, or the reason why there is none. Typing a code always works beside it.
class CameraWindow extends StatefulWidget {
  const CameraWindow({required this.onRead, super.key});
  final ValueChanged<String> onRead;
  @override
  State<CameraWindow> createState() => _CameraWindowState();
}

class _CameraWindowState extends State<CameraWindow> {
  MobileScannerController? _camera;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) _open();
  }

  void _open() => _camera = MobileScannerController(
    detectionTimeoutMs: 150,
    formats: const [BarcodeFormat.qrCode, BarcodeFormat.code128, BarcodeFormat.aztec, BarcodeFormat.pdf417],
  );

  Future<void> _again() async {
    final old = _camera;
    setState(_open);
    await old?.dispose();
  }

  @override
  void dispose() {
    unawaited(_camera?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    if (camera == null) return const CameraOff('There is no camera in the browser version. Type the code below.');
    return MobileScanner(
      key: ObjectKey(camera),
      controller: camera,
      onDetect: (found) {
        for (final b in found.barcodes) {
          if (b.rawValue case final String code when code.isNotEmpty) return widget.onRead(code);
        }
      },
      placeholderBuilder: (_) => const ColoredBox(color: Paints.dusk),
      errorBuilder: (_, e) => CameraOff(
        e.errorCode == MobileScannerErrorCode.permissionDenied
            ? 'This app may not use the camera. Allow it in the phone’s settings, or type the code.'
            : 'The camera does not start. Type the code, or try again.',
        onAgain: _again,
      ),
    );
  }
}

class CameraOff extends StatelessWidget {
  const CameraOff(this.why, {this.onAgain, super.key});
  final String why;
  final VoidCallback? onAgain;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            why,
            textAlign: TextAlign.center,
            style: type(17, colour: Paints.white, weight: 500, height: 1.35),
          ),
          if (onAgain != null) ...[
            const SizedBox(height: 16),
            CardButton('Try the camera again', quiet: true, onPressed: onAgain),
          ],
        ],
      ),
    ),
  );
}
