import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api_client.dart';
import '../core/app_settings.dart';
import '../core/formatters.dart';
import '../widgets/common.dart';

const double _chartLeft = 6;
const double _chartRight = 6;

/// Lịch + biểu đồ + chi tiết lợi nhuận hằng ngày (lãi thật + ví demo CoinVid).
class ProfitScreen extends StatefulWidget {
  final ApiClient api;
  final AppSettings settings;

  const ProfitScreen({super.key, required this.api, required this.settings});

  @override
  State<ProfitScreen> createState() => _ProfitScreenState();
}

class _ProfitScreenState extends State<ProfitScreen> {
  Timer? _timer;
  bool _inFlight = false;
  bool _loading = true;
  DateTime? _updatedAt;

  Map<String, dynamic>? _data;
  String? _error;

  DateTime? _month; // ngày đầu tháng đang xem
  String? _selectedDay; // 'YYYY-MM-DD'
  int _metric = 0; // 0 = CoinVid thật (USDT), 1 = VN169 (đ), 2 = Demo CoinVid (USDT)

  // Real-time update control
  static const _refreshInterval = Duration(seconds: 2);
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    _load();
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant ProfitScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings.refreshSec != widget.settings.refreshSec) {
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(
      _refreshInterval,
      (_) => _paused ? null : _load(silent: true),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // Forces immediate refresh without waiting for timer
  Future<void> refreshImmediately() async {
    _paused = true;
    await _load(silent: true);
    if (!mounted) return;
    setState(() {});
    _paused = false;
  }

  // Trạng thái loading hiện tại (cho nút làm mới)
  bool get _isLoadingNow => _inFlight || _loading;

  // ---------------------------------------------------------------------------
  // Tải dữ liệu lợi nhuận (gọi từ timer hoặc nút làm mới)
  // ---------------------------------------------------------------------------
  Future<void> _load({bool silent = false}) async {
    if (_inFlight) return;
    _inFlight = true;
    if (!silent && mounted) setState(() => _loading = true);
    Map<String, dynamic>? data;
    String? err;
    try {
      data = await widget.api.getProfitHistory();
    } catch (e) {
      err = e.toString();
    }
    _inFlight = false;
    if (!mounted) return;
    setState(() {
      if (data != null) _data = data;
      _error = err;
      _updatedAt = DateTime.now();
      _loading = false;
      final todayStr = _data?['today']?.toString();
      final today = _parseYmd(todayStr) ?? DateTime.now();
      _month ??= DateTime(today.year, today.month, 1);
      _selectedDay ??= todayStr ?? _ymd(today);
      final sel = _parseYmd(_selectedDay);
      if (sel != null && _month != null && (sel.year != _month!.year || sel.month != _month!.month)) {
        _selectedDay = _ymd(DateTime(_month!.year, _month!.month, 1));
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Lấy map days từ data
  // ---------------------------------------------------------------------------
  Map<String, dynamic> get _days => asMap(_data?['days']);

  // ---------------------------------------------------------------------------
  // Tiện ích ngày & số liệu
  // ---------------------------------------------------------------------------
  static String _two(int x) => x.toString().padLeft(2, '0');

  static String _ymd(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

  static DateTime? _parseYmd(String? s) {
    if (s == null) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
    if (m == null) return null;
    final y = int.tryParse(m.group(1)!);
    final mo = int.tryParse(m.group(2)!);
    final d = int.tryParse(m.group(3)!);
    if (y == null || mo == null || d == null) return null;
    return DateTime(y, mo, d);
  }

  Map<String, dynamic> _bucket(String date) => asMap(_days[date]);

  int get _daysInMonth {
    final m = _month ?? DateTime.now();
    return DateTime(m.year, m.month + 1, 0).day;
  }

  bool get _isCurrentMonth {
    final today = _parseYmd(_data?['today']?.toString()) ?? DateTime.now();
    final m = _month;
    return m != null && m.year == today.year && m.month == today.month;
  }

  num _metricOf(Map<String, dynamic> b) {
    switch (_metric) {
      case 0:
        return asNum(b['totalUsdt']) ?? 0;
      case 1:
        return asNum(b['totalVnd']) ?? 0;
      default:
        return asNum(asMap(b['demo'])['pnl']) ?? 0;
    }
  }

  List<double> _monthValues() {
    final m = _month ?? DateTime.now();
    final n = _daysInMonth;
    return List<double>.generate(n, (i) {
      final date = '${m.year}-${_two(m.month)}-${_two(i + 1)}';
      return _metricOf(_bucket(date)).toDouble();
    });
  }

  num _monthTotal(int metric) {
    final m = _month ?? DateTime.now();
    final prefix = '${m.year}-${_two(m.month)}-';
    num sum = 0;
    for (final entry in _days.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      final b = asMap(entry.value);
      switch (metric) {
        case 0:
          sum += asNum(b['totalUsdt']) ?? 0;
          break;
        case 1:
          sum += asNum(b['totalVnd']) ?? 0;
          break;
        default:
          sum += asNum(asMap(b['demo'])['pnl']) ?? 0;
      }
    }
    return sum;
  }

  int? _selectedIndexInMonth(int daysInMonth) {
    final sel = _parseYmd(_selectedDay);
    final m = _month;
    if (sel == null || m == null) return null;
    if (sel.year != m.year || sel.month != m.month) return null;
    if (sel.day < 1 || sel.day > daysInMonth) return null;
    return sel.day - 1;
  }

  String _fmtMetricValue(num? v, int metric, {bool signed = true, int frac = 2}) {
    if (v == null) return '—';
    if (metric == 1) {
      return '${signed ? fmtSignedVnd(v) : fmtVnd(v)} đ';
    }
    return '${signed ? fmtSigned(v, maxFrac: frac) : fmtNum(v, maxFrac: frac)} USDT';
  }

  String _fmtSumUsdt(num? v) {
    if (v == null) return '—';
    final s = fmtSigned(v, maxFrac: 2);
    return '$s USDT';
  }

  String _fmtCompactUsdt(num v) {
    final sign = v > 0 ? '+' : (v < 0 ? '-' : '');
    final a = v.abs();
    if (a >= 100) return '$sign${a.round()}';
    if (a >= 1) return '$sign${a.toStringAsFixed(a >= 10 ? 1 : 2)}';
    return '$sign${a.toStringAsFixed(2)}';
  }

  String _fmtCompactVnd(num v) {
    final sign = v > 0 ? '+' : (v < 0 ? '-' : '');
    final a = v.abs();
    if (a >= 1000000) return '$sign${(a / 1000000).toStringAsFixed(2)}M';
    if (a >= 1000) {
      final k = a / 1000;
      return '$sign${k.toStringAsFixed(k >= 100 ? 0 : (k >= 10 ? 1 : 2))}k';
    }
    return '$sign${a.round()}';
  }

  Color _pnlColor(num? v) {
    if (v == null || v == 0) return AppColors.muted;
    return v > 0 ? AppColors.green : AppColors.red;
  }

  void _selectDay(int day) {
    final m = _month;
    if (m == null) return;
    final n = _daysInMonth;
    if (day < 1 || day > n) return;
    setState(() => _selectedDay = _ymd(DateTime(m.year, m.month, day)));
  }

  void _shiftMonth(int delta) {
    final m = _month ?? DateTime.now();
    final next = DateTime(m.year, m.month + delta, 1);
    setState(() {
      _month = next;
      _selectedDay = _ymd(next);
    });
  }

  void _goToday() {
    final today = _parseYmd(_data?['today']?.toString()) ?? DateTime.now();
    setState(() {
      _month = DateTime(today.year, today.month, 1);
      _selectedDay = _ymd(today);
    });
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final month = _month ?? DateTime.now();
    return RefreshIndicator(
      onRefresh: () async {
        // Đồng bộ ngay khi pull down (không delay)
        await refreshImmediately();
      },
      color: AppColors.green,
      backgroundColor: AppColors.cardAlt,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          // Header với nút làm mới tức thì
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Lợi nhuận',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppColors.text,
                    ),
                  ),
                ),
                // Nút làm mới tức thì - nhảy trạng thái luôn
                Tooltip(
                  message: 'Làm mới tức thì',
                  child: Icon(
                    _isLoadingNow
                        ? Icons.autorenew_rounded
                        : Icons.refresh_rounded,
                    size: 20,
                    color: _isLoadingNow ? AppColors.orange : AppColors.muted,
                  ),
                ),
                const SizedBox(width: 4),
                // Nút đồng bộ ngay
                Tooltip(
                  message: 'Đồng bộ ngay',
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppColors.green.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.sync_rounded, size: 18, color: AppColors.green),
                  ),
                ),
              ],
            ),
          ),
          if (_data == null && _loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_data == null)
            InlineError(
              message: _error ?? 'Chưa có dữ liệu lợi nhuận',
              onRetry: () => _load(),
            )
          else ...[
            _buildMonthSelector(month),
            if (_error != null) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: InlineError(message: _error!, onRetry: () => _load()),
              ),
            ],
            _buildSummaryCard(month),
            _buildChartCard(),
            _buildCalendarCard(month),
            _buildDetailCard(),
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Text(
                'Lãi thật lấy từ lịch sử cược thật của từng bot. VN169 tính theo thay đổi số dư thật trong ngày. '
                'Ví demo CoinVid dùng chung cho RG30S + RG1M.',
                style: TextStyle(fontSize: 11, color: AppColors.muted, height: 1.4),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMonthSelector(DateTime month) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Tháng trước',
            onPressed: () => _shiftMonth(-1),
            icon: const Icon(Icons.chevron_left_rounded, color: AppColors.text, size: 28),
          ),
          Expanded(
            child: Center(
              child: Text(
                'Tháng ${_two(month.month)}/${month.year}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Tháng sau',
            onPressed: () => _shiftMonth(1),
            icon: const Icon(Icons.chevron_right_rounded, color: AppColors.text, size: 28),
          ),
          if (!_isCurrentMonth)
            TextButton(
              onPressed: _goToday,
              child: const Text('Hôm nay', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard(DateTime month) {
    final coinvid = _monthTotal(0);
    final vn = _monthTotal(1);
    final demo = _monthTotal(2);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MiniTitle('TỔNG THÁNG ${_two(month.month)}/${month.year}', icon: Icons.summarize_rounded),
          StatGrid(
            columns: 3,
            children: [
              StatTile(
                label: 'CoinVid thật',
                value: fmtSigned(coinvid, maxFrac: 2),
                sub: 'USDT',
                valueColor: _pnlColor(coinvid),
              ),
              StatTile(
                label: 'VN169 thật',
                value: fmtSignedVnd(vn),
                sub: 'đ',
                valueColor: _pnlColor(vn),
              ),
              StatTile(
                label: 'Demo CoinVid',
                value: fmtSigned(demo, maxFrac: 2),
                sub: 'USDT',
                valueColor: _pnlColor(demo),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildChartCard() {
    final values = _monthValues();
    final hasData = values.any((v) => v != 0);
    final maxAbs = values.fold<double>(0, (m, v) => v.abs() > m ? v.abs() : m);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const MiniTitle('BIỂU ĐỒ LỢI NHUẬN NGÀY', icon: Icons.bar_chart_rounded),
          SegmentedChoice<int>(
            options: const [
              (value: 0, label: 'CoinVid'),
              (value: 1, label: 'VN169'),
              (value: 2, label: 'Demo'),
            ],
            selected: _metric,
            onChanged: (v) => setState(() => _metric = v),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 176,
            child: LayoutBuilder(
              builder: (context, c) {
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) {
                    final n = values.length;
                    final chartW = c.maxWidth - _chartLeft - _chartRight;
                    if (n == 0 || chartW <= 0) return;
                    final idx = ((d.localPosition.dx - _chartLeft) / (chartW / n)).floor();
                    if (idx >= 0 && idx < n) _selectDay(idx + 1);
                  },
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _BarChartPainter(
                            values: values,
                            selectedIndex: _selectedIndexInMonth(values.length),
                          ),
                        ),
                      ),
                      if (!hasData)
                        const Center(
                          child: Text(
                            'Chưa có dữ liệu trong tháng này',
                            style: TextStyle(fontSize: 12, color: AppColors.muted),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Container(width: 8, height: 8, decoration: const BoxDecoration(color: AppColors.green, shape: BoxShape.circle)),
              const SizedBox(width: 4),
              const Text('Lãi', style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
              const SizedBox(width: 10),
              Container(width: 8, height: 8, decoration: const BoxDecoration(color: AppColors.red, shape: BoxShape.circle)),
              const SizedBox(width: 4),
              const Text('Lỗ', style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
              const Spacer(),
              if (hasData)
                Text(
                  'Cao nhất ${_fmtMetricValue(maxAbs, _metric, signed: false)} · chạm cột để chọn ngày',
                  style: const TextStyle(fontSize: 10, color: AppColors.muted),
                ),
            ],
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _buildCalendarCard(DateTime month) {
    final daysInMonth = _daysInMonth;
    final lead = (DateTime(month.year, month.month, 1).weekday - 1) % 7; // T2 = 0
    final cells = <Widget>[];
    for (var i = 0; i < lead; i++) {
      cells.add(const Expanded(child: SizedBox(height: 64)));
    }
    for (var d = 1; d <= daysInMonth; d++) {
      cells.add(AnimatedOpacity(
        opacity: 1,
        duration: Duration(milliseconds: 200 + d * 10),
        child: _buildDayCell(month, d),
      ));
    }
    while (cells.length % 7 != 0) {
      cells.add(const Expanded(child: SizedBox(height: 64)));
    }
    final rows = <Widget>[];
    for (var i = 0; i < cells.length; i += 7) {
      rows.add(Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: cells.sublist(i, i + 7),
      ));
    }
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MiniTitle('LỊCH THÁNG ${_two(month.month)}/${month.year} · CHẠM NGÀY ĐỂ XEM CHI TIẾT',
              icon: Icons.calendar_month_rounded),
          Row(
            children: [
              for (final w in const ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'])
                Expanded(
                  child: Center(
                    child: Text(
                      w,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          ...rows,
        ],
      ),
    );
  }

  Widget _buildDayCell(DateTime month, int day) {
    final date = '${month.year}-${_two(month.month)}-${_two(day)}';
    final b = _bucket(date);
    final rg30s = asNum(asMap(b['rg30s'])['real']) ?? 0;
    final rg1m = asNum(asMap(b['rg1m'])['real']) ?? 0;
    final totalUsdt = asNum(b['totalUsdt']) ?? (rg30s + rg1m);
    final vnd = asNum(b['totalVnd']) ?? asNum(asMap(b['vn169'])['real']) ?? 0;
    final demoPnl = asNum(asMap(b['demo'])['pnl']) ?? 0;

    final selected = _selectedDay == date;
    final today = _data?['today']?.toString() == date;

    num signValue = 0;
    if (totalUsdt.abs() > 1e-9) {
      signValue = totalUsdt;
    } else if (vnd.abs() > 1e-9) {
      signValue = vnd;
    } else if (demoPnl.abs() > 1e-9) {
      signValue = demoPnl;
    }
    Color? tint;
    if (signValue > 0) tint = AppColors.green.withValues(alpha: 0.12);
    if (signValue < 0) tint = AppColors.red.withValues(alpha: 0.12);

    return Padding(
      padding: const EdgeInsets.all(1.5),
      child: Material(
        color: tint ?? AppColors.cardAlt,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _selectDay(day),
          child: Container(
            height: 62,
            padding: const EdgeInsets.fromLTRB(4, 3, 3, 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected
                    ? AppColors.green
                    : (today ? AppColors.teal.withValues(alpha: 0.55) : Colors.transparent),
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '$day',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: selected ? AppColors.green : (today ? AppColors.teal : AppColors.text),
                      ),
                    ),
                    const Spacer(),
                    if (today)
                      Container(
                        width: 4,
                        height: 4,
                        decoration: const BoxDecoration(color: AppColors.teal, shape: BoxShape.circle),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                if (totalUsdt != 0)
                  Text(
                    _fmtCompactUsdt(totalUsdt),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: totalUsdt > 0 ? AppColors.green : AppColors.red,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                if (vnd != 0)
                  Text(
                    _fmtCompactVnd(vnd),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: vnd > 0 ? AppColors.teal : AppColors.orange,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                if (demoPnl != 0)
                  Text(
                    'D${fmtSigned(demoPnl, maxFrac: 1)}',
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: demoPnl > 0 ? AppColors.orange : AppColors.muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetailCard() {
    final date = _selectedDay;
    final parsed = _parseYmd(date);
    if (date == null || parsed == null) return const SizedBox.shrink();
    final b = _bucket(date);
    final rg30s = asMap(b['rg30s']);
    final rg1m = asMap(b['rg1m']);
    final vn169 = asMap(b['vn169']);
    final demo = asMap(b['demo']);

    final r30 = asNum(rg30s['real']) ?? 0;
    final r1m = asNum(rg1m['real']) ?? 0;
    final totalUsdt = asNum(b['totalUsdt']) ?? (r30 + r1m);
    final vnPnl = asNum(vn169['real']) ?? 0;
    final demoPnl = asNum(demo['pnl']) ?? 0;

    String subOf(Map<String, dynamic> m) {
      final bets = (asNum(m['bets']) ?? 0).toInt();
      final wins = (asNum(m['wins']) ?? 0).toInt();
      final losses = (asNum(m['losses']) ?? 0).toInt();
      if (bets <= 0) return 'Chưa có lệnh';
      return '$bets lệnh · $wins thắng / $losses thua';
    }

    final vnSubParts = <String>[];
    final vnBets = (asNum(vn169['bets']) ?? 0).toInt();
    if (vnBets > 0) vnSubParts.add('$vnBets lần biến động số dư');
    if (vn169['balanceStart'] != null && vn169['balanceEnd'] != null) {
      vnSubParts.add('số dư ${fmtNum(asNum(vn169['balanceStart']), maxFrac: 2)} → '
          '${fmtNum(asNum(vn169['balanceEnd']), maxFrac: 2)}');
    }
    if (vnSubParts.isEmpty) vnSubParts.add('Chưa có thay đổi số dư');

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MiniTitle(
            'CHI TIẾT NGÀY ${_two(parsed.day)}/${_two(parsed.month)}/${parsed.year}',
            icon: Icons.receipt_long_rounded,
          ),
          _detailRow(
            'CoinVid · RG30S (thật)',
            _fmtSumUsdt(r30),
            _pnlColor(r30),
            subOf(rg30s),
          ),
          const Divider(height: 1, color: AppColors.border),
          _detailRow(
            'CoinVid · RG1M (thật)',
            _fmtSumUsdt(r1m),
            _pnlColor(r1m),
            subOf(rg1m),
          ),
          const Divider(height: 1, color: AppColors.border),
          _detailRow(
            'Tổng lãi thật CoinVid',
            _fmtSumUsdt(totalUsdt),
            _pnlColor(totalUsdt),
            'RG30S + RG1M',
          ),
          const Divider(height: 1, color: AppColors.border),
          _detailRow(
            'VN169 (thật)',
            '${fmtSignedVnd(vnPnl)} đ',
            _pnlColor(vnPnl),
            vnSubParts.join(' · '),
          ),
          const Divider(height: 1, color: AppColors.border),
          _detailRow(
            'Ví demo CoinVid (dùng chung)',
            _fmtSumUsdt(demoPnl),
            _pnlColor(demoPnl),
            subOf(demo),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String title, String value, Color valueColor, String sub) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  style: const TextStyle(fontSize: 11, color: AppColors.muted, height: 1.3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: valueColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _BarChartPainter extends CustomPainter {
  final List<double> values;
  final int? selectedIndex;

  const _BarChartPainter({required this.values, required this.selectedIndex});

  @override
  void paint(Canvas canvas, Size size) {
    const topPad = 10.0;
    const bottomPad = 22.0;
    final left = _chartLeft;
    final right = size.width - _chartRight;
    final chartW = right - left;
    final bottom = size.height - bottomPad;
    final chartH = bottom - topPad;
    final n = values.length;
    if (n <= 0 || chartW <= 0 || chartH <= 0) return;

    double maxPos = 0;
    double maxNeg = 0;
    for (final v in values) {
      if (!v.isFinite) continue;
      if (v > maxPos) maxPos = v;
      if (v < 0 && -v > maxNeg) maxNeg = -v;
    }
    final hasPos = maxPos > 0;
    final hasNeg = maxNeg > 0;
    final double y0;
    final double posH;
    final double negH;
    if (hasPos && hasNeg) {
      y0 = topPad + chartH * (maxPos / (maxPos + maxNeg));
      posH = y0 - topPad;
      negH = bottom - y0;
    } else if (hasPos) {
      y0 = bottom;
      posH = chartH;
      negH = 0;
    } else if (hasNeg) {
      y0 = topPad;
      posH = 0;
      negH = chartH;
    } else {
      y0 = bottom;
      posH = 0;
      negH = 0;
    }

    final colW = chartW / n;
    if (selectedIndex != null && selectedIndex! >= 0 && selectedIndex! < n) {
      final cx = left + selectedIndex! * colW;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(cx + 1, topPad - 4, colW - 2, chartH + 8),
          const Radius.circular(6),
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.05),
      );
    }

    canvas.drawLine(
      Offset(left, y0),
      Offset(right, y0),
      Paint()
        ..color = AppColors.border
        ..strokeWidth = 1,
    );

    for (var i = 0; i < n; i++) {
      final v = values[i];
      if (!v.isFinite || v == 0) continue;
      final bw = (colW * 0.62).clamp(3.0, 18.0);
      final cx = left + (i + 0.5) * colW;
      double top;
      double bottomY;
      if (v > 0) {
        final h = posH > 0 ? (v / maxPos) * posH : 0.0;
        top = y0 - h;
        bottomY = y0 - 1;
      } else {
        final h = negH > 0 ? (-v / maxNeg) * negH : 0.0;
        top = y0 + 1;
        bottomY = y0 + h;
      }
      if (bottomY - top < 1.5) bottomY = top + 1.5;
      final color = v > 0 ? AppColors.green : AppColors.red;
      final paint = Paint()..color = color.withValues(alpha: i == selectedIndex ? 1.0 : 0.72);
      final rect = Rect.fromLTRB(cx - bw / 2, top, cx + bw / 2, bottomY);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(3)), paint);
    }

    for (var i = 0; i < n; i++) {
      final day = i + 1;
      final isSel = i == selectedIndex;
      // Gan cuoi thang (vd 30 va 31) khong ve nhan trung nhau.
      final nearEnd = n - day < 4 && day != n;
      if (!(day == 1 || day == n || (day % 5 == 0 && !nearEnd) || isSel)) continue;
      final tp = TextPainter(
        text: TextSpan(
          text: '$day',
          style: TextStyle(
            fontSize: 9.5,
            color: isSel ? AppColors.text : AppColors.muted,
            fontWeight: isSel ? FontWeight.w800 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final cx = left + (i + 0.5) * colW;
      tp.paint(canvas, Offset(cx - tp.width / 2, size.height - bottomPad + 6));
    }
  }

  @override
  bool shouldRepaint(covariant _BarChartPainter old) =>
      old.selectedIndex != selectedIndex ||
      old.values.length != values.length ||
      !_sameList(old.values, values);

  static bool _sameList(List<double> a, List<double> b) {
    for (var i = 0; i < a.length && i < b.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}