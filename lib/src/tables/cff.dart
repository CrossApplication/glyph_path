/// Parser for the OpenType `CFF ` (Compact Font Format) table and Type 2 charstring interpreter.
library;

import 'dart:typed_data';

import '../binary_reader.dart';
import '../font_header.dart';
import '../path_commands.dart';
import '../resource_limits.dart';

const int _kFdArrayKey = 36; // escape key for FDArray in Top DICT
const int _kFdSelectKey = 37; // escape key for FDSelect in Top DICT

/// Throws [FontParseException] if [stack] has reached [ResourceLimits.maxCffStackDepth].
///
/// CFF DICT operand stacks (Top DICT, Private DICT, Font DICT) have no
/// explicit operator-driven flush between pushes; a crafted DICT with
/// thousands of operand bytes and no intervening operator would otherwise
/// grow [stack] unbounded. [dictName] identifies the DICT in the thrown
/// message (e.g. `'Top'`, `'Private'`, `'FD'`).
void _checkDictStackDepth(List<num> stack, String dictName) {
  if (stack.length >= ResourceLimits.maxCffStackDepth) {
    throw FontParseException(
      'CFF $dictName DICT operand stack depth limit '
      '(${ResourceLimits.maxCffStackDepth}) exceeded',
    );
  }
}

/// Parsed CFF font data sufficient for path generation.
class CffFont {
  /// Creates a [CffFont] with the given charstring data and subroutine tables.
  CffFont({
    required this.glyphCount,
    required this.charstrings,
    required this.globalSubrs,
    required this.localSubrs,
    required this.defaultWidthX,
    required this.nominalWidthX,
    this.fdSelect,
    this.fdLocalSubrs,
    this.fdDefaultWidthX,
    this.fdNominalWidthX,
  });

  /// Total number of glyphs (including .notdef at index 0).
  final int glyphCount;

  /// Raw Type 2 charstring bytes, one list per glyph ID.
  final List<List<int>> charstrings;

  /// Global subroutines shared across all glyphs.
  final List<List<int>> globalSubrs;

  /// Local subroutines from the Private DICT (non-CID fonts).
  final List<List<int>> localSubrs;

  /// Default advance width used when the charstring encodes no explicit width (non-CID).
  final int defaultWidthX;

  /// Nominal width added to a charstring-encoded delta to get the actual advance width (non-CID).
  final int nominalWidthX;

  /// FDSelect array mapping each glyph ID to its Font Dict index (CID fonts only; null for non-CID).
  final List<int>? fdSelect;

  /// Per-Font-Dict local subroutines for CID-keyed fonts (null for non-CID).
  final List<List<List<int>>>? fdLocalSubrs;

  /// Per-Font-Dict defaultWidthX values for CID-keyed fonts (null for non-CID).
  final List<int>? fdDefaultWidthX;

  /// Per-Font-Dict nominalWidthX values for CID-keyed fonts (null for non-CID).
  final List<int>? fdNominalWidthX;

  /// Returns the local subroutines for [glyphId], resolving via FDSelect for CID fonts.
  List<List<int>> localSubrsForGlyph(int glyphId) {
    final List<int>? sel = fdSelect;
    final List<List<List<int>>>? perFd = fdLocalSubrs;
    if (sel == null || perFd == null) return localSubrs;
    final int fd = glyphId < sel.length ? sel[glyphId] : 0;
    return fd < perFd.length ? perFd[fd] : const <List<int>>[];
  }

  /// Returns the defaultWidthX for [glyphId], resolving via FDSelect for CID fonts.
  int defaultWidthXForGlyph(int glyphId) {
    final List<int>? sel = fdSelect;
    final List<int>? perFd = fdDefaultWidthX;
    if (sel == null || perFd == null) return defaultWidthX;
    final int fd = glyphId < sel.length ? sel[glyphId] : 0;
    return fd < perFd.length ? perFd[fd] : 0;
  }

  /// Returns the nominalWidthX for [glyphId], resolving via FDSelect for CID fonts.
  int nominalWidthXForGlyph(int glyphId) {
    final List<int>? sel = fdSelect;
    final List<int>? perFd = fdNominalWidthX;
    if (sel == null || perFd == null) return nominalWidthX;
    final int fd = glyphId < sel.length ? sel[glyphId] : 0;
    return fd < perFd.length ? perFd[fd] : 0;
  }
}

/// Parses the `CFF ` table from [reader], which must already be sliced to the
/// table's declared byte range (offset 0 = start of CFF data).
///
/// Returns a [CffFont] for the first (and typically only) font in the file.
/// Supports both simple CFF fonts and CID-keyed CFF fonts with FDArray/FDSelect.
CffFont parseCff(BinaryReader reader) {
  // --- Header ---
  final int major = reader.readUint8();
  if (major != 1) {
    throw FontParseException(
      'Unsupported CFF version: $major (only version 1 is supported).',
    );
  }
  reader.readUint8(); // minor
  final int hdrSize = reader.readUint8();
  reader
      .readUint8(); // offSize (global, unused — offSize in each INDEX is independent)

  // --- Name INDEX (skip) ---
  reader.seek(hdrSize);
  _skipIndex(reader);

  // --- Top DICT INDEX ---
  final List<List<int>> topDictData = _readIndexEntries(reader);
  if (topDictData.isEmpty) {
    throw FontParseException('CFF Top DICT INDEX is empty.');
  }
  final _TopDict topDict = _parseTopDict(topDictData[0]);

  // --- String INDEX (skip) ---
  _skipIndex(reader);

  // --- Global Subr INDEX ---
  final List<List<int>> globalSubrs = _readIndexEntries(reader);

  // --- CharStrings INDEX ---
  final int charStringsOffset = topDict.charStringsOffset;
  if (charStringsOffset == 0) {
    throw FontParseException('CFF Top DICT has no CharStrings offset.');
  }
  reader.seek(charStringsOffset);
  final List<List<int>> charstrings = _readIndexEntries(reader);

  if (topDict.fdArrayOffset != 0) {
    // CID-keyed font: resolve Private DICT per FD.
    return _parseCidFont(
      reader: reader,
      tableOffset: 0,
      topDict: topDict,
      charstrings: charstrings,
      globalSubrs: globalSubrs,
    );
  }

  // --- Non-CID: Private DICT + Local Subrs ---
  int defaultWidthX = 0;
  int nominalWidthX = 0;
  final List<List<int>> localSubrs = <List<int>>[];

  if (topDict.privateDictSize > 0 && topDict.privateDictOffset > 0) {
    final int privateStart = topDict.privateDictOffset;
    final _PrivateDict privateDict = _parsePrivateDict(
      reader,
      privateStart,
      topDict.privateDictSize,
    );
    defaultWidthX = privateDict.defaultWidthX;
    nominalWidthX = privateDict.nominalWidthX;

    if (privateDict.localSubrOffset > 0) {
      reader.seek(privateStart + privateDict.localSubrOffset);
      localSubrs.addAll(_readIndexEntries(reader));
    }
  }

  return CffFont(
    glyphCount: charstrings.length,
    charstrings: charstrings,
    globalSubrs: globalSubrs,
    localSubrs: localSubrs,
    defaultWidthX: defaultWidthX,
    nominalWidthX: nominalWidthX,
  );
}

