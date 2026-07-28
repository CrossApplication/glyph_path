/// Parser for the OpenType `cmap` format 4 and format 12 character-to-glyph mapping subtables.
library;

import 'dart:math' show min;

import 'package:meta/meta.dart';

import '../binary_reader.dart';
import '../font_header.dart';
import '../resource_limits.dart';

void _addCmapEntry(Map<int, int> map, int codePoint, int glyphId, int base) {
  if (map.length >= ResourceLimits.maxGlyphs) {
    throw FontParseException(
      'cmap charToGlyph entry count exceeded '
      'ResourceLimits.maxGlyphs (${ResourceLimits.maxGlyphs})',
      offset: base,
    );
  }
  map[codePoint] = glyphId;
}

/// Parses a cmap format 4 subtable from [reader] at its current position.
///
/// Returns a map from Unicode code point to glyph ID. Unmapped code points
/// should fall back to glyph 0 (.notdef) via `map[codePoint] ?? 0`.
Map<int, int> parseCmapFormat4(BinaryReader reader) {
  final int base = reader.position;
  if (reader.length - base < 14) {
    throw FontParseException(
      'cmap format 4 subtable too short: need 14 bytes for fixed header',
      offset: base,
    );
  }
  final int format = reader.readUint16();
  if (format != 4) {
    throw FontParseException(
      'Expected cmap format 4, got $format',
      offset: base,
    );
  }
  final int length = reader.readUint16();
  if (length & 1 != 0) {
    throw FontParseException(
      'cmap format 4 length must be even, got $length',
      offset: base,
    );
  }
  if (base + length > reader.length) {
    throw FontParseException(
      'cmap format 4 length exceeds buffer',
      offset: base,
    );
  }
  reader.readUint16(); // language
  final int segCountX2 = reader.readUint16();
  if (segCountX2 & 1 != 0) {
    throw FontParseException(
      'cmap format 4 segCountX2 must be even, got $segCountX2',
      offset: base,
    );
  }
  final int segCount = segCountX2 >> 1;
  final int minLength = 16 + 8 * segCount;
  if (length < minLength) {
    throw FontParseException(
      'cmap format 4 length $length is too small for segCount $segCount (need $minLength)',
      offset: base,
    );
  }
  reader.readUint16(); // searchRange
  reader.readUint16(); // entrySelector
  reader.readUint16(); // rangeShift

  // endCode[segCount]
  final List<int> endCodes = List<int>.generate(
    segCount,
    (_) => reader.readUint16(),
  );
  reader.readUint16(); // reservedPad

  // startCode[segCount]
  final List<int> startCodes = List<int>.generate(
    segCount,
    (_) => reader.readUint16(),
  );

  // idDelta[segCount]
  final List<int> idDeltas = List<int>.generate(
    segCount,
    (_) => reader.readInt16(),
  );

  // idRangeOffset[segCount] — record position of each entry for indirect lookup
  final int idRangeOffsetPos = reader.position;
  final List<int> idRangeOffsets = List<int>.generate(
    segCount,
    (_) => reader.readUint16(),
  );

  // glyphIdArray starts here
  final int glyphIdArrayBase = reader.position;
  final int glyphIdArrayByteLen = (base + length) - glyphIdArrayBase;
  if (glyphIdArrayByteLen & 1 != 0) {
    throw FontParseException(
      'cmap format 4 glyphIdArray byte length must be even, got $glyphIdArrayByteLen',
      offset: base,
    );
  }
  final int glyphIdArrayLen = glyphIdArrayByteLen ~/ 2;
  final List<int> glyphIdArray = List<int>.generate(
    glyphIdArrayLen,
    (int i) => reader.readUint16At(glyphIdArrayBase + i * 2),
  );

  int totalIterations = 0;
  for (int i = 0; i < segCount; i++) {
    if (startCodes[i] == 0xFFFF) break;
    if (startCodes[i] > endCodes[i]) {
      throw FontParseException(
        'cmap format 4 segment $i has startCode '
        '(0x${startCodes[i].toRadixString(16).toUpperCase()}) > endCode '
        '(0x${endCodes[i].toRadixString(16).toUpperCase()}): inverted range',
        offset: base,
      );
    }
    totalIterations += endCodes[i] - startCodes[i] + 1;
    if (totalIterations > ResourceLimits.maxCmapIterations) {
      throw FontParseException(
        'cmap format 4 cumulative segment iteration count ($totalIterations) '
        'exceeds ResourceLimits.maxCmapIterations '
        '(${ResourceLimits.maxCmapIterations})',
        offset: base,
      );
    }
  }

  final Map<int, int> result = <int, int>{};

  for (int i = 0; i < segCount; i++) {
    final int start = startCodes[i];
    final int end = endCodes[i];
    if (start == 0xFFFF) break;

    for (int c = start; c <= end; c++) {
      int glyphId;
      if (idRangeOffsets[i] == 0) {
        glyphId = (c + idDeltas[i]) & 0xFFFF;
      } else {
        // The offset stored is in bytes, relative to the position of idRangeOffset[i] entry.
        // Position of idRangeOffset[i] = idRangeOffsetPos + i * 2
        // glyphIdArray entry address = idRangeOffset[i] + pos(idRangeOffset[i]) + (c - start) * 2
        final int entryPos =
            (idRangeOffsetPos + i * 2) + idRangeOffsets[i] + (c - start) * 2;
        final int arrayIndex = (entryPos - glyphIdArrayBase) ~/ 2;
        if (arrayIndex < 0 || arrayIndex >= glyphIdArray.length) {
          glyphId = 0;
        } else {
          final int rawId = glyphIdArray[arrayIndex];
          glyphId = rawId == 0 ? 0 : (rawId + idDeltas[i]) & 0xFFFF;
        }
      }
      if (glyphId != 0) {
        _addCmapEntry(result, c, glyphId, base);
      }
    }
  }

  return result;
}

