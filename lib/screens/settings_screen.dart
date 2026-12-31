import 'package:material_ui/material_ui.dart';

import '../core/api_client.dart';
import '../core/app_settings.dart';
import '../core/formatters.dart';
import '../widgets/common.dart';

/// Cài đặt kết nối tới API trên VPS và tuỳ chọn hiển thị.
class SettingsScreen extends StatefulWidget {
  final AppSettings settings;
  final ValueChanged<AppSettings> onSettingsChanged;

  const SettingsScreen({
    super.key,
    required this.settings,
    required this.onSettingsChanged,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _urlCtrl;
  late final TextEditingController _tokenCtrl;
  late int _refreshSec;
  bool _obscureToken = true;
  bool _testing = false;
  bool _saving = false;
  _TestResult? _testResult;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: widget.settings.baseUrl);
    _tokenCtrl = TextEditingController(text: widget.settings.token);
    _refreshSec = widget.settings.refreshSec;
  }

  @override
  void didUpdateWidget(covariant SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings.baseUrl != widget.settings.baseUrl) {
      _urlCtrl.text = widget.settings.baseUrl;
    }
    if (oldWidget.settings.token != widget.settings.token) {
      _tokenCtrl.text = widget.settings.token;
    }
    if (oldWidget.settings.refreshSec != widget.settings.refreshSec) {
      _refreshSec = widget.settings.refreshSec;
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  String _cleanUrl(String raw) {
    var u = raw.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  String? _validateUrl(String u) {
    if (u.isEmpty) return 'Chưa nhập địa chỉ API';
    final uri = Uri.tryParse(u);
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http') || uri.host.isEmpty) {
      return 'Địa chỉ phải bắt đầu bằng https:// hoặc http://';
    }
    return null;
  }

  ApiClient _tempClient() => ApiClient(
        baseUrl: _cleanUrl(_urlCtrl.text),
        token: _tokenCtrl.text.trim(),
      );

  Future<void> _save() async {
    if (_saving) return;
    final url = _cleanUrl(_urlCtrl.text);
    final token = _tokenCtrl.text.trim();
    final urlErr = _validateUrl(url);
    if (urlErr != null) {
      showAppSnack(context, urlErr, error: true);
      return;
    }
    if (token.isEmpty) {
      showAppSnack(context, 'Chưa nhập token API', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final next = widget.settings.copyWith(
        baseUrl: url,
        token: token,
        refreshSec: _refreshSec,
      );
      await next.save();
      if (!mounted) return;
      showAppSnack(context, 'Đã lưu cài đặt');
      widget.onSettingsChanged(next);
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, 'Không lưu được cài đặt: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _testConnection() async {
    if (_testing) return;
    final urlErr = _validateUrl(_cleanUrl(_urlCtrl.text));
    if (urlErr != null) {
      setState(() => _testResult = _TestResult(false, urlErr));
      return;
    }
    if (_tokenCtrl.text.trim().isEmpty) {
      setState(() => _testResult = const _TestResult(false, 'Chưa nhập token API'));
      return;
    }
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final api = _tempClient();
    final sw = Stopwatch()..start();
    try {
      final results = await Future.wait([
        api.getStatus().then<dynamic>((v) => v).catchError((e) => e),
        api.getExtra().then<dynamic>((v) => v).catchError((e) => e),
      ]);
      sw.stop();
      final st = results[0];
      final ex = results[1];
      if (st is ApiException) {
        if (!mounted) return;
        setState(() => _testResult = _TestResult(false, st.message));
        return;
      }
      if (ex is ApiException) {
        // /status chạy được nhưng /extra-status lỗi (vd bản API cũ) — vẫn coi là kết nối OK.
        if (!mounted) return;
        final mode = st is Map ? (st['mode'] ?? '—') : '—';
        setState(() => _testResult = _TestResult(
              true,
              'Kết nối OK (${sw.elapsedMilliseconds} ms) · VN169 mode: $mode\n'
              'Lưu ý: không đọc được /extra-status (${ex.message})',
            ));
        return;
      }
      final status = st is Map ? st : const {};
      final extra = ex is Map ? ex : const {};
      final services = asMap(extra['services']);
      final host = asMap(extra['host']);
      final up = services.entries.where((e) => e.value == 'active').length;
      if (!mounted) return;
      setState(() => _testResult = _TestResult(
            true,
            'Kết nối OK (${sw.elapsedMilliseconds} ms)\n'
            'VN169 mode: ${status['mode'] ?? '—'} · engineAlive: ${status['engineAlive'] == true ? 'có' : 'không'}\n'
            'Máy chủ: ${host['hostname'] ?? '—'} · dịch vụ active: $up/${services.length}\n'
            'Tunnel: ${extra['tunnelUrl'] ?? '—'}',
          ));
    } catch (e) {
      sw.stop();
      if (!mounted) return;
      setState(() => _testResult = _TestResult(false, e.toString()));
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _fetchTunnelUrl() async {
    if (_testing) return;
    final urlErr = _validateUrl(_cleanUrl(_urlCtrl.text));
    if (urlErr != null) {
      showAppSnack(context, urlErr, error: true);
      return;
    }
    setState(() => _testing = true);
    try {
      final extra = await _tempClient().getExtra();
      final tunnel = extra['tunnelUrl']?.toString();
      if (!mounted) return;
      if (tunnel == null || tunnel.isEmpty) {
        showAppSnack(context, 'Máy chủ không trả về URL tunnel', error: true);
        return;
      }
      final changed = _cleanUrl(tunnel) != _cleanUrl(_urlCtrl.text);
      if (changed) {
        setState(() => _urlCtrl.text = _cleanUrl(tunnel));
        showAppSnack(context, 'Đã điền URL tunnel mới — bấm "Lưu cài đặt" để áp dụng');
      } else {
        showAppSnack(context, 'URL tunnel hiện tại trùng với URL đang dùng');
      }
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, 'Không lấy được URL tunnel: $e', error: true);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  InputDecoration _decoration({
    required String label,
    String? hint,
    String? helper,
    Widget? suffixIcon,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.border),
    );
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(fontSize: 12.5, color: AppColors.muted),
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13, color: AppColors.muted),
      helperText: helper,
      helperStyle: const TextStyle(fontSize: 11, color: AppColors.muted),
      helperMaxLines: 3,
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: AppColors.bg,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: const BorderSide(color: AppColors.green)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    );
  }

  @override
  Widget build(BuildContext context) {
    final savedUrl = widget.settings.baseUrl;
    final configured = widget.settings.isConfigured;
    return RefreshIndicator(
      onRefresh: () async {
        if (mounted) setState(() {});
      },
      color: AppColors.green,
      backgroundColor: AppColors.cardAlt,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          const PageHeader(
            title: 'Cài đặt',
            subtitle: 'Kết nối API trên VPS · lưu cục bộ trên điện thoại',
          ),
          if (!configured) ...[
            const InfoBanner(
              text: 'Chưa cấu hình địa chỉ API hoặc token. Nhập URL Cloudflare Tunnel và token API rồi bấm "Lưu cài đặt".',
              color: AppColors.orange,
              icon: Icons.info_outline_rounded,
            ),
            const SizedBox(height: 14),
          ],
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const MiniTitle('KẾT NỐI API', icon: Icons.link_rounded),
                TextField(
                  controller: _urlCtrl,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: const TextStyle(fontSize: 13.5, color: AppColors.text, fontFamily: 'monospace'),
                  decoration: _decoration(
                    label: 'Địa chỉ API (https://…)',
                    hint: 'https://xxx.trycloudflare.com',
                    helper: 'Địa chỉ Cloudflare Tunnel trỏ tới API 127.0.0.1:8700 trên VPS.',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _tokenCtrl,
                  obscureText: _obscureToken,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: const TextStyle(fontSize: 13.5, color: AppColors.text, fontFamily: 'monospace'),
                  decoration: _decoration(
                    label: 'Token API (x-api-token)',
                    hint: 'Dán token vào đây',
                    suffixIcon: IconButton(
                      tooltip: _obscureToken ? 'Hiện token' : 'Ẩn token',
                      onPressed: () => setState(() => _obscureToken = !_obscureToken),
                      icon: Icon(
                        _obscureToken ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                        color: AppColors.muted,
                        size: 20,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Tự động làm mới',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text),
                ),
                const SizedBox(height: 6),
                SegmentedChoice<int>(
                  options: const [
                    (value: 5, label: '5 giây'),
                    (value: 10, label: '10 giây'),
                    (value: 15, label: '15 giây'),
                    (value: 30, label: '30 giây'),
                    (value: 60, label: '60 giây'),
                  ],
                  selected: _refreshSec,
                  onChanged: (v) => setState(() => _refreshSec = v),
                ),
              ],
            ),
          ),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const MiniTitle('KIỂM TRA', icon: Icons.wifi_tethering_rounded),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _testing || _saving ? null : _testConnection,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.blue.withValues(alpha: 0.18),
                          foregroundColor: AppColors.blue,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        icon: _testing
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.blue),
                              )
                            : const Icon(Icons.network_check_rounded, size: 17),
                        label: const Text('Kiểm tra kết nối', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _testing || _saving ? null : _fetchTunnelUrl,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.muted,
                          side: const BorderSide(color: AppColors.border),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        icon: const Icon(Icons.travel_explore_rounded, size: 17),
                        label: const Text('Lấy URL tunnel', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
                if (_testResult != null) ...[
                  const SizedBox(height: 12),
                  InfoBanner(
                    text: _testResult!.message,
                    color: _testResult!.ok ? AppColors.green : AppColors.red,
                    icon: _testResult!.ok ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded,
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.green,
                      foregroundColor: const Color(0xFF04231A),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    icon: _saving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF04231A)),
                          )
                        : const Icon(Icons.save_rounded, size: 18),
                    label: const Text('Lưu cài đặt', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const MiniTitle('GHI CHÚ QUAN TRỌNG', icon: Icons.info_outline_rounded, color: AppColors.orange),
                const _NoteLine(
                  'Token API được nhúng sẵn khi build APK và có thể bị trích xuất từ APK. Không gửi/chia sẻ APK này cho người khác.',
                ),
                const _NoteLine(
                  'URL Cloudflare Tunnel (dạng https://xxx.trycloudflare.com) là tunnel tạm. Nếu VPS khởi động lại hoặc dịch vụ cloudflared-pepper khởi động lại, URL sẽ đổi — khi đó cần lấy URL mới trên VPS, nhập vào đây (hoặc build lại app với URL mới).',
                ),
                const _NoteLine(
                  'Nút "Lấy URL tunnel" đọc URL hiện tại từ máy chủ qua /extra-status, chỉ hoạt động khi URL đang nhập vẫn còn kết nối được.',
                ),
                const _NoteLine(
                  'Mọi thay đổi thang cược / giới hạn được áp dụng trực tiếp trên VPS. Chế độ "Chạy thật" dùng tiền thật — app luôn hỏi xác nhận trước khi bật.',
                ),
              ],
            ),
          ),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const MiniTitle('THÔNG TIN', icon: Icons.phone_android_rounded),
                KeyValueRow(label: 'Ứng dụng', value: 'Pepper Bots 0.1.0'),
                KeyValueRow(label: 'URL đang lưu', value: savedUrl.isEmpty ? '—' : savedUrl),
                KeyValueRow(
                  label: 'Trạng thái',
                  value: configured ? 'Đã cấu hình' : 'Chưa cấu hình',
                  valueColor: configured ? AppColors.green : AppColors.orange,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TestResult {
  final bool ok;
  final String message;
  const _TestResult(this.ok, this.message);
}

class _NoteLine extends StatelessWidget {
  final String text;
  const _NoteLine(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6, right: 8),
            child: Icon(Icons.circle, size: 5, color: AppColors.muted),
          ),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12, color: AppColors.muted, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}
