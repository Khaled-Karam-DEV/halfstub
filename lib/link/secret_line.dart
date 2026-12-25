import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'line.dart';

/// Said by both sides before anything else, so that two versions never misunderstand each other.
const _hello = [0x48, 0x53, 0x54, 1];
const _saltSize = 16, _macSize = 16, _maxMessage = 4 << 20, _maxProof = 256, _maxWaiting = 8 << 20;

Uint8List randomBytes(int n) {
  final r = Random.secure();
  return Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
}

/// A socket on which only somebody with the key from the QR code can read or write.
///
/// Each connection makes its own two keys out of that key and two random numbers, one from each side.
/// The number of the message is its nonce, so nothing can be repeated, left out or moved.
class SecretLine implements Line {
  SecretLine._(this._socket, this._mine, this._theirs, this._bytes);

  final Socket _socket;
  final SecretKey _mine, _theirs;
  final _Bytes _bytes;
  static final _aes = AesGcm.with256bits();
  int _sent = 0, _waiting = 0;
  bool _open = true;
  Future<void> _queue = Future.value();

  /// Shakes hands. Throws when the other side is silent, is something else, or has another key.
  static Future<SecretLine> open(
    Socket socket,
    List<int> key, {
    required bool host,
    Duration patience = const Duration(seconds: 5),
  }) async {
    final bytes = _Bytes(socket);
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
      return await () async {
        final salt = randomBytes(_saltSize);
        socket.add([..._hello, ...salt]);
        final start = await bytes.take(_hello.length + _saltSize);
        for (var i = 0; i < _hello.length; i++) {
          if (start[i] != _hello[i]) throw const FormatException('not Halfstub');
        }
        final other = start.sublist(_hello.length), both = host ? [...salt, ...other] : [...other, ...salt];
        Future<SecretKey> make(String way) => Hkdf(
          hmac: Hmac.sha256(),
          outputLength: 32,
        ).deriveKey(secretKey: SecretKey(key), nonce: both, info: utf8.encode('halfstub 1 $way'));
        final fromHost = await make('from the box'), fromDoor = await make('from the door');
        final line = SecretLine._(socket, host ? fromHost : fromDoor, host ? fromDoor : fromHost, bytes);
        // Each side proves the key before anybody says a name.
        line.send(const {'proof': true});
        final proof = await line._read(0, _maxProof);
        if (proof['proof'] != true) throw const FormatException('no proof');
        return line;
      }().timeout(patience);
    } on Object {
      bytes.close();
      socket.destroy();
      rethrow;
    }
  }

  static Uint8List _nonce(int n) => (ByteData(12)..setUint64(4, n)).buffer.asUint8List();

  Future<Message> _read(int n, [int most = _maxMessage]) async {
    final size = ByteData.sublistView(await _bytes.take(4)).getUint32(0);
    if (size < _macSize || size > most) throw const FormatException('size');
    final body = await _bytes.take(size), cut = size - _macSize;
    final box = SecretBox(body.sublist(0, cut), nonce: _nonce(n), mac: Mac(body.sublist(cut)));
    return jsonDecode(utf8.decode(await _aes.decrypt(box, secretKey: _theirs))) as Message;
  }

  @override
  late final Stream<Message> incoming = () async* {
    try {
      for (var n = 1; _open; n++) {
        yield await _read(n);
      }
    } on Object {
      // Closed, cut, or somebody is playing tricks. All three mean: this line is over.
    } finally {
      await close();
    }
  }();

  @override
  void send(Message m) {
    if (!_open) return;
    final n = _sent++, plain = utf8.encode(jsonEncode(m));
    _waiting += plain.length;
    // The other phone reads nothing any more: do not fill the memory with what it will never get.
    if (_waiting > _maxWaiting) return unawaited(close());
    _queue = _queue.then((_) => _write(n, plain));
  }

  Future<void> _write(int n, List<int> plain) async {
    if (!_open) return;
    try {
      final box = await _aes.encrypt(plain, secretKey: _mine, nonce: _nonce(n));
      final size = ByteData(4)..setUint32(0, box.cipherText.length + _macSize);
      _socket.add([...size.buffer.asUint8List(), ...box.cipherText, ...box.mac.bytes]);
      await _socket.flush();
      _waiting -= plain.length;
    } on Object {
      await close();
    }
  }

  @override
  Future<void> close() async {
    if (!_open) return;
    _open = false;
    _bytes.close();
    _socket.destroy();
  }
}

/// The socket as a row of bytes that can be taken in pieces.
class _Bytes {
  _Bytes(Stream<Uint8List> from) {
    _sub = from.listen(_add, onError: (Object _) => _end(), onDone: _end, cancelOnError: true);
  }
  late final StreamSubscription<Uint8List> _sub;
  final _have = <Uint8List>[];
  int _length = 0, _need = 0;
  bool _ended = false;
  Completer<void>? _wait;

  void _add(Uint8List d) {
    _have.add(d);
    _length += d.length;
    if (_length >= _need) _wake();
    if (_length > _maxMessage * 2) _sub.pause();
  }

  void _wake() {
    final w = _wait;
    _wait = null;
    w?.complete();
  }

  void _end() {
    _ended = true;
    _wake();
  }

  void close() {
    unawaited(_sub.cancel());
    _end();
  }

  Future<Uint8List> take(int n) async {
    _need = n;
    if (_sub.isPaused) _sub.resume();
    while (_length < n) {
      if (_ended) throw const SocketException('the line ended');
      await (_wait = Completer<void>()).future;
    }
    final out = Uint8List(n);
    var at = 0;
    while (at < n) {
      final first = _have.first, use = min(first.length, n - at);
      out.setRange(at, at + use, first);
      at += use;
      use == first.length ? _have.removeAt(0) : _have[0] = Uint8List.sublistView(first, use);
    }
    _length -= n;
    return out;
  }
}
