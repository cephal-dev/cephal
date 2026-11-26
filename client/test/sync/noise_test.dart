import 'dart:typed_data';

import 'package:Cephal/sync/net/noise.dart';
import 'package:flutter_test/flutter_test.dart';

/// Two vectors of the cacophony suite (haskell-cryptography/cacophony,
/// `vectors/cacophony.txt`): our Noise must produce these exact bytes.
const _vectors = [
  {
    'protocol': NoisePattern.xx,
    'prologue': '4a6f686e2047616c74',
    'init_static':
        'e61ef9919cde45dd5f82166404bd08e38bceb5dfdfded0a34c8df7ed542214d1',
    'init_ephemeral':
        '893e28b9dc6ca8d611ab664754b8ceb7bac5117349a4439a6b0569da977c464a',
    'resp_static':
        '4a3acbfdb163dec651dfa3194dece676d437029c62a408b4c5ea9114246e4893',
    'resp_ephemeral':
        'bbdb4cdbd309f1a1f2e1456967fe288cadd6f712d65dc7b7793d5e63da6b375b',
    'handshake_hash':
        'c8e5f64e846193be2a834104c2a009868d6c9f3bd3c186299888b488b2f1f58e',
    'messages': [
      [
        '4c756477696720766f6e204d69736573',
        'ca35def5ae56cec33dc2036731ab14896bc4c75dbb07a61f879f8e3afa4c7944'
            '4c756477696720766f6e204d69736573',
      ],
      [
        '4d757272617920526f746862617264',
        '95ebc60d2b1fa672c1f46a8aa265ef51bfe38e7ccb39ec5be34069f144808843'
            '81cbad1f276e038c48378ffce2b65285e08d6b68aaa3629a5a8639392490e5b9'
            'bd5269c2f1e4f488ed8831161f19b7815528f8982ffe09be9b5c412f8a0db50f'
            '8814c7194e83f23dbd8d162c9326ad',
      ],
      [
        '462e20412e20486179656b',
        'c7195ffacac1307ff99046f219750fc47693e23c3cb08b89c2af808b444850a8'
            '0ae475b9df0f169ae80a89be0865b57f58c9fea0d4ec82a286427402f113e4b6'
            'ae769a1d95941d49b25030',
      ],
      [
        '4361726c204d656e676572',
        '96763ed773f8e47bb3712f0e29b3060ffc956ffc146cee53d5e1df',
      ],
      [
        '4a65616e2d426170746973746520536179',
        '3e40f15f6f3a46ae446b253bf8b1d9ffb6ed9b174d272328ff91a7e2e5c79c07f5',
      ],
      [
        '457567656e2042f6686d20766f6e2042617765726b',
        'eb3f3515110702e047a6c9da4478b6ead94873c11c0f2d710ddb3f09fce024b3'
            'a58502ae3f',
      ],
    ],
  },
  {
    'protocol': NoisePattern.kk,
    'prologue': '4a6f686e2047616c74',
    'init_static':
        'e61ef9919cde45dd5f82166404bd08e38bceb5dfdfded0a34c8df7ed542214d1',
    'init_ephemeral':
        '893e28b9dc6ca8d611ab664754b8ceb7bac5117349a4439a6b0569da977c464a',
    'resp_static':
        '4a3acbfdb163dec651dfa3194dece676d437029c62a408b4c5ea9114246e4893',
    'resp_ephemeral':
        'bbdb4cdbd309f1a1f2e1456967fe288cadd6f712d65dc7b7793d5e63da6b375b',
    'handshake_hash':
        '24c6b51ecb76277140ca018b5985bc9f03de321dae2d34dcae433dafef0131d9',
    'messages': [
      [
        '4c756477696720766f6e204d69736573',
        'ca35def5ae56cec33dc2036731ab14896bc4c75dbb07a61f879f8e3afa4c7944'
            '0177015efc1fe7a37c629af7120a96274e6ab7afcc9261901d0e09ae32a5bb96',
      ],
      [
        '4d757272617920526f746862617264',
        '95ebc60d2b1fa672c1f46a8aa265ef51bfe38e7ccb39ec5be34069f144808843'
            'b274d3429adc47ca093ba63ef90f8da89fda108db471dccfa4894aa7b00003',
      ],
      [
        '462e20412e20486179656b',
        '966b05bc69ec01b8454d3160a214e6f24a3d884eb31ec2408af63f',
      ],
      [
        '4361726c204d656e676572',
        '0ad887fba4f611bbb4afe44ba3556b8164332ca7d5934634d63d80',
      ],
      [
        '4a65616e2d426170746973746520536179',
        '012b28ae646ae7830e2c5472cb023eab071c1db3d8413ec69b513b83832f974c2d',
      ],
      [
        '457567656e2042f6686d20766f6e2042617765726b',
        'bb3e6a48160d9c5971d37f975727294e0d868342db31832e54d07191ab0ca3c3'
            '703b5ed3d9',
      ],
    ],
  },
];

