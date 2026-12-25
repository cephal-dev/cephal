import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:Cephal/sync/net/noise.dart';
import 'package:Cephal/sync/net/wire.dart';
import 'package:cryptography/cryptography.dart';

/// What a connection is for, said in the clear before the handshake and
/// bound to it as the Noise prologue.
enum ChannelMode {
  /// Pairing two devices (`XX`, §7.2): only while the other device shows
  /// its pairing screen.
  pair(0x50),

  /// A sync session between paired devices (`KK`).
  sync(0x53);

  const ChannelMode(this.code);

  final int code;
}

/// The connection was refused or broken: not a Cephal device, an unknown
/// key, pairing not open, a timeout, or the socket closed.
class ChannelException implements Exception {
  const ChannelException(this.message);

  final String message;

  @override
  String toString() => 'ChannelException: $message';
}

const _magic = [0x43, 0x50, 0x48, 0x4c]; // "CPHL"

/// The version of the channel and of the session messages.
const channelVersion = 1;

/// A message received is at most this long once its frames are put back
/// together.
const maxMessageLength = 256 * 1024 * 1024;

/// Bytes received, taken a given number at a time.
class _ByteQueue {
  _ByteQueue(Socket input) {
    // A write that fails (the other side has gone) ends the reads too.
    input.done.then((_) {}, onError: fail);
    _subscription = input.listen(
      (chunk) {
        _chunks.add(chunk);
        _length += chunk.length;
        _wake();
      },
      onError: fail,
      onDone: () {
        _closed = true;
        _wake();
        // The other device closes once it has all it waits for: what is
        // being written may be there already.
        _grace = Timer(closedGrace, _break);
      },
      cancelOnError: true,
    );
  }

  late final StreamSubscription<Uint8List> _subscription;
  final _chunks = <List<int>>[];
  int _length = 0;
  int _offset = 0;
  bool _closed = false;
  Object? _error;
  Completer<void>? _waiting;

  final _broken = Completer<void>();

  /// How long what is being written may still take once the other device has
  /// closed the connection.
  static const closedGrace = Duration(seconds: 2);
  Timer? _grace;

  /// Ends when the other device is gone. What is written to the socket after
  /// that never ends, well or not.
  Future<void> get broken => _broken.future;

  /// Throws once the other device is gone.
  void check() {
    if (_broken.isCompleted) throw _gone;
  }

  ChannelException get _gone => ChannelException(
    _error == null ? 'connection closed' : 'connection error: $_error',
  );

  void _break() {
    if (!_broken.isCompleted) _broken.complete();
  }

  /// The connection is of no more use, because of [e].
  void fail(Object e) {
    _error ??= e;
    _break();
    _wake();
  }

  void _wake() {
    final w = _waiting;
    _waiting = null;
    w?.complete();
  }

  Future<Uint8List> take(int n) async {
    while (_length - _offset < n) {
      if (_error != null) throw ChannelException('connection error: $_error');
      if (_closed) throw const ChannelException('connection closed');
      await (_waiting = Completer<void>()).future;
    }
    final out = Uint8List(n);
    var filled = 0;
    while (filled < n) {
      final first = _chunks.first;
      final available = first.length - _offset;
      final count = available < n - filled ? available : n - filled;
      out.setRange(filled, filled + count, first, _offset);
      filled += count;
      _offset += count;
      if (_offset == first.length) {
        _chunks.removeAt(0);
        _length -= first.length;
        _offset = 0;
      }
    }
    return out;
  }

  Future<void> cancel() {
    _grace?.cancel();
    return _subscription.cancel();
  }
}

/// An encrypted, authenticated connection to another device (§7.3): Noise
/// messages of at most 64 KB, each after its 2-byte length; a message of
/// the session is cut in as many as it needs.
class SecureChannel {
  SecureChannel._(
    this._socket,
    this._input,
    this._send,
    this._receive,
    this.remoteStatic,
    this.handshakeHash,
    this.remoteInfo,
    this.mode,
  );

  final Socket _socket;

  /// The other device's address, null once the socket is gone.
  String? get remoteAddress {
    try {
      return _socket.remoteAddress.address;
    } catch (_) {
      return null;
    }
  }

  /// The other device's port: the one it listens on when this side
  /// connected.
  int? get remotePort {
    try {
      return _socket.remotePort;
    } catch (_) {
      return null;
    }
  }

  final _ByteQueue _input;
  final NoiseCipher _send;
  final NoiseCipher _receive;

