import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui/first_page.dart';
import 'ui/look.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Anybody'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  runApp(const Halfstub());
}

class Halfstub extends StatelessWidget {
  const Halfstub({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Halfstub',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      fontFamily: 'Anybody',
      scaffoldBackgroundColor: Paints.ground,
      colorScheme: ColorScheme.fromSeed(seedColor: Paints.ground, brightness: Brightness.dark, surface: Paints.ground),
    ),
    home: const FirstPage(),
  );
}