/// Parses a cmap format 12 subtable from [reader] at its current position.
///
/// Returns a map from Unicode code point to glyph ID. Unmapped code points
/// should fall back to glyph 0 (.notdef) via `map[codePoint] ?? 0`.
Map<int, int> parseCmapFormat12(BinaryReader reader) {
  final int base = reader.position;
  if (reader.length - base < 16) {
    throw FontParseException(
      'cmap format 12 subtable too short: need 16 bytes for fixed header',
      offset: base,
    );
  }
  final int format = reader.readUint16();
  if (format != 12) {
    throw FontParseException(
      'Expected cmap format 12, got $format',
      offset: base,
    );
  }
  reader.readUint16(); // reserved
  final int length = reader.readUint32();
  reader.readUint32(); // language
  final int numGroups = reader.readUint32();

  if (numGroups > ResourceLimits.maxCmapGroups) {
    throw FontParseException(
      'cmap format 12 numGroups ($numGroups) exceeds '
      'ResourceLimits.maxCmapGroups (${ResourceLimits.maxCmapGroups})',
      offset: base,
    );
  }

  if (base + length > reader.length) {
    throw FontParseException(
      'cmap format 12 length exceeds buffer',
      offset: base,
    );
  }

  final int minLength = 16 + 12 * numGroups;
  if (length < minLength) {
    throw FontParseException(
      'cmap format 12 length $length is too small for numGroups $numGroups '
      '(need $minLength)',
      offset: base,
    );
  }

  // Pre-read all group headers so the cumulative span can be validated before
  // any inner-loop iteration begins (mirrors the format 4 pre-check pattern).
  final List<(int, int, int)> groups = <(int, int, int)>[];
  for (int i = 0; i < numGroups; i++) {
    groups.add((reader.readUint32(), reader.readUint32(), reader.readUint32()));
  }

  int totalSpan = 0;
  for (int i = 0; i < numGroups; i++) {
    final (int startCharCode, int endCharCode, _) = groups[i];
    if (startCharCode > ResourceLimits.maxUnicodeCodePoint) continue;
    if (startCharCode > endCharCode) {
      throw FontParseException(
        'cmap format 12 group $i has inverted range: '
        'startCharCode 0x${startCharCode.toRadixString(16)} > '
        'endCharCode 0x${endCharCode.toRadixString(16)}',
        offset: base,
      );
    }
    final int effectiveEnd = min(
      endCharCode,
      ResourceLimits.maxUnicodeCodePoint,
    );
    totalSpan += effectiveEnd - startCharCode + 1;
    if (totalSpan > ResourceLimits.maxCmapFormat12Span) {
      throw FontParseException(
        'cmap format 12 cumulative code point span ($totalSpan) exceeds '
        'ResourceLimits.maxCmapFormat12Span '
        '(${ResourceLimits.maxCmapFormat12Span})',
        offset: base,
      );
    }
  }

  final Map<int, int> result = <int, int>{};
  for (final (int startCharCode, int endCharCode, int startGlyphId) in groups) {
    if (startCharCode > ResourceLimits.maxUnicodeCodePoint) continue;
    final int effectiveEnd = min(
      endCharCode,
      ResourceLimits.maxUnicodeCodePoint,
    );
    for (int c = startCharCode; c <= effectiveEnd; c++) {
      final int glyphId = startGlyphId + (c - startCharCode);
      if (glyphId != 0) {
        _addCmapEntry(result, c, glyphId, base);
      }
    }
  }

  return result;
}