// ---------------------------------------------------------------------------
// CID-keyed font parsing
// ---------------------------------------------------------------------------

CffFont _parseCidFont({
  required BinaryReader reader,
  required int tableOffset,
  required _TopDict topDict,
  required List<List<int>> charstrings,
  required List<List<int>> globalSubrs,
}) {
  final int glyphCount = charstrings.length;

  // Parse FDSelect to map glyph IDs → FD indices.
  List<int> fdSelect = List<int>.filled(glyphCount, 0);
  if (topDict.fdSelectOffset != 0) {
    fdSelect = _parseFdSelect(
      reader,
      tableOffset,
      topDict.fdSelectOffset,
      glyphCount,
    );
  }

  // Parse FDArray to get per-FD Private DICT data.
  reader.seek(tableOffset + topDict.fdArrayOffset);
  final List<List<int>> fdDictEntries = _readIndexEntries(reader);

  final List<List<List<int>>> fdLocalSubrs = <List<List<int>>>[];
  final List<int> fdDefaultWidthX = <int>[];
  final List<int> fdNominalWidthX = <int>[];

  for (final List<int> fdDictData in fdDictEntries) {
    final (int size, int offset) = _parseFontDictPrivate(fdDictData);
    if (size > 0 && offset > 0) {
      final int privateStart = tableOffset + offset;
      final _PrivateDict priv = _parsePrivateDict(reader, privateStart, size);
      fdDefaultWidthX.add(priv.defaultWidthX);
      fdNominalWidthX.add(priv.nominalWidthX);
      if (priv.localSubrOffset > 0) {
        reader.seek(privateStart + priv.localSubrOffset);
        fdLocalSubrs.add(_readIndexEntries(reader));
      } else {
        fdLocalSubrs.add(<List<int>>[]);
      }
    } else {
      fdDefaultWidthX.add(0);
      fdNominalWidthX.add(0);
      fdLocalSubrs.add(<List<int>>[]);
    }
  }

  return CffFont(
    glyphCount: glyphCount,
    charstrings: charstrings,
    globalSubrs: globalSubrs,
    localSubrs: const <List<int>>[],
    defaultWidthX: 0,
    nominalWidthX: 0,
    fdSelect: fdSelect,
    fdLocalSubrs: fdLocalSubrs,
    fdDefaultWidthX: fdDefaultWidthX,
    fdNominalWidthX: fdNominalWidthX,
  );
}

/// Extracts the Private DICT (size, offset) from a Font DICT entry in the FDArray.
(int size, int offset) _parseFontDictPrivate(List<int> data) {
  int privateDictSize = 0;
  int privateDictOffset = 0;

  final List<num> stack = <num>[];
  int i = 0;
  while (i < data.length) {
    final int b = data[i];
    if (b == 28) {
      if (i + 2 >= data.length) {
        throw FontParseException(
          'CFF FD DICT truncated: shortint (byte 28) at position $i '
          'needs 2 more bytes but data ends at ${data.length - 1}.',
        );
      }
      _checkDictStackDepth(stack, 'FD');
      stack.add(((data[i + 1] << 8) | data[i + 2]).toSigned(16));
      i += 3;
    } else if (b == 29) {
      if (i + 4 >= data.length) {
        throw FontParseException(
          'CFF FD DICT truncated: longint (byte 29) at position $i '
          'needs 4 more bytes but data ends at ${data.length - 1}.',
        );
      }
      final int v =
          ((data[i + 1] << 24) |
                  (data[i + 2] << 16) |
                  (data[i + 3] << 8) |
                  data[i + 4])
              .toSigned(32);
      _checkDictStackDepth(stack, 'FD');
      stack.add(v);
      i += 5;
    } else if (b == 30) {
      // Real number — skip until terminator nibble 0xF
      i++;
      while (i < data.length) {
        final int byte = data[i++];
        if ((byte & 0x0F) == 0x0F || (byte >> 4) == 0x0F) break;
      }
      _checkDictStackDepth(stack, 'FD');
      stack.add(0.0); // We don't need real values for path generation
    } else if (b >= 32 && b <= 246) {
      _checkDictStackDepth(stack, 'FD');
      stack.add(b - 139);
      i++;
    } else if (b >= 247 && b <= 254) {
      if (i + 1 >= data.length) {
        throw FontParseException(
          'CFF FD DICT truncated: 2-byte int (byte $b) at position $i '
          'needs 1 more byte but data ends at ${data.length - 1}.',
        );
      }
      _checkDictStackDepth(stack, 'FD');
      if (b <= 250) {
        stack.add((b - 247) * 256 + data[i + 1] + 108);
      } else {
        stack.add(-(b - 251) * 256 - data[i + 1] - 108);
      }
      i += 2;
    } else if (b == 12) {
      // Escape: two-byte operator — skip
      i += 2;
      stack.clear();
    } else {
      if (b == 18 && stack.length >= 2) {
        // Private: (size, offset)
        privateDictSize = stack[stack.length - 2].toInt();
        privateDictOffset = stack[stack.length - 1].toInt();
      }
      stack.clear();
      i++;
    }
  }
  return (privateDictSize, privateDictOffset);
}

