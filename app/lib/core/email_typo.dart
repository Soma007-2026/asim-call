// Suggests a correction for common e-mail domain typos, such as
// "hotmai.com" -> "hotmail.com" or "gmial.com" -> "gmail.com".
// A confirmation link sent to a mistyped domain never arrives, and the
// account then keeps the phone number and username reserved.

const _knownDomains = <String>[
  'gmail.com',
  'googlemail.com',
  'hotmail.com',
  'hotmail.co.uk',
  'hotmail.fr',
  'outlook.com',
  'outlook.sa',
  'live.com',
  'msn.com',
  'yahoo.com',
  'yahoo.co.uk',
  'yahoo.fr',
  'ymail.com',
  'icloud.com',
  'me.com',
  'mac.com',
  'aol.com',
  'protonmail.com',
  'proton.me',
  'gmx.com',
  'mail.com',
  'yandex.com',
  'zoho.com',
];

// Endings that are almost always a slip of ".com".
const _tldFixes = <String, String>{
  '.con': '.com',
  '.cmo': '.com',
  '.ocm': '.com',
  '.comm': '.com',
  '.co,': '.com',
  '.cm': '.com',
  '.om': '.com',
  '.vom': '.com',
  '.xom': '.com',
};

/// Returns the corrected address, or null when the domain looks fine
/// (known, or not close to any known provider).
String? suggestEmailFix(String input) {
  final email = input.trim().toLowerCase();
  final at = email.lastIndexOf('@');
  if (at <= 0 || at == email.length - 1) return null;
  final local = email.substring(0, at);
  var domain = email.substring(at + 1);
  if (_knownDomains.contains(domain)) return null;

  // Fix a mistyped ".com" ending first: "gmail.con" -> "gmail.com".
  for (final e in _tldFixes.entries) {
    if (domain.endsWith(e.key)) {
      domain = domain.substring(0, domain.length - e.key.length) + e.value;
      break;
    }
  }
  // "gmailcom" -> "gmail.com"
  if (!domain.contains('.') && domain.endsWith('com') && domain.length > 3) {
    domain = '${domain.substring(0, domain.length - 3)}.com';
  }
  if (_knownDomains.contains(domain)) return '$local@$domain';

  // A known provider under another country ending ("hotmail.it", "yahoo.de")
  // is a real address: leave it alone.
  final label = domain.split('.').first;
  if (domain.contains('.') && _knownDomains.any((d) => d.split('.').first == label)) {
    final fixed = '$local@$domain';
    return fixed == email ? null : fixed;
  }

  String? best;
  var bestDist = 3;
  for (final d in _knownDomains) {
    final dist = _distance(domain, d);
    if (dist < bestDist) {
      bestDist = dist;
      best = d;
    }
  }
  // Short domains need a closer match so "me.com" is not forced onto "mac.com".
  final limit = domain.length <= 6 ? 1 : 2;
  if (best != null && bestDist <= limit) {
    final fixed = '$local@$best';
    return fixed == email ? null : fixed;
  }
  // Only the ending was wrong ("company.con" -> "company.com").
  final fixed = '$local@$domain';
  return fixed == email ? null : fixed;
}

/// Damerau–Levenshtein distance (optimal string alignment): a swap of two
/// neighbouring letters ("gmial") counts as one edit.
int _distance(String a, String b) {
  final m = a.length, n = b.length;
  final d = List.generate(m + 1, (_) => List<int>.filled(n + 1, 0));
  for (var i = 0; i <= m; i++) {
    d[i][0] = i;
  }
  for (var j = 0; j <= n; j++) {
    d[0][j] = j;
  }
  for (var i = 1; i <= m; i++) {
    for (var j = 1; j <= n; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var v = d[i - 1][j] + 1;
      if (d[i][j - 1] + 1 < v) v = d[i][j - 1] + 1;
      if (d[i - 1][j - 1] + cost < v) v = d[i - 1][j - 1] + cost;
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] && d[i - 2][j - 2] + 1 < v) {
        v = d[i - 2][j - 2] + 1;
      }
      d[i][j] = v;
    }
  }
  return d[m][n];
}
