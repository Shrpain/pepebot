import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api_client.dart';
import '../core/app_settings.dart';
import '../core/formatters.dart';
import '../widgets/common.dart';

class _Fetch {
  final Map<String, dynamic>? data;
  final String? error;
  const _Fetch(this.data, this.error);
}

class DashboardScreen extends StatefulWidget {
  final ApiClient api;
  final AppSettings settings;
  final ValueChanged<int> onOpenTab;

  const DashboardScreen({
    super.key,
    required this.api,
    required this.settings,
    required this.onOpenTab,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  Timer? _timer;
  bool _loading = true;
  bool _inFlight = false;
  DateTime? _updatedAt;

  Map<String, dynamic>? _extra;
  Map<String, dynamic>? _status;
  Map<String, dynamic>? _rg30s;
  Map<String, dynamic>? _rg1m;
  Map<String, dynamic>? _rotation;
  bool _rotBusy = false;

  String? _eExtra;
  String? _eStatus;
  String? _eRg30s;
  String? _eRg1m;
  String? _eRotation;

  @override
  void initState() {
    super.initState();
    _load();
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings.refreshSec != widget.settings.refreshSec ||
        oldWidget.api.baseUrl != widget.api.baseUrl ||
        oldWidget.api.token != widget.api.token) {
      _startTimer();
      _load();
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
    super.dispose();
  }

  Future<_Fetch> _grab(Future<Map<String, dynamic>> Function() fn) async {
    try {
      return _Fetch(await fn(), null);
    } catch (e) {
      return _Fetch(null, e.toString());
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (_inFlight) return;
    _inFlight = true;
    if (!silent && mounted) setState(() => _loading = true);
    final results = await Future.wait([
      _grab(widget.api.getExtra),
      _grab(widget.api.getStatus),
      _grab(widget.api.getCoinvidBot),
      _grab(widget.api.getCoinvidGames),
      _grab(widget.api.getRotation),
    ]);
    _inFlight = false;
    if (!mounted) return;
    setState(() {
      _extra = results[0].data;
      _eExtra = results[0].error;
      _status = results[1].data;
      _eStatus = results[1].error;
      _rg30s = results[2].data;
      _eRg30s = results[2].error;
      _rg1m = results[3].data;
      _eRg1m = results[3].error;
      _rotation = results[4].data;
      _eRotation = results[4].error;
      _loading = false;
      _updatedAt = DateTime.now();
    });
  }

  Color _pnlColor(num? v) {
    if (v == null || v == 0) return AppColors.text;
    return v > 0 ? AppColors.green : AppColors.red;
  }

  Widget _botIcon(IconData icon, Color color) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Icon(icon, color: color, size: 21),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allFailed = _eStatus != null && _eRg30s != null && _eRg1m != null && _eExtra != null;
    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      color: AppColors.green,
      backgroundColor: AppColors.cardAlt,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          PageHeader(
            title: 'Tổng quan',
            subtitle: _updatedAt == null
                ? 'Đang kết nối máy chủ…'
                : 'Cập nhật lúc ${fmtTime(_updatedAt)}',
            actions: [
              IconButton(
                tooltip: 'Làm mới',
                onPressed: () => _load(),
                icon: const Icon(Icons.refresh_rounded, color: AppColors.muted),
              ),
            ],
          ),
          if (allFailed)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: InlineError(
                message:
                    'Không kết nối được API.\n${_eStatus ?? ''}\nKiểm tra URL tunnel / token trong tab Cài đặt.',
                onRetry: () => _load(),
              ),
            ),
          if (_updatedAt == null && _loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            _buildServerCard(),
            _buildRotationCard(),
            _buildRg30sCard(),
            _buildRg1mCard(),
            _buildVn169Card(),
            const SizedBox(height: 4),
            const Center(
              child: Text(
                'Chạm vào thẻ bot để mở trang điều khiển chi tiết',
                style: TextStyle(fontSize: 11.5, color: AppColors.muted),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Máy chủ
  // ---------------------------------------------------------------------------
  Widget _buildServerCard() {
    final extra = _extra;
    if (extra == null) {
      return SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _CardTitle(
              icon: Icons.dns_rounded,
              color: AppColors.teal,
              title: 'Máy chủ pepper-vps',
            ),
            const SizedBox(height: 10),
            InlineError(
              message: _eExtra ?? 'Chưa có dữ liệu máy chủ',
              onRetry: () => _load(),
            ),
          ],
        ),
      );
    }

    final host = asMap(extra['host']);
    final services = asMap(extra['services']);
    final processes = asMap(extra['processes']);
    final tunnelUrl = extra['tunnelUrl'] as String?;

    final memTotal = asNum(host['memTotal']) ?? 0;
    final memFree = asNum(host['memFree']) ?? 0;
    final memUsed = (memTotal - memFree).clamp(0, memTotal).toDouble();
    final memPct = memTotal > 0 ? memUsed / memTotal : 0.0;

    final diskTotal = asNum(host['diskTotal']) ?? 0;
    final diskFree = asNum(host['diskFree']) ?? 0;
    final diskUsed = (diskTotal - diskFree).clamp(0, diskTotal).toDouble();
    final diskPct = diskTotal > 0 ? diskUsed / diskTotal : 0.0;

    final load = asList(host['load'])
        .map((e) => fmtNum(asNum(e), maxFrac: 2))
        .join(' · ');

    const serviceLabels = <String, String>{
      'coinvid-bot': 'RG30S',
      'coinvid-games': 'RG1M',
      'vn169': 'VN169 engine',
      'vn169-api': 'API 8700',
      'vn169-signals': 'Signals 8701',
      'cloudflared-pepper': 'Tunnel',
    };

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _botIcon(Icons.dns_rounded, AppColors.teal),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Máy chủ · ${host['hostname'] ?? 'pepper-vps'}',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Uptime ${fmtUptime(asNum(host['uptimeSec']))} · ${host['cpus'] ?? '—'} CPU · load $load',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Pill(text: 'ONLINE', color: AppColors.green, icon: Icons.circle),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Text('RAM', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
              const Spacer(),
              Text(
                '${fmtBytes(memUsed)} / ${fmtBytes(memTotal)} (${(memPct * 100).round()}%)',
                style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
              ),
            ],
          ),
          const SizedBox(height: 5),
          LineBar(value: memPct, color: memPct > 0.85 ? AppColors.red : AppColors.teal),
          const SizedBox(height: 10),
          Row(
            children: [
              const Text('Ổ đĩa', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
              const Spacer(),
              Text(
                '${fmtBytes(diskUsed)} / ${fmtBytes(diskTotal)} (${(diskPct * 100).round()}%)',
                style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
              ),
            ],
          ),
          const SizedBox(height: 5),
          LineBar(value: diskPct, color: diskPct > 0.88 ? AppColors.red : AppColors.orange),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in serviceLabels.entries)
                Pill(
                  text: entry.value,
                  color: services[entry.key] == 'active' ? AppColors.green : AppColors.red,
                  icon: services[entry.key] == 'active'
                      ? Icons.check_circle_rounded
                      : Icons.cancel_rounded,
                ),
              Pill(
                text: 'HTNR farm',
                color: processes['htnrFarm'] == true ? AppColors.green : AppColors.muted,
                icon: Icons.smart_toy_outlined,
              ),
              Pill(
                text: 'NRO server',
                color: processes['nroServer'] == true ? AppColors.green : AppColors.muted,
                icon: Icons.dns_outlined,
              ),
            ],
          ),
          if (tunnelUrl != null && tunnelUrl.isNotEmpty) ...[
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                Clipboard.setData(ClipboardData(text: tunnelUrl));
                showAppSnack(context, 'Đã copy URL tunnel');
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    const Icon(Icons.link_rounded, size: 15, color: AppColors.teal),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tunnelUrl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5, color: AppColors.teal),
                      ),
                    ),
                    const Icon(Icons.copy_rounded, size: 14, color: AppColors.muted),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Xoay vòng bot
  // ---------------------------------------------------------------------------
  String _rotBotLabel(String bot) {
    switch (bot) {
      case 'RG30S':
        return 'CoinVid RG30S';
      case 'RG1M':
        return 'CoinVid RG1M';
      case 'VN169':
        return 'VN169';
      default:
        return bot;
    }
  }

  String _rotTargetUnit(String bot) => bot == 'VN169' ? 'đ' : 'USDT';

  String _fmtRotTarget(String bot, dynamic raw) {
    final v = asNum(raw);
    if (v == null) return '—';
    return bot == 'VN169' ? '${fmtVnd(v)} đ' : '${fmtNum(v, maxFrac: 4)} USDT';
  }

  String _fmtRotPnl(String bot, num? v) {
    if (v == null) return '—';
    return bot == 'VN169' ? '${fmtSignedVnd(v)} đ' : '${fmtSigned(v, maxFrac: 4)} USDT';
  }

  Widget _rotationModePill(Map<String, dynamic> info) {
    final dry = info['dryRun'] != false;
    return Pill(
      text: dry ? 'CHẠY THỬ' : 'CHẠY THẬT',
      color: dry ? AppColors.orange : AppColors.green,
      icon: dry ? Icons.science_outlined : Icons.bolt_rounded,
    );
  }

  Widget _buildRotationCard() {
    final rot = _rotation;
    if (rot == null) {
      return SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _CardTitle(
              icon: Icons.autorenew_rounded,
              color: AppColors.teal,
              title: 'Xoay vòng bot',
              subtitle: 'RG30S → RG1M → VN169',
            ),
            const SizedBox(height: 10),
            InlineError(
              message: _eRotation ?? 'Chưa có dữ liệu xoay vòng',
              onRetry: () => _load(),
            ),
          ],
        ),
      );
    }
    final enabled = rot['enabled'] == true;
    final order = asList(rot['order']).map((e) => e.toString()).toList();
    final bots = asMap(rot['bots']);
    final targets = asMap(rot['targets']);
    final active = rot['active']?.toString();
    final history = asList(rot['history']);
    final realInOrder = order.where((b) => asMap(bots[b])['dryRun'] == false).toList();

    return SectionCard(
      borderColor: enabled ? AppColors.teal.withValues(alpha: 0.55) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _botIcon(Icons.autorenew_rounded, AppColors.teal),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Xoay vòng bot',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      order.isEmpty ? 'Chưa chọn bot' : order.map(_rotBotLabel).join('  →  '),
                      style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (_rotBusy)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                Switch(
                  value: enabled,
                  onChanged: (v) {
                    _setRotationEnabled(v);
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (realInOrder.isNotEmpty) ...[
            InfoBanner(
              text:
                  'Có bot CHẠY THẬT trong vòng xoay: ${realInOrder.map(_rotBotLabel).join(', ')}. '
                  'Xoay chỉ bật/tắt bot, giữ nguyên chế độ tiền của từng bot.',
              color: AppColors.red,
              icon: Icons.warning_amber_rounded,
            ),
            const SizedBox(height: 10),
          ],
          if (!enabled) ...[
            const InfoBanner(
              text:
                  'Đang tắt. Bật xoay để bot đầu tiên chạy tới khi lãi lượt đạt target, rồi dừng và chuyển sang bot kế tiếp.',
              color: AppColors.teal,
              icon: Icons.info_outline_rounded,
            ),
            const SizedBox(height: 10),
          ] else ...[
            Row(
              children: [
                const Icon(Icons.play_circle_fill_rounded, size: 16, color: AppColors.teal),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Lượt hiện tại: ${active == null ? '—' : _rotBotLabel(active)}'
                    '${rot['turnStartedAt'] != null ? ' · bắt đầu ${fmtTime(rot['turnStartedAt'], sec: false)}' : ''}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.teal,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          for (final b in order)
            _rotationBotRow(
              b,
              asMap(bots[b]),
              targets[b],
              enabled && active == b,
              enabled,
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _rotBusy ? null : _showRotationConfig,
                  icon: const Icon(Icons.tune_rounded, size: 16),
                  label: const Text('Cấu hình xoay'),
                ),
              ),
              if (enabled) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _rotBusy ? null : _skipRotation,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.teal.withValues(alpha: 0.18),
                      foregroundColor: AppColors.teal,
                    ),
                    icon: const Icon(Icons.skip_next_rounded, size: 18),
                    label: const Text(
                      'Bỏ qua lượt',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (history.isNotEmpty) ...[
            const SizedBox(height: 14),
            const MiniTitle('LƯỢT GẦN ĐÂY'),
            ...history.take(3).map((h) {
              final m = asMap(h);
              final bot = m['bot']?.toString() ?? '';
              final pnl = asNum(m['pnl']);
              final mode = m['mode']?.toString() == 'real' ? 'thật' : 'demo';
              final reason = switch (m['reason']?.toString()) {
                'skip' => 'Bỏ qua',
                'order' => 'Đổi thứ tự',
                'enable' => 'Bắt đầu',
                _ => 'Đạt target',
              };
              final color = (pnl ?? 0) > 0
                  ? AppColors.green
                  : ((pnl ?? 0) < 0 ? AppColors.red : AppColors.muted);
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_rotBotLabel(bot)} · $reason · $mode',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_fmtRotPnl(bot, pnl)} · ${fmtTime(m['endedAt'], sec: false)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: color,
                        fontFeatures: const [FontFeature.tabularFigures()],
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

  Widget _rotationBotRow(
    String bot,
    Map<String, dynamic> info,
    dynamic targetRaw,
    bool active,
    bool rotationEnabled,
  ) {
    final target = targetRaw ?? info['target'];
    final pnl = asNum(info['turnPnl']);
    final progress = asNum(info['progress'])?.toDouble() ?? 0;
    final real = info['dryRun'] == false;
    final accent = real ? AppColors.green : AppColors.orange;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: active ? AppColors.teal.withValues(alpha: 0.08) : AppColors.cardAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: active ? AppColors.teal.withValues(alpha: 0.55) : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                active ? Icons.play_arrow_rounded : Icons.circle_outlined,
                size: 16,
                color: active ? AppColors.teal : AppColors.muted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _rotBotLabel(bot),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _rotationModePill(info),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: Text(
                  active
                      ? 'Lãi lượt ${_fmtRotPnl(bot, pnl)} / target ${_fmtRotTarget(bot, target)}'
                      : (rotationEnabled
                          ? 'Chờ lượt · target ${_fmtRotTarget(bot, target)}'
                          : 'Target ${_fmtRotTarget(bot, target)}'),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? AppColors.text : AppColors.muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (!active) ...[
                const SizedBox(width: 8),
                Pill(
                  text: info['enabled'] == true ? 'ĐANG BẬT' : 'TẮT',
                  color: info['enabled'] == true ? accent : AppColors.muted,
                  icon: Icons.circle,
                ),
              ],
            ],
          ),
          if (active) ...[
            const SizedBox(height: 6),
            LineBar(
              value: progress,
              color: real ? AppColors.green : AppColors.teal,
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _rotAct(
    String okMsg,
    Future<Map<String, dynamic>> Function(bool confirmReal) fn,
  ) async {
    if (_rotBusy) return;
    setState(() => _rotBusy = true);
    var ok = false;
    String? err;
    try {
      await fn(false);
      ok = true;
    } catch (e) {
      err = e.toString();
    }
    if (mounted) setState(() => _rotBusy = false);
    if (err != null && err.contains('real_mode_confirm_required')) {
      if (!mounted) return;
      final yes = await confirmAction(
        context,
        title: 'Có bot chạy thật trong vòng xoay',
        message:
            'Máy chủ báo có bot trong vòng xoay đang ở chế độ CHẠY THẬT (dùng tiền thật). Vẫn bật xoay?',
        confirmLabel: 'Vẫn bật',
        danger: true,
      );
      if (!yes) {
        err = null;
      } else {
        if (mounted) setState(() => _rotBusy = true);
        try {
          await fn(true);
          ok = true;
          err = null;
        } catch (e2) {
          err = e2.toString();
        }
        if (mounted) setState(() => _rotBusy = false);
      }
    }
    if (!mounted) return;
    if (err != null) {
      showAppSnack(context, err, error: true);
    } else if (ok) {
      showAppSnack(context, okMsg);
    }
    await _load(silent: true);
  }

  Future<void> _setRotationEnabled(bool v) async {
    final rot = _rotation;
    if (rot == null || _rotBusy) return;
    final order = asList(rot['order']).map((e) => e.toString()).toList();
    final bots = asMap(rot['bots']);
    final targets = asMap(rot['targets']);
    if (v) {
      if (order.isEmpty) {
        showAppSnack(context, 'Vòng xoay chưa có bot nào — bấm Cấu hình xoay', error: true);
        return;
      }
      final realBots = order.where((b) => asMap(bots[b])['dryRun'] == false).toList();
      final orderText = order
          .map((b) => '• ${_rotBotLabel(b)} — target ${_fmtRotTarget(b, targets[b])}')
          .join('\n');
      final ok = await confirmAction(
        context,
        title: 'Bật xoay vòng bot?',
        message:
            'Thứ tự chạy:\n$orderText\n\nXoay sẽ bật bot đầu tiên và tắt các bot còn lại trong vòng xoay. '
            'Mỗi bot dừng khi lãi lượt đạt target rồi chuyển sang bot kế tiếp; chế độ chạy thử / chạy thật của từng bot giữ nguyên.'
            '${realBots.isNotEmpty ? '\n\nCẢNH BÁO: ${realBots.map(_rotBotLabel).join(', ')} đang ở chế độ CHẠY THẬT (dùng tiền thật)!' : ''}',
        confirmLabel: 'Bật xoay',
        danger: realBots.isNotEmpty,
      );
      if (!ok) return;
      await _rotAct(
        'Đã bật xoay vòng bot',
        (confirmReal) => widget.api.setRotation({
          'enabled': true,
          if (confirmReal || realBots.isNotEmpty) 'confirmReal': true,
        }),
      );
    } else {
      final ok = await confirmAction(
        context,
        title: 'Tắt xoay vòng?',
        message:
            'Các bot sẽ giữ nguyên trạng thái bật/tắt hiện tại; anh có thể điều khiển tay từng bot như bình thường.',
        confirmLabel: 'Tắt xoay',
      );
      if (!ok) return;
      await _rotAct('Đã tắt xoay vòng', (_) => widget.api.setRotation({'enabled': false}));
    }
  }

  Future<void> _skipRotation() async {
    final ok = await confirmAction(
      context,
      title: 'Bỏ qua lượt hiện tại?',
      message: 'Bot đang chạy sẽ dừng và bot kế tiếp trong vòng xoay được bật ngay.',
      confirmLabel: 'Bỏ qua lượt',
    );
    if (!ok) return;
    await _rotAct('Đã chuyển sang bot kế tiếp', (_) => widget.api.skipRotation());
  }

  double? _parseRotTarget(String bot, String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    if (bot == 'VN169') {
      final digits = t.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.isEmpty) return null;
      return double.tryParse(digits);
    }
    final v = double.tryParse(t.replaceAll(',', '.'));
    if (v == null || !v.isFinite) return null;
    return v;
  }

  Future<void> _showRotationConfig() async {
    final rot = _rotation;
    if (rot == null || _rotBusy) return;
    const allBots = ['RG30S', 'RG1M', 'VN169'];
    final rotOrder = asList(rot['order']).map((e) => e.toString()).where(allBots.contains).toList();
    final order = rotOrder.isEmpty ? <String>[...allBots] : <String>[...rotOrder];
    final rotTargets = asMap(rot['targets']);
    const defaults = <String, double>{'RG30S': 1, 'RG1M': 1, 'VN169': 100000};
    final targets = <String, double>{
      for (final b in allBots) b: asNum(rotTargets[b])?.toDouble() ?? defaults[b]!,
    };
    final ctrls = <String, TextEditingController>{
      for (final b in allBots)
        b: TextEditingController(
          text: b == 'VN169'
              ? targets[b]!.round().toString()
              : fmtNum(targets[b], maxFrac: 4),
        ),
    };
    final botsInfo = asMap(rot['bots']);
    String? sheetError;

    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setS) {
            final realSelected = order.where((b) => asMap(botsInfo[b])['dryRun'] == false).toList();
            return Padding(
              padding: EdgeInsets.fromLTRB(18, 14, 18, MediaQuery.of(ctx).viewInsets.bottom + 16),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Cấu hình xoay vòng',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                        ),
                      ],
                    ),
                    const Text(
                      'Chọn bot tham gia, thứ tự chạy và target lãi của mỗi lượt. '
                      'Bot đạt target sẽ dừng và nhường lượt cho bot kế tiếp; hết vòng quay lại từ đầu. '
                      'Bot ngoài vòng xoay không bị điều khiển.',
                      style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.4),
                    ),
                    if (rot['enabled'] == true) ...[
                      const SizedBox(height: 8),
                      const InfoBanner(
                        text: 'Xoay đang bật — đổi thứ tự sẽ bắt đầu lại vòng từ bot đầu tiên.',
                        color: AppColors.teal,
                        icon: Icons.info_outline_rounded,
                      ),
                    ],
                    if (realSelected.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      InfoBanner(
                        text:
                            'Có bot CHẠY THẬT trong vòng xoay: ${realSelected.map(_rotBotLabel).join(', ')}.',
                        color: AppColors.red,
                        icon: Icons.warning_amber_rounded,
                      ),
                    ],
                    const SizedBox(height: 12),
                    const MiniTitle('TRONG VÒNG XOAY (THEO THỨ TỰ)'),
                    if (order.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Chưa có bot nào — thêm ít nhất 1 bot bên dưới.',
                          style: TextStyle(fontSize: 12, color: AppColors.orange),
                        ),
                      ),
                    for (var i = 0; i < order.length; i++) _rotConfigRow(
                      ctx: ctx,
                      setS: setS,
                      bot: order[i],
                      index: i,
                      total: order.length,
                      ctrl: ctrls[order[i]]!,
                      info: asMap(botsInfo[order[i]]),
                      onUp: i > 0
                          ? () => setS(() {
                                final t = order[i];
                                order[i] = order[i - 1];
                                order[i - 1] = t;
                              })
                          : null,
                      onDown: i < order.length - 1
                          ? () => setS(() {
                                final t = order[i];
                                order[i] = order[i + 1];
                                order[i + 1] = t;
                              })
                          : null,
                      onRemove: order.length > 1
                          ? () => setS(() => order.remove(order[i]))
                          : null,
                    ),
                    if (allBots.any((b) => !order.contains(b))) ...[
                      const SizedBox(height: 6),
                      const MiniTitle('NGOÀI VÒNG XOAY'),
                      for (final b in allBots.where((b) => !order.contains(b)))
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.cardAlt,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _rotBotLabel(b),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.muted,
                                  ),
                                ),
                              ),
                              _rotationModePill(asMap(botsInfo[b])),
                              const SizedBox(width: 6),
                              TextButton.icon(
                                onPressed: () => setS(() => order.add(b)),
                                icon: const Icon(Icons.add_rounded, size: 17),
                                label: const Text('Thêm'),
                              ),
                            ],
                          ),
                        ),
                    ],
                    if (sheetError != null) ...[
                      const SizedBox(height: 6),
                      InfoBanner(
                        text: sheetError!,
                        color: AppColors.red,
                        icon: Icons.error_outline_rounded,
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('Huỷ'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.green,
                              foregroundColor: const Color(0xFF04231A),
                            ),
                            onPressed: () {
                              if (order.isEmpty) {
                                setS(() => sheetError = 'Cần ít nhất 1 bot trong vòng xoay');
                                return;
                              }
                              final vals = <String, double>{};
                              for (final b in order) {
                                final v = _parseRotTarget(b, ctrls[b]!.text);
                                if (v == null || !v.isFinite || v <= 0) {
                                  setS(() => sheetError =
                                      'Target ${_rotBotLabel(b)} không hợp lệ (phải lớn hơn 0)');
                                  return;
                                }
                                vals[b] = v;
                              }
                              Navigator.of(ctx).pop({'order': [...order], 'targets': vals});
                            },
                            icon: const Icon(Icons.save_rounded, size: 17),
                            label: const Text(
                              'Lưu cấu hình',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Target CoinVid tính bằng USDT (lãi thật nếu chạy thật, lãi ví demo nếu chạy thử). '
                      'Target VN169 tính bằng đồng (lãi thật nếu chạy thật, mô phỏng theo tín hiệu nếu chạy thử).',
                      style: TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.35),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    for (final c in ctrls.values) {
      c.dispose();
    }
    if (result == null || !mounted) return;
    await _rotAct(
      'Đã lưu cấu hình xoay vòng',
      (_) => widget.api.setRotation({
        'order': result['order'],
        'targets': result['targets'],
      }),
    );
  }

  Widget _rotConfigRow({
    required BuildContext ctx,
    required void Function(void Function()) setS,
    required String bot,
    required int index,
    required int total,
    required TextEditingController ctrl,
    required Map<String, dynamic> info,
    required VoidCallback? onUp,
    required VoidCallback? onDown,
    required VoidCallback? onRemove,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      decoration: BoxDecoration(
        color: AppColors.cardAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.green.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.green,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _rotBotLabel(bot),
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'Lên',
                onPressed: onUp,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                iconSize: 19,
                icon: Icon(
                  Icons.arrow_upward_rounded,
                  color: onUp == null ? AppColors.border : AppColors.muted,
                ),
              ),
              IconButton(
                tooltip: 'Xuống',
                onPressed: onDown,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                iconSize: 19,
                icon: Icon(
                  Icons.arrow_downward_rounded,
                  color: onDown == null ? AppColors.border : AppColors.muted,
                ),
              ),
              IconButton(
                tooltip: 'Bỏ khỏi vòng xoay',
                onPressed: onRemove,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                iconSize: 18,
                icon: Icon(
                  Icons.close_rounded,
                  color: onRemove == null ? AppColors.border : AppColors.red,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              _rotationModePill(info),
              const SizedBox(width: 8),
              const Text('Target', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: ctrl,
                  keyboardType: TextInputType.numberWithOptions(decimal: bot != 'VN169'),
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                    fontFamily: 'monospace',
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    suffixText: _rotTargetUnit(bot),
                    suffixStyle: const TextStyle(fontSize: 11, color: AppColors.muted),
                    filled: true,
                    fillColor: AppColors.bg,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: AppColors.green),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (bot == 'VN169')
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Nhập số đồng, không dấu chấm (vd: 100000)',
                  style: TextStyle(fontSize: 10, color: AppColors.muted),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // CoinVid RG30S
  // ---------------------------------------------------------------------------
  Widget _buildRg30sCard() {
    final data = _rg30s;
    final st = asMap(data?['state']);
    final control = asMap(st['control']);
    final enabled = control['enabled'] == true;
    final dryRun = control['dryRun'] != false;

    final balance = asNum(st['balance']);
    final demo = asNum(asMap(st['demo'])['balance']);
    final dayPnl = asNum(asMap(st['dayPnl'])['pnl']);
    final hourPnl = asNum(asMap(st['hourPnl'])['pnl']);
    final lossStreak = asNum(st['lossStreak']) ?? 0;
    final loggedOut = st['loggedOut'] == true;
    final loggedIn = st['loggedIn'] == true;
    final lastError = st['lastError'];

    return SectionCard(
      onTap: () => widget.onOpenTab(1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _botIcon(Icons.sports_esports_rounded, AppColors.green),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CoinVid · RG30S',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Đỏ / Xanh · 30 giây · theo gợi ý sàn',
                      style: TextStyle(fontSize: 11.5, color: AppColors.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              ModePill(enabled: enabled, dryRun: dryRun),
            ],
          ),
          const SizedBox(height: 14),
          if (data == null)
            InlineError(message: _eRg30s ?? 'Chưa có dữ liệu', onRetry: () => _load())
          else ...[
            StatGrid(
              columns: 3,
              children: [
                StatTile(label: 'Số dư thật', value: fmtUsdt(balance)),
                StatTile(
                  label: 'Lãi ngày',
                  value: fmtSigned(dayPnl),
                  valueColor: _pnlColor(dayPnl),
                ),
                StatTile(
                  label: 'Lãi giờ',
                  value: fmtSigned(hourPnl),
                  valueColor: _pnlColor(hourPnl),
                ),
                StatTile(label: 'Ví demo', value: fmtNum(demo)),
                StatTile(label: 'Chuỗi thua', value: fmtNum(lossStreak, maxFrac: 0)),
                StatTile(
                  label: 'Đăng nhập',
                  value: loggedOut ? 'Đã thoát' : (loggedIn ? 'OK' : '—'),
                  valueColor: loggedOut
                      ? AppColors.orange
                      : (loggedIn ? AppColors.green : AppColors.muted),
                ),
              ],
            ),
            if (lastError != null) ...[
              const SizedBox(height: 10),
              InfoBanner(
                text: 'Lỗi: $lastError',
                color: AppColors.red,
                icon: Icons.warning_amber_rounded,
              ),
            ],
            if (loggedOut) ...[
              const SizedBox(height: 10),
              const InfoBanner(
                text: 'Bot đang đăng xuất — vào tab CoinVid để đăng nhập lại.',
                color: AppColors.orange,
                icon: Icons.logout_rounded,
              ),
            ],
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // CoinVid RG1M
  // ---------------------------------------------------------------------------
  Widget _buildRg1mCard() {
    final data = _rg1m;
    final st = asMap(data?['state']);
    final game = asMap(asMap(st['games'])['RG1M']);
    final control = asMap(game['control']);
    final enabled = control['enabled'] == true;
    final dryRun = control['dryRun'] != false;

    final stats = asMap(game['stats']);
    final balance = asNum(st['balance']);
    final demo = asNum(asMap(st['demo'])['balance']);
    final dayPnl = asNum(asMap(game['dayPnl'])['pnl']);
    final hourPnl = asNum(asMap(game['hourPnl'])['pnl']);
    final lossStreak = asNum(game['lossStreak']) ?? 0;
    final loggedIn = st['loggedIn'] == true;
    final pausedByLogout = st['pausedByLogout'] == true;
    final lastError = game['lastError'] ?? st['lastError'];

    return SectionCard(
      onTap: () => widget.onOpenTab(1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _botIcon(Icons.casino_rounded, AppColors.blue),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CoinVid · RG1M',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Đỏ / Xanh · 1 phút · theo gợi ý sàn',
                      style: TextStyle(fontSize: 11.5, color: AppColors.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              ModePill(enabled: enabled, dryRun: dryRun),
            ],
          ),
          const SizedBox(height: 14),
          if (data == null)
            InlineError(message: _eRg1m ?? 'Chưa có dữ liệu', onRetry: () => _load())
          else ...[
            StatGrid(
              columns: 3,
              children: [
                StatTile(label: 'Số dư thật', value: fmtUsdt(balance)),
                StatTile(
                  label: 'Lãi ngày',
                  value: fmtSigned(dayPnl),
                  valueColor: _pnlColor(dayPnl),
                ),
                StatTile(
                  label: 'Lãi giờ',
                  value: fmtSigned(hourPnl),
                  valueColor: _pnlColor(hourPnl),
                ),
                StatTile(label: 'Ví demo', value: fmtNum(demo)),
                StatTile(
                  label: 'Thắng / Thua',
                  value: '${fmtNum(asNum(stats['wins']), maxFrac: 0)} / ${fmtNum(asNum(stats['losses']), maxFrac: 0)}',
                ),
                StatTile(label: 'Chuỗi thua', value: fmtNum(lossStreak, maxFrac: 0)),
              ],
            ),
            if (lastError != null) ...[
              const SizedBox(height: 10),
              InfoBanner(
                text: 'Lỗi: $lastError',
                color: AppColors.red,
                icon: Icons.warning_amber_rounded,
              ),
            ],
            if (pausedByLogout || !loggedIn) ...[
              const SizedBox(height: 10),
              const InfoBanner(
                text: 'Bot RG1M dùng chung phiên đăng nhập với RG30S (đang tạm dừng vì đăng xuất).',
                color: AppColors.orange,
                icon: Icons.logout_rounded,
              ),
            ],
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // VN169
  // ---------------------------------------------------------------------------
  Widget _buildVn169Card() {
    final st = _status;
    if (st == null) {
      return SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _CardTitle(
              icon: Icons.insights_rounded,
              color: AppColors.purple,
              title: 'VN169 · WINGO 1 phút',
              subtitle: 'Bot theo tín hiệu Telegram',
            ),
            const SizedBox(height: 10),
            InlineError(message: _eStatus ?? 'Chưa có dữ liệu', onRetry: () => _load()),
          ],
        ),
      );
    }

    final control = asMap(st['control']);
    final enabled = control['enabled'] == true;
    final dryRun = control['dryRun'] != false;
    final engineAlive = st['engineAlive'] == true;
    final lastLimits = asMap(st['lastLimits']);
    final lastEvent = asMap(st['lastEvent']);
    final balance = asNum(lastLimits['balance']);
    final dayProfit = asNum(lastLimits['dayProfit']);
    final hourProfit = asNum(lastLimits['hourProfit']);
    final step = asNum(st['step']) ?? 0;
    final multiplier = asNum(st['multiplier']) ?? 1;
    final streak = asNum(st['streak']) ?? 0;
    final pauseReason = st['pauseReason'];
    final followMode = control['followMode'] == 'ai' ? 'Theo AI' : 'Theo tín hiệu';
    final outcome = lastEvent['outcome']?.toString();
    final outcomeColor = outcome == null
        ? AppColors.muted
        : (outcome == 'THẮNG' ? AppColors.green : AppColors.red);

    return SectionCard(
      onTap: () => widget.onOpenTab(2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _botIcon(Icons.insights_rounded, AppColors.purple),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'VN169 · WINGO 1 phút',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Telegram signal · $followMode',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              ModePill(enabled: enabled, dryRun: dryRun),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill(
                text: engineAlive ? 'Engine đang chạy' : 'Engine dừng',
                color: engineAlive ? AppColors.green : AppColors.red,
                icon: Icons.circle,
              ),
              Pill(
                text: control['autoLogin'] == true ? 'Tự đăng nhập' : 'Không tự đăng nhập',
                color: control['autoLogin'] == true ? AppColors.teal : AppColors.muted,
                icon: Icons.login_rounded,
              ),
            ],
          ),
          const SizedBox(height: 14),
          StatGrid(
            columns: 3,
            children: [
              StatTile(label: 'Số dư game', value: fmtNum(balance, maxFrac: 2)),
              StatTile(
                label: 'Lãi ngày (đ)',
                value: fmtSignedVnd(dayProfit),
                valueColor: _pnlColor(dayProfit),
              ),
              StatTile(
                label: 'Lãi giờ (đ)',
                value: fmtSignedVnd(hourProfit),
                valueColor: _pnlColor(hourProfit),
              ),
              StatTile(label: 'Bậc hiện tại', value: '${step.toInt() + 1}'),
              StatTile(label: 'Hệ số', value: 'x${fmtNum(multiplier, maxFrac: 2)}'),
              StatTile(label: 'Chuỗi thắng', value: fmtNum(streak, maxFrac: 0)),
            ],
          ),
          if (lastEvent.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: AppColors.cardAlt,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.flag_rounded, size: 15, color: AppColors.muted),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'Kỳ ${lastEvent['period'] ?? '—'} · ${lastEvent['value'] ?? '—'}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                      ),
                    ),
                  ),
                  Text(
                    outcome ?? '—',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: outcomeColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (pauseReason != null) ...[
            const SizedBox(height: 10),
            InfoBanner(
              text: 'Tạm dừng: $pauseReason',
              color: AppColors.orange,
              icon: Icons.pause_circle_outline_rounded,
            ),
          ],
        ],
      ),
    );
  }
}

class _CardTitle extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;

  const _CardTitle({
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.3)),
          ),
          child: Icon(icon, color: color, size: 21),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
