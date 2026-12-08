// Validates all ARB translation files in app/lib/l10n against app_en.arb.
// Exits non-zero if any file misses a key, has unexpected extra keys, or has
// mismatched placeholders / ICU variable names.
//
// Usage: dart run tools/i18n-check.dart

import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final l10nDir = Directory(
    args.isNotEmpty ? args.first : 'app${Platform.pathSeparator}lib${Platform.pathSeparator}l10n',
  );

  if (!l10nDir.existsSync()) {
    stderr.writeln('i18n-check: directory not found: ${l10nDir.path}');
    exit(2);
  }

  final templateFile = File('${l10nDir.path}${Platform.pathSeparator}app_en.arb');
  if (!templateFile.existsSync()) {
    stderr.writeln('i18n-check: template file not found: ${templateFile.path}');
    exit(2);
  }

  final templateMap = _parseArb(templateFile);
  final templateKeys = <String, String>{};
  for (final entry in templateMap.entries) {
    if (entry.key.startsWith('@')) continue;
    templateKeys[entry.key] = entry.value.toString();
  }

  final arbFiles = l10nDir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.arb') && !f.path.endsWith('app_en.arb'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  if (arbFiles.isEmpty) {
    stderr.writeln('i18n-check: no non-English ARB files found in ${l10nDir.path}');
    exit(1);
  }

  var failures = 0;

  for (final file in arbFiles) {
    final name = file.uri.pathSegments.last;
    final map = _parseArb(file);
    final keys = <String, String>{};
    for (final entry in map.entries) {
      if (entry.key.startsWith('@')) continue;
      keys[entry.key] = entry.value.toString();
    }

    final missing = <String>[];
    final extra = <String>[];
    final placeholderErrors = <String>[];

    for (final key in templateKeys.keys) {
      if (!keys.containsKey(key)) {
        missing.add(key);
        continue;
      }
      final expectedPh = _extractPlaceholders(templateKeys[key]!);
      final actualPh = _extractPlaceholders(keys[key]!);
      if (!_setEquals(expectedPh, actualPh)) {
        placeholderErrors.add(
          '$key: expected placeholders $expectedPh, got $actualPh',
        );
      }
    }

    for (final key in keys.keys) {
      if (!templateKeys.containsKey(key)) {
        extra.add(key);
      }
    }

    if (missing.isEmpty && extra.isEmpty && placeholderErrors.isEmpty) {
      stdout.writeln('PASS $name (${keys.length} keys verified)');
    } else {
      failures++;
      stderr.writeln('FAIL $name:');
      for (final k in missing) {
        stderr.writeln('  missing key: $k');
      }
      for (final k in extra) {
        stderr.writeln('  extra key: $k');
      }
      for (final e in placeholderErrors) {
        stderr.writeln('  placeholder mismatch: $e');
      }
    }
  }

  if (failures > 0) {
    stderr.writeln('i18n-check: $failures file(s) failed validation.');
    exit(1);
  }
  stdout.writeln(
    'i18n-check: all ${arbFiles.length} translation files match app_en.arb (${templateKeys.length} keys).',
  );
}

Map<String, dynamic> _parseArb(File file) {
  final raw = file.readAsStringSync();
  final decoded = jsonDecode(raw);
  if (decoded is! Map<String, dynamic>) {
    stderr.writeln('i18n-check: ${file.path} is not a JSON object');
    exit(2);
  }
  return decoded;
}

/// Extracts top-level placeholder names from an ICU message string.
/// Handles both simple `{name}` placeholders and ICU `{count, plural, ...}` /
/// `{flag, select, ...}` forms including nested placeholders inside branches.
Set<String> _extractPlaceholders(String message) {
  final result = <String>{};
  _scanIcu(message, 0, message.length, result);
  return result;
}

void _scanIcu(String s, int start, int end, Set<String> out) {
  var i = start;
  while (i < end) {
    final ch = s.codeUnitAt(i);
    // Single-quote escaping in ICU (e.g. '' or '{literal}')
    if (ch == 0x27) {
      if (i + 1 < end && s.codeUnitAt(i + 1) == 0x27) {
        i += 2;
        continue;
      }
      // Only treat single quote as escape when followed by '{' or '}'
      if (i + 1 < end &&
          (s.codeUnitAt(i + 1) == 0x7B || s.codeUnitAt(i + 1) == 0x7D)) {
        i += 2;
        while (i < end && s.codeUnitAt(i) != 0x27) {
          i++;
        }
        i++;
        continue;
      }
      i++;
      continue;
    }

    if (ch == 0x7B) {
      // Find matching closing brace for this ICU expression.
      final close = _findMatchingBrace(s, i, end);
      if (close < 0) break;

      final body = s.substring(i + 1, close);
      final commaIdx = body.indexOf(',');
      if (commaIdx < 0) {
        final name = body.trim();
        if (name.isNotEmpty) out.add(name);
      } else {
        final name = body.substring(0, commaIdx).trim();
        if (name.isNotEmpty) out.add(name);
        // Recurse into plural/select branch bodies `{...}`.
        final rest = body.substring(commaIdx + 1);
        final secondComma = rest.indexOf(',');
        if (secondComma >= 0) {
          final branches = rest.substring(secondComma + 1);
          var bi = 0;
          while (bi < branches.length) {
            if (branches.codeUnitAt(bi) == 0x7B) {
              final bClose = _findMatchingBrace(branches, bi, branches.length);
              if (bClose < 0) break;
              _scanIcu(branches, bi + 1, bClose, out);
              bi = bClose + 1;
            } else {
              bi++;
            }
          }
        }
      }
      i = close + 1;
      continue;
    }
    i++;
  }
}

int _findMatchingBrace(String s, int openIdx, int end) {
  var depth = 0;
  for (var i = openIdx; i < end; i++) {
    final c = s.codeUnitAt(i);
    if (c == 0x7B) {
      depth++;
    } else if (c == 0x7D) {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

bool _setEquals(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);