  /// The other device's long-term public key.
  final Uint8List remoteStatic;

  /// Equal on both sides; the pairing code comes from it.
  final Uint8List handshakeHash;

  /// What the other device said of itself while pairing; null in a sync
  /// session.
  final DeviceInfo? remoteInfo;

  final ChannelMode mode;

  /// How long a read waits before the connection is dropped.
  /// A phone may take a while to collect a large workspace before its
  /// first batch.
  static Duration timeout = const Duration(minutes: 5);

  Future<void> _sending = Future.value();
  bool _closed = false;

  static Future<void> _writeFrame(Socket socket, List<int> frame) async {
    if (frame.length > noiseMaxMessage) {
      throw const ChannelException('frame too long');
    }
    socket.add(
      Uint8List(frame.length + 2)
        ..[0] = frame.length >> 8
        ..[1] = frame.length & 0xff
        ..setRange(2, frame.length + 2, frame),
    );
  }

  static Future<Uint8List> _readFrame(
    _ByteQueue input,
    Duration timeout,
  ) async {
    final head = await input.take(2).timeout(timeout);
    return input.take(head[0] << 8 | head[1]).timeout(timeout);
  }

  /// Sends one message, in order with the others.
  Future<void> send(Uint8List message) {
    final next = _sending.then((_) async {
      if (_closed) throw const ChannelException('channel closed');
      const room = noiseMaxMessage - noiseTagLength - 1;
      var at = 0;
      do {
        final end = message.length - at <= room ? message.length : at + room;
        final last = end == message.length;
        final plain =
            Uint8List(end - at + 1)
              ..[0] = last ? 1 : 0
              ..setRange(1, end - at + 1, message, at);
        final frame = await _send.encrypt(plain);
        _input.check();
        await _writeFrame(_socket, frame);
        // One frame at a time: Dart does not accept one more in a socket
        // that failed while it wrote the last.
        await _flush();
        at = end;
      } while (at < message.length);
    });
    _sending = next.catchError((_) {});
    return next;
  }

  /// Waits for what was written to leave, unless the other device is gone.
  Future<void> _flush() async {
    try {
      await Future.any([
        _socket.flush(),
        _input.broken.then((_) => _input.check()),
      ]).timeout(timeout);
    } on TimeoutException {
      _input.fail(const ChannelException('timeout'));
      throw const ChannelException('timeout');
    } catch (e) {
      _input.fail(e);
      rethrow;
    }
  }

  /// The next message.
  Future<Uint8List> receive({Duration? within}) async {
    final out = BytesBuilder(copy: false);
    while (true) {
      final plain = await _receive.decrypt(
        await _readFrame(_input, within ?? timeout),
      );
      if (plain.isEmpty) throw const ChannelException('empty frame');
      out.add(Uint8List.sublistView(plain, 1));
      if (out.length > maxMessageLength) {
        throw const ChannelException('message too long');
      }
      if (plain[0] == 1) return out.takeBytes();
    }
  }

  /// How long [close] waits for what is still being sent.
  static const closeTimeout = Duration(seconds: 3);

  /// Closes the connection, in a short time whatever the state of the other
  /// device: one that left while something was sent to it would be waited
  /// for until the app is quit.
  Future<void> close() async {
    if (_closed) return;
    try {
      await Future.any([
        _sending.whenComplete(() => _closed = true).then((_) async {
          await _input.cancel();
          await _socket.close();
        }),
        _input.broken,
      ]).timeout(closeTimeout);
    } catch (_) {}
    _closed = true;
    unawaited(_input.cancel());
    _socket.destroy();
  }

  static List<int> _preamble(ChannelMode mode, List<int>? key) => [
    ..._magic,
    channelVersion,
    mode.code,
    ...?key,
  ];

