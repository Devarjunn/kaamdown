// Pure-Dart Unicode normalization helpers, digit folding, tokenizer, and bounded Levenshtein.
// Preserves Indic combining marks and logical RTL Urdu ordering.

class RouterToken {
  const RouterToken({
    required this.raw,
    required this.norm,
    required this.start,
    required this.end,
  });

  final String raw;
  final String norm;
  final int start;
  final int end;
}

/// Converts Indic, Bengali, Gurmukhi, Gujarati, Tamil, Telugu, Kannada, Malayalam,
/// and Arabic/Urdu decimal digits into ASCII '0'..'9'.
String foldDigits(String input) {
  final out = StringBuffer();
  for (final rune in input.runes) {
    int? digit;
    if (rune >= 0x0660 && rune <= 0x0669) {
      digit = rune - 0x0660; // Arabic-Indic
    } else if (rune >= 0x06F0 && rune <= 0x06F9) {
      digit = rune - 0x06F0; // Extended Arabic-Indic / Urdu
    } else if (rune >= 0x0966 && rune <= 0x096F) {
      digit = rune - 0x0966; // Devanagari
    } else if (rune >= 0x09E6 && rune <= 0x09EF) {
      digit = rune - 0x09E6; // Bengali
    } else if (rune >= 0x0A66 && rune <= 0x0A6F) {
      digit = rune - 0x0A66; // Gurmukhi
    } else if (rune >= 0x0AE6 && rune <= 0x0AEF) {
      digit = rune - 0x0AE6; // Gujarati
    } else if (rune >= 0x0BE6 && rune <= 0x0BEF) {
      digit = rune - 0x0BE6; // Tamil
    } else if (rune >= 0x0C66 && rune <= 0x0C6F) {
      digit = rune - 0x0C66; // Telugu
    } else if (rune >= 0x0CE6 && rune <= 0x0CEF) {
      digit = rune - 0x0CE6; // Kannada
    } else if (rune >= 0x0D66 && rune <= 0x0D6F) {
      digit = rune - 0x0D66; // Malayalam
    }
    if (digit != null) {
      out.writeCharCode(0x30 + digit);
    } else {
      out.writeCharCode(rune);
    }
  }
  return out.toString();
}

/// Folds apostrophes, quotes, dashes, and NBSP/ZWSP variants without dropping newlines.
String normalizeShadow(String raw) {
  final folded = foldDigits(raw)
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\u2018', "'")
      .replaceAll('\u2019', "'")
      .replaceAll('\u02BC', "'")
      .replaceAll('\u201C', '"')
      .replaceAll('\u201D', '"')
      .replaceAll('\u00A0', ' ')
      .replaceAll('\u200B', '');
  return folded;
}

String normalizeMatchText(String text) =>
    normalizeShadow(text)
        .toLowerCase()
        .replaceAll(RegExp(r'[.,!?;:()\[\]{}]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

/// Tokenizes preserving UTF-16 spans and Unicode letter/mark/digit clusters.
/// Keeps `:` inside times (`18:30`) and `'` inside contractions (`don't`, `what's`).
List<RouterToken> tokenize(String shadow, {int maxTokens = 128}) {
  final tokens = <RouterToken>[];
  final pattern = RegExp(
    r"""[\p{L}\p{M}\p{N}]+(?:[':/.-][\p{L}\p{M}\p{N}]+)*|[?,!&]|\n""",
    unicode: true,
  );
  for (final m in pattern.allMatches(shadow)) {
    if (tokens.length >= maxTokens + 1) break;
    final raw = m.group(0)!;
    tokens.add(
      RouterToken(
        raw: raw,
        norm: raw.toLowerCase(),
        start: m.start,
        end: m.end,
      ),
    );
  }
  return tokens;
}

/// Splits non-empty Unicode code points (keeps Indic combining marks attached to base letter).
List<String> graphemeUnits(String s) {
  final out = <String>[];
  for (final rune in s.runes) {
    final isMark =
        (rune >= 0x0300 && rune <= 0x036F) ||
        (rune >= 0x0900 && rune <= 0x0903) ||
        (rune >= 0x093A && rune <= 0x094F) ||
        (rune >= 0x0951 && rune <= 0x0957) ||
        (rune >= 0x0962 && rune <= 0x0963) ||
        (rune >= 0x0981 && rune <= 0x0983) ||
        (rune >= 0x09BC && rune <= 0x09CD) ||
        (rune >= 0x09D7 && rune <= 0x09D7) ||
        (rune >= 0x09E2 && rune <= 0x09E3) ||
        (rune >= 0x0B82 && rune <= 0x0B83) ||
        (rune >= 0x0BBE && rune <= 0x0BCD) ||
        (rune >= 0x064B && rune <= 0x065F);
    final ch = String.fromCharCode(rune);
    if (isMark && out.isNotEmpty) {
      out[out.length - 1] = '${out.last}$ch';
    } else {
      out.add(ch);
    }
  }
  return out;
}

String scriptFamily(String s) {
  for (final r in s.runes) {
    if (r >= 0x0041 && r <= 0x024F) return 'latin';
    if (r >= 0x0900 && r <= 0x097F) return 'devanagari';
    if (r >= 0x0980 && r <= 0x09FF) return 'bengali';
    if (r >= 0x0A00 && r <= 0x0A7F) return 'gurmukhi';
    if (r >= 0x0A80 && r <= 0x0AFF) return 'gujarati';
    if (r >= 0x0B80 && r <= 0x0BFF) return 'tamil';
    if (r >= 0x0C00 && r <= 0x0C7F) return 'telugu';
    if (r >= 0x0C80 && r <= 0x0CFF) return 'kannada';
    if (r >= 0x0D00 && r <= 0x0D7F) return 'malayalam';
    if (r >= 0x0600 && r <= 0x06FF) return 'arabic';
  }
  return 'other';
}

/// Bounded Levenshtein edit distance over grapheme clusters.
/// Returns a value > [maxEdits] as soon as all band cells exceed the limit.
int boundedLevenshtein(List<String> a, List<String> b, {int maxEdits = 2}) {
  final n = a.length;
  final m = b.length;
  if ((n - m).abs() > maxEdits) return maxEdits + 1;
  var prev = List<int>.generate(m + 1, (j) => j);
  var curr = List<int>.filled(m + 1, maxEdits + 1);
  for (var i = 1; i <= n; i++) {
    curr.fillRange(0, m + 1, maxEdits + 1);
    final lo = (i - maxEdits) > 1 ? i - maxEdits : 1;
    final hi = (i + maxEdits) < m ? i + maxEdits : m;
    if (lo == 1) curr[0] = i;
    var rowMin = curr[0];
    for (var j = lo; j <= hi; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var best = prev[j] + 1;
      final ins = curr[j - 1] + 1;
      if (ins < best) best = ins;
      final sub = prev[j - 1] + cost;
      if (sub < best) best = sub;
      curr[j] = best;
      if (best < rowMin) rowMin = best;
    }
    if (rowMin > maxEdits) return maxEdits + 1;
    final tmp = prev;
    prev = curr;
    curr = tmp;
  }
  return prev[m];
}

String capitalizeFirstAscii(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return trimmed;
  final code = trimmed.codeUnitAt(0);
  if (code >= 0x61 && code <= 0x7A) {
    return '${trimmed[0].toUpperCase()}${trimmed.substring(1)}';
  }
  return trimmed;
}

String extractNumberSignature(String s) {
  final matches = RegExp(r'\d+').allMatches(s).map((m) => m.group(0)!).toList();
  return matches.join('|');
}
