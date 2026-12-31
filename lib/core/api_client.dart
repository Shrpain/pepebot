import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;

  ApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Client gọi API điều khiển bot trên VPS (qua Cloudflare Tunnel).
/// Mọi request đều gửi kèm header `x-api-token`.
/// - `baseUrl` và `token` được quyết định lúc tạo đối tượng.
/// - Sử dụng `ApiClient.fromPrefs()` (async) để tạo instance đọc từ SharedPreferences.
/// - Hoặc `ApiClient.build()` để dùng build-time default (cho bản APK cũ).
class ApiClient {
  /// URL cơ bản của API (kèm header x-api-token)
  final String baseUrl;
  /// Token xác thực API
  final String token;

  /// Constructor riêng: nhận trực tiếp giá trị baseUrl và token.
  /// Sử dụng khi đã biết URL/token muốn dùng (từ SharedPreferences hoặc build default).
  ApiClient({required this.baseUrl, required this.token});

  /// --- Xây dựng từ SharedPreferences (lưu trữ config user) ---
  /// - Nếu user đã lưu config trước → dùng URL/token đó (không cần rebuild APK).
  /// - Nếu chưa có → fallback về build-time default.
  static Future<ApiClient> fromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final String? savedBaseUrl = prefs.getString('saved_base_url');
    final String? savedToken = prefs.getString('saved_api_token');

    // Giá trị mặc định build-time (sẽ dùng nếu user chưa lưu gì)
    final String defaultBaseUrl =
        'https://surge-arrives-psychology-textile.trycloudflare.com';
    final String defaultToken = 'INSERT_TOKEN_HERE_FROM_TOOLS_FILE';

    if (savedBaseUrl?.isNotEmpty == true && savedToken?.isNotEmpty == true) {
      // User đã lưu config mới → dùng luôn (cập nhật tức thì qua Settings)
      return ApiClient(
        baseUrl: savedBaseUrl!.trim().replaceAll(RegExp(r'/+$'), ''),
        token: savedToken!.trim(),
      );
    }

    // Chưa có config → dùng build-time default (phiên bản APK cũ vẫn hoạt động)
    return ApiClient(
      baseUrl: defaultBaseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
      token: defaultToken,
    );
  }

  /// --- Build-time default (cho APK bản cũ, không cần thay đổi) ---
  /// Tạo ApiClient dùng URL/token embed lúc compile (--dart-define).
  /// Cần phương thức này để tương thích với các bản APK đã build trước.
  static ApiClient build() {
    return ApiClient(
      baseUrl: defaultBaseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
      token: defaultToken,
    );
  }

  // Giá trị mặc định static (trong class)
  static const String _buildBaseUrl =
      'https://surge-arrives-psychology-textile.trycloudflare.com';
  static const String _buildApiToken =
      'INSERT_TOKEN_HERE_FROM_TOOLS_FILE';
  static const String defaultBaseUrl =
      'https://surge-arrives-psychology-textile.trycloudflare.com';
  static const String defaultToken = 'INSERT_TOKEN_HERE_FROM_TOOLS_FILE';

  // ---------------------------------------------------------------------------
  // Cập nhật config tại runtime (gọi từ Settings screen)
  // ---------------------------------------------------------------------------
  /// Lưu URL và token mới vào SharedPreferences.
  /// Lần sau app khởi động sẽ dùng URL mới này (không cần rebuild APK).
  Future<void> saveConfig() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('saved_base_url', baseUrl);
    await prefs.setString('saved_api_token', token);
  }

  // ---------------------------------------------------------------------------
  // Headers và timeout
  // ---------------------------------------------------------------------------
  static const Duration _timeout = Duration(seconds: 20);

  Map<String, String> get _headers => {
        'x-api-token': token,
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  Future<Map<String, dynamic>> _send(
      Future<http.Response> Function() fn) async {
    http.Response res;
    try {
      res = await fn().timeout(_timeout);
    } on http.ClientException catch (e) {
      throw ApiException('Không kết nối được máy chủ: ${e.message}');
    } catch (e) {
      throw ApiException('Lỗi kết nối: $e');
    }

    final body = utf8.decode(res.bodyBytes, allowMalformed: true);
    dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      decoded = null;
    }

    if (res.statusCode == 401) {
      throw ApiException('Sai token API (401)', statusCode: 401);
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      String msg = 'HTTP ${res.statusCode}';
      if (decoded is Map && decoded['status'] != null) {
        msg = '$msg · ${decoded['status']}';
      } else if (decoded is Map && decoded['error'] != null) {
        msg = '$msg · ${decoded['error']}';
      }
      throw ApiException(msg, statusCode: res.statusCode);
    }
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) {
      return decoded.map((k, v) => MapEntry(k.toString(), v));
    }
    throw ApiException('Phản hồi không hợp lệ từ máy chủ');
  }

  // ---------------------- GET / POST ---------------------

  Future<Map<String, dynamic>> get(String path,
          {Map<String, String>? query}) =>
      _send(() => http.get(Uri.parse('$baseUrl$path'), headers: _headers));

  Future<Map<String, dynamic>> post(
          String path, Map<String, dynamic> body) =>
      _send(() => http.post(Uri.parse('$baseUrl$path'), headers: _headers,
          body: jsonEncode(body)));

  // ---------------- VN169 ----------------
  Future<Map<String, dynamic>> getState() => get('/state');
  Future<Map<String, dynamic>> getStatus() => get('/status');
  Future<Map<String, dynamic>> getControl() => get('/control');
  Future<Map<String, dynamic>> postControl(Map<String, dynamic> body) =>
      post('/control', body);
  Future<Map<String, dynamic>> getConfig() => get('/config');
  Future<Map<String, dynamic>> postConfig(Map<String, dynamic> body) =>
      post('/config', body);
  Future<Map<String, dynamic>> getRisk() => get('/risk');
  Future<Map<String, dynamic>> getLog({int lines = 120}) =>
      get('/log', query: {'lines': '$lines'});
  Future<Map<String, dynamic>> getSignals() => get('/signals');

  // ---------------- CoinVid ----------------
  Future<Map<String, dynamic>> getCoinvidBot() => get('/coinvid-bot');
  Future<Map<String, dynamic>> setCoinvidBot(Map<String, dynamic> body) =>
      post('/coinvid-bot/control', body);
  Future<Map<String, dynamic>> getCoinvidGames() => get('/coinvid-games');
  Future<Map<String, dynamic>> setCoinvidGames(Map<String, dynamic> body) =>
      post('/coinvid-games/control', body);
  Future<Map<String, dynamic>> getCoinvidDemo() => get('/coinvid-demo');
  Future<Map<String, dynamic>> resetCoinvidDemo(num amount) =>
      post('/coinvid-demo/reset', {'amount': amount});

  // ---------------- Xoay vòng & lợi nhuận ----------------
  Future<Map<String, dynamic>> getRotation() => get('/rotation');
  Future<Map<String, dynamic>> setRotation(Map<String, dynamic> body) =>
      post('/rotation', body);
  Future<Map<String, dynamic>> skipRotation() => post('/rotation/skip', {});
  Future<Map<String, dynamic>> getProfitHistory() => get('/profit-history');

  // ---------------- Hệ thống ----------------
  Future<Map<String, dynamic>> getExtra() => get('/extra-status');
}