/// Parses FDSelect data and returns a list of FD indices, one per glyph.
List<int> _parseFdSelect(
  BinaryReader reader,
  int tableOffset,
  int fdSelectOffset,
  int glyphCount,
) {
  reader.seek(tableOffset + fdSelectOffset);
  final int format = reader.readUint8();

  if (format == 0) {
    // One byte per glyph, directly giving the FD index.
    if (reader.length - reader.position < glyphCount) {
      throw FontParseException(
        'FDSelect format 0: need $glyphCount bytes for glyphCount, '
        'have ${reader.length - reader.position}.',
      );
    }
    return List<int>.generate(glyphCount, (_) => reader.readUint8());
  } else if (format == 3) {
    // Ranges: nRanges × (first:uint16, fd:uint8), followed by sentinel uint16.
    final int nRanges = reader.readUint16();
    final List<int> fdSelect = List<int>.filled(glyphCount, 0);
    final List<int> rangeStarts = <int>[];
    final List<int> rangeFds = <int>[];
    for (int i = 0; i < nRanges; i++) {
      rangeStarts.add(reader.readUint16());
      rangeFds.add(reader.readUint8());
    }
    final int sentinel = reader.readUint16();
    if (nRanges > 0 && rangeStarts[0] != 0) {
      throw FontParseException(
        'FDSelect format 3: first range must start at glyph 0 '
        '(got ${rangeStarts[0]}).',
      );
    }
    for (int i = 0; i < nRanges; i++) {
      if (i > 0 && rangeStarts[i] <= rangeStarts[i - 1]) {
        throw FontParseException(
          'FDSelect format 3: range[$i].first (${rangeStarts[i]}) '
          'must be greater than range[${i - 1}].first (${rangeStarts[i - 1]}).',
        );
      }
      if (rangeStarts[i] >= sentinel) {
        throw FontParseException(
          'FDSelect format 3: range[$i].first (${rangeStarts[i]}) '
          '>= sentinel ($sentinel).',
        );
      }
      final int start = rangeStarts[i];
      final int end = i + 1 < nRanges ? rangeStarts[i + 1] : sentinel;
      final int fd = rangeFds[i];
      for (int g = start; g < end && g < glyphCount; g++) {
        fdSelect[g] = fd;
      }
    }
    return fdSelect;
  }

  // Unknown format: fall back to FD 0 for all glyphs.
  return List<int>.filled(glyphCount, 0);
}

// ---------------------------------------------------------------------------
// INDEX reader
// ---------------------------------------------------------------------------

/// Reads a CFF INDEX and returns a list of byte arrays, one per entry.
List<List<int>> _readIndexEntries(BinaryReader reader) {
  final int count = reader.readUint16();
  if (count == 0) return <List<int>>[];

  final int offSize = reader.readUint8();
  if (offSize < 1 || offSize > 4) {
    throw FontParseException(
      'CFF INDEX offSize $offSize is outside the valid range 1–4.',
    );
  }
  final List<int> offsets = List<int>.generate(
    count + 1,
    (_) => _readOffset(reader, offSize),
  );

  for (int i = 0; i <= count; i++) {
    if (offsets[i] < 1) {
      throw FontParseException(
        'CFF INDEX offset[$i] is ${offsets[i]} '
        '(must be >= 1; CFF offsets are 1-based)',
      );
    }
    if (i > 0 && offsets[i] < offsets[i - 1]) {
      throw FontParseException(
        'CFF INDEX offset[$i] (${offsets[i]}) is less than offset[${i - 1}] '
        '(${offsets[i - 1]}); INDEX offsets must be non-decreasing.',
      );
    }
  }

  final int dataStart = reader.position;
  final List<List<int>> entries = <List<int>>[];
  for (int i = 0; i < count; i++) {
    final int start = offsets[i] - 1;
    final int end = offsets[i + 1] - 1;
    final int absoluteStart = dataStart + start;
    final int absoluteEnd = dataStart + end;
    if (absoluteEnd > reader.bytes.length) {
      throw FontParseException(
        'CFF INDEX entry [$i] range $absoluteStart..$absoluteEnd exceeds '
        'table buffer size ${reader.bytes.length}.',
      );
    }
    entries.add(reader.bytes.sublist(absoluteStart, absoluteEnd));
  }
  // Advance past the data
  reader.seek(dataStart + offsets[count] - 1);
  return entries;
}

void _skipIndex(BinaryReader reader) {
  final int count = reader.readUint16();
  if (count == 0) return;
  final int offSize = reader.readUint8();
  if (offSize < 1 || offSize > 4) {
    throw FontParseException(
      'CFF INDEX offSize $offSize is outside the valid range 1–4.',
    );
  }
  // Read all count+1 offsets and skip past the data
  int lastOffset = 0;
  for (int i = 0; i <= count; i++) {
    lastOffset = _readOffset(reader, offSize);
  }
  // Advance position by (lastOffset - 1) bytes of data
  reader.seek(reader.position + lastOffset - 1);
}

int _readOffset(BinaryReader reader, int offSize) {
  int value = 0;
  for (int i = 0; i < offSize; i++) {
    value = (value << 8) | reader.readUint8();
  }
  return value;
}

// ---------------------------------------------------------------------------
// Top DICT
// ---------------------------------------------------------------------------

class _TopDict {
  _TopDict({
    required this.charStringsOffset,
    required this.charsetOffset,
    required this.privateDictSize,
    required this.privateDictOffset,
    required this.fdArrayOffset,
    required this.fdSelectOffset,
  });
  final int charStringsOffset;
  final int charsetOffset;
  final int privateDictSize;
  final int privateDictOffset;
  final int fdArrayOffset; // 0 if absent (non-CID font)
  final int fdSelectOffset; // 0 if absent
}

