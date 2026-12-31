import 'dart:convert';
import 'dart:ui' show Color;

/// Bảng màu tối dùng xuyên suốt ứng dụng.
class AppColors {
  static const bg = Color(0xFF0B0F14);
  static const card = Color(0xFF141A21);
  static const cardAlt = Color(0xFF1B232D);
  static const border = Color(0xFF24313F);
  static const text = Color(0xFFE7EEF5);
  static const muted = Color(0xFF8C9AAC);
  static const green = Color(0xFF2ECC8F);
  static const red = Color(0xFFFF5C6C);
  static const orange = Color(0xFFFFB020);
  static const blue = Color(0xFF4DA3FF);
  static const purple = Color(0xFFA78BFA);
  static const teal = Color(0xFF22D3EE);
}

String fmtNum(num? v, {int maxFrac = 4}) {
  if (v == null) return '—';
  final s = v.toStringAsFixed(maxFrac);
  if (!s.contains('.')) return s;
  var t = s.replaceFirst(RegExp(r'0+$'), '');
  if (t.endsWith('.')) t = t.substring(0, t.length - 1);
  return t;
}

String fmtSigned(num? v, {int maxFrac = 4}) {
  if (v == null) return '—';
  final s = fmtNum(v.abs(), maxFrac: maxFrac);
  if (v > 0) return '+$s';
  if (v < 0) return '-$s';
  return '0';
}

/// `1234567` -> `1.234.567`
String fmtVnd(num? v) {
  if (v == null) return '—';
  final neg = v < 0;
  final n = v.abs().round();
  final s = n.toString().replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+$)'),
        (m) => '${m[1]}.',
      );
  return neg ? '-$s' : s;
}

String fmtSignedVnd(num? v) {
  if (v == null) return '—';
  final s = fmtVnd(v.abs());
  if (v > 0) return '+$s';
  if (v < 0) return '-$s';
  return '0';
}

String fmtUsdt(num? v, {int maxFrac = 4}) =>
    v == null ? '—' : '${fmtNum(v, maxFrac: maxFrac)} USDT';

DateTime? parseTime(dynamic v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  if (v is num) {
    // Mốc thời gian dạng milli-giây (vd _lastBal, lastLimits.updatedAt).
    if (v <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(v.toInt());
  }
  if (v is String && v.isNotEmpty) {
    return DateTime.tryParse(v)?.toLocal();
  }
  return null;
}

String _two(int x) => x.toString().padLeft(2, '0');

String fmtTime(dynamic v, {bool sec = true}) {
  final d = parseTime(v);
  if (d == null) return '—';
  final hm = '${_two(d.hour)}:${_two(d.minute)}';
  final date = '${_two(d.day)}/${_two(d.month)}';
  return sec ? '$hm:${_two(d.second)} $date' : '$hm $date';
}

/// Chỉ giờ:phút (dùng cho danh sách tín hiệu / kết quả).
String fmtClock(dynamic v) {
  final d = parseTime(v);
  if (d == null) return '—';
  return '${_two(d.hour)}:${_two(d.minute)}';
}

String fmtUptime(num? sec) {
  if (sec == null) return '—';
  final s = sec.toInt();
  final d = s ~/ 86400;
  final h = (s % 86400) ~/ 3600;
  final m = (s % 3600) ~/ 60;
  if (d > 0) return '${d}n ${h}g ${m}p';
  if (h > 0) return '${h}g ${m}p';
  return '${m}p';
}

String fmtBytes(num? b) {
  if (b == null) return '—';
  const gb = 1024 * 1024 * 1024;
  if (b >= gb) return '${(b / gb).toStringAsFixed(2)} GB';
  const mb = 1024 * 1024;
  return '${(b / mb).toStringAsFixed(0)} MB';
}

String prettyJson(dynamic v) {
  try {
    return const JsonEncoder.withIndent('  ').convert(v);
  } catch (_) {
    return '$v';
  }
}

/// Ép một giá trị bất kỳ thành `Map<String, dynamic>` (an toàn cho JSON lồng nhau).
Map<String, dynamic> asMap(dynamic v) {
  if (v is Map<String, dynamic>) return v;
  if (v is Map) return v.map((k, val) => MapEntry(k.toString(), val));
  return <String, dynamic>{};
}

List<dynamic> asList(dynamic v) => v is List ? v : const [];

num? asNum(dynamic v) {
  if (v is num) return v;
  if (v is String) return num.tryParse(v);
  return null;
}

bool? asBool(dynamic v) {
  if (v is bool) return v;
  return null;
}

List<double> parseStepsText(String raw) {
  final parts = raw
      .split(RegExp(r'[,\s;]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  if (parts.isEmpty) {
    throw const FormatException('Thang cược trống');
  }
  final out = <double>[];
  for (final p in parts) {
    final n = double.tryParse(p.replaceAll(',', '.'));
    if (n == null || !n.isFinite || n <= 0) {
      throw FormatException('Giá trị không hợp lệ: "$p"');
    }
    out.add(n);
  }
  return out;
}

String stepsToText(dynamic steps) =>
    asList(steps).map((e) => fmtNum(asNum(e), maxFrac: 6)).join(', ');
