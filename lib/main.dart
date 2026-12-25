import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'data/cloud.dart';
import 'data/cupboard.dart';
import 'data/supabase_cloud.dart';
import 'ui/demo_page.dart';
import 'ui/look.dart';
import 'ui/start_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Anybody'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Color(0x00000000),
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Paints.ground,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  final Cloud? cloud;
  try {
    final set = serverSettings(_url, _key);
    if (set == null) {
      cloud = null;
    } else {
      await Supabase.initialize(url: set.url, publishableKey: set.key);
      cloud = SupabaseCloud(Supabase.instance.client);
    }
  } on FormatException catch (e) {
    return runApp(WrongSettings(e.message));
  }
  final cupboard = kIsWeb
      ? MemoryCupboard()
      : FileCupboard(Directory('${(await getApplicationSupportDirectory()).path}/evenings'));
  runApp(Halfstub(cupboard: cupboard, cloud: cloud, demoFirst: kIsWeb));
}

const _url = String.fromEnvironment('SUPABASE_URL'), _key = String.fromEnvironment('SUPABASE_KEY');

/// It stops and says so, instead of starting with something else than was asked for.
class WrongSettings extends StatelessWidget {
  const WrongSettings(this.why, {super.key});
  final String why;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      backgroundColor: Paints.ground,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(why, style: type(20, colour: Paints.white, weight: 600, height: 1.35)),
        ),
      ),
    ),
  );
}

class Halfstub extends StatefulWidget {
  const Halfstub({required this.cupboard, this.cloud, this.demoFirst = false, super.key});
  final Cupboard cupboard;
  final Cloud? cloud;

  /// A visitor of the web page sees the two doors at once, and finds the rest from there.
  final bool demoFirst;
  @override
  State<Halfstub> createState() => _HalfstubState();
}

/// The app has one address. Somebody who types another one behind it, while the app is open, stays where they are.
/// It listens before the navigator does, which would look for a page of that name and fail.
class _HalfstubState extends State<Halfstub> with WidgetsBindingObserver {
  Cupboard get _cupboard => widget.cupboard;
  Cloud? get _cloud => widget.cloud;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async => true;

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
    home: widget.demoFirst
        ? Builder(
            builder: (context) => DemoPage(
              onLeave: () => Navigator.of(context).push(up<void>(StartPage(cupboard: _cupboard, cloud: _cloud))),
            ),
          )
        : StartPage(cupboard: _cupboard, cloud: _cloud),
  );
}
