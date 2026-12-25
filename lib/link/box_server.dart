import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'invite.dart';
import 'line.dart';
import 'secret_line.dart';

/// Opens the door for other phones on this network. Only a line with the right key gets through.
class BoxServer {
  BoxServer._(this._socket, this.key, this._onLine) {
    _socket.listen(_knock, onError: (Object _) {});
  }

  final ServerSocket _socket;
  final Uint8List key;
  final void Function(Line line) _onLine;
  final _knocking = <Socket>[];
  bool _closed = false;

  /// Strangers who say nothing must not use up the phone, and one of them must not keep the others out.
  static const _patienceFor = 32, _fromOne = 8;

  /// Takes [port] when it is free, so that doors find this phone again after a restart.
  static Future<BoxServer> open({
    required Uint8List key,
    required void Function(Line line) onLine,
    int port = 0,
    InternetAddress? on,
  }) async {
    final where = on ?? InternetAddress.anyIPv4;
    ServerSocket socket;
    try {
      socket = await ServerSocket.bind(where, port);
    } on SocketException {
      socket = await ServerSocket.bind(where, 0);
    }
    return BoxServer._(socket, key, onLine);
  }

  int get port => _socket.port;

  Future<void> _knock(Socket s) async {
    final from = s.remoteAddress;
    if (_closed ||
        _knocking.length >= _patienceFor ||
        _knocking.where((k) => k.remoteAddress == from).length >= _fromOne) {
      return s.destroy();
    }
    _knocking.add(s);
    try {
      final line = await SecretLine.open(s, key, host: true);
      _closed ? await line.close() : _onLine(line);
    } on Object {
      // A stranger, or another version. SecretLine has hung up already.
    } finally {
      _knocking.remove(s);
    }
  }

  /// Also hangs up on whoever is still shaking hands: nobody is here to talk to them.
  Future<void> close() async {
    _closed = true;
    for (final s in [..._knocking]) {
      s.destroy();
    }
    await _socket.close();
  }
}

/// Where this phone can be reached on its own network. Empty without Wi-Fi or a hotspot.
Future<List<String>> nearAddresses() async => [
  for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
    for (final a in i.addresses)
      if (!a.isLoopback && Invite.isNear(a.address)) a.address,
];

/// Tries every address of the invite at once and keeps the first that knows the key.
Future<Line> callBox(Invite invite, {Duration patience = const Duration(seconds: 3)}) {
  final first = Completer<Line>();
  var left = invite.addresses.length;
  for (final a in invite.addresses) {
    unawaited(() async {
      try {
        final s = await Socket.connect(a, invite.port, timeout: patience);
        final line = await SecretLine.open(s, invite.key, host: false, patience: patience);
        first.isCompleted ? unawaited(line.close()) : first.complete(line);
      } on Object catch (e) {
        if (--left == 0 && !first.isCompleted) first.completeError(e);
      }
    }());
  }
  return first.future;
}
