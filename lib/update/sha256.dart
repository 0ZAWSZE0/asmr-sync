import 'dart:io';
import 'dart:typed_data';

const List<int> _kConstants = <int>[
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

int _rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xFFFFFFFF;

/// Pure-Dart FIPS 180-4 streaming SHA-256 implementation.
class Sha256Sink {
  int _h0 = 0x6a09e667;
  int _h1 = 0xbb67ae85;
  int _h2 = 0x3c6ef372;
  int _h3 = 0xa54ff53a;
  int _h4 = 0x510e527f;
  int _h5 = 0x9b05688c;
  int _h6 = 0x1f83d9ab;
  int _h7 = 0x5be0cd19;

  final Uint8List _buffer = Uint8List(64);
  final Uint32List _schedule = Uint32List(64);
  int _bufferLength = 0;
  int _totalBytes = 0;
  bool _closed = false;

  void add(List<int> bytes) {
    if (_closed) {
      throw StateError('Sha256Sink is already closed.');
    }
    var offset = 0;
    final length = bytes.length;
    _totalBytes += length;
    while (offset < length) {
      final remaining = 64 - _bufferLength;
      final available = length - offset;
      final toCopy = available < remaining ? available : remaining;
      for (var i = 0; i < toCopy; i++) {
        _buffer[_bufferLength + i] = bytes[offset + i] & 0xFF;
      }
      _bufferLength += toCopy;
      offset += toCopy;
      if (_bufferLength == 64) {
        _processBlock(_buffer, 0);
        _bufferLength = 0;
      }
    }
  }

  String close() {
    if (_closed) {
      throw StateError('Sha256Sink is already closed.');
    }
    _closed = true;

    final bitLength = _totalBytes * 8;
    _buffer[_bufferLength++] = 0x80;
    if (_bufferLength > 56) {
      while (_bufferLength < 64) {
        _buffer[_bufferLength++] = 0;
      }
      _processBlock(_buffer, 0);
      _bufferLength = 0;
    }
    while (_bufferLength < 56) {
      _buffer[_bufferLength++] = 0;
    }
    final highBits = (bitLength ~/ 0x100000000) & 0xFFFFFFFF;
    final lowBits = bitLength & 0xFFFFFFFF;
    _writeUint32BigEndian(_buffer, 56, highBits);
    _writeUint32BigEndian(_buffer, 60, lowBits);
    _processBlock(_buffer, 0);

    return '${_hex32(_h0)}${_hex32(_h1)}${_hex32(_h2)}${_hex32(_h3)}'
        '${_hex32(_h4)}${_hex32(_h5)}${_hex32(_h6)}${_hex32(_h7)}';
  }

  void _processBlock(Uint8List block, int offset) {
    final w = _schedule;
    for (var i = 0; i < 16; i++) {
      final j = offset + i * 4;
      w[i] =
          ((block[j] << 24) |
              (block[j + 1] << 16) |
              (block[j + 2] << 8) |
              block[j + 3]) &
          0xFFFFFFFF;
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
    }

    var a = _h0;
    var b = _h1;
    var c = _h2;
    var d = _h3;
    var e = _h4;
    var f = _h5;
    var g = _h6;
    var h = _h7;

    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
      final temp1 = (h + s1 + ch + _kConstants[i] + w[i]) & 0xFFFFFFFF;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xFFFFFFFF;

      h = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xFFFFFFFF;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xFFFFFFFF;
    }

    _h0 = (_h0 + a) & 0xFFFFFFFF;
    _h1 = (_h1 + b) & 0xFFFFFFFF;
    _h2 = (_h2 + c) & 0xFFFFFFFF;
    _h3 = (_h3 + d) & 0xFFFFFFFF;
    _h4 = (_h4 + e) & 0xFFFFFFFF;
    _h5 = (_h5 + f) & 0xFFFFFFFF;
    _h6 = (_h6 + g) & 0xFFFFFFFF;
    _h7 = (_h7 + h) & 0xFFFFFFFF;
  }

  static void _writeUint32BigEndian(Uint8List target, int offset, int value) {
    target[offset] = (value >>> 24) & 0xFF;
    target[offset + 1] = (value >>> 16) & 0xFF;
    target[offset + 2] = (value >>> 8) & 0xFF;
    target[offset + 3] = value & 0xFF;
  }

  static String _hex32(int value) {
    return (value & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
  }
}

String computeBytesSha256Hex(List<int> bytes) {
  final sink = Sha256Sink()..add(bytes);
  return sink.close();
}

Future<String> computeFileSha256Hex(File file) async {
  final sink = Sha256Sink();
  await for (final chunk in file.openRead()) {
    sink.add(chunk);
  }
  return sink.close();
}

final RegExp _sha256HexPattern = RegExp(r'\b([0-9a-fA-F]{64})\b');

String? parseSha256FileContent(String content) {
  final match = _sha256HexPattern.firstMatch(content);
  return match?.group(1)?.toLowerCase();
}
