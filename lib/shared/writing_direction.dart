import 'dart:ui' show TextDirection;

final _letter = RegExp(r'\p{L}', unicode: true);
final _arabicScript = RegExp(r'[\u0600-\u08ff]');

/// Ignore leading punctuation and digits when choosing the direction of Urdu.
TextDirection writingDirection(String text) {
  final first = _letter.firstMatch(text)?.group(0);
  return first != null && _arabicScript.hasMatch(first)
      ? TextDirection.rtl
      : TextDirection.ltr;
}