_TopDict _parseTopDict(List<int> data) {
  int charStringsOffset = 0;
  int charsetOffset = 0;
  int privateDictSize = 0;
  int privateDictOffset = 0;
  int fdArrayOffset = 0;
  int fdSelectOffset = 0;

  final List<num> stack = <num>[];
  int i = 0;
  while (i < data.length) {
    final int b = data[i];
    if (b == 28) {
      // 2-byte signed int: needs 2 more bytes
      if (i + 2 >= data.length) {
        throw FontParseException(
          'CFF Top DICT truncated: shortint (byte 28) at position $i '
          'needs 2 more bytes but data ends at ${data.length - 1}.',
        );
      }
      final int v = ((data[i + 1] << 8) | data[i + 2]).toSigned(16);
      _checkDictStackDepth(stack, 'Top');
      stack.add(v);
      i += 3;
    } else if (b == 29) {
      // 4-byte signed int: needs 4 more bytes
      if (i + 4 >= data.length) {
        throw FontParseException(
          'CFF Top DICT truncated: longint (byte 29) at position $i '
          'needs 4 more bytes but data ends at ${data.length - 1}.',
        );
      }
      final int v =
          ((data[i + 1] << 24) |
                  (data[i + 2] << 16) |
                  (data[i + 3] << 8) |
                  data[i + 4])
              .toSigned(32);
      _checkDictStackDepth(stack, 'Top');
      stack.add(v);
      i += 5;
    } else if (b == 30) {
      // Real number — skip until terminator nibble 0xF
      i++;
      while (i < data.length) {
        final int byte = data[i++];
        if ((byte & 0x0F) == 0x0F || (byte >> 4) == 0x0F) break;
      }
      _checkDictStackDepth(stack, 'Top');
      stack.add(0.0); // We don't need real values for path generation
    } else if (b >= 32 && b <= 246) {
      _checkDictStackDepth(stack, 'Top');
      stack.add(b - 139);
      i++;
    } else if (b >= 247 && b <= 254) {
      // 2-byte integer: needs 1 more byte
      if (i + 1 >= data.length) {
        throw FontParseException(
          'CFF Top DICT truncated: 2-byte int (byte $b) at position $i '
          'needs 1 more byte but data ends at ${data.length - 1}.',
        );
      }
      _checkDictStackDepth(stack, 'Top');
      if (b <= 250) {
        stack.add((b - 247) * 256 + data[i + 1] + 108);
      } else {
        stack.add(-(b - 251) * 256 - data[i + 1] - 108);
      }
      i += 2;
    } else if (b == 12) {
      // Escape: two-byte operator
      i++;
      if (i >= data.length) {
        throw FontParseException(
          'CFF Top DICT truncated: escape (byte 12) at position ${i - 1} '
          'needs 1 more byte but data ends at ${data.length - 1}.',
        );
      }
      final int op2 = data[i++];
      if (op2 == _kFdArrayKey && stack.isNotEmpty) {
        fdArrayOffset = stack.last.toInt();
      } else if (op2 == _kFdSelectKey && stack.isNotEmpty) {
        fdSelectOffset = stack.last.toInt();
      }
      stack.clear();
    } else {
      // Single-byte operator
      switch (b) {
        case 15: // charset
          if (stack.isNotEmpty) charsetOffset = stack.last.toInt();
        case 17: // CharStrings
          if (stack.isNotEmpty) charStringsOffset = stack.last.toInt();
        case 18: // Private: (size, offset)
          if (stack.length >= 2) {
            privateDictSize = stack[stack.length - 2].toInt();
            privateDictOffset = stack[stack.length - 1].toInt();
          }
      }
      stack.clear();
      i++;
    }
  }

  return _TopDict(
    charStringsOffset: charStringsOffset,
    charsetOffset: charsetOffset,
    privateDictSize: privateDictSize,
    privateDictOffset: privateDictOffset,
    fdArrayOffset: fdArrayOffset,
    fdSelectOffset: fdSelectOffset,
  );
}

// ---------------------------------------------------------------------------
// Private DICT
// ---------------------------------------------------------------------------

class _PrivateDict {
  _PrivateDict({
    required this.defaultWidthX,
    required this.nominalWidthX,
    required this.localSubrOffset,
  });
  final int defaultWidthX;
  final int nominalWidthX;
  final int localSubrOffset;
}

_PrivateDict _parsePrivateDict(BinaryReader reader, int start, int size) {
  if (start < 0 || size < 0 || start + size > reader.bytes.length) {
    throw FontParseException(
      'CFF Private DICT range $start..${start + size} exceeds table buffer '
      'size ${reader.bytes.length}.',
    );
  }
  final Uint8List data = reader.bytes.sublist(start, start + size);

  int defaultWidthX = 0;
  int nominalWidthX = 0;
  int localSubrOffset = 0;

  final List<num> stack = <num>[];
  int i = 0;
  while (i < data.length) {
    final int b = data[i];
    if (b == 28) {
      if (i + 2 >= data.length) {
        throw FontParseException(
          'CFF Private DICT truncated: shortint (byte 28) at position $i '
          'needs 2 more bytes but data ends at ${data.length - 1}.',
        );
      }
      _checkDictStackDepth(stack, 'Private');
      stack.add(((data[i + 1] << 8) | data[i + 2]).toSigned(16));
      i += 3;
    } else if (b == 29) {
      if (i + 4 >= data.length) {
        throw FontParseException(
          'CFF Private DICT truncated: longint (byte 29) at position $i '
          'needs 4 more bytes but data ends at ${data.length - 1}.',
        );
      }
      final int v =
          ((data[i + 1] << 24) |
                  (data[i + 2] << 16) |
                  (data[i + 3] << 8) |
                  data[i + 4])
              .toSigned(32);
      _checkDictStackDepth(stack, 'Private');
      stack.add(v);
      i += 5;
    } else if (b >= 32 && b <= 246) {
      _checkDictStackDepth(stack, 'Private');
      stack.add(b - 139);
      i++;
    } else if (b >= 247 && b <= 254) {
      if (i + 1 >= data.length) {
        throw FontParseException(
          'CFF Private DICT truncated: 2-byte int (byte $b) at position $i '
          'needs 1 more byte but data ends at ${data.length - 1}.',
        );
      }
      _checkDictStackDepth(stack, 'Private');
      if (b <= 250) {
        stack.add((b - 247) * 256 + data[i + 1] + 108);
      } else {
        stack.add(-(b - 251) * 256 - data[i + 1] - 108);
      }
      i += 2;
    } else if (b == 12) {
      // Escape: two-byte operator — skip
      i += 2;
      stack.clear();
    } else {
      switch (b) {
        case 20: // defaultWidthX
          if (stack.isNotEmpty) defaultWidthX = stack.last.toInt();
        case 21: // nominalWidthX
          if (stack.isNotEmpty) nominalWidthX = stack.last.toInt();
        case 19: // Subrs (local subr offset, relative to Private DICT start)
          if (stack.isNotEmpty) localSubrOffset = stack.last.toInt();
      }
      stack.clear();
      i++;
    }
  }

  return _PrivateDict(
    defaultWidthX: defaultWidthX,
    nominalWidthX: nominalWidthX,
    localSubrOffset: localSubrOffset,
  );
}

// ---------------------------------------------------------------------------
// Subroutine bias
// ---------------------------------------------------------------------------

int _subrBias(int count) {
  if (count < 1240) return 107;
  if (count < 33900) return 1131;
  return 32768;
}

// ---------------------------------------------------------------------------
// Type 2 charstring interpreter
// ---------------------------------------------------------------------------

