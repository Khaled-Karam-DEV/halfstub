import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'data/cupboard.dart';
import 'ui/demo_page.dart';
import 'ui/look.dart';
import 'ui/start_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Anybody'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final cupboard = kIsWeb
      ? MemoryCupboard()
      : FileCupboard(Directory('${(await getApplicationSupportDirectory()).path}/evenings'));
  runApp(Halfstub(cupboard: cupboard, demoFirst: kIsWeb));
}

class Halfstub extends StatelessWidget {
  const Halfstub({required this.cupboard, this.demoFirst = false, super.key});
  final Cupboard cupboard;

  /// A visitor of the web page sees the two doors at once, and finds the rest from there.
  final bool demoFirst;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Halfstub',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      fontFamily: 'Anybody',
      scaffoldBackgroundColor: Paints.ground,
      splashFactory: NoSplash.splashFactory,
      colorScheme: ColorScheme.fromSeed(seedColor: Paints.ground, brightness: Brightness.dark, surface: Paints.dusk),
    ),
    home: demoFirst
        ? Builder(
            builder: (context) =>
                DemoPage(onLeave: () => Navigator.of(context).push(up<void>(StartPage(cupboard: cupboard)))),
          )
        : StartPage(cupboard: cupboard),
  );
}