  /// Opens the channel from this side. A sync session needs [remoteStatic],
  /// the paired device's key; pairing sends [info] to the other device.
  static Future<SecureChannel> connect(
    Socket socket, {
    required ChannelMode mode,
    required SimpleKeyPair staticKey,
    Uint8List? remoteStatic,
    DeviceInfo? info,
    Duration handshakeTimeout = const Duration(seconds: 15),
  }) async {
    final input = _ByteQueue(socket);
    try {
      final preamble = _preamble(
        mode,
        mode == ChannelMode.sync ? await publicKeyOf(staticKey) : null,
      );
      await _writeFrame(socket, preamble);
      final handshake = await NoiseHandshake.start(
        pattern: mode == ChannelMode.pair ? NoisePattern.xx : NoisePattern.kk,
        initiator: true,
        staticKey: staticKey,
        remoteStatic: remoteStatic,
        prologue: preamble,
      );
      DeviceInfo? remoteInfo;
      if (mode == ChannelMode.pair) {
        await _writeFrame(socket, await handshake.writeMessage());
        final payload = await handshake.readMessage(
          await _readFrame(input, handshakeTimeout),
        );
        remoteInfo = DeviceInfo.decode(payload);
        await _writeFrame(socket, await handshake.writeMessage(info!.encode()));
      } else {
        await _writeFrame(socket, await handshake.writeMessage());
        await handshake.readMessage(await _readFrame(input, handshakeTimeout));
      }
      await socket.flush().timeout(handshakeTimeout);
      final r = handshake.result;
      return SecureChannel._(
        socket,
        input,
        r.send,
        r.receive,
        r.remoteStatic,
        r.handshakeHash,
        remoteInfo,
        mode,
      );
    } catch (e) {
      await input.cancel();
      socket.destroy();
      if (e is TimeoutException) throw const ChannelException('timeout');
      if (e is NoiseException) throw ChannelException(e.message);
      if (e is SocketException) throw ChannelException(e.message);
      rethrow;
    }
  }

  /// Answers a connection. [knownKey] returns whether a key is a paired
  /// device's; pairing is accepted only when [pairingInfo] is given (the
  /// pairing screen is open), and that is what this side sends.
  static Future<SecureChannel> accept(
    Socket socket, {
    required SimpleKeyPair staticKey,
    required Future<bool> Function(Uint8List key) knownKey,
    DeviceInfo? pairingInfo,
    Duration handshakeTimeout = const Duration(seconds: 15),
  }) async {
    final input = _ByteQueue(socket);
    try {
      final preamble = await _readFrame(input, handshakeTimeout);
      if (preamble.length < 6 ||
          !_magic.indexed.every((e) => preamble[e.$1] == e.$2)) {
        throw const ChannelException('not a Cephal device');
      }
      if (preamble[4] != channelVersion) {
        throw ChannelException('protocol version ${preamble[4]}');
      }
      final mode = ChannelMode.values.where((m) => m.code == preamble[5]);
      if (mode.isEmpty) throw const ChannelException('unknown mode');
      DeviceInfo? remoteInfo;
      late NoiseHandshake handshake;
      if (mode.first == ChannelMode.pair) {
        if (pairingInfo == null) {
          throw const ChannelException('pairing is not open');
        }
        if (preamble.length != 6) throw const ChannelException('bad preamble');
        handshake = await NoiseHandshake.start(
          pattern: NoisePattern.xx,
          initiator: false,
          staticKey: staticKey,
          prologue: preamble,
        );
        await handshake.readMessage(await _readFrame(input, handshakeTimeout));
        await _writeFrame(
          socket,
          await handshake.writeMessage(pairingInfo.encode()),
        );
        await socket.flush().timeout(handshakeTimeout);
        remoteInfo = DeviceInfo.decode(
          await handshake.readMessage(
            await _readFrame(input, handshakeTimeout),
          ),
        );
      } else {
        if (preamble.length != 6 + 32) {
          throw const ChannelException('bad preamble');
        }
        final key = Uint8List.sublistView(preamble, 6);
        if (!await knownKey(key)) {
          throw const ChannelException('unknown device');
        }
        handshake = await NoiseHandshake.start(
          pattern: NoisePattern.kk,
          initiator: false,
          staticKey: staticKey,
          remoteStatic: key,
          prologue: preamble,
        );
        await handshake.readMessage(await _readFrame(input, handshakeTimeout));
        await _writeFrame(socket, await handshake.writeMessage());
        await socket.flush().timeout(handshakeTimeout);
      }
      final r = handshake.result;
      return SecureChannel._(
        socket,
        input,
        r.send,
        r.receive,
        r.remoteStatic,
        r.handshakeHash,
        remoteInfo,
        mode.first,
      );
    } catch (e) {
      await input.cancel();
      socket.destroy();
      if (e is TimeoutException) throw const ChannelException('timeout');
      if (e is NoiseException) throw ChannelException(e.message);
      if (e is SocketException) throw ChannelException(e.message);
      if (e is WireException) throw ChannelException(e.message);
      rethrow;
    }
  }
}