/// Interprets a Type 2 [charstring] and returns a list of path commands.
///
/// [scale] is applied to all coordinates; [offsetX] shifts all x values.
/// [globalSubrs] and [localSubrs] are used to resolve `callgsubr`/`callsubr`.
List<PathCommand> interpretCharstring(
  List<int> charstring,
  double scale,
  double offsetX, {
  List<List<int>> globalSubrs = const <List<int>>[],
  List<List<int>> localSubrs = const <List<int>>[],
  int defaultWidthX = 0,
  int nominalWidthX = 0,
}) {
  final List<PathCommand> commands = <PathCommand>[];
  _interpretCs(
    charstring,
    commands,
    scale,
    offsetX,
    globalSubrs,
    localSubrs,
    _State(),
    defaultWidthX: defaultWidthX,
    nominalWidthX: nominalWidthX,
  );
  return commands;
}

class _State {
  double x = 0;
  double y = 0;
  bool hasWidth = false;
  bool inContour = false;
  int stemCount = 0; // total hint pairs (hstem + vstem) for hintmask byte count
  int subrCallCount = 0;
  int outputCommandCount = 0;
}

void _interpretCs(
  List<int> cs,
  List<PathCommand> out,
  double scale,
  double offsetX,
  List<List<int>> gSubrs,
  List<List<int>> lSubrs,
  _State state, {
  required int defaultWidthX,
  required int nominalWidthX,
  int depth = 0,
}) {
  final List<double> stack = <double>[];
  int i = 0;
  int si = 0; // read index into stack; avoids O(N) removeAt(0)

  void addCmd(PathCommand cmd) {
    state.outputCommandCount++;
    if (state.outputCommandCount > ResourceLimits.maxCffOutputCommands) {
      throw FontParseException(
        'CFF output command limit '
        '(${ResourceLimits.maxCffOutputCommands}) exceeded',
      );
    }
    out.add(cmd);
  }

  void addStemPairs(int count) {
    state.stemCount += count;
    if (state.stemCount > ResourceLimits.maxCffStemCount) {
      throw FontParseException(
        'CFF charstring stem count limit '
        '(${ResourceLimits.maxCffStemCount}) exceeded at position $i',
      );
    }
  }

  void doMoveTo(double dx, double dy) {
    if (state.inContour) addCmd(ClosePath());
    state.x += dx;
    state.y += dy;
    addCmd(MoveTo(offsetX + state.x * scale, state.y * scale));
    state.inContour = true;
  }

  // Handle optional width argument that precedes the first moveto/hmoveto/vmoveto
  // If stack has an extra element, it is a width delta.
  void consumeWidth(int expectedArgs) {
    if (!state.hasWidth && stack.length - si > expectedArgs) {
      state.hasWidth = true;
      si++; // skip width
    }
  }

  while (i < cs.length) {
    final int prevI = i;
    final int b = cs[i];

    // Number decoding
    if (b == 28) {
      // Type 2 shortint: 3-byte encoding
      if (i + 2 >= cs.length) {
        throw FontParseException(
          'CFF charstring truncated: shortint (byte 28) at position $i '
          'requires 2 more bytes but only ${cs.length - i - 1} remain',
        );
      }
      if (stack.length >= ResourceLimits.maxCffStackDepth) {
        throw FontParseException(
          'CFF charstring stack depth limit '
          '(${ResourceLimits.maxCffStackDepth}) exceeded at position $i',
        );
      }
      final int v = ((cs[i + 1] << 8) | cs[i + 2]).toSigned(16);
      stack.add(v.toDouble());
      i += 3;
      continue;
    } else if (b == 255) {
      // Type 2 fixedpt: 16.16 fixed-point (rare in practice)
      if (i + 4 >= cs.length) {
        throw FontParseException(
          'CFF charstring truncated: fixed-point (byte 255) at position $i '
          'requires 4 more bytes but only ${cs.length - i - 1} remain',
        );
      }
      if (stack.length >= ResourceLimits.maxCffStackDepth) {
        throw FontParseException(
          'CFF charstring stack depth limit '
          '(${ResourceLimits.maxCffStackDepth}) exceeded at position $i',
        );
      }
      final int hi = (cs[i + 1] << 8) | cs[i + 2];
      final int lo = (cs[i + 3] << 8) | cs[i + 4];
      stack.add(hi.toDouble() + lo / 65536.0);
      i += 5;
      continue;
    } else if (b >= 32 && b <= 246) {
      if (stack.length >= ResourceLimits.maxCffStackDepth) {
        throw FontParseException(
          'CFF charstring stack depth limit '
          '(${ResourceLimits.maxCffStackDepth}) exceeded at position $i',
        );
      }
      stack.add((b - 139).toDouble());
      i++;
      continue;
    } else if (b >= 247 && b <= 250) {
      if (i + 1 >= cs.length) {
        throw FontParseException(
          'CFF charstring truncated: 2-byte number (byte $b) at position $i '
          'requires 1 more byte but the charstring ends here',
        );
      }
      if (stack.length >= ResourceLimits.maxCffStackDepth) {
        throw FontParseException(
          'CFF charstring stack depth limit '
          '(${ResourceLimits.maxCffStackDepth}) exceeded at position $i',
        );
      }
      stack.add(((b - 247) * 256 + cs[i + 1] + 108).toDouble());
      i += 2;
      continue;
    } else if (b >= 251 && b <= 254) {
      if (i + 1 >= cs.length) {
        throw FontParseException(
          'CFF charstring truncated: 2-byte number (byte $b) at position $i '
          'requires 1 more byte but the charstring ends here',
        );
      }
      if (stack.length >= ResourceLimits.maxCffStackDepth) {
        throw FontParseException(
          'CFF charstring stack depth limit '
          '(${ResourceLimits.maxCffStackDepth}) exceeded at position $i',
        );
      }
      stack.add((-(b - 251) * 256 - cs[i + 1] - 108).toDouble());
      i += 2;
      continue;
    }

    i++;

    switch (b) {
      // --- Hint opcodes (count pairs, discard coordinates) ---
      case 1: // hstem
      case 18: // hstemhm
        consumeWidth(0);
        addStemPairs((stack.length - si) ~/ 2);
        stack.clear();
        si = 0;

      case 3: // vstem
      case 23: // vstemhm
        consumeWidth(0);
        addStemPairs((stack.length - si) ~/ 2);
        stack.clear();
        si = 0;

      case 19: // hintmask
      case 20: // cntrmask
        consumeWidth(0);
        // Any remaining stack elements are implicit vstemhm declarations.
        addStemPairs((stack.length - si) ~/ 2);
        stack.clear();
        si = 0;
        // Skip ceil(stemCount / 8) mask bytes.
        i += (state.stemCount + 7) ~/ 8;

      // --- Move operators ---
      case 21: // rmoveto
        consumeWidth(2);
        if (stack.length >= 2) {
          doMoveTo(stack[stack.length - 2], stack[stack.length - 1]);
        }
        stack.clear();
        si = 0;

      case 22: // hmoveto
        consumeWidth(1);
        if (stack.isNotEmpty) doMoveTo(stack.last, 0);
        stack.clear();
        si = 0;

      case 4: // vmoveto
        consumeWidth(1);
        if (stack.isNotEmpty) doMoveTo(0, stack.last);
        stack.clear();
        si = 0;

      // --- Line operators ---
      case 5: // rlineto — pairs of (dx, dy)
        while (stack.length - si >= 2) {
          state.x += stack[si++];
          state.y += stack[si++];
          addCmd(LineTo(offsetX + state.x * scale, state.y * scale));
        }
        stack.clear();
        si = 0;

      case 6: // hlineto — alternating h and v
        bool horizontal = true;
        while (si < stack.length) {
          if (horizontal) {
            state.x += stack[si++];
          } else {
            state.y += stack[si++];
          }
          addCmd(LineTo(offsetX + state.x * scale, state.y * scale));
          horizontal = !horizontal;
        }
        stack.clear();
        si = 0;

      case 7: // vlineto — alternating v and h
        bool vertical = true;
        while (si < stack.length) {
          if (vertical) {
            state.y += stack[si++];
          } else {
            state.x += stack[si++];
          }
          addCmd(LineTo(offsetX + state.x * scale, state.y * scale));
          vertical = !vertical;
        }
        stack.clear();
        si = 0;

      // --- Curve operators ---
      case 8: // rrcurveto — groups of 6
        while (stack.length - si >= 6) {
          final double dx1 = stack[si++];
          final double dy1 = stack[si++];
          final double dx2 = stack[si++];
          final double dy2 = stack[si++];
          final double dx3 = stack[si++];
          final double dy3 = stack[si++];
          final double c1x = state.x + dx1;
          final double c1y = state.y + dy1;
          final double c2x = c1x + dx2;
          final double c2y = c1y + dy2;
          state.x = c2x + dx3;
          state.y = c2y + dy3;
          addCmd(
            CubicTo(
              offsetX + c1x * scale,
              c1y * scale,
              offsetX + c2x * scale,
              c2y * scale,
              offsetX + state.x * scale,
              state.y * scale,
            ),
          );
        }
        stack.clear();
        si = 0;

      case 27: // hhcurveto
        // dy1? dx1 dx2 dy2 dx3  (repeating)
        // dy1 applies only to the first group; subsequent groups use dy1=0.
        final bool hasLeadingDy = (stack.length - si) % 4 != 0;
        final double dy1Leading = hasLeadingDy ? stack[si++] : 0.0;
        bool isFirstHh = true;
        while (stack.length - si >= 4) {
          final double dy1 = isFirstHh ? dy1Leading : 0.0;
          isFirstHh = false;
          final double dx1 = stack[si++];
          final double dx2 = stack[si++];
          final double dy2 = stack[si++];
          final double dx3 = stack[si++];
          final double c1x = state.x + dx1;
          final double c1y = state.y + dy1;
          final double c2x = c1x + dx2;
          final double c2y = c1y + dy2;
          state.x = c2x + dx3;
          state.y = c2y;
          addCmd(
            CubicTo(
              offsetX + c1x * scale,
              c1y * scale,
              offsetX + c2x * scale,
              c2y * scale,
              offsetX + state.x * scale,
              state.y * scale,
            ),
          );
        }
        stack.clear();
        si = 0;

      case 26: // vvcurveto
        // dx1? dy1 dx2 dy2 dy3  (repeating)
        // dx1 applies only to the first group; subsequent groups use dx1=0.
        final bool hasLeadingDx = (stack.length - si) % 4 != 0;
        final double dx1Leading = hasLeadingDx ? stack[si++] : 0.0;
        bool isFirstVv = true;
        while (stack.length - si >= 4) {
          final double dx1 = isFirstVv ? dx1Leading : 0.0;
          isFirstVv = false;
          final double dy1 = stack[si++];
          final double dx2 = stack[si++];
          final double dy2 = stack[si++];
          final double dy3 = stack[si++];
          final double c1x = state.x + dx1;
          final double c1y = state.y + dy1;
          final double c2x = c1x + dx2;
          final double c2y = c1y + dy2;
          state.x = c2x;
          state.y = c2y + dy3;
          addCmd(
            CubicTo(
              offsetX + c1x * scale,
              c1y * scale,
              offsetX + c2x * scale,
              c2y * scale,
              offsetX + state.x * scale,
              state.y * scale,
            ),
          );
        }
        stack.clear();
        si = 0;

      case 30: // vhcurveto
        bool vFirst = true;
        while (stack.length - si >= 4) {
          double dx1, dy1, dx2, dy2, dx3, dy3;
          if (vFirst) {
            dy1 = stack[si++];
            dx2 = stack[si++];
            dy2 = stack[si++];
            dx3 = stack[si++];
            dx1 = 0;
            dy3 = si >= stack.length ? 0 : stack[si++];
          } else {
            dx1 = stack[si++];
            dx2 = stack[si++];
            dy2 = stack[si++];
            dy3 = stack[si++];
            dy1 = 0;
            dx3 = si >= stack.length ? 0 : stack[si++];
          }
          final double c1x = state.x + dx1;
          final double c1y = state.y + dy1;
          final double c2x = c1x + dx2;
          final double c2y = c1y + dy2;
          state.x = c2x + dx3;
          state.y = c2y + dy3;
          addCmd(
            CubicTo(
              offsetX + c1x * scale,
              c1y * scale,
              offsetX + c2x * scale,
              c2y * scale,
              offsetX + state.x * scale,
              state.y * scale,
            ),
          );
          vFirst = !vFirst;
        }
        stack.clear();
        si = 0;

      case 31: // hvcurveto
        bool hFirst = true;
        while (stack.length - si >= 4) {
          double dx1, dy1, dx2, dy2, dx3, dy3;
          if (hFirst) {
            dx1 = stack[si++];
            dx2 = stack[si++];
            dy2 = stack[si++];
            dy3 = stack[si++];
            dy1 = 0;
            dx3 = si >= stack.length ? 0 : stack[si++];
          } else {
            dy1 = stack[si++];
            dx2 = stack[si++];
            dy2 = stack[si++];
            dx3 = stack[si++];
            dx1 = 0;
            dy3 = si >= stack.length ? 0 : stack[si++];
          }
          final double c1x = state.x + dx1;
          final double c1y = state.y + dy1;
          final double c2x = c1x + dx2;
          final double c2y = c1y + dy2;
          state.x = c2x + dx3;
          state.y = c2y + dy3;
          addCmd(
            CubicTo(
              offsetX + c1x * scale,
              c1y * scale,
              offsetX + c2x * scale,
              c2y * scale,
              offsetX + state.x * scale,
              state.y * scale,
            ),
          );
          hFirst = !hFirst;
        }
        stack.clear();
        si = 0;

      // --- Subroutine calls ---
      case 10: // callsubr
        if (stack.isNotEmpty && lSubrs.isNotEmpty) {
          state.subrCallCount++;
          if (state.subrCallCount > ResourceLimits.maxCffTotalSubrCalls) {
            throw FontParseException(
              'CFF subroutine call count limit '
              '(${ResourceLimits.maxCffTotalSubrCalls}) exceeded',
            );
          }
          if (depth >= ResourceLimits.maxCffSubrDepth) {
            throw FontParseException(
              'CFF subroutine call depth limit '
              '(${ResourceLimits.maxCffSubrDepth}) exceeded',
            );
          }
          final int bias = _subrBias(lSubrs.length);
          final int idx = stack.removeLast().toInt() + bias;
          if (idx >= 0 && idx < lSubrs.length) {
            _interpretCs(
              lSubrs[idx],
              out,
              scale,
              offsetX,
              gSubrs,
              lSubrs,
              state,
              defaultWidthX: defaultWidthX,
              nominalWidthX: nominalWidthX,
              depth: depth + 1,
            );
          }
        }

      case 29: // callgsubr
        if (stack.isNotEmpty && gSubrs.isNotEmpty) {
          state.subrCallCount++;
          if (state.subrCallCount > ResourceLimits.maxCffTotalSubrCalls) {
            throw FontParseException(
              'CFF subroutine call count limit '
              '(${ResourceLimits.maxCffTotalSubrCalls}) exceeded',
            );
          }
          if (depth >= ResourceLimits.maxCffSubrDepth) {
            throw FontParseException(
              'CFF global subroutine call depth limit '
              '(${ResourceLimits.maxCffSubrDepth}) exceeded',
            );
          }
          final int bias = _subrBias(gSubrs.length);
          final int idx = stack.removeLast().toInt() + bias;
          if (idx >= 0 && idx < gSubrs.length) {
            _interpretCs(
              gSubrs[idx],
              out,
              scale,
              offsetX,
              gSubrs,
              lSubrs,
              state,
              defaultWidthX: defaultWidthX,
              nominalWidthX: nominalWidthX,
              depth: depth + 1,
            );
          }
        }

      case 11: // return (from subroutine)
        return;

      // --- End ---
      case 14: // endchar
        consumeWidth(0);
        if (state.inContour) {
          addCmd(ClosePath());
          state.inContour = false;
        }
        return;

      // --- Escape prefix (flex drawing operators and others) ---
      case 12:
        if (i >= cs.length) break;
        final int op2 = cs[i++];
        switch (op2) {
          case 34:
            _doHflex(stack, si, state, addCmd, scale, offsetX);
          case 35:
            _doFlex(stack, si, state, addCmd, scale, offsetX);
          case 36:
            _doHflex1(stack, si, state, addCmd, scale, offsetX);
          case 37:
            _doFlex1(stack, si, state, addCmd, scale, offsetX);
          default:
            break; // arithmetic and other escape opcodes: ignore
        }
        stack.clear();
        si = 0;

      default:
        // Unknown opcode — clear stack and continue
        stack.clear();
        si = 0;
    }
    // Invariant: i has already been incremented unconditionally before the switch
    // (the `i++` immediately before the switch statement), so i is always > prevI
    // when the switch returns.  The `continue` paths for numeric literals (bytes
    // 28, 255, 32–246, 247–254) also advance i by 1–5 bytes before jumping back
    // to the loop header, bypassing this check entirely.  Therefore this guard
    // can only fire if a switch case somehow decremented or reassigned i, which
    // would be an interpreter bug, not malformed input.
    if (i <= prevI) {
      throw FontParseException(
        'CFF charstring interpreter stalled at byte $prevI (opcode 0x${b.toRadixString(16)})',
      );
    }
  }
}