// Selects and parses the best available cmap subtable.
//
// Priority: platform 3/enc 10/fmt 12 > platform 0/fmt 12
//         > platform 3/enc 1/fmt 4  > platform 0/fmt 4
@internal
Map<int, int> parseCmapTable(BinaryReader reader) {
  if (reader.length < 4) {
    throw FontParseException(
      'cmap table too short: need 4 bytes for version and numSubtables, '
      'got ${reader.length}.',
    );
  }
  reader.readUint16(); // version
  final int numSubtables = reader.readUint16();

  if (reader.length < 4 + numSubtables * 8) {
    throw FontParseException(
      'cmap table too short for $numSubtables encoding records: '
      'need ${4 + numSubtables * 8} bytes, have ${reader.length}.',
    );
  }

  // Priority slots: index 0 = highest priority, 3 = lowest.
  final List<int?> best = <int?>[null, null, null, null];

  for (int i = 0; i < numSubtables; i++) {
    final int platformId = reader.readUint16();
    final int encodingId = reader.readUint16();
    final int subtableOffset = reader.readUint32();

    if (subtableOffset + 2 > reader.length) continue;

    final int format = reader.readUint16At(subtableOffset);
    if (format != 4 && format != 12) continue;

    if (platformId == 3 && encodingId == 10 && format == 12) {
      best[0] ??= subtableOffset;
    } else if (platformId == 0 && format == 12) {
      best[1] ??= subtableOffset;
    } else if (platformId == 3 && encodingId == 1 && format == 4) {
      best[2] ??= subtableOffset;
    } else if (platformId == 0 && format == 4) {
      best[3] ??= subtableOffset;
    }
  }

  int? selectedOffset;
  int? selectedFormat;
  for (int slot = 0; slot < best.length; slot++) {
    if (best[slot] != null) {
      selectedOffset = best[slot];
      selectedFormat = slot < 2 ? 12 : 4;
      break;
    }
  }

  if (selectedOffset == null) {
    if (numSubtables == 0) return <int, int>{};
    throw FontParseException(
      'No supported cmap subtable found '
      '(need format 4 or 12 on platform 0 or 3).',
    );
  }

  reader.seek(selectedOffset);
  if (selectedFormat == 4) {
    return parseCmapFormat4(reader);
  } else {
    return parseCmapFormat12(reader);
  }
}
