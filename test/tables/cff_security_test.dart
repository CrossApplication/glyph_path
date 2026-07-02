/// Security tests for CFF charstring interpreter DoS guards.
///
/// Covers: cumulative subroutine call count limit (fanout attack) and
/// output PathCommand count limit (memory exhaustion via wide call trees).
import 'package:test/test.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/tables/cff.dart';

// Encodes a small CFF integer n ∈ [-107, 107] as a single byte.
int _enc(int n) => n + 139;

// ---------------------------------------------------------------------------
// Subroutine fanout guard
// ---------------------------------------------------------------------------

/// Builds 7 local subroutines forming a B=5 call tree.
///
/// lSubrs[0] = leaf (return).
/// lSubrs[k] calls lSubrs[k-1] exactly 5 times then returns (k = 1..6).
///
/// Calling lSubrs[6] from the main charstring triggers ~19 531 total
/// callsubr invocations — well above maxCffTotalSubrCalls = 10 000.
/// Depth never exceeds 7, so the existing depth guard (maxCffSubrDepth=10)
/// does not fire first.
List<List<int>> _buildFanoutSubrs() {
  const int branches = 5;
  // bias = 107 for count=7 (< 1240). To call lSubrs[k]: push(k-107) → enc.
  final List<List<int>> subrs = <List<int>>[
    <int>[11], // lSubrs[0]: return (leaf)
  ];
  for (int k = 1; k <= 6; k++) {
    final int callByte = _enc(k - 1 - 107); // push index (k-1) relative to bias
    final List<int> body = <int>[];
    for (int i = 0; i < branches; i++) {
      body.add(callByte);
      body.add(10); // callsubr
    }
    body.add(11); // return
    subrs.add(body);
  }
  return subrs;
}

// ---------------------------------------------------------------------------
// Output command limit guard
// ---------------------------------------------------------------------------

/// Builds a subroutine that emits 256 LineTo commands via a single rlineto.
///
/// Pushes 256 (dx=1, dy=0) pairs then opcode 5 (rlineto) + opcode 11 (return).
/// 512 stack entries < maxCffStackDepth (513).
List<int> _buildHighOutputSubr() {
  final List<int> body = <int>[];
  for (int i = 0; i < 256; i++) {
    body.add(_enc(1)); // dx = 1
    body.add(_enc(0)); // dy = 0
  }
  body.add(5); // rlineto → 256 LineTo commands
  body.add(11); // return
  return body;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('CFF subroutine fanout DoS guard', () {
    test('wide branching call tree exceeds maxCffTotalSubrCalls and throws', () {
      final List<List<int>> lSubrs = _buildFanoutSubrs();
      // main: push index for lSubrs[6] (enc(6-107)=enc(-101)=38), callsubr, endchar
      final List<int> cs = <int>[_enc(6 - 107), 10, 14];
      expect(
        () => interpretCharstring(cs, 1.0, 0.0, localSubrs: lSubrs),
        throwsA(
          isA<FontParseException>().having(
            (FontParseException e) => e.message,
            'message',
            contains('subroutine call count limit'),
          ),
        ),
      );
    });

    test('normal glyph with few subroutine calls succeeds', () {
      // lSubrs[0]: return
      // lSubrs[1]: calls lSubrs[0] three times → total 4 calls, far under 10 000
      // bias=107 (count=2), lSubrs[0]: push(0-107)=push(-107)→enc=32
      final List<List<int>> lSubrs = <List<int>>[
        <int>[11], // lSubrs[0]
        <int>[_enc(-107), 10, _enc(-107), 10, _enc(-107), 10, 11], // lSubrs[1]
      ];
      // main: push index for lSubrs[1] (enc(1-107)=enc(-106)=33), callsubr, endchar
      final List<int> cs = <int>[_enc(-106), 10, 14];
      expect(
        () => interpretCharstring(cs, 1.0, 0.0, localSubrs: lSubrs),
        returnsNormally,
      );
    });
  });

  group('CFF output command limit guard', () {
    test('charstring generating too many output commands throws', () {
      // lSubrs[0]: 256 LineTo commands per call.
      // bias=107 (count=1); call: push(0-107=−107)→enc=32, callsubr(10).
      // main calls lSubrs[0] 150 times → 150×256=38 400 commands > 32 768.
      final List<List<int>> lSubrs = <List<int>>[_buildHighOutputSubr()];
      final List<int> cs = <int>[
        for (int i = 0; i < 150; i++) ...<int>[_enc(-107), 10],
        14, // endchar
      ];
      expect(
        () => interpretCharstring(cs, 1.0, 0.0, localSubrs: lSubrs),
        throwsA(
          isA<FontParseException>().having(
            (FontParseException e) => e.message,
            'message',
            contains('output command limit'),
          ),
        ),
      );
    });

    test('normal glyph with modest output succeeds', () {
      // 10 rlineto pairs → 10 LineTo commands, well under maxCffOutputCommands.
      final List<int> cs = <int>[
        for (int i = 0; i < 10; i++) ...<int>[_enc(1), _enc(0)],
        5, // rlineto
        14, // endchar
      ];
      expect(() => interpretCharstring(cs, 1.0, 0.0), returnsNormally);
    });
  });

  group('CFF stemCount limit guard (M1)', () {
    test('hstem with more than 96 stem pairs throws FontParseException', () {
      // 200 operands (all valid small ints) followed by hstem (opcode 1):
      // stemCount = 200 ~/ 2 = 100, which exceeds the 96-pair implementation
      // limit. Without a cap, hintmask/cntrmask later in a crafted charstring
      // could skip `(stemCount + 7) ~/ 8` bytes — an unbounded value derived
      // directly from attacker-controlled stack contents.
      final List<int> cs = <int>[
        for (int i = 0; i < 200; i++) _enc(1),
        1, // hstem
        14, // endchar
      ];
      expect(
        () => interpretCharstring(cs, 1.0, 0.0),
        throwsA(isA<FontParseException>()),
      );
    });

    test('hstem with 96 stem pairs or fewer succeeds', () {
      // 192 operands → stemCount = 96, exactly at the limit.
      final List<int> cs = <int>[
        for (int i = 0; i < 192; i++) _enc(1),
        1, // hstem
        14, // endchar
      ];
      expect(() => interpretCharstring(cs, 1.0, 0.0), returnsNormally);
    });
  });
}
