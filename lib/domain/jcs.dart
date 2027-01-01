import 'dart:convert';

import 'package:crypto/crypto.dart';

/// RFC 8785 JSON Canonicalization Scheme (JCS) serialization.
String canonicalizeJcs(Object? value) {
  final out = StringBuffer();
  _write(value, out);
  return out.toString();
}

/// UTF-8 bytes of [canonicalizeJcs].
List<int> jcsUtf8(Object? value) => utf8.encode(canonicalizeJcs(value));

/// Lowercase SHA-256 of [jcsUtf8].
String jcsSha256(Object? value) =>
    sha256.convert(jcsUtf8(value)).toString();

void _write(Object? value, StringBuffer out) {
  if (value == null) {
    out.write('null');
  } else if (value is bool) {
    out.write(value ? 'true' : 'false');
  } else if (value is num) {
    out.write(_numberToString(value));
  } else if (value is String) {
    _writeString(value, out);
  } else if (value is List) {
    out.write('[');
    for (var i = 0; i < value.length; i++) {
      if (i > 0) out.write(',');
      _write(value[i], out);
    }
    out.write(']');
  } else if (value is Map) {
    final keys = value.keys.map((key) {
      if (key is! String) throw const FormatException('JCS object keys must be strings');
      return key;
    }).toList();
    keys.sort(_compareCodeUnits);
    out.write('{');
    for (var i = 0; i < keys.length; i++) {
      if (i > 0) out.write(',');
      _writeString(keys[i], out);
      out.write(':');
      _write(value[keys[i]], out);
    }
    out.write('}');
  } else {
    throw FormatException('JCS cannot serialize ${value.runtimeType}');
  }
}

int _compareCodeUnits(String a, String b) {
  final aUnits = a.codeUnits;
  final bUnits = b.codeUnits;
  final n = aUnits.length < bUnits.length ? aUnits.length : bUnits.length;
  for (var i = 0; i < n; i++) {
    final diff = aUnits[i] - bUnits[i];
    if (diff != 0) return diff;
  }
  return aUnits.length - bUnits.length;
}

String _numberToString(num value) {
  if (value is int) return value.toString();
  final d = value.toDouble();
  if (!d.isFinite) {
    throw FormatException('JCS numbers must be finite: $value');
  }
  if (d == 0) return '0';
  var text = d.toString();
  if (text.endsWith('.0')) {
    text = text.substring(0, text.length - 2);
  }
  return text;
}

void _writeString(String value, StringBuffer out) {
  out.write('"');
  for (var i = 0; i < value.length; i++) {
    final unit = value.codeUnitAt(i);
    switch (unit) {
      case 0x22:
        out.write(r'\"');
      case 0x5c:
        out.write(r'\\');
      case 0x08:
        out.write(r'\b');
      case 0x09:
        out.write(r'\t');
      case 0x0a:
        out.write(r'\n');
      case 0x0c:
        out.write(r'\f');
      case 0x0d:
        out.write(r'\r');
      default:
        if (unit < 0x20) {
          out.write('\\u${unit.toRadixString(16).padLeft(4, '0')}');
        } else if (unit == 0x2028 || unit == 0x2029) {
          out.write('\\u${unit.toRadixString(16)}');
        } else if (unit >= 0xd800 && unit <= 0xdbff) {
          if (i + 1 >= value.length) {
            throw const FormatException('JCS string has an unpaired surrogate');
          }
          final low = value.codeUnitAt(i + 1);
          if (low < 0xdc00 || low > 0xdfff) {
            throw const FormatException('JCS string has an unpaired surrogate');
          }
          out.writeCharCode(unit);
          out.writeCharCode(low);
          i++;
        } else if (unit >= 0xdc00 && unit <= 0xdfff) {
          throw const FormatException('JCS string has an unpaired surrogate');
        } else {
          out.writeCharCode(unit);
        }
    }
  }
  out.write('"');
}
