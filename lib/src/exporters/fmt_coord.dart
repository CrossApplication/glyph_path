/// Formats [v] as a compact decimal string rounded to at most 4 decimal places,
/// stripping trailing zeros and a trailing decimal point.
String fmtCoord(double v) {
  String s = v.toStringAsFixed(4);
  if (s.contains('.')) {
    s = s.replaceAll(RegExp(r'0+$'), '');
    s = s.replaceAll(RegExp(r'\.$'), '');
  }
  return s;
}
