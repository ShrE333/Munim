import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../services/api_client.dart';
import '../services/munim_brain.dart' show inr;
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Sales so far and where the month is heading.
///
/// The chart draws measured days solid and forecast days dashed, so it is
/// obvious where the record stops and the prediction starts — a line that
/// hides that distinction is the kind of chart that gets a demo picked apart.
class ForecastScreen extends StatefulWidget {
  const ForecastScreen({super.key});

  @override
  State<ForecastScreen> createState() => _ForecastScreenState();
}

class _ForecastScreenState extends State<ForecastScreen> {
  Forecast? _data;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final res = await ApiClient.instance.forecast();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _data = res.value;
      _error = res.ok ? null : res.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: const Text('Sales forecast'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _data == null
              ? _unavailable(app)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _content(_data!),
                ),
    );
  }

  Widget _unavailable(AppState app) => ListView(
        children: [
          const SizedBox(height: 40),
          EmptyState(
            icon: Icons.insights_rounded,
            title: app.apiReady ? 'Forecast unavailable' : 'Needs the backend',
            body: app.apiReady
                ? 'The backend has not answered /api/forecast yet.'
                    '${_error == null ? '' : '\n\n$_error'}'
                : 'Set a backend URL in Profile → Developer settings. The '
                    'forecast is computed on the server from your sales '
                    'history.',
          ),
        ],
      );

  Widget _content(Forecast f) {
    final growth = f.growthPct;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 30),
      children: [
        Row(
          children: [
            Expanded(
              child: StatTile(
                label: 'Today',
                value: inr(f.todaySales),
                icon: Icons.today_rounded,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: StatTile(
                label: 'This month',
                value: inr(f.monthSales),
                icon: Icons.calendar_month_rounded,
                color: AppColors.cyan,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        StatTile(
          label: 'Next month, predicted',
          value: inr(f.nextMonthSales),
          sub: growth == null
              ? 'No history to compare against yet'
              : '${growth >= 0 ? '▲' : '▼'} '
                  '${growth.abs().toStringAsFixed(1)}% against this month',
          icon: Icons.trending_up_rounded,
          color: growth == null
              ? AppColors.inkFaint
              : (growth >= 0 ? AppColors.success : AppColors.danger),
        ),
        const SizedBox(height: 18),
        const SectionHeader('Daily sales'),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 2),
          child: Text(
            'Solid is what happened, dashed is predicted',
            style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft),
          ),
        ),
        const SizedBox(height: 10),
        if (f.daily.length < 2)
          PCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  f.daily.isEmpty
                      ? 'No daily figures yet'
                      : 'Only one day of data — a line needs two',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.inkSoft,
                  ),
                ),
              ),
            ),
          )
        else
          PCard(
            padding: const EdgeInsets.fromLTRB(6, 18, 14, 6),
            child: SizedBox(height: 230, child: _chart(f.daily)),
          ),
        const SizedBox(height: 14),
        _legend(),
      ],
    );
  }

  Widget _legend() => PCard(
        color: AppColors.skyTint,
        padding: const EdgeInsets.all(13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MunimAvatar(size: 34),
            const SizedBox(width: 11),
            const Expanded(
              child: Text(
                'The prediction comes from the backend, which has your full '
                'sales history. Munim uses the same figures when it checks '
                'whether a loan EMI is affordable.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.inkSoft,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _chart(List<ForecastPoint> pts) {
    // Split into measured and predicted, overlapping by one point so the two
    // lines meet rather than leaving a visual gap at the handover.
    final firstPredicted = pts.indexWhere((p) => p.predicted);
    final cut = firstPredicted < 0 ? pts.length : firstPredicted;

    final actual = <FlSpot>[];
    final predicted = <FlSpot>[];
    for (var i = 0; i < pts.length; i++) {
      final spot = FlSpot(i.toDouble(), pts[i].amount);
      if (i < cut) actual.add(spot);
      if (i >= cut - 1 && cut > 0 && firstPredicted >= 0) predicted.add(spot);
      if (cut == 0) predicted.add(spot);
    }

    final maxY = pts.map((p) => p.amount).reduce((a, b) => a > b ? a : b);
    final fmt = DateFormat('d MMM');

    return LineChart(
      LineChartData(
        minY: 0,
        maxY: maxY <= 0 ? 1 : maxY * 1.18,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: maxY <= 0 ? 1 : maxY / 3,
          getDrawingHorizontalLine: (_) =>
              const FlLine(color: AppColors.line, strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              interval: maxY <= 0 ? 1 : maxY / 3,
              getTitlesWidget: (v, _) => Text(
                v >= 1000 ? '${(v / 1000).toStringAsFixed(0)}k' : '${v.toInt()}',
                style: const TextStyle(
                  fontSize: 10,
                  color: AppColors.inkFaint,
                ),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              // At most six labels, whatever the range, so they never collide.
              interval: (pts.length / 5).ceilToDouble().clamp(1, 999),
              getTitlesWidget: (v, _) {
                final i = v.round();
                if (i < 0 || i >= pts.length) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    fmt.format(pts[i].date),
                    style: const TextStyle(
                      fontSize: 9.5,
                      color: AppColors.inkFaint,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => AppColors.navy,
            getTooltipItems: (spots) => spots.map((s) {
              final i = s.x.round();
              final p = i >= 0 && i < pts.length ? pts[i] : null;
              return LineTooltipItem(
                '${p == null ? '' : '${fmt.format(p.date)}\n'}'
                '${inr(s.y)}${p?.predicted ?? false ? '  (predicted)' : ''}',
                const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              );
            }).toList(),
          ),
        ),
        lineBarsData: [
          if (actual.length >= 2)
            LineChartBarData(
              spots: actual,
              isCurved: true,
              curveSmoothness: .22,
              color: AppColors.navy,
              barWidth: 2.6,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: AppColors.navy.withValues(alpha: .08),
              ),
            ),
          if (predicted.length >= 2)
            LineChartBarData(
              spots: predicted,
              isCurved: true,
              curveSmoothness: .22,
              color: AppColors.cyan,
              barWidth: 2.4,
              dashArray: const [6, 4],
              dotData: const FlDotData(show: false),
            ),
        ],
      ),
    );
  }
}