// ---------------------------------------------------------------------------
// Flex drawing operator helpers
// ---------------------------------------------------------------------------

/// `hflex` (12 34) — 7-argument horizontal flex.
/// args: dx1 dx2 dy2 dx3 dx4 dx5 dx6
void _doHflex(
  List<double> stack,
  int si,
  _State state,
  void Function(PathCommand) addCmd,
  double scale,
  double offsetX,
) {
  if (stack.length - si < 7) return;
  final double dx1 = stack[si];
  final double dx2 = stack[si + 1];
  final double dy2 = stack[si + 2];
  final double dx3 = stack[si + 3];
  final double dx4 = stack[si + 4];
  final double dx5 = stack[si + 5];
  final double dx6 = stack[si + 6];

  final double entryY = state.y;
  // curve 1
  final double c1x = state.x + dx1;
  final double c1y = entryY; // dy1 = 0
  final double c2x = c1x + dx2;
  final double c2y = entryY + dy2;
  final double p1x = c2x + dx3;
  final double p1y = entryY + dy2; // flex point stays at y+dy2
  addCmd(
    CubicTo(
      offsetX + c1x * scale,
      c1y * scale,
      offsetX + c2x * scale,
      c2y * scale,
      offsetX + p1x * scale,
      p1y * scale,
    ),
  );
  // curve 2
  final double c3x = p1x + dx4;
  final double c3y = p1y; // horizontal departure from flex point
  final double c4x = c3x + dx5;
  final double c4y = entryY; // −dy2 returns to entry y
  final double p2x = c4x + dx6;
  final double p2y = entryY;
  addCmd(
    CubicTo(
      offsetX + c3x * scale,
      c3y * scale,
      offsetX + c4x * scale,
      c4y * scale,
      offsetX + p2x * scale,
      p2y * scale,
    ),
  );
  state.x = p2x;
  state.y = p2y;
}

