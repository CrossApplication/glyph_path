final RegExp _trailingZeros = RegExp(r'0+$');
final RegExp _trailingDot = RegExp(r'\.$');

/// Formats [v] as a compact decimal string rounded to at most 4 decimal places,
/// stripping trailing zeros and a trailing decimal point.
String fmtCoord(double v) {
  String s = v.toStringAsFixed(4);
  if (s.contains('.')) {
    s = s.replaceAll(_trailingZeros, '');
    s = s.replaceAll(_trailingDot, '');
  }
  return s;
}