Uint8List _hex(String s) => Uint8List.fromList([
  for (var i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
]);

String _toHex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  for (final v in _vectors) {
    final pattern = v['protocol'] as NoisePattern;
    test('${pattern.protocolName} matches the cacophony vector', () async {
      final initStatic = await noiseKeyPair(_hex(v['init_static'] as String));
      final respStatic = await noiseKeyPair(_hex(v['resp_static'] as String));
      final prologue = _hex(v['prologue'] as String);
      final kk = pattern == NoisePattern.kk;
      final init = await NoiseHandshake.start(
        pattern: pattern,
        initiator: true,
        staticKey: initStatic,
        remoteStatic: kk ? await publicKeyOf(respStatic) : null,
        prologue: prologue,
        ephemeral: await noiseKeyPair(_hex(v['init_ephemeral'] as String)),
      );
      final resp = await NoiseHandshake.start(
        pattern: pattern,
        initiator: false,
        staticKey: respStatic,
        remoteStatic: kk ? await publicKeyOf(initStatic) : null,
        prologue: prologue,
        ephemeral: await noiseKeyPair(_hex(v['resp_ephemeral'] as String)),
      );

      final messages = (v['messages'] as List).cast<List<String>>();
      late NoiseCipher initSend, initReceive, respSend, respReceive;
      for (var i = 0; i < messages.length; i++) {
        final payload = _hex(messages[i][0]);
        final fromInit = i.isEven;
        late Uint8List wire;
        late Uint8List read;
        if (!init.isFinished) {
          final (w, r) = fromInit ? (init, resp) : (resp, init);
          wire = await w.writeMessage(payload);
          read = await r.readMessage(wire);
          if (init.isFinished) {
            expect(resp.isFinished, isTrue);
            expect(_toHex(init.result.handshakeHash), v['handshake_hash']);
            expect(_toHex(resp.result.handshakeHash), v['handshake_hash']);
            initSend = init.result.send;
            initReceive = init.result.receive;
            respSend = resp.result.send;
            respReceive = resp.result.receive;
          }
        } else {
          final send = fromInit ? initSend : respSend;
          final receive = fromInit ? respReceive : initReceive;
          wire = await send.encrypt(payload);
          read = await receive.decrypt(wire);
        }
        expect(_toHex(wire), messages[i][1], reason: 'message $i');
        expect(read, payload, reason: 'message $i');
      }
    });
  }

  test('XX gives each side the other\'s static key', () async {
    final a = await newNoiseKeyPair();
    final b = await newNoiseKeyPair();
    final i = await NoiseHandshake.start(
      pattern: NoisePattern.xx,
      initiator: true,
      staticKey: a,
    );
    final r = await NoiseHandshake.start(
      pattern: NoisePattern.xx,
      initiator: false,
      staticKey: b,
    );
    await r.readMessage(await i.writeMessage());
    await i.readMessage(await r.writeMessage());
    await r.readMessage(await i.writeMessage());
    expect(i.result.remoteStatic, await publicKeyOf(b));
    expect(r.result.remoteStatic, await publicKeyOf(a));
  });

  test('KK with a wrong remote key fails', () async {
    final a = await newNoiseKeyPair();
    final b = await newNoiseKeyPair();
    final stranger = await newNoiseKeyPair();
    final i = await NoiseHandshake.start(
      pattern: NoisePattern.kk,
      initiator: true,
      staticKey: stranger,
      remoteStatic: await publicKeyOf(b),
    );
    // b believes it talks to a.
    final r = await NoiseHandshake.start(
      pattern: NoisePattern.kk,
      initiator: false,
      staticKey: b,
      remoteStatic: await publicKeyOf(a),
    );
    await expectLater(
      r.readMessage(await i.writeMessage()),
      throwsA(isA<NoiseException>()),
    );
  });

  test('a changed byte does not authenticate', () async {
    final key = NoiseCipher(List.filled(32, 7));
    final out = await key.encrypt([1, 2, 3]);
    out[0] ^= 1;
    await expectLater(
      NoiseCipher(List.filled(32, 7)).decrypt(out),
      throwsA(isA<NoiseException>()),
    );
  });
}
