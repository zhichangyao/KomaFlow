/// Natural ("human") ordering for file names and paths.
///
/// Rules (see docs/neeview-reference.md §4 and §8.2):
/// * Case-insensitive for ASCII letters.
/// * Full-width ASCII (`Ａ`, `１`, ...) and the ideographic space are treated
///   as their half-width forms.
/// * Runs of digits compare by numeric value (any length, no overflow), so
///   `2` < `10`.
/// * Equal numbers with different leading zeros: more zeros first
///   (`001` < `01` < `1`). This only breaks ties after the whole string has
///   been compared.
/// * Everything else compares by (normalized) UTF-16 code unit.
/// * Strings that are still equal fall back to plain [String.compareTo], so
///   the result is a total order and sorting is deterministic.
library;

/// Compares two names in natural order. Returns a negative number, zero or a
/// positive number, like [Comparable.compareTo].
int compareNatural(String a, String b) {
  if (identical(a, b)) return 0;

  var i = 0;
  var j = 0;
  var tieBreak = 0; // first leading-zero difference, if any

  while (i < a.length && j < b.length) {
    final ca = _normalize(a.codeUnitAt(i));
    final cb = _normalize(b.codeUnitAt(j));

    if (_isDigit(ca) && _isDigit(cb)) {
      final startA = i;
      final startB = j;
      while (i < a.length && _isDigit(_normalize(a.codeUnitAt(i)))) {
        i++;
      }
      while (j < b.length && _isDigit(_normalize(b.codeUnitAt(j)))) {
        j++;
      }

      // Skip leading zeros, but keep at least one digit ("0", "00").
      var sigA = startA;
      while (sigA < i - 1 && _normalize(a.codeUnitAt(sigA)) == _zero) {
        sigA++;
      }
      var sigB = startB;
      while (sigB < j - 1 && _normalize(b.codeUnitAt(sigB)) == _zero) {
        sigB++;
      }

      // More significant digits => bigger number.
      final lenA = i - sigA;
      final lenB = j - sigB;
      if (lenA != lenB) return lenA < lenB ? -1 : 1;

      // Same length: compare digit by digit.
      for (var k = 0; k < lenA; k++) {
        final da = _normalize(a.codeUnitAt(sigA + k));
        final db = _normalize(b.codeUnitAt(sigB + k));
        if (da != db) return da < db ? -1 : 1;
      }

      // Same value. Remember the first leading-zero difference.
      if (tieBreak == 0) {
        final zerosA = sigA - startA;
        final zerosB = sigB - startB;
        if (zerosA != zerosB) tieBreak = zerosA > zerosB ? -1 : 1;
      }
      continue;
    }

    if (ca != cb) return ca < cb ? -1 : 1;
    i++;
    j++;
  }

  if (i < a.length) return 1; // b is a prefix of a
  if (j < b.length) return -1;
  if (tieBreak != 0) return tieBreak;
  return a.compareTo(b).sign;
}

/// Compares two `/`-separated relative paths (as used for book pages).
///
/// The parent folders are compared first, segment by segment, so all pages of
/// one folder stay together and files directly in the root come before files
/// in sub-folders. Then the file names are compared.
int comparePaths(String a, String b) {
  if (identical(a, b) || a == b) return 0;

  final sa = a.split('/');
  final sb = b.split('/');
  final dirsA = sa.length - 1;
  final dirsB = sb.length - 1;

  final common = dirsA < dirsB ? dirsA : dirsB;
  for (var k = 0; k < common; k++) {
    final c = compareNatural(sa[k], sb[k]);
    if (c != 0) return c;
  }
  if (dirsA != dirsB) return dirsA < dirsB ? -1 : 1;

  final c = compareNatural(sa.last, sb.last);
  return c != 0 ? c : a.compareTo(b).sign;
}

const _zero = 0x30;

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

/// Maps a UTF-16 code unit to the form used for comparison.
int _normalize(int c) {
  if (c < 0x80) {
    // ASCII upper case -> lower case.
    return (c >= 0x41 && c <= 0x5A) ? c + 0x20 : c;
  }
  if (c >= 0xFF01 && c <= 0xFF5E) {
    // Full-width ASCII -> half-width, then fold case.
    return _normalize(c - 0xFEE0);
  }
  if (c == 0x3000) return 0x20; // ideographic space
  return c;
}
