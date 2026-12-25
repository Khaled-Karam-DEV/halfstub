import '../domain/night.dart';
import 'demo_night.dart';

/// Where evenings come from. No screen knows whether it is the demo or a real server.
abstract interface class Venue {
  /// Tonight first, then others this phone should recognise.
  Future<List<Night>> nights();
}

class DemoVenue implements Venue {
  const DemoVenue();
  @override
  Future<List<Night>> nights() async => [demoNight, demoOther];
}
