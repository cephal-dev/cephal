import 'dart:convert';
import 'dart:typed_data';

/// Reads a `.safetensors` file (FR-7.8): an 8-byte little-endian header
/// length, a JSON header naming each tensor (dtype, shape, byte range), then
/// the raw data. Only `F32`, `F16` and `BF16` tensors are read, as `float32`,
/// and tables of signed bytes (`I8`) whose rows each have a scale, in the
/// tensor of the same name with `.scale` (`granite_r2_fr_en.py`).
class SafeTensors {
  SafeTensors._(this._bytes, this._dataStart, this._entries);

  final Uint8List _bytes;
  final int _dataStart;
  final Map<String, _Entry> _entries;

  /// Throws [FormatException] when [bytes] is not a safetensors file.
  factory SafeTensors.parse(Uint8List bytes) {
    if (bytes.length < 8) throw const FormatException('safetensors: too short');
    final data = ByteData.sublistView(bytes);
    final headerLength = data.getUint64(0, Endian.little);
    if (headerLength <= 0 || 8 + headerLength > bytes.length) {
      throw const FormatException('safetensors: bad header length');
    }
    final Object? header;
    try {
      header = jsonDecode(
        utf8.decode(Uint8List.sublistView(bytes, 8, 8 + headerLength)),
      );
    } on FormatException {
      throw const FormatException('safetensors: bad header');
    }
    if (header is! Map<String, dynamic>) {
      throw const FormatException('safetensors: bad header');
    }
    final dataStart = 8 + headerLength;
    final entries = <String, _Entry>{};
    for (final MapEntry(:key, :value) in header.entries) {
      if (key == '__metadata__' || value is! Map) continue;
      final offsets = (value['data_offsets'] as List).cast<int>();
      final entry = _Entry(
        value['dtype'] as String,
        (value['shape'] as List).cast<int>(),
        offsets[0],
        offsets[1],
      );
      if (dataStart + entry.end > bytes.length || entry.start > entry.end) {
        throw FormatException('safetensors: $key goes past the end');
      }
      entries[key] = entry;
    }
    return SafeTensors._(bytes, dataStart, entries);
  }

  Iterable<String> get names => _entries.keys;

  List<int> shape(String name) => _entry(name).shape;

  /// The tensor [name] as float32, row-major. [expectShape], when given, must
  /// match.
  Float32List floats(String name, [List<int>? expectShape]) {
    final e = _entry(name);
    if (expectShape != null && !_sameShape(e.shape, expectShape)) {
      throw FormatException(
        'safetensors: $name is ${e.shape}, expected $expectShape',
      );
    }
    final count = e.shape.fold<int>(1, (a, b) => a * b);
    final data = ByteData.sublistView(
      _bytes,
      _dataStart + e.start,
      _dataStart + e.end,
    );
    final out = Float32List(count);
    switch (e.dtype) {
      case 'F32':
        if (data.lengthInBytes != count * 4) _sizeError(name);
        for (var i = 0; i < count; i++) {
          out[i] = data.getFloat32(i * 4, Endian.little);
        }
      case 'F16':
        if (data.lengthInBytes != count * 2) _sizeError(name);
        for (var i = 0; i < count; i++) {
          out[i] = halfToFloat(data.getUint16(i * 2, Endian.little));
        }
      case 'BF16':
        // The top half of a float32: shifted back, exact.
        if (data.lengthInBytes != count * 2) _sizeError(name);
        final bits = Uint32List(1);
        final asFloat = Float32List.view(bits.buffer);
        for (var i = 0; i < count; i++) {
          bits[0] = data.getUint16(i * 2, Endian.little) << 16;
          out[i] = asFloat[0];
        }
      case 'I8':
        final table = rows(name);
        for (var i = 0; i < table.length; i++) {
          table.read(i, out, i * table.width);
        }
      default:
        throw FormatException('safetensors: $name is ${e.dtype}');
    }
    return out;
  }

  /// The table [name], its rows made into floats only when they are read: the
  /// vectors of the pieces are most of a model, and a text needs a few.
  TensorRows rows(String name) {
    final e = _entry(name);
    if (e.shape.length != 2) {
      throw FormatException('safetensors: $name is not a table');
    }
    final [length, width] = e.shape;
    if (e.dtype != 'I8') {
      final values = floats(name);
      return TensorRows._(length, width, values, null, null);
    }
    if (e.end - e.start != length * width) _sizeError(name);
    // A copy: the file it was read from can go.
    final bytes = Int8List.fromList(
      Int8List.sublistView(_bytes, _dataStart + e.start, _dataStart + e.end),
    );
    return TensorRows._(
      length,
      width,
      null,
      bytes,
      floats('$name.scale', [length]),
    );
  }

  _Entry _entry(String name) =>
      _entries[name] ??
      (throw FormatException('safetensors: no tensor named $name'));

  static Never _sizeError(String name) =>
      throw FormatException('safetensors: $name has the wrong size');

  static bool _sameShape(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// IEEE 754 half precision to a double.
  static double halfToFloat(int h) {
    final sign = (h & 0x8000) != 0 ? -1.0 : 1.0;
    final exponent = (h >> 10) & 0x1f;
    final mantissa = h & 0x3ff;
    if (exponent == 0) {
      return sign * mantissa * 5.960464477539063e-8; // 2^-24
    }
    if (exponent == 0x1f) {
      return mantissa == 0 ? sign * double.infinity : double.nan;
    }
    return sign * (1 + mantissa / 1024) * _pow2(exponent - 15);
  }

  static double _pow2(int e) {
    var r = 1.0;
    if (e >= 0) {
      for (var i = 0; i < e; i++) {
        r *= 2;
      }
    } else {
      for (var i = 0; i < -e; i++) {
        r /= 2;
      }
    }
    return r;
  }
}

/// The rows of a table of a [SafeTensors] file.
class TensorRows {
  TensorRows._(
    this.length,
    this.width,
    this._floats,
    this._bytes,
    this._scales,
  );

  final int length;
  final int width;
  final Float32List? _floats;
  final Int8List? _bytes;
  final Float32List? _scales;

  /// Writes row [index] in [out], from [at].
  void read(int index, Float32List out, int at) {
    RangeError.checkValidIndex(index, this, 'row', length);
    final from = index * width;
    final floats = _floats;
    if (floats != null) {
      out.setRange(at, at + width, floats, from);
      return;
    }
    final bytes = _bytes!;
    final scale = _scales![index];
    for (var i = 0; i < width; i++) {
      out[at + i] = bytes[from + i] * scale;
    }
  }
}

class _Entry {
  _Entry(this.dtype, this.shape, this.start, this.end);
  final String dtype;
  final List<int> shape;
  final int start;
  final int end;
}
