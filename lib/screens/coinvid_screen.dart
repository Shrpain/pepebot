import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api_client.dart';
import '../core/app_settings.dart';
import '../core/formatters.dart';
import '../widgets/common.dart';

/// Quản lý 2 bot CoinVid: RG30S (bot.js) và RG1M (games_bot.js).
class CoinVidScreen extends StatefulWidget {
  final ApiClient api;
  final AppSettings settings;

  const CoinVidScreen({super.key, required this.api, required this.settings});

  @override
  State<CoinVidScreen> createState() => _CoinVidScreenState();
}

class _CoinVidScreenState extends State<CoinVidScreen> {
  Timer? _timer;
  bool _busy = false;
  bool _inFlight = false;
  DateTime? _updatedAt;
  int _tab = 0; // 0 = RG30S, 1 = RG1M

  Map<String, dynamic>? _bot;
  Map<String, dynamic>? _games;
  Map<String, dynamic>? _demo;
  String? _eBot;
  String? _eGames;
  String? _eDemo;

  final _botStepsCtrl = TextEditingController();
  final _gamesStepsCtrl = TextEditingController();
  bool _botStepsDirty = false;
  bool _gamesStepsDirty = false;
  bool _stepsInitialized = false;

  @override
  void initState() {
    super.initState();
    _load();
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant CoinVidScreen oldWidget) {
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
    _botStepsCtrl.dispose();
    _gamesStepsCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (_inFlight) return;
    _inFlight = true;
    final results = await Future.wait([
      _grab(widget.api.getCoinvidBot),
      _grab(widget.api.getCoinvidGames),
      _grab(widget.api.getCoinvidDemo),
    ]);
    _inFlight = false;
    if (!mounted) return;

    final bot = results[0].data;
    final games = results[1].data;

    // Đồng bộ ô nhập thang cược khi người dùng chưa sửa.
    final botSteps = bot?['steps'] ?? asMap(bot?['state'])['steps'];
    final gamesSteps = asMap(asMap(asMap(games?['state'])['games'])['RG1M'])['steps'];
    if (!_stepsInitialized || (!_botStepsDirty && botSteps != null)) {
      final txt = stepsToText(botSteps);
      if (txt != _botStepsCtrl.text && !_botStepsDirty) _botStepsCtrl.text = txt;
    }
    if (!_stepsInitialized || (!_gamesStepsDirty && gamesSteps != null)) {
      final txt = stepsToText(gamesSteps);
      if (txt != _gamesStepsCtrl.text && !_gamesStepsDirty) _gamesStepsCtrl.text = txt;
    }
    _stepsInitialized = true;

    setState(() {
      _bot = bot;
      _eBot = results[0].error;
      _games = games;
      _eGames = results[1].error;
      _demo = results[2].data;
      _eDemo = results[2].error;
      _updatedAt = DateTime.now();
    });
  }

