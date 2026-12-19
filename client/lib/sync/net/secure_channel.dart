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
    input.done.then(
      (_) {},
      onError: (Object e) {
        _error ??= e;
        _wake();
      },
    );
    _subscription = input.listen(
      (chunk) {
        _chunks.add(chunk);
        _length += chunk.length;
        _wake();
      },
      onError: (Object e) {
        _error = e;
        _wake();
      },
      onDone: () {
        _closed = true;
        _wake();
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

  Future<void> cancel() => _subscription.cancel();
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
    socket.add([frame.length >> 8, frame.length & 0xff, ...frame]);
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
        await _writeFrame(_socket, await _send.encrypt(plain));
        at = end;
      } while (at < message.length);
      await _socket.flush();
    });
    _sending = next.catchError((_) {});
    return next;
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

  Future<void> close() async {
    if (_closed) return;
    try {
      await _sending;
    } catch (_) {}
    _closed = true;
    await _input.cancel();
    try {
      await _socket.close();
    } catch (_) {}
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
      await socket.flush();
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
        await socket.flush();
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
        await socket.flush();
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
