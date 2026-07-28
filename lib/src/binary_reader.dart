/// Sequential big-endian binary reader backed by a [Uint8List].
library;

import 'dart:typed_data';

/// Reads primitive integer types from a byte buffer in big-endian order.
///
/// Maintains a [position] cursor that advances after each sequential read.
/// Random-access reads (e.g. [readUint16At]) do not move the cursor.
class BinaryReader {
  /// Creates a reader over [data].
  BinaryReader(this._data) : _view = ByteData.sublistView(_data) {
    assert(() {
      debugAllocationCount++;
      return true;
    }());
  }
  final Uint8List _data;
  final ByteData _view;

  /// Number of [BinaryReader] instances created since the last [resetDebugAllocationCount] call.
  ///
  /// This counter is incremented only in debug builds (when asserts are enabled,
  /// e.g. `dart test` or Flutter debug/profile mode). In release builds it is
  /// always `0`. Do not rely on this value in production code.
  static int debugAllocationCount = 0;

  /// Resets [debugAllocationCount] to zero.
  ///
  /// Intended for use in tests only. In release builds [debugAllocationCount]
  /// is always `0` regardless of how many instances have been created.
  static void resetDebugAllocationCount() => debugAllocationCount = 0;

  /// Current byte offset for sequential reads.
  int position = 0;

  /// Total number of bytes in the buffer.
  int get length => _data.length;

  /// The underlying byte buffer, for bulk reads via [Uint8List.sublist].
  Uint8List get bytes => _data;

  /// Reads one unsigned byte and advances [position] by 1.
  int readUint8() {
    _checkBounds(1);
    return _data[position++];
  }

  /// Reads a big-endian unsigned 16-bit integer and advances [position] by 2.
  int readUint16() {
    _checkBounds(2);
    final int v = _view.getUint16(position, Endian.big);
    position += 2;
    return v;
  }

  /// Reads a big-endian signed 16-bit integer and advances [position] by 2.
  int readInt16() {
    _checkBounds(2);
    final int v = _view.getInt16(position, Endian.big);
    position += 2;
    return v;
  }

  /// Reads a big-endian unsigned 32-bit integer and advances [position] by 4.
  int readUint32() {
    _checkBounds(4);
    final int v = _view.getUint32(position, Endian.big);
    position += 4;
    return v;
  }

  /// Reads a signed byte and advances [position] by 1.
  int readInt8() {
    final int v = readUint8();
    return v >= 128 ? v - 256 : v;
  }

  /// Reads a big-endian F2Dot14 fixed-point value and advances [position] by 2.
  ///
  /// F2Dot14 is a 16-bit signed fixed-point format with 2 integer bits and
  /// 14 fractional bits. Decoded as `int16 / 16384.0`.
  double readF2Dot14() => readInt16() / 16384.0;

  /// Reads a big-endian signed 32-bit integer and advances [position] by 4.
  int readInt32() {
    _checkBounds(4);
    final int v = _view.getInt32(position, Endian.big);
    position += 4;
    return v;
  }

  /// Moves [position] to [offset] without reading any data.
  void seek(int offset) {
    if (offset < 0 || offset > _data.length) {
      throw RangeError.range(offset, 0, _data.length, 'offset');
    }
    position = offset;
  }

  /// Reads one unsigned byte at [offset] without moving [position].
  int readUint8At(int offset) {
    _checkBoundsAt(offset, 1);
    return _data[offset];
  }

  /// Reads a big-endian unsigned 16-bit integer at [offset] without moving [position].
  int readUint16At(int offset) {
    _checkBoundsAt(offset, 2);
    return _view.getUint16(offset, Endian.big);
  }

  /// Reads a big-endian unsigned 32-bit integer at [offset] without moving [position].
  int readUint32At(int offset) {
    _checkBoundsAt(offset, 4);
    return _view.getUint32(offset, Endian.big);
  }

  /// Reads a big-endian signed 16-bit integer at [offset] without moving [position].
  int readInt16At(int offset) {
    _checkBoundsAt(offset, 2);
    return _view.getInt16(offset, Endian.big);
  }

  /// Returns a new [BinaryReader] backed by a zero-copy view of the bytes
  /// at `[offset, offset + length)` in this reader's buffer.
  ///
  /// The returned reader has `length == length` and `position == 0`.
  /// Throws [RangeError] if `offset + length > this.length`.
  BinaryReader slice(int offset, int length) {
    if (offset < 0 || length < 0 || offset + length > _data.length) {
      throw RangeError.range(
        offset + length,
        0,
        _data.length,
        'offset + length',
      );
    }
    return BinaryReader(
      _data.buffer.asUint8List(_data.offsetInBytes + offset, length),
    );
  }

  void _checkBounds(int size) {
    if (position + size > _data.length) {
      throw RangeError.range(
        position,
        0,
        size > _data.length ? _data.length : _data.length - size,
        'position',
      );
    }
  }

  void _checkBoundsAt(int offset, int size) {
    if (offset < 0 || offset + size > _data.length) {
      throw RangeError.range(
        offset,
        0,
        size > _data.length ? _data.length : _data.length - size,
        'offset',
      );
    }
  }
}
