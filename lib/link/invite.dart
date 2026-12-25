import 'dart:convert';
import 'dart:typed_data';

/// What the box phone shows as a QR code: where it is, and the key to the line.
class Invite {
  const Invite({required this.addresses, required this.port, required this.key});
  final List<String> addresses;
  final int port;
  final Uint8List key;

  static const _start = 'HALFSTUB1:';

  @override
  String toString() => '$_start${addresses.join(',')}:$port:${base64Url.encode(key).replaceAll('=', '')}';

  static Invite? read(String s) {
    if (!s.startsWith(_start)) return null;
    final p = s.substring(_start.length).split(':');
    if (p.length != 3) return null;
    final addresses = [
          for (final a in p[0].split(','))
            if (_v4(a) && isNear(a)) a,
        ],
        port = int.tryParse(p[1]) ?? 0;
    try {
      final key = base64Url.decode(base64Url.normalize(p[2]));
      if (addresses.isEmpty || addresses.length > 8 || port < 1024 || port > 65535 || key.length != 32) return null;
      return Invite(addresses: addresses, port: port, key: key);
    } on FormatException {
      return null;
    }
  }

  static bool _v4(String a) {
    final n = a.split('.').map(int.tryParse).toList();
    return n.length == 4 && n.every((x) => x != null && x >= 0 && x <= 255);
  }

  /// Only phones on the same network. A code from a stranger must not send this phone across the internet.
  static bool isNear(String a) {
    final n = a.split('.').map(int.parse).toList();
    return n[0] == 10 ||
        n[0] == 127 ||
        (n[0] == 192 && n[1] == 168) ||
        (n[0] == 172 && n[1] >= 16 && n[1] < 32) ||
        (n[0] == 169 && n[1] == 254);
  }
}
