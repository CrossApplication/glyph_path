/// OpenType/TrueType font offset table and table directory parsing.
library;

import 'binary_reader.dart';

/// Thrown when font binary data is malformed or an unsupported format is encountered.
class FontParseException implements Exception {
  /// Creates a [FontParseException] with the given [message] and optional byte [offset].
  FontParseException(this.message, {this.offset});

  /// Human-readable description of the parse failure.
  final String message;

  /// Byte offset within the font data where the problem was detected, or null if unknown.
  final int? offset;

  @override
  String toString() => offset != null
      ? 'FontParseException: $message (at byte $offset)'
      : 'FontParseException: $message';
}

/// The offset table at the start of an OpenType/TrueType font file.
class OffsetTable {
  /// Creates an [OffsetTable] with the given header values.
  OffsetTable({
    required this.sfVersion,
    required this.numTables,
    required this.searchRange,
    required this.entrySelector,
    required this.rangeShift,
  });

  /// Sfnt version tag identifying the font flavor (TrueType, CFF, or Apple TrueType).
  final int sfVersion;

  /// Number of tables in the table directory.
  final int numTables;

  /// Binary search optimization value derived from [numTables].
  final int searchRange;

  /// Binary search optimization value derived from [numTables].
  final int entrySelector;

  /// Binary search optimization value derived from [numTables].
  final int rangeShift;
}

/// A single entry in the OpenType table directory.
class TableEntry {
  /// Creates a [TableEntry] with the given tag, checksum, offset, and length.
  TableEntry({
    required this.tag,
    required this.checksum,
    required this.offset,
    required this.length,
  });

  /// Four-character tag identifying the table (e.g. `"head"`, `"cmap"`).
  final String tag;

  /// Checksum of the table data.
  final int checksum;

  /// Byte offset of the table from the start of the font file.
  final int offset;

  /// Byte length of the table.
  final int length;
}

const Set<int> _validSfVersions = <int>{
  0x00010000,
  0x74727565, // 'true'
  0x4F54544F, // 'OTTO'
  0x74797031, // 'typ1'
};

/// Reads and validates the sfnt offset table from [reader].
///
/// Throws [FontParseException] if the sfVersion tag is not a recognized font flavor.
OffsetTable parseOffsetTable(BinaryReader reader) {
  final int sfVersion = reader.readUint32();
  if (!_validSfVersions.contains(sfVersion)) {
    throw FontParseException(
      'Unsupported sfVersion: 0x${sfVersion.toRadixString(16).padLeft(8, '0')}. '
      'Expected 0x00010000 (TrueType), 0x74727565 ("true"), 0x4F54544F ("OTTO"), or 0x74797031 ("typ1").',
    );
  }
  final int numTables = reader.readUint16();
  final int searchRange = reader.readUint16();
  final int entrySelector = reader.readUint16();
  final int rangeShift = reader.readUint16();
  return OffsetTable(
    sfVersion: sfVersion,
    numTables: numTables,
    searchRange: searchRange,
    entrySelector: entrySelector,
    rangeShift: rangeShift,
  );
}

/// Reads [numTables] table directory entries from [reader] and returns them keyed by tag.
Map<String, TableEntry> parseTableDirectory(
  BinaryReader reader,
  int numTables,
) {
  final Map<String, TableEntry> result = <String, TableEntry>{};
  for (int i = 0; i < numTables; i++) {
    final List<int> tagBytes = <int>[
      reader.readUint8(),
      reader.readUint8(),
      reader.readUint8(),
      reader.readUint8(),
    ];
    final String tag = String.fromCharCodes(tagBytes);
    final int checksum = reader.readUint32();
    final int offset = reader.readUint32();
    final int length = reader.readUint32();
    result[tag] = TableEntry(
      tag: tag,
      checksum: checksum,
      offset: offset,
      length: length,
    );
  }
  return result;
}
