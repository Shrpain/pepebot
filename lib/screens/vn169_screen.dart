import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api_client.dart';
import '../core/app_settings.dart';
import '../core/formatters.dart';
import '../widgets/common.dart';

/// Quản lý bot VN169: trạng thái, điều khiển, cấu hình, tín hiệu, rủi ro, log.
class Vn169Screen extends StatefulWidget {
  final ApiClient api;
  final AppSettings settings;

  const Vn169Screen({super.key, required this.api, required this.settings});

  @override
  State<Vn169Screen> createState() => _Vn169ScreenState();
}

class _Vn169ScreenState extends State<Vn169Screen> {
  Timer? _timer;
  bool _busy = false;
  bool _inFlight = false;
  DateTime? _updatedAt;

  Map<String, dynamic>? _status;
  Map<String, dynamic>? _control;
  Map<String, dynamic>? _config;
  Map<String, dynamic>? _signals;
  Map<String, dynamic>? _risk;
  Map<String, dynamic>? _log;
  String? _eStatus;
  String? _eControl;
  String? _eConfig;
  String? _eSignals;
  String? _eRisk;
  String? _eLog;

  final _stepsCtrl = TextEditingController();
  final _dayLossCtrl = TextEditingController();
  final _hourLossCtrl = TextEditingController();
  final _targetDayCtrl = TextEditingController();
  final _targetHourCtrl = TextEditingController();
  bool _cfgDirty = false;
  bool _cfgInitialized = false;