/// `flex` (12 35) — 13-argument general flex.
/// args: dx1 dy1 dx2 dy2 dx3 dy3 dx4 dy4 dx5 dy5 dx6 dy6 fd
void _doFlex(
  List<double> stack,
  int si,
  _State state,
  void Function(PathCommand) addCmd,
  double scale,
  double offsetX,
) {
  if (stack.length - si < 13) return;
  final double dx1 = stack[si];
  final double dy1 = stack[si + 1];
  final double dx2 = stack[si + 2];
  final double dy2 = stack[si + 3];
  final double dx3 = stack[si + 4];
  final double dy3 = stack[si + 5];
  final double dx4 = stack[si + 6];
  final double dy4 = stack[si + 7];
  final double dx5 = stack[si + 8];
  final double dy5 = stack[si + 9];
  final double dx6 = stack[si + 10];
  final double dy6 = stack[si + 11];
  // stack[si + 12] = fd — consumed and ignored
  // curve 1
  final double c1x = state.x + dx1;
  final double c1y = state.y + dy1;
  final double c2x = c1x + dx2;
  final double c2y = c1y + dy2;
  final double p1x = c2x + dx3;
  final double p1y = c2y + dy3;
  addCmd(
    CubicTo(
      offsetX + c1x * scale,
      c1y * scale,
      offsetX + c2x * scale,
      c2y * scale,
      offsetX + p1x * scale,
      p1y * scale,
    ),
  );
  // curve 2
  final double c3x = p1x + dx4;
  final double c3y = p1y + dy4;
  final double c4x = c3x + dx5;
  final double c4y = c3y + dy5;
  final double p2x = c4x + dx6;
  final double p2y = c4y + dy6;
  addCmd(
    CubicTo(
      offsetX + c3x * scale,
      c3y * scale,
      offsetX + c4x * scale,
      c4y * scale,
      offsetX + p2x * scale,
      p2y * scale,
    ),
  );
  state.x = p2x;
  state.y = p2y;
}

