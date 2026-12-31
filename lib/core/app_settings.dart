import 'package:shared_preferences/shared_preferences.dart';

/// Cấu hình kết nối + tùy chọn, lưu trên thiết bị (SharedPreferences).
/// Giá trị mặc định được nhúng lúc build qua --dart-define (API_BASE_URL, API_TOKEN).
class AppSettings {
  String baseUrl;
  String token;
  int refreshSec;

  AppSettings({
    required this.baseUrl,
    required this.token,
    this.refreshSec = 10,
  });

  static const String defaultBaseUrl =
      String.fromEnvironment('API_BASE_URL', defaultValue: '');
  static const String defaultToken =
      String.fromEnvironment('API_TOKEN', defaultValue: '');
  static const int defaultRefreshSec = 10;

  bool get isConfigured => baseUrl.trim().isNotEmpty && token.trim().isNotEmpty;

  static Future<AppSettings> load() async {
    final p = await SharedPreferences.getInstance();
    return AppSettings(
      baseUrl: p.getString('api_base_url') ?? defaultBaseUrl,
      token: p.getString('api_token') ?? defaultToken,
      refreshSec: p.getInt('refresh_sec') ?? defaultRefreshSec,
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('api_base_url', baseUrl.trim());
    await p.setString('api_token', token.trim());
    await p.setInt('refresh_sec', refreshSec);
  }

  AppSettings copyWith({String? baseUrl, String? token, int? refreshSec}) =>
      AppSettings(
        baseUrl: baseUrl ?? this.baseUrl,
        token: token ?? this.token,
        refreshSec: refreshSec ?? this.refreshSec,
      );
}