  @override
  void initState() {
    super.initState();
    _load();
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant Vn169Screen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings.refreshSec != widget.settings.refreshSec) {
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(
      Duration(seconds: widget.settings.refreshSec.clamp(3, 300)),
      (_) => _load(silent: true),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _stepsCtrl.dispose();
    _dayLossCtrl.dispose();
    _hourLossCtrl.dispose();
    _targetDayCtrl.dispose();
    _targetHourCtrl.dispose();
    super.dispose();
  }

  Future<_Grab> _grab(Future<Map<String, dynamic>> Function() fn) async {
    try {
      return _Grab(await fn(), null);
    } catch (e) {
      return _Grab(null, e.toString());
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (_inFlight) return;
    _inFlight = true;
    final results = await Future.wait([
      _grab(widget.api.getStatus),
      _grab(widget.api.getControl),
      _grab(widget.api.getConfig),
      _grab(widget.api.getSignals),
      _grab(widget.api.getRisk),
      _grab(() => widget.api.getLog(lines: 200)),
    ]);
    _inFlight = false;
    if (!mounted) return;

    final cfg = results[2].data;
    if (cfg != null && (!_cfgInitialized || !_cfgDirty)) {
      final limits = asMap(cfg['limits']);
      _stepsCtrl.text = stepsToText(cfg['steps']);
      _dayLossCtrl.text = _vndInput(asNum(limits['dayLossLimit']));
      _hourLossCtrl.text = _vndInput(asNum(limits['hourLossLimit']));
      _targetDayCtrl.text = _vndInput(asNum(limits['targetDayProfit']));
      _targetHourCtrl.text = _vndInput(asNum(limits['targetHourProfit']));
      _cfgInitialized = true;
      _cfgDirty = false;
    }

    setState(() {
      _status = results[0].data;
      _eStatus = results[0].error;
      _control = results[1].data;
      _eControl = results[1].error;
      _config = cfg;
      _eConfig = results[2].error;
      _signals = results[3].data;
      _eSignals = results[3].error;
      _risk = results[4].data;
      _eRisk = results[4].error;
      _log = results[5].data;
      _eLog = results[5].error;
      _updatedAt = DateTime.now();
    });
  }

  Future<void> _act(String okMsg, Future<Map<String, dynamic>> Function() fn) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final res = await fn();
      if (!mounted) return;
      final warn = res['warning'];
      showAppSnack(
        context,
        warn == 'thang_khong_tang_dan' ? '$okMsg (lưu ý: thang không tăng dần)' : okMsg,
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load(silent: true);
  }

  // ---------------------------------------------------------------------------
  // Trạng thái suy ra
  // ---------------------------------------------------------------------------
  Map<String, dynamic> get _ctrl {
    // /control là nguồn chính; /status.control dùng dự phòng khi /control lỗi.
    if (_control != null) return _control!;
    return asMap(_status?['control']);
  }

  bool get _enabled => _ctrl['enabled'] != false;

  /// dry-run hiệu lực = control.dryRun nếu được đặt, ngược lại theo config.dryRun.
  bool get _effectiveDry {
    final c = _ctrl['dryRun'];
    if (c is bool) return c;
    final cfg = _config?['dryRun'];
    if (cfg is bool) return cfg;
    final st = _status?['control'];
    if (st is Map && st['dryRun'] is bool) return st['dryRun'] as bool;
    return true;
  }

  String get _dryChoice {
    final c = _ctrl['dryRun'];
    if (c is bool) return c ? 'dry' : 'real';
    return 'cfg';
  }

  String get _followMode {
    final m = _ctrl['followMode'];
    return m == 'ai' ? 'ai' : 'signal';
  }

  bool get _autoLogin => _ctrl['autoLogin'] != false;

  // ---------------------------------------------------------------------------
  // Điều khiển
  // ---------------------------------------------------------------------------
  Future<void> _setEnabled(bool v) async {
    if (v && !_effectiveDry) {
      final ok = await confirmAction(
        context,
        title: 'Bật VN169 ở chế độ CHẠY THẬT?',
        message: 'Bot sẽ bắt đầu đặt cược bằng tiền thật theo cấu hình hiện tại.',
        confirmLabel: 'Bật chạy thật',
        danger: true,
      );
      if (!ok) return;
    }
    await _act(
      v ? 'Đã bật VN169' : 'Đã tắt VN169',
      () => widget.api.postControl({'enabled': v}),
    );
  }

  Future<void> _setDryChoice(String choice) async {
    if (choice == 'real') {
      final ok = await confirmAction(
        context,
        title: 'Chuyển VN169 sang CHẠY THẬT?',
        message: 'Bot sẽ đặt cược bằng tiền thật. Số dư gần nhất: '
            '${fmtVnd(asNum(asMap(_status?['lastLimits'])['balance']))} đ.',
        confirmLabel: 'Dùng tiền thật',
        danger: true,
      );
      if (!ok) return;
    }
    final dynamic value = choice == 'cfg' ? null : (choice == 'dry');
    await _act(
      choice == 'real'
          ? 'VN169 chuyển sang chạy thật'
          : (choice == 'dry'
              ? 'VN169 chuyển sang chạy thử (dry-run)'
              : 'VN169 dùng chế độ theo cấu hình'),
      () => widget.api.postControl({'dryRun': value}),
    );
  }

  Future<void> _setFollowMode(String mode) async {
    await _act(
      mode == 'ai' ? 'Đã chuyển sang theo AI' : 'Đã chuyển sang theo tín hiệu',
      () => widget.api.postControl({'followMode': mode}),
    );
  }

  Future<void> _setAutoLogin(bool v) async {
    await _act(
      v ? 'Đã bật tự đăng nhập' : 'Đã tắt tự đăng nhập',
      () => widget.api.postControl({'autoLogin': v}),
    );
  }

  // ---------------------------------------------------------------------------
  // Cấu hình
  // ---------------------------------------------------------------------------
  void _resetConfigFields() {
    final cfg = _config;
    if (cfg == null) return;
    final limits = asMap(cfg['limits']);
    setState(() {
      _cfgDirty = false;
      _stepsCtrl.text = stepsToText(cfg['steps']);
      _dayLossCtrl.text = _vndInput(asNum(limits['dayLossLimit']));
      _hourLossCtrl.text = _vndInput(asNum(limits['hourLossLimit']));
      _targetDayCtrl.text = _vndInput(asNum(limits['targetDayProfit']));
      _targetHourCtrl.text = _vndInput(asNum(limits['targetHourProfit']));
    });
  }

  Future<void> _saveConfig() async {
    List<double> steps;
    try {
      steps = parseStepsText(_stepsCtrl.text);
    } on FormatException catch (e) {
      showAppSnack(context, 'Thang cược không hợp lệ: ${e.message}', error: true);
      return;
    }
    final dayLoss = _parseVnd(_dayLossCtrl.text);
    final hourLoss = _parseVnd(_hourLossCtrl.text);
    final targetDay = _parseVnd(_targetDayCtrl.text);
    final targetHour = _parseVnd(_targetHourCtrl.text);
    if (dayLoss == null || dayLoss <= 0) {
      showAppSnack(context, 'Giới hạn lỗ ngày không hợp lệ', error: true);
      return;
    }
    if (hourLoss == null || hourLoss <= 0) {
      showAppSnack(context, 'Giới hạn lỗ giờ không hợp lệ', error: true);
      return;
    }
    if (targetDay == null || targetDay < 0) {
      showAppSnack(context, 'Mục tiêu lãi ngày không hợp lệ', error: true);
      return;
    }
    if (targetHour == null || targetHour < 0) {
      showAppSnack(context, 'Mục tiêu lãi giờ không hợp lệ', error: true);
      return;
    }
    await _act('Đã lưu cấu hình VN169 (áp dụng ngay)', () async {
      final r = await widget.api.postConfig({
        'steps': steps,
        'limits': {
          'dayLossLimit': dayLoss,
          'hourLossLimit': hourLoss,
          'targetDayProfit': targetDay,
          'targetHourProfit': targetHour,
        },
      });
      _cfgDirty = false;
      return r;
    });
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      color: AppColors.green,
      backgroundColor: AppColors.cardAlt,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          PageHeader(
            title: 'VN169',
            subtitle: _updatedAt == null ? 'Đang tải…' : 'Cập nhật lúc ${fmtTime(_updatedAt)}',
            actions: [
              IconButton(
                tooltip: 'Làm mới',
                onPressed: () => _load(),
                icon: const Icon(Icons.refresh_rounded, color: AppColors.muted),
              ),
            ],
          ),
          if (_busy) ...[
            const LineBar(value: null, color: AppColors.green),
            const SizedBox(height: 12),
          ],
          _buildOverviewCard(),
          _buildControlCard(),
          _buildConfigCard(),
          _buildSignalsCard(),
          _buildRiskCard(),
          _buildLogCard(),
        ],
      ),
    );
  }

  Widget _buildOverviewCard() {
    final st = _status;
    if (st == null) {
      return SectionCard(
        child: InlineError(message: _eStatus ?? 'Chưa có dữ liệu VN169', onRetry: () => _load()),
      );
    }
    final lastLimits = asMap(st['lastLimits']);
    final lastEvent = asMap(st['lastEvent']);
    final lastBet = st['lastBet'];
    final pauseReason = st['pauseReason'];
    final pauseUntil = st['pauseUntil'];
    final engineAlive = st['engineAlive'] == true;
    final balance = asNum(lastLimits['balance']);
    final dayProfit = asNum(lastLimits['dayProfit']);
    final hourProfit = asNum(lastLimits['hourProfit']);
    final step = asNum(st['step']) ?? 0;
    final multiplier = asNum(st['multiplier']) ?? 1;
    final streak = asNum(st['streak']) ?? 0;
    final modeText = st['mode']?.toString();
    final outcome = lastEvent['outcome']?.toString();

    return Column(
      children: [
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Trạng thái VN169',
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.text),
                    ),
                  ),
                  ModePill(enabled: _enabled, dryRun: _effectiveDry),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Tài xỉu VN169 · engine ${engineAlive ? 'đang chạy' : 'không phản hồi'}'
                '${modeText != null ? ' · $modeText' : ''}',
                style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
              ),
              if (pauseReason != null) ...[
                const SizedBox(height: 10),
                InfoBanner(
                  text: 'Đang tạm dừng: $pauseReason'
                      '${pauseUntil != null ? ' · tới ${fmtTime(pauseUntil)}' : ''}',
                  color: AppColors.orange,
                  icon: Icons.pause_circle_outline_rounded,
                ),
              ],
              if (!engineAlive) ...[
                const SizedBox(height: 10),
                const InfoBanner(
                  text: 'Engine VN169 không phản hồi hoặc chưa ghi trạng thái gần đây.',
                  color: AppColors.red,
                  icon: Icons.warning_amber_rounded,
                ),
              ],
              const SizedBox(height: 14),
              StatGrid(
                columns: 3,
                children: [
                  StatTile(label: 'Số dư', value: fmtVnd(balance), sub: 'đ', valueColor: AppColors.green),
                  StatTile(
                    label: 'Lãi ngày',
                    value: fmtSignedVnd(dayProfit),
                    valueColor: _pnlColor(dayProfit),
                    sub: 'đ · ${fmtClock(lastLimits['updatedAt'])}',
                  ),
                  StatTile(
                    label: 'Lãi giờ',
                    value: fmtSignedVnd(hourProfit),
                    valueColor: _pnlColor(hourProfit),
                    sub: 'đ',
                  ),
                  StatTile(label: 'Bậc hiện tại', value: '${step.toInt() + 1}', sub: 'bước ${step.toInt()}'),
                  StatTile(label: 'Hệ số', value: 'x${fmtNum(multiplier)}'),
                  StatTile(label: 'Chuỗi thắng', value: fmtNum(streak, maxFrac: 0)),
                ],
              ),
              const SizedBox(height: 12),
              KeyValueRow(
                label: 'Kết quả gần nhất',
                value: lastEvent.isEmpty
                    ? '—'
                    : 'Kỳ ${lastEvent['period'] ?? ''} · ${lastEvent['value'] ?? ''}',
                valueColor: outcome == 'THẮNG'
                    ? AppColors.green
                    : (outcome == 'THUA' ? AppColors.red : AppColors.muted),
                trailing: outcome == null
                    ? null
                    : Pill(
                        text: outcome.toString(),
                        color: outcome == 'THẮNG' ? AppColors.green : AppColors.red,
                      ),
              ),
              KeyValueRow(label: 'Giờ kết quả', value: fmtTime(lastEvent['date'])),
              KeyValueRow(label: 'Lệnh đang chờ', value: lastBet == null ? '—' : _brief(lastBet)),
              KeyValueRow(label: 'Cập nhật status', value: fmtTime(st['updatedAt'])),
              if (st['serverTime'] != null)
                KeyValueRow(label: 'Giờ máy chủ', value: fmtTime(st['serverTime'])),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildControlCard() {
    final enabled = _enabled;
    final dry = _effectiveDry;
    final follow = _followMode;
    final followLabel = follow == 'ai' ? 'AI' : 'Tín hiệu';
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: MiniTitle('ĐIỀU KHIỂN', icon: Icons.tune_rounded)),
              ModePill(enabled: enabled, dryRun: dry),
            ],
          ),
          if (_eControl != null && _status == null) ...[
            InlineError(message: _eControl!, onRetry: () => _load()),
            const SizedBox(height: 8),
          ],
          ToggleRow(
            title: 'Bật bot',
            subtitle: enabled ? 'Bot đang nhận tín hiệu và đặt cược theo cấu hình' : 'Bot đang tắt',
            value: enabled,
            onChanged: _busy ? null : _setEnabled,
          ),
          const SizedBox(height: 8),
          const Text(
            'Chế độ chạy',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text),
          ),
          const SizedBox(height: 6),
          SegmentedChoice<String>(
            options: const [
              (value: 'cfg', label: 'Theo cấu hình'),
              (value: 'dry', label: 'Chạy thử'),
              (value: 'real', label: 'Chạy thật'),
            ],
            selected: _dryChoice,
            onChanged: _busy ? null : _setDryChoice,
          ),
          const SizedBox(height: 6),
          Text(
            _dryChoice == 'cfg'
                ? 'Đang theo config.dryRun: ${dry ? 'chạy thử (dry-run)' : 'chạy thật'}'
                : (_dryChoice == 'dry'
                    ? 'Đang ép chạy thử, không đặt cược tiền thật'
                    : 'ĐANG ĐẶT CƯỢC BẰNG TIỀN THẬT'),
            style: TextStyle(
              fontSize: 11.5,
              color: dry ? AppColors.muted : AppColors.red,
              height: 1.35,
              fontWeight: dry ? FontWeight.w500 : FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Nguồn tín hiệu',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text),
          ),
          const SizedBox(height: 6),
          SegmentedChoice<String>(
            options: const [
              (value: 'signal', label: 'Theo tín hiệu'),
              (value: 'ai', label: 'Theo AI'),
            ],
            selected: follow,
            onChanged: _busy ? null : _setFollowMode,
          ),
          const SizedBox(height: 6),
          Text(
            'Đang theo: $followLabel',
            style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
          ),
          const SizedBox(height: 6),
          ToggleRow(
            title: 'Tự đăng nhập lại',
            subtitle: 'Tự động đăng nhập khi phiên game hết hạn',
            value: _autoLogin,
            onChanged: _busy ? null : _setAutoLogin,
          ),
        ],
      ),
    );
  }

  Widget _buildConfigCard() {
    final cfg = _config;
    if (cfg == null) {
      return SectionCard(
        child: InlineError(message: _eConfig ?? 'Chưa có cấu hình VN169', onRetry: () => _load()),
      );
    }
    final unit = asNum(cfg['unit']);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MiniTitle(
            'CẤU HÌNH${unit != null ? ' · ĐƠN VỊ ${fmtVnd(unit)} đ' : ''}',
            icon: Icons.tune_rounded,
          ),
          const Text(
            'Thang cược (bội số đơn vị)',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text),
          ),
          const SizedBox(height: 6),
          _buildField(
            controller: _stepsCtrl,
            hint: 'vd: 1, 2, 4, 8, 16',
            helper: 'Các mức cược cách nhau bởi dấu phẩy',
            keyboard: TextInputType.numberWithOptions(decimal: true),
          ),
          const SizedBox(height: 12),
          const Text(
            'Giới hạn & mục tiêu (VND)',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _buildField(
                  controller: _dayLossCtrl,
                  label: 'Lỗ tối đa / ngày',
                  suffix: 'đ',
                  keyboard: TextInputType.number,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildField(
                  controller: _hourLossCtrl,
                  label: 'Lỗ tối đa / giờ',
                  suffix: 'đ',
                  keyboard: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildField(
                  controller: _targetDayCtrl,
                  label: 'Mục tiêu lãi / ngày',
                  suffix: 'đ',
                  keyboard: TextInputType.number,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildField(
                  controller: _targetHourCtrl,
                  label: 'Mục tiêu lãi / giờ',
                  suffix: 'đ',
                  keyboard: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy || !_cfgDirty ? null : _resetConfigFields,
                  icon: const Icon(Icons.undo_rounded, size: 16),
                  label: const Text('Hoàn tác'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _saveConfig,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.green,
                    foregroundColor: const Color(0xFF04231A),
                  ),
                  icon: const Icon(Icons.save_rounded, size: 16),
                  label: const Text('Lưu cấu hình', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Cấu hình được engine đọc lại và áp dụng ngay, không khởi động lại, không mất bậc thang đang leo.',
            style: TextStyle(fontSize: 11, color: AppColors.muted, height: 1.35),
          ),
        ],
      ),
    );
  }

  Widget _buildField({
    required TextEditingController controller,
    String? label,
    String? hint,
    String? helper,
    String? suffix,
    TextInputType? keyboard,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.border),
    );
    return TextField(
      controller: controller,
      enabled: !_busy,
      keyboardType: keyboard,
      onChanged: (_) {
        if (!_cfgDirty) setState(() => _cfgDirty = true);
      },
      style: const TextStyle(fontSize: 14, color: AppColors.text, fontFamily: 'monospace'),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 12, color: AppColors.muted),
        hintText: hint,
        hintStyle: const TextStyle(color: AppColors.muted, fontFamily: 'monospace'),
        helperText: helper,
        helperStyle: const TextStyle(fontSize: 11, color: AppColors.muted),
        suffixText: suffix,
        suffixStyle: const TextStyle(fontSize: 12, color: AppColors.muted),
        isDense: true,
        filled: true,
        fillColor: AppColors.bg,
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(borderSide: const BorderSide(color: AppColors.green)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
    );
  }

  Widget _buildSignalsCard() {
    final s = _signals;
    if (s == null) {
      return SectionCard(
        child: InlineError(message: _eSignals ?? 'Chưa có dữ liệu tín hiệu', onRetry: () => _load()),
      );
    }
    final status = s['status']?.toString() ?? '—';
    final connected = status == 'connected';
    final target = asMap(s['target']);
    final last = asMap(s['last_result']);
    final events = asList(s['events']);
    final current = s['current'];
    final nextPeriod = s['next_period'];
    final lastOutcome = last['outcome']?.toString();

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: MiniTitle('TÍN HIỆU', icon: Icons.sensors_rounded)),
              Pill(
                text: connected ? 'Đã kết nối' : status,
                color: connected ? AppColors.green : AppColors.orange,
                icon: connected ? Icons.wifi_rounded : Icons.wifi_off_rounded,
              ),
            ],
          ),
          KeyValueRow(label: 'Kênh', value: '${target['name'] ?? '—'}'),
          if (current != null) KeyValueRow(label: 'Tín hiệu hiện tại', value: _brief(current)),
          if (nextPeriod != null) KeyValueRow(label: 'Kỳ kế tiếp', value: _brief(nextPeriod)),
          KeyValueRow(
            label: 'Kết quả gần nhất',
            value: last.isEmpty
                ? '—'
                : 'Kỳ ${last['period'] ?? ''} · ${last['value'] ?? ''} (${fmtClock(last['date'])})',
            valueColor: lastOutcome == 'THẮNG'
                ? AppColors.green
                : (lastOutcome == 'THUA' ? AppColors.red : AppColors.muted),
            trailing: lastOutcome == null
                ? null
                : Pill(
                    text: lastOutcome,
                    color: lastOutcome == 'THẮNG' ? AppColors.green : AppColors.red,
                  ),
          ),
          if (events.isNotEmpty) ...[
            const SizedBox(height: 10),
            const MiniTitle('KẾT QUẢ GẦN NHẤT'),
            ...events.take(20).map((e) {
              final m = asMap(e);
              final outcome = m['outcome']?.toString() ?? '';
              final value = m['value']?.toString() ?? '';
              final isResult = m['type'] == null || m['type'] == 'result';
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 3.5),
                child: Row(
                  children: [
                    SizedBox(
                      width: 44,
                      child: Text(
                        fmtClock(m['date']),
                        style: const TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ),
                    SizedBox(
                      width: 46,
                      child: Text(
                        '${m['period'] ?? ''}',
                        style: const TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        isResult
                            ? value
                            : '${m['type'] ?? ''}${m['side'] != null ? ' · ${m['side']}' : ''}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: value == 'LỚN'
                              ? AppColors.red
                              : (value == 'NHỎ' ? AppColors.blue : AppColors.text),
                        ),
                      ),
                    ),
                    if (outcome.isNotEmpty)
                      Text(
                        outcome,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: outcome == 'THẮNG' ? AppColors.green : AppColors.red,
                        ),
                      ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildRiskCard() {
    final r = _risk;
    if (r == null) {
      return SectionCard(
        child: InlineError(message: _eRisk ?? 'Chưa có dữ liệu rủi ro', onRetry: () => _load()),
      );
    }
    final steps = asList(r['steps']);
    final unit = asNum(r['unit']);
    final open = asMap(r['openStreak']);
    final sim = asMap(r['simulation']);
    final simAi = r['simulationAi'] == null ? null : asMap(r['simulationAi']);
    final sim24 = asMap(r['simulation24h']);

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MiniTitle('RỦI RO & MÔ PHỎNG · ${r['date'] ?? ''}', icon: Icons.shield_outlined),
          StatGrid(
            columns: 3,
            children: [
              StatTile(label: 'Kết quả hôm nay', value: fmtNum(asNum(r['results']), maxFrac: 0)),
              StatTile(label: 'Thắng', value: fmtNum(asNum(r['wins']), maxFrac: 0), valueColor: AppColors.green),
              StatTile(label: 'Thua', value: fmtNum(asNum(r['losses']), maxFrac: 0), valueColor: AppColors.red),
              StatTile(label: 'Chuỗi thua hiện tại', value: fmtNum(asNum(r['streakCount']), maxFrac: 0)),
              StatTile(label: 'Chuỗi thua dài nhất', value: fmtNum(asNum(r['longest']), maxFrac: 0)),
              StatTile(label: 'Độ dài TB', value: fmtNum(asNum(r['avgLen']), maxFrac: 2)),
              StatTile(label: 'Khoảng cách TB', value: fmtNum(asNum(r['avgGap']), maxFrac: 2)),
              StatTile(
                label: 'Lỗ giả định tối đa',
                value: fmtVnd(asNum(r['totalHypoLoss'])),
                valueColor: AppColors.orange,
              ),
              StatTile(label: 'Bậc thang', value: '${steps.length} bậc'),
            ],
          ),
          const SizedBox(height: 10),
          KeyValueRow(
            label: 'Thang cược',
            value: steps.isEmpty ? '—' : '${stepsToText(steps)} × ${unit == null ? '—' : fmtVnd(unit)} đ',
          ),
          if (open.isNotEmpty)
            KeyValueRow(
              label: 'Chuỗi thua đang mở',
              value: 'dài ${open['len'] ?? '—'} · lỗ ${fmtVnd(asNum(open['loss']))} đ'
                  '${open['start'] != null ? ' · từ ${fmtClock(open['start'])}' : ''}',
              valueColor: AppColors.orange,
            ),
          const SizedBox(height: 12),
          _simBlock('MÔ PHỎNG THANG HIỆN TẠI', sim, extra: 'endLevel'),
          if (simAi != null) ...[
            const SizedBox(height: 12),
            _simBlock('MÔ PHỎNG THEO AI', simAi, extra: 'endLevel'),
          ],
          if (sim24.isNotEmpty) ...[
            const SizedBox(height: 12),
            _simBlock(
              'MÔ PHỎNG 24H',
              sim24,
              extra: 'results',
              note: '${fmtTime(sim24['from'])} → ${fmtTime(sim24['to'])}',
            ),
          ],
        ],
      ),
    );
  }

  Widget _simBlock(String title, Map<String, dynamic> sim, {String? extra, String? note}) {
    if (sim.isEmpty) {
      return Text(title, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.muted));
    }
    final pnl = asNum(sim['pnl']);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: AppColors.muted),
                ),
              ),
              Text(
                '${fmtSignedVnd(pnl)} đ',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: _pnlColor(pnl),
                ),
              ),
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: 2),
            Text(note, style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
          ],
          const SizedBox(height: 8),
          StatGrid(
            columns: 4,
            spacing: 8,
            runSpacing: 10,
            children: [
              StatTile(label: 'Lệnh', value: fmtNum(asNum(sim['bets']), maxFrac: 0)),
              StatTile(label: 'Thắng', value: fmtNum(asNum(sim['wins']), maxFrac: 0), valueColor: AppColors.green),
              StatTile(label: 'Thua', value: fmtNum(asNum(sim['losses']), maxFrac: 0), valueColor: AppColors.red),
              StatTile(label: 'Tổng cược', value: fmtVnd(asNum(sim['staked']))),
              StatTile(
                label: 'Drawdown',
                value: fmtVnd(asNum(sim['maxDrawdown'])),
                valueColor: (asNum(sim['maxDrawdown']) ?? 0) > 0 ? AppColors.orange : null,
              ),
              StatTile(label: 'Bỏ qua', value: fmtNum(asNum(sim['skipped']), maxFrac: 0)),
              StatTile(label: 'Tạm dừng', value: fmtNum(asNum(sim['pauses']), maxFrac: 0)),
              StatTile(
                label: extra == 'results' ? 'Kết quả' : 'Bậc cuối',
                value: fmtNum(asNum(sim[extra ?? 'endLevel']), maxFrac: extra == 'results' ? 0 : 2),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLogCard() {
    final log = _log;
    if (log == null) {
      return SectionCard(
        child: InlineError(message: _eLog ?? 'Chưa có log VN169', onRetry: () => _load()),
      );
    }
    final shown = asList(log['lines']).map((e) => e.toString()).toList().reversed.take(150).toList();
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const MiniTitle('LOG GẦN NHẤT (MỚI NHẤT Ở TRÊN)', icon: Icons.receipt_long_rounded),
          LogBox(shown.isEmpty ? '(chưa có log)' : shown.join('\n'), fontSize: 10, maxHeight: 300),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => _load(silent: true),
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Tải lại'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Grab {
  final Map<String, dynamic>? data;
  final String? error;
  const _Grab(this.data, this.error);
}

Color _pnlColor(num? v) {
  if (v == null || v == 0) return AppColors.text;
  return v > 0 ? AppColors.green : AppColors.red;
}

String _vndInput(num? v) {
  if (v == null) return '';
  return v.round().toString();
}

int? _parseVnd(String raw) {
  final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return null;
  return int.tryParse(digits);
}

String _brief(dynamic v) {
  if (v == null) return '—';
  return prettyJson(v).replaceAll('\n', '').replaceAll(RegExp(r'\s+'), ' ');
}
