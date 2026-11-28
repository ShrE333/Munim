import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/munim_brain.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'approvals_screen.dart';
import 'loans_screen.dart';
import 'qr_screen.dart';
import 'requests_screen.dart';
import 'settlements_screen.dart';
import 'shell.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: RefreshIndicator(
        onRefresh: () async {
          // With a backend, a pull means "re-read the server". Without one it
          // falls back to the local demo behaviour so the gesture still does
          // something on an offline build.
          if (s.cfg.apiLive) {
            await s.refreshFromBackend();
          } else {
            s.simulateIncomingPayment();
            await Future<void>.delayed(const Duration(milliseconds: 600));
          }
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            _header(context, s),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
              sliver: SliverList.list(
                children: [
                  const SizedBox(height: 14),
                  _munimBriefing(context, s),
                  _needsYou(context, s),
                  const SectionHeader('Quick actions'),
                  _quickActions(context, s),
                  const SectionHeader('Your money', icon: Icons.insights_rounded),
                  _moneyRow(context, s),
                  const SizedBox(height: 12),
                  _chartCard(context, s),
                  SectionHeader(
                    'Munim activity',
                    action: 'View all',
                    onAction: () => ShellNav.of(context)?.go(2),
                    icon: Icons.auto_awesome,
                  ),
                  _activityPreview(context, s),
                  SectionHeader(
                    'Recent payments',
                    action: 'See all',
                    onAction: () => ShellNav.of(context)?.go(1),
                    icon: Icons.receipt_long_rounded,
                  ),
                  _recentPayments(context, s),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── Header ─────────────────────────

  Widget _header(BuildContext context, AppState s) {
    final up = s.dayOnDayPct >= 0;
    return SliverAppBar(
      pinned: true,
      expandedHeight: 244,
      backgroundColor: AppColors.navy,
      automaticallyImplyLeading: false,
      title: Row(
        children: [
          const PaytmLogo(size: 19, onDark: true),
          const SizedBox(width: 6),
          const Text('for Business',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white70)),
          const Spacer(),
          IconButton(
            tooltip: 'Simulate a customer payment',
            onPressed: () {
              s.simulateIncomingPayment();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Soundbox: "Paytm par payment prapt hua"')),
              );
            },
            icon: const Icon(Icons.volume_up_rounded, color: Colors.white),
          ),
          IconButton(
            onPressed: () => ShellNav.of(context)?.go(2),
            icon: const Icon(Icons.notifications_none_rounded, color: Colors.white),
          ),
        ],
      ),
      flexibleSpace: FlexibleSpaceBar(
        background: Container(
          decoration: const BoxDecoration(gradient: AppColors.brandGradient),
          padding: const EdgeInsets.fromLTRB(18, 96, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.merchant.shopName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.4,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${s.merchant.id}  ·  ${s.merchant.upiId}',
                          style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .16),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: s.merchant.soundboxActive
                                ? const Color(0xFF4ADE80)
                                : AppColors.inkFaint,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        const Text('Soundbox',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const Text("Today's collection",
                  style: TextStyle(color: Colors.white70, fontSize: 12.5)),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    money0.format(s.todayCollected),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 36,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.6,
                      height: 1.05,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: (up ? const Color(0xFF4ADE80) : const Color(0xFFFF8A8A))
                            .withValues(alpha: .22),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                              size: 11,
                              color: up ? const Color(0xFF86EFAC) : const Color(0xFFFFB4B4)),
                          const SizedBox(width: 2),
                          Text(
                            '${s.dayOnDayPct.abs().toStringAsFixed(0)}%',
                            style: TextStyle(
                              color: up ? const Color(0xFF86EFAC) : const Color(0xFFFFB4B4),
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '${s.todayTxns.where((t) => t.status == TxnStatus.success).length} payments  ·  '
                '${s.pendingSettlement != null ? 'settling tomorrow 11:00 am' : 'settled'}',
                style: const TextStyle(color: Colors.white60, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ───────────────────────── Munim briefing ─────────────────────────

  Widget _munimBriefing(BuildContext context, AppState s) {
    final queue = s.collectionQueue;
    final top = queue.isNotEmpty ? queue.first : null;

    return Container(
      decoration: BoxDecoration(
        gradient: AppColors.munimGradient,
        borderRadius: BorderRadius.circular(18),
        boxShadow: Tok.lift,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => ShellNav.of(context)?.go(2),
          child: Padding(
            padding: const EdgeInsets.all(17),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const MunimAvatar(size: 38, speaking: true),
                    const SizedBox(width: 11),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Munim',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -.3)),
                          Text('Working for you right now',
                              style: TextStyle(color: Colors.white70, fontSize: 11.5)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .2),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.bolt_rounded, size: 12, color: AppColors.gold),
                          SizedBox(width: 3),
                          Text('Autopilot',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 15),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .13),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      RichText(
                        text: TextSpan(
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13.5, height: 1.55),
                          children: [
                            const TextSpan(text: 'You have '),
                            TextSpan(
                              text: money0.format(s.totalOutstanding),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, color: AppColors.gold),
                            ),
                            TextSpan(
                                text: ' stuck in udhaar across ${s.activeUdhaarCount} customers. '),
                            TextSpan(
                              text: '${s.overdueCount} are overdue.',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                      if (top != null) ...[
                        const SizedBox(height: 10),
                        Container(height: 1, color: Colors.white24),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Icon(top.value.channel.icon, size: 15, color: Colors.white70),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                'Next: ${top.value.channel.label} to ${top.key.name} '
                                '${MunimBrain.friendlyWhen(top.value.when)}',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 13),
                Row(
                  children: [
                    Expanded(
                      child: _briefStat(
                        money0.format(s.expectedRecovery7d),
                        'expected back\nin 7 days',
                      ),
                    ),
                    Container(width: 1, height: 34, color: Colors.white24),
                    Expanded(
                      child: _briefStat('${s.actionsToday}', 'actions taken\nfor you today'),
                    ),
                    Container(width: 1, height: 34, color: Colors.white24),
                    Expanded(
                      child: _briefStat(
                          '${s.hoursSaved.toStringAsFixed(1)}h', 'your time\nsaved today'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => ShellNav.of(context)?.go(2),
                    icon: const Icon(Icons.mic_rounded, size: 18),
                    label: const Text('Talk to Munim'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.munim,
                      minimumSize: const Size.fromHeight(46),
                      elevation: 0,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _briefStat(String v, String l) => Column(
        children: [
          Text(v,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.5)),
          const SizedBox(height: 2),
          Text(l,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white60, fontSize: 10, height: 1.3)),
        ],
      );

  // ───────────────────────── Quick actions ─────────────────────────

  Widget _quickActions(BuildContext context, AppState s) {
    final items = <(IconData, String, Color, VoidCallback)>[
      (
        Icons.qr_code_2_rounded,
        'QR code',
        AppColors.navy,
        () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QrScreen()))
      ),
      (
        Icons.menu_book_rounded,
        'Khata',
        AppColors.warn,
        () => ShellNav.of(context)?.go(3)
      ),
      (
        Icons.account_balance_rounded,
        'Settlement',
        AppColors.success,
        () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const SettlementsScreen()))
      ),
      (
        Icons.credit_score_rounded,
        'Loans',
        AppColors.munim,
        () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LoansScreen()))
      ),
    ];

    return Row(
      children: items
          .map(
            (it) => Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: InkWell(
                  onTap: it.$4,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: it.$3.withValues(alpha: .11),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(it.$1, size: 20, color: it.$3),
                        ),
                        const SizedBox(height: 7),
                        Text(it.$2,
                            style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  // ───────────────────────── Money row ─────────────────────────

  /// Things only the merchant can decide, surfaced before anything else.
  ///
  /// A khata entry waiting on approval is money not yet in the book, and a
  /// customer's unanswered question is a sale walking out of the door. Both
  /// are time-sensitive in a way the rest of the dashboard is not, so they sit
  /// above it and disappear entirely when there is nothing to do.
  Widget _needsYou(BuildContext context, AppState s) {
    final approvals = s.dashboard?.pendingApprovals ?? s.approvals.length;
    final requests = s.dashboard?.pendingRequests ?? s.openRequests.length;
    if (approvals == 0 && requests == 0) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        children: [
          if (approvals > 0)
            Expanded(
              child: _NeedsCard(
                count: approvals,
                label: approvals == 1 ? 'khata approval' : 'khata approvals',
                icon: Icons.verified_outlined,
                color: AppColors.warn,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ApprovalsScreen()),
                ),
              ),
            ),
          if (approvals > 0 && requests > 0) const SizedBox(width: 10),
          if (requests > 0)
            Expanded(
              child: _NeedsCard(
                count: requests,
                label: requests == 1 ? 'customer asking' : 'customers asking',
                icon: Icons.chat_bubble_outline_rounded,
                color: AppColors.cyanDark,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const RequestsScreen()),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _moneyRow(BuildContext context, AppState s) {
    // Backend figures when it answers, local ledger when it does not, so the
    // screen is never blank and never silently shows stale server numbers.
    final d = s.dashboard;
    return Row(
      children: [
        Expanded(
          child: StatTile(
            label: 'Udhaar outstanding',
            value: money0.format(d?.totalOutstanding ?? s.totalOutstanding),
            sub: '${d?.overdueCount ?? s.overdueCount} overdue',
            icon: Icons.schedule_rounded,
            color: AppColors.warn,
            onTap: () => ShellNav.of(context)?.go(3),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: StatTile(
            label: 'Settling tomorrow',
            value: money0.format(s.pendingSettlement?.grossSales ?? 0),
            sub: 'HDFC ••••4412',
            icon: Icons.account_balance_rounded,
            color: AppColors.success,
            onTap: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const SettlementsScreen())),
          ),
        ),
      ],
    );
  }

  // ───────────────────────── Chart ─────────────────────────

  Widget _chartCard(BuildContext context, AppState s) {
    final stats = s.dayStats;
    final maxY = stats.fold(0.0, (m, d) => d.collected > m ? d.collected : m);

    return PCard(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Collections, last 14 days',
                    style: TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
              ),
              Pill(
                money0.format(stats.fold(0.0, (a, d) => a + d.collected)),
                color: AppColors.navy,
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 128,
            child: BarChart(
              BarChartData(
                maxY: maxY * 1.22,
                alignment: BarChartAlignment.spaceAround,
                borderData: FlBorderData(show: false),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: maxY / 2 <= 0 ? 1 : maxY / 2,
                  getDrawingHorizontalLine: (_) =>
                      const FlLine(color: AppColors.line, strokeWidth: 1, dashArray: [4, 4]),
                ),
                titlesData: FlTitlesData(
                  leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 22,
                      getTitlesWidget: (v, meta) {
                        final i = v.toInt();
                        if (i < 0 || i >= stats.length) return const SizedBox();
                        // Label every third day plus the last, but never two
                        // adjacent labels — they collide at this width.
                        final isLast = i == stats.length - 1;
                        if (!isLast && (i % 3 != 0 || i == stats.length - 2)) {
                          return const SizedBox();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            DateFormat('d/M').format(stats[i].day),
                            style: const TextStyle(fontSize: 9.5, color: AppColors.inkFaint),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => AppColors.ink,
                    getTooltipItem: (g, gi, r, ri) => BarTooltipItem(
                      '${DateFormat('d MMM').format(stats[gi].day)}\n'
                      '${money0.format(stats[gi].collected)}',
                      const TextStyle(
                          color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < stats.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: stats[i].collected,
                          width: 11,
                          borderRadius: BorderRadius.circular(4),
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: i == stats.length - 1
                                ? [AppColors.navy, AppColors.cyan]
                                : [
                                    AppColors.cyan.withValues(alpha: .45),
                                    AppColors.cyan.withValues(alpha: .85)
                                  ],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────── Activity ─────────────────────────

  Widget _activityPreview(BuildContext context, AppState s) {
    final items = s.actions.take(3).toList();
    if (items.isEmpty) {
      return const PCard(
        child: EmptyState(
          icon: Icons.auto_awesome,
          title: 'Nothing yet',
          body: 'Munim will log every call and message here.',
        ),
      );
    }
    return PCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(indent: 56),
            _activityRow(context, items[i]),
          ],
        ],
      ),
    );
  }

  Widget _activityRow(BuildContext context, AgentAction a) {
    final c = statusColor(a.status);
    return InkWell(
      onTap: () => ShellNav.of(context)?.go(2),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: c.withValues(alpha: .11),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(a.channel.icon, size: 16, color: c),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          a.customerName,
                          style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink),
                        ),
                      ),
                      Text(relTime(a.createdAt),
                          style: const TextStyle(fontSize: 10.5, color: AppColors.inkFaint)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    a.outcome ?? a.intent,
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.inkSoft, height: 1.35),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── Payments ─────────────────────────

  Widget _recentPayments(BuildContext context, AppState s) {
    final items = s.txns.take(4).toList();
    return PCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(indent: 60),
            _txnRow(items[i]),
          ],
        ],
      ),
    );
  }

  Widget _txnRow(Txn t) {
    final ok = t.status == TxnStatus.success;
    final color = switch (t.status) {
      TxnStatus.success => AppColors.success,
      TxnStatus.pending => AppColors.warn,
      TxnStatus.refunded => AppColors.munim,
      TxnStatus.failed => AppColors.danger,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Initials(t.payerName, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.payerName,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.ink)),
                const SizedBox(height: 2),
                Text(
                  '${t.method.label}  ·  ${DateFormat('h:mm a').format(t.at)}',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.inkSoft),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '+ ${money0.format(t.amount)}',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: ok ? AppColors.ink : AppColors.inkFaint,
                  decoration: t.status == TxnStatus.failed ? TextDecoration.lineThrough : null,
                ),
              ),
              const SizedBox(height: 3),
              if (!ok) Pill(t.status.label, color: color, fontSize: 9.5),
            ],
          ),
        ],
      ),
    );
  }
}


/// One tap to the thing that needs a decision. Big number, plain label, no
/// chart — these are meant to be read and acted on, not studied.
class _NeedsCard extends StatelessWidget {
  const _NeedsCard({
    required this.count,
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final int count;
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      color: color.withValues(alpha: .09),
      border: Border.all(color: color.withValues(alpha: .35)),
      child: Row(
        children: [
          Icon(icon, size: 22, color: color),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: color,
                    height: 1.05,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded,
              size: 20, color: AppColors.inkFaint),
        ],
      ),
    );
  }
}