/// `hflex1` (12 36) — 9-argument modified horizontal flex.
/// args: dx1 dy1 dx2 dy2 dx3 dx4 dx5 dy5 dx6
void _doHflex1(
  List<double> stack,
  int si,
  _State state,
  void Function(PathCommand) addCmd,
  double scale,
  double offsetX,
) {
  if (stack.length - si < 9) return;
  final double dx1 = stack[si];
  final double dy1 = stack[si + 1];
  final double dx2 = stack[si + 2];
  final double dy2 = stack[si + 3];
  final double dx3 = stack[si + 4];
  // dy3 = 0: horizontal arrival at flex point
  final double dx4 = stack[si + 5];
  // dy4 = 0: horizontal departure from flex point
  final double dx5 = stack[si + 6];
  final double dy5 = stack[si + 7];
  final double dx6 = stack[si + 8];

  final double entryY = state.y;
  // curve 1
  final double c1x = state.x + dx1;
  final double c1y = state.y + dy1;
  final double c2x = c1x + dx2;
  final double c2y = c1y + dy2;
  final double p1x = c2x + dx3;
  final double p1y = c2y; // dy3 = 0
  addCmd(
    CubicTo(
      offsetX + c1x * scale,
      c1y * scale,
      offsetX + c2x * scale,
      c2y * scale,
      offsetX + p1x * scale,
      p1y * scale,
    ),
  );
  // curve 2
  final double c3x = p1x + dx4;
  final double c3y = p1y; // dy4 = 0
  final double c4x = c3x + dx5;
  final double c4y = c3y + dy5;
  final double p2x = c4x + dx6;
  final double p2y = entryY; // endpoint returns to entry y
  addCmd(
    CubicTo(
      offsetX + c3x * scale,
      c3y * scale,
      offsetX + c4x * scale,
      c4y * scale,
      offsetX + p2x * scale,
      p2y * scale,
    ),
  );
  state.x = p2x;
  state.y = p2y;
}

/// `flex1` (12 37) — 11-argument modified flex with axis-detection.
/// args: dx1 dy1 dx2 dy2 dx3 dy3 dx4 dy4 dx5 dy5 d6
void _doFlex1(
  List<double> stack,
  int si,
  _State state,
  void Function(PathCommand) addCmd,
  double scale,
  double offsetX,
) {
  if (stack.length - si < 11) return;
  final double dx1 = stack[si];
  final double dy1 = stack[si + 1];
  final double dx2 = stack[si + 2];
  final double dy2 = stack[si + 3];
  final double dx3 = stack[si + 4];
  final double dy3 = stack[si + 5];
  final double dx4 = stack[si + 6];
  final double dy4 = stack[si + 7];
  final double dx5 = stack[si + 8];
  final double dy5 = stack[si + 9];
  final double d6 = stack[si + 10];

  final double entryX = state.x;
  final double entryY = state.y;

  // Five intermediate points (relative to entry)
  final double p1x = entryX + dx1, p1y = entryY + dy1;
  final double p2x = p1x + dx2, p2y = p1y + dy2;
  final double p3x = p2x + dx3, p3y = p2y + dy3; // flex point / end of curve 1
  final double p4x = p3x + dx4, p4y = p3y + dy4;
  final double p5x = p4x + dx5, p5y = p4y + dy5;

  // d6 axis selection
  final double sumDx = dx1 + dx2 + dx3 + dx4 + dx5;
  final double sumDy = dy1 + dy2 + dy3 + dy4 + dy5;
  final double p6x, p6y;
  if (sumDx.abs() > sumDy.abs()) {
    p6x = p5x + d6; // horizontal: return to entry y
    p6y = entryY;
  } else {
    p6x = entryX; // vertical: return to entry x
    p6y = p5y + d6;
  }

  // curve 1: cp1=p1, cp2=p2, end=p3
  addCmd(
    CubicTo(
      offsetX + p1x * scale,
      p1y * scale,
      offsetX + p2x * scale,
      p2y * scale,
      offsetX + p3x * scale,
      p3y * scale,
    ),
  );
  // curve 2: cp1=p4, cp2=p5, end=p6
  addCmd(
    CubicTo(
      offsetX + p4x * scale,
      p4y * scale,
      offsetX + p5x * scale,
      p5y * scale,
      offsetX + p6x * scale,
      p6y * scale,
    ),
  );
  state.x = p6x;
  state.y = p6y;
}