  Future<_Grab> _grab(Future<Map<String, dynamic>> Function() fn) async {
    try {
      return _Grab(await fn(), null);
    } catch (e) {
      return _Grab(null, e.toString());
    }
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
  // RG30S
  // ---------------------------------------------------------------------------
  Map<String, dynamic> get _botState => asMap(_bot?['state']);
  Map<String, dynamic> get _botControl => asMap(_botState['control']);
  bool get _botEnabled => _botControl['enabled'] == true;
  bool get _botDry => _botControl['dryRun'] != false;

  Future<void> _setBotEnabled(bool v) async {
    if (v && !_botDry) {
      final ok = await confirmAction(
        context,
        title: 'Bật RG30S ở chế độ CHẠY THẬT?',
        message: 'Bot sẽ bắt đầu đặt cược bằng tiền thật theo thang cược hiện tại.',
        confirmLabel: 'Bật chạy thật',
        danger: true,
      );
      if (!ok) return;
    }
    await _act(
      v ? 'Đã bật RG30S' : 'Đã tắt RG30S (chờ lệnh kế tiếp)',
      () => widget.api.setCoinvidBot({'enabled': v}),
    );
  }

  Future<void> _setBotDry(bool dry) async {
    if (!dry) {
      final ok = await confirmAction(
        context,
        title: 'Chuyển RG30S sang CHẠY THẬT?',
        message: 'Bot sẽ đặt cược bằng tiền thật (số dư hiện tại: ${fmtUsdt(asNum(_botState['balance']))}).',
        confirmLabel: 'Dùng tiền thật',
        danger: true,
      );
      if (!ok) return;
    }
    await _act(
      dry ? 'RG30S chuyển sang chạy thử (dry-run)' : 'RG30S chuyển sang chạy thật',
      () => widget.api.setCoinvidBot({'dryRun': dry}),
    );
  }

  Future<void> _saveBotSteps() async {
    List<double> steps;
    try {
      steps = parseStepsText(_botStepsCtrl.text);
    } on FormatException catch (e) {
      showAppSnack(context, 'Thang cược không hợp lệ: ${e.message}', error: true);
      return;
    }
    await _act('Đã lưu thang cược RG30S', () async {
      final r = await widget.api.setCoinvidBot({'steps': steps});
      _botStepsDirty = false;
      return r;
    });
  }

  Future<void> _botAccount(String action) async {
    if (action == 'logout') {
      final ok = await confirmAction(
        context,
        title: 'Đăng xuất tài khoản CoinVid?',
        message: 'Bot sẽ đăng xuất khỏi sàn và tạm dừng đặt cược cho tới khi đăng nhập lại.',
        confirmLabel: 'Đăng xuất',
        danger: true,
      );
      if (!ok) return;
    }
    await _act(
      action == 'login' ? 'Đã gửi lệnh đăng nhập' : 'Đã gửi lệnh đăng xuất',
      () => widget.api.setCoinvidBot({'cmd': action}),
    );
  }

  // ---------------------------------------------------------------------------
  // RG1M
  // ---------------------------------------------------------------------------
  Map<String, dynamic> get _gamesState => asMap(_games?['state']);
  Map<String, dynamic> get _rg1m => asMap(asMap(_gamesState['games'])['RG1M']);
  Map<String, dynamic> get _rg1mControl => asMap(_rg1m['control']);
  bool get _rg1mEnabled => _rg1mControl['enabled'] == true;
  bool get _rg1mDry => _rg1mControl['dryRun'] != false;

  Future<void> _setRg1mEnabled(bool v) async {
    if (v && !_rg1mDry) {
      final ok = await confirmAction(
        context,
        title: 'Bật RG1M ở chế độ CHẠY THẬT?',
        message: 'Bot sẽ bắt đầu đặt cược bằng tiền thật theo thang cược hiện tại.',
        confirmLabel: 'Bật chạy thật',
        danger: true,
      );
      if (!ok) return;
    }
    await _act(
      v ? 'Đã bật RG1M' : 'Đã tắt RG1M (chờ lệnh kế tiếp)',
      () => widget.api.setCoinvidGames({'game': 'RG1M', 'enabled': v}),
    );
  }

  Future<void> _setRg1mDry(bool dry) async {
    if (!dry) {
      final ok = await confirmAction(
        context,
        title: 'Chuyển RG1M sang CHẠY THẬT?',
        message: 'Bot sẽ đặt cược bằng tiền thật (số dư hiện tại: ${fmtUsdt(asNum(_gamesState['balance']))}).',
        confirmLabel: 'Dùng tiền thật',
        danger: true,
      );
      if (!ok) return;
    }
    await _act(
      dry ? 'RG1M chuyển sang chạy thử (dry-run)' : 'RG1M chuyển sang chạy thật',
      () => widget.api.setCoinvidGames({'game': 'RG1M', 'dryRun': dry}),
    );
  }

  Future<void> _saveRg1mSteps() async {
    List<double> steps;
    try {
      steps = parseStepsText(_gamesStepsCtrl.text);
    } on FormatException catch (e) {
      showAppSnack(context, 'Thang cược không hợp lệ: ${e.message}', error: true);
      return;
    }
    await _act('Đã lưu thang cược RG1M', () async {
      final r = await widget.api.setCoinvidGames({'game': 'RG1M', 'steps': steps});
      _gamesStepsDirty = false;
      return r;
    });
  }

  // ---------------------------------------------------------------------------
  // Demo
  // ---------------------------------------------------------------------------
  Future<void> _showResetDemoDialog() async {
    final demoMap = asMap(_demo?['demo']);
    final cur = asNum(demoMap['balance']) ?? asNum(asMap(_botState['demo'])['balance']) ?? 10;
    final ctrl = TextEditingController(text: fmtNum(cur, maxFrac: 2));
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: AppColors.cardAlt,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Đặt lại ví demo CoinVid', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Số dư demo sẽ được đặt lại về giá trị mới (0 < số dư ≤ 100000).',
                style: TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.4),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Số dư demo mới',
                  suffixText: 'USDT',
                  errorText: error,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Huỷ', style: TextStyle(color: AppColors.muted)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.green, foregroundColor: const Color(0xFF04231A)),
              onPressed: () {
                final v = double.tryParse(ctrl.text.trim().replaceAll(',', '.'));
                if (v == null || !v.isFinite || v <= 0 || v > 100000) {
                  setD(() => error = 'Nhập số từ 0 đến 100000');
                  return;
                }
                Navigator.of(ctx).pop(true);
              },
              child: const Text('Đặt lại', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      final v = double.tryParse(ctrl.text.trim().replaceAll(',', '.'));
      if (v != null) {
        await _act('Đã đặt lại ví demo về ${fmtNum(v)} USDT', () => widget.api.resetCoinvidDemo(v));
      }
    }
    ctrl.dispose();
  }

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
            title: 'CoinVid',
            subtitle: _updatedAt == null ? 'Đang tải…' : 'Cập nhật lúc ${fmtTime(_updatedAt)}',
            actions: [
              IconButton(
                tooltip: 'Làm mới',
                onPressed: () => _load(),
                icon: const Icon(Icons.refresh_rounded, color: AppColors.muted),
              ),
            ],
          ),
          SegmentedChoice<int>(
            options: const [
              (value: 0, label: 'RG30S · 30 giây'),
              (value: 1, label: 'RG1M · 1 phút'),
            ],
            selected: _tab,
            onChanged: (v) => setState(() => _tab = v),
          ),
          const SizedBox(height: 14),
          if (_busy) ...[
            const LineBar(value: null, color: AppColors.green),
            const SizedBox(height: 12),
          ],
          if (_tab == 0) ..._buildRg30s() else ..._buildRg1m(),
          _buildDemoCard(),
        ],
      ),
    );
  }

  List<Widget> _buildRg30s() {
    final data = _bot;
    if (data == null) {
      return [
        SectionCard(
          child: InlineError(message: _eBot ?? 'Chưa có dữ liệu RG30S', onRetry: () => _load()),
        ),
      ];
    }
    final st = _botState;
    final enabled = _botEnabled;
    final dry = _botDry;
    final balance = asNum(st['balance']);
    final dayPnl = asNum(asMap(st['dayPnl'])['pnl']);
    final hourPnl = asNum(asMap(st['hourPnl'])['pnl']);
    final pending = asList(st['pending']);
    final nextBet = st['nextBet'];
    final lossStreak = asNum(st['lossStreak']) ?? 0;
    final streakPause = st['streakPause'];
    final lastError = st['lastError'];
    final loggedIn = st['loggedIn'] == true;
    final loggedOut = st['loggedOut'] == true;
    final authUser = st['authUser'];
    final updatedAt = st['updatedAt'];
    final demo = asMap(st['demo']);
    final loggedSteps = asList(data['steps']);
    final log = asList(data['log']).map((e) => e.toString()).toList().reversed.take(60).toList();
    final logText = log.isEmpty ? '(chưa có log)' : log.join('\n');

    return [
      // Điều khiển
      SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Điều khiển RG30S',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.text),
                  ),
                ),
                ModePill(enabled: enabled, dryRun: dry),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Đỏ / Xanh · 30 giây · bot.js',
              style: TextStyle(fontSize: 11.5, color: AppColors.muted),
            ),
            const SizedBox(height: 8),
            ToggleRow(
              title: 'Bật bot',
              subtitle: enabled ? 'Bot đang nhận lệnh đặt cược' : 'Bot đang tạm dừng',
              value: enabled,
              onChanged: _busy ? null : _setBotEnabled,
            ),
            ToggleRow(
              title: 'Chạy thử (dry-run)',
              subtitle: dry
                  ? 'Chỉ mô phỏng, không đặt cược thật'
                  : 'ĐANG ĐẶT CƯỢC BẰNG TIỀN THẬT',
              value: dry,
              onChanged: _busy ? null : _setBotDry,
            ),
            if (lastError != null) ...[
              const SizedBox(height: 8),
              InfoBanner(text: 'Lỗi gần nhất: $lastError', color: AppColors.red, icon: Icons.warning_amber_rounded),
            ],
            if (streakPause != null) ...[
              const SizedBox(height: 8),
              InfoBanner(
                text: 'Tạm nghỉ sau chuỗi thua: ${prettyJson(streakPause)}',
                color: AppColors.orange,
                icon: Icons.pause_circle_outline_rounded,
              ),
            ],
            if (loggedOut) ...[
              const SizedBox(height: 8),
              const InfoBanner(
                text: 'Bot đã đăng xuất — bấm "Đăng nhập lại" bên dưới để tiếp tục.',
                color: AppColors.orange,
                icon: Icons.logout_rounded,
              ),
            ],
          ],
        ),
      ),

      // Số liệu
      SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MiniTitle('SỐ LIỆU', icon: Icons.bar_chart_rounded),
            StatGrid(
              columns: 3,
              children: [
                StatTile(label: 'Số dư thật', value: fmtUsdt(balance), valueColor: AppColors.green),
                StatTile(
                  label: 'Lãi ngày',
                  value: fmtSigned(dayPnl),
                  valueColor: _pnlColor(dayPnl),
                  sub: '${asMap(st['dayPnl'])['key'] ?? ''}',
                ),
                StatTile(
                  label: 'Lãi giờ',
                  value: fmtSigned(hourPnl),
                  valueColor: _pnlColor(hourPnl),
                  sub: '${asMap(st['hourPnl'])['key'] ?? ''}'.replaceAll('T', ' · '),
                ),
                StatTile(label: 'Ví demo', value: fmtNum(asNum(demo['balance'])), sub: 'lãi ${fmtSigned(asNum(demo['pnl']))}'),
                StatTile(label: 'Chuỗi thua', value: fmtNum(lossStreak, maxFrac: 0)),
                StatTile(
                  label: 'Lệnh chờ',
                  value: '${pending.length}',
                  sub: pending.isEmpty ? null : prettyJson(pending).replaceAll('\n', '').replaceAll(' ', ''),
                ),
              ],
            ),
            const SizedBox(height: 12),
            KeyValueRow(label: 'Bước kế tiếp', value: nextBet == null ? '—' : prettyJson(nextBet).replaceAll('\n', '').replaceAll(' ', '')),
            KeyValueRow(label: 'Thang đang chạy', value: stepsToText(loggedSteps)),
            KeyValueRow(
              label: 'Tài khoản',
              value: authUser == null ? '—' : '$authUser',
              valueColor: loggedIn ? AppColors.text : AppColors.orange,
              trailing: Pill(
                text: loggedOut ? 'Đã thoát' : (loggedIn ? 'Đã đăng nhập' : 'Chưa rõ'),
                color: loggedOut ? AppColors.red : (loggedIn ? AppColors.green : AppColors.muted),
              ),
            ),
            KeyValueRow(label: 'Cập nhật state', value: fmtTime(updatedAt)),
          ],
        ),
      ),

      // Thang cược
      SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MiniTitle('THANG CƯỢC (USDT)', icon: Icons.stairs_rounded),
            TextField(
              controller: _botStepsCtrl,
              enabled: !_busy,
              onChanged: (_) => _botStepsDirty = true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(fontSize: 14, color: AppColors.text, fontFamily: 'monospace'),
              decoration: InputDecoration(
                hintText: 'vd: 0.1, 0.2, 0.3, 0.6, 1.2',
                hintStyle: const TextStyle(color: AppColors.muted, fontFamily: 'monospace'),
                helperText: 'Nhập các mức cược cách nhau bởi dấu phẩy. Bot áp dụng ngay, không cần khởi động lại.',
                helperStyle: const TextStyle(fontSize: 11, color: AppColors.muted),
                helperMaxLines: 2,
                filled: true,
                fillColor: AppColors.bg,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.green)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy || !_botStepsDirty
                        ? null
                        : () {
                            setState(() {
                              _botStepsDirty = false;
                              _botStepsCtrl.text = stepsToText(loggedSteps);
                            });
                          },
                    icon: const Icon(Icons.undo_rounded, size: 16),
                    label: const Text('Hoàn tác'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _saveBotSteps,
                    style: FilledButton.styleFrom(backgroundColor: AppColors.green, foregroundColor: const Color(0xFF04231A)),
                    icon: const Icon(Icons.save_rounded, size: 16),
                    label: const Text('Lưu thang', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),

      // Tài khoản
      SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MiniTitle('TÀI KHOẢN SÀN', icon: Icons.manage_accounts_rounded),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => _botAccount('login'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.blue.withValues(alpha: 0.18),
                      foregroundColor: AppColors.blue,
                    ),
                    icon: const Icon(Icons.login_rounded, size: 17),
                    label: const Text('Đăng nhập lại', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => _botAccount('logout'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.red.withValues(alpha: 0.16),
                      foregroundColor: AppColors.red,
                    ),
                    icon: const Icon(Icons.logout_rounded, size: 17),
                    label: const Text('Đăng xuất', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Lệnh được ghi vào bot_state.json và bot thực hiện ở vòng lặp kế tiếp (vài giây).',
              style: TextStyle(fontSize: 11, color: AppColors.muted, height: 1.35),
            ),
          ],
        ),
      ),

      // Log
      SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MiniTitle('LOG GẦN NHẤT (MỚI NHẤT Ở TRÊN)', icon: Icons.receipt_long_rounded),
            LogBox(logText, fontSize: 10.5, maxHeight: 280),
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
      ),
    ];
  }

  List<Widget> _buildRg1m() {
    final data = _games;
    if (data == null) {
      return [
        SectionCard(
          child: InlineError(message: _eGames ?? 'Chưa có dữ liệu RG1M', onRetry: () => _load()),
        ),
      ];
    }
    final st = _gamesState;
    final game = _rg1m;
    final enabled = _rg1mEnabled;
    final dry = _rg1mDry;
    final balance = asNum(st['balance']);
    final stats = asMap(game['stats']);
    final dayPnl = asNum(asMap(game['dayPnl'])['pnl']);
    final hourPnl = asNum(asMap(game['hourPnl'])['pnl']);
    final lossStreak = asNum(game['lossStreak']) ?? 0;
    final stepIndex = asNum(game['stepIndex']) ?? 0;
    final lastOutcome = game['lastOutcome'];
    final lastBet = game['lastBet'];
    final nextBet = game['nextBet'];
    final pending = asList(game['pending']);
    final limitPause = game['limitPause'];
    final streakPause = game['streakPause'];
    final lastError = game['lastError'] ?? st['lastError'];
    final pausedByLogout = st['pausedByLogout'] == true;
    final loggedIn = st['loggedIn'] == true;
    final authUser = st['authUser'];
    final demo = asMap(st['demo']);
    final log = asList(data['log']).map((e) => e.toString()).toList().reversed.take(60).toList();
    final logText = log.isEmpty ? '(chưa có log)' : log.join('\n');

    return [
      SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Điều khiển RG1M',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.text),
                  ),
                ),
                ModePill(enabled: enabled, dryRun: dry),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Đỏ / Xanh · 1 phút · games_bot.js',
              style: TextStyle(fontSize: 11.5, color: AppColors.muted),
            ),
            const SizedBox(height: 8),
            ToggleRow(
              title: 'Bật bot',
              subtitle: enabled ? 'Bot đang nhận lệnh đặt cược' : 'Bot đang tạm dừng',
              value: enabled,
              onChanged: _busy ? null : _setRg1mEnabled,
            ),
            ToggleRow(
              title: 'Chạy thử (dry-run)',
              subtitle: dry ? 'Chỉ mô phỏng, không đặt cược thật' : 'ĐANG ĐẶT CƯỢC BẰNG TIỀN THẬT',
              value: dry,
              onChanged: _busy ? null : _setRg1mDry,
            ),
            if (lastError != null) ...[
              const SizedBox(height: 8),
              InfoBanner(text: 'Lỗi gần nhất: $lastError', color: AppColors.red, icon: Icons.warning_amber_rounded),
            ],
            if (limitPause != null) ...[
              const SizedBox(height: 8),
              InfoBanner(
                text: 'Tạm dừng do chạm giới hạn: ${prettyJson(limitPause).replaceAll('\n', ' ')}',
                color: AppColors.orange,
                icon: Icons.speed_rounded,
              ),
            ],
            if (streakPause != null) ...[
              const SizedBox(height: 8),
              InfoBanner(
                text: 'Tạm nghỉ sau chuỗi thua: ${prettyJson(streakPause).replaceAll('\n', ' ')}',
                color: AppColors.orange,
                icon: Icons.pause_circle_outline_rounded,
              ),
            ],
            if (pausedByLogout || !loggedIn) ...[
              const SizedBox(height: 8),
              InfoBanner(
                text: pausedByLogout
                    ? 'RG1M dùng chung phiên đăng nhập với RG30S và đang tạm dừng vì tài khoản đã đăng xuất.'
                    : 'Phiên đăng nhập CoinVid chưa sẵn sàng (dùng chung với RG30S).',
                color: AppColors.orange,
                icon: Icons.logout_rounded,
              ),
            ],
          ],
        ),
      ),

      SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MiniTitle('SỐ LIỆU', icon: Icons.bar_chart_rounded),
            StatGrid(
              columns: 3,
              children: [
                StatTile(label: 'Số dư thật', value: fmtUsdt(balance), valueColor: AppColors.green),
                StatTile(
                  label: 'Lãi ngày',
                  value: fmtSigned(dayPnl),
                  valueColor: _pnlColor(dayPnl),
                  sub: '${asMap(game['dayPnl'])['key'] ?? ''}',
                ),
                StatTile(
                  label: 'Lãi giờ',
                  value: fmtSigned(hourPnl),
                  valueColor: _pnlColor(hourPnl),
                  sub: '${asMap(game['hourPnl'])['key'] ?? ''}'.replaceAll('T', ' · '),
                ),
                StatTile(label: 'Thắng', value: fmtNum(asNum(stats['wins']), maxFrac: 0), valueColor: AppColors.green),
                StatTile(label: 'Thua', value: fmtNum(asNum(stats['losses']), maxFrac: 0), valueColor: AppColors.red),
                StatTile(label: 'Tổng cược', value: '${fmtNum(asNum(stats['bets']), maxFrac: 0)} lệnh', sub: 'lãi ${fmtSigned(asNum(stats['pnl']))}'),
                StatTile(label: 'Chuỗi thua', value: fmtNum(lossStreak, maxFrac: 0)),
                StatTile(label: 'Bậc hiện tại', value: '${stepIndex.toInt() + 1}'),
                StatTile(label: 'Lệnh chờ', value: '${pending.length}'),
              ],
            ),
            const SizedBox(height: 12),
            KeyValueRow(
              label: 'Kết quả gần nhất',
              value: lastOutcome?.toString() ?? '—',
              valueColor: lastOutcome == 'THẮNG'
                  ? AppColors.green
                  : (lastOutcome == 'THUA' ? AppColors.red : AppColors.muted),
            ),
            KeyValueRow(label: 'Cược gần nhất', value: _brief(lastBet)),
            KeyValueRow(label: 'Cược kế tiếp', value: _brief(nextBet)),
            KeyValueRow(label: 'Thang đang chạy', value: stepsToText(game['steps'])),
            KeyValueRow(
              label: 'Tài khoản',
              value: authUser == null ? '—' : '$authUser',
              trailing: Pill(
                text: loggedIn ? 'Đã đăng nhập' : 'Chưa đăng nhập',
                color: loggedIn ? AppColors.green : AppColors.orange,
              ),
            ),
            KeyValueRow(label: 'Demo', value: '${fmtNum(asNum(demo['balance']))} USDT · ${fmtNum(asNum(demo['bets']), maxFrac: 0)} lệnh'),
            KeyValueRow(label: 'Cập nhật state', value: fmtTime(st['updatedAt'])),
          ],
        ),
      ),

      SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MiniTitle('THANG CƯỢC (USDT)', icon: Icons.stairs_rounded),
            TextField(
              controller: _gamesStepsCtrl,
              enabled: !_busy,
              onChanged: (_) => _gamesStepsDirty = true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(fontSize: 14, color: AppColors.text, fontFamily: 'monospace'),
              decoration: InputDecoration(
                hintText: 'vd: 0.01, 0.03, 0.06',
                hintStyle: const TextStyle(color: AppColors.muted, fontFamily: 'monospace'),
                helperText: 'Các mức cược cách nhau bởi dấu phẩy. Áp dụng ngay cho ván kế tiếp.',
                helperStyle: const TextStyle(fontSize: 11, color: AppColors.muted),
                helperMaxLines: 2,
                filled: true,
                fillColor: AppColors.bg,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.green)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy || !_gamesStepsDirty
                        ? null
                        : () {
                            setState(() {
                              _gamesStepsDirty = false;
                              _gamesStepsCtrl.text = stepsToText(game['steps']);
                            });
                          },
                    icon: const Icon(Icons.undo_rounded, size: 16),
                    label: const Text('Hoàn tác'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _saveRg1mSteps,
                    style: FilledButton.styleFrom(backgroundColor: AppColors.green, foregroundColor: const Color(0xFF04231A)),
                    icon: const Icon(Icons.save_rounded, size: 16),
                    label: const Text('Lưu thang', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),

      SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MiniTitle('LOG GẦN NHẤT (MỚI NHẤT Ở TRÊN)', icon: Icons.receipt_long_rounded),
            LogBox(logText, fontSize: 10.5, maxHeight: 280),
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
      ),
    ];
  }

  Widget _buildDemoCard() {
    final demo = asMap(_demo?['demo']).isNotEmpty ? asMap(_demo?['demo']) : asMap(asMap(_botState['demo']));
    final history = asList(demo['history']);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: MiniTitle('VÍ DEMO COINVID (DÙNG CHUNG)', icon: Icons.savings_rounded)),
              IconButton(
                tooltip: 'Đặt lại ví demo',
                onPressed: _busy ? null : _showResetDemoDialog,
                icon: const Icon(Icons.restart_alt_rounded, color: AppColors.orange),
              ),
            ],
          ),
          if (_demo == null && _eDemo != null)
            InlineError(message: _eDemo!, onRetry: () => _load())
          else ...[
            StatGrid(
              columns: 3,
              children: [
                StatTile(label: 'Số dư demo', value: fmtNum(asNum(demo['balance'])), valueColor: AppColors.orange),
                StatTile(label: 'Vốn ban đầu', value: fmtNum(asNum(demo['initial']))),
                StatTile(
                  label: 'Lãi/lỗ demo',
                  value: fmtSigned(asNum(demo['pnl'])),
                  valueColor: _pnlColor(asNum(demo['pnl'])),
                ),
                StatTile(label: 'Lệnh demo', value: fmtNum(asNum(demo['bets']), maxFrac: 0)),
                StatTile(label: 'Thắng', value: fmtNum(asNum(demo['wins']), maxFrac: 0), valueColor: AppColors.green),
                StatTile(label: 'Thua', value: fmtNum(asNum(demo['losses']), maxFrac: 0), valueColor: AppColors.red),
              ],
            ),
            if (history.isNotEmpty) ...[
              const SizedBox(height: 12),
              const MiniTitle('LỊCH SỬ DEMO GẦN NHẤT'),
              ...history.take(10).map((h) {
                final m = asMap(h);
                final status = m['status']?.toString() ?? '';
                final pending = status == 'pending';
                final win = status == 'win';
                final statusText = pending
                    ? 'ĐANG CHỜ'
                    : (win ? 'THẮNG' : (status == 'lose' ? 'THUA' : status.toUpperCase()));
                final statusColor = pending
                    ? AppColors.orange
                    : (win ? AppColors.green : AppColors.red);
                final pnl = asNum(m['pnl']);
                final result = m['result']?.toString();
                final subParts = <String>[
                  if (result != null && result.isNotEmpty) 'KQ: $result',
                  if (pnl != null) 'lãi ${fmtSigned(pnl)}',
                  if (m['balanceAfter'] != null) 'còn ${fmtNum(asNum(m['balanceAfter']))}',
                ];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${m['game'] ?? ''} · kỳ ${m['issue'] ?? ''} · ${m['label'] ?? ''} ${fmtNum(asNum(m['amount']))} USDT',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.text,
                              ),
                            ),
                            if (subParts.isNotEmpty)
                              Text(
                                subParts.join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, color: AppColors.muted),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        statusText,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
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

String _brief(dynamic v) {
  if (v == null) return '—';
  return prettyJson(v).replaceAll('\n', '').replaceAll(RegExp(r'\s+'), ' ');
}
