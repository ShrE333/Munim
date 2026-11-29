import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

class SettlementsScreen extends StatelessWidget {
  const SettlementsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final list = s.settlements;
    final credited = list.where((x) => x.credited).toList();
    final total7 = credited.fold(0.0, (a, x) => a + x.netCredited);
    final fees7 = credited.fold(0.0, (a, x) => a + x.deductions);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: const Text('Settlements')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: AppColors.brandGradient,
              borderRadius: BorderRadius.circular(18),
              boxShadow: Tok.soft,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Credited in the last 7 days',
                    style: TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 5),
                Text(money2.format(total7),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 31,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.3)),
                const SizedBox(height: 4),
                Text('to HDFC ••••4412  ·  ${money2.format(fees7)} deducted in all',
                    style: const TextStyle(color: Colors.white60, fontSize: 11.5)),
                if (s.pendingSettlement != null) ...[
                  const SizedBox(height: 15),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.schedule_rounded, size: 16, color: AppColors.gold),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            '${money0.format(s.pendingSettlement!.grossSales)} from today '
                            'is being processed — in your bank by 11:00 am tomorrow.',
                            style: const TextStyle(
                                color: Colors.white, fontSize: 12, height: 1.45),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          _munimNote(context, s),
          const SectionHeader('Cycle by cycle'),
          for (final st in list) ...[
            _SettlementCard(settlement: st),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  Widget _munimNote(BuildContext context, AppState s) {
    final st = s.settlements.firstWhere((x) => x.credited,
        orElse: () => s.settlements.first);
    final gap = st.grossSales - st.netCredited;

    // Name the deductions that actually happened, largest first, so the
    // explanation can never contradict the breakdown below it.
    final lines = [...st.lines.where((l) => l.isDeduction && l.amount > 0)]
      ..sort((a, b) => b.amount.compareTo(a.amount));
    // Lowercase only the first letter so acronyms (MDR, GST) survive.
    final names = lines
        .map((l) => l.label.isEmpty
            ? l.label
            : l.label[0].toLowerCase() + l.label.substring(1))
        .toList();
    final reason = switch (names.length) {
      0 => 'nothing was deducted at all',
      1 => 'all of it is ${names.first}',
      _ =>
        'it is ${names.sublist(0, names.length - 1).join(', ')} and ${names.last}',
    };

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: PCard(
        color: AppColors.skyTint,
        border: Border.all(color: AppColors.munim.withValues(alpha: .18)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MunimAvatar(size: 34),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Munim explains',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.munim)),
                  const SizedBox(height: 6),
                  Text(
                    'On ${DateFormat('d MMM').format(st.cycleDate)} you sold '
                    '${money2.format(st.grossSales)} but ${money2.format(st.netCredited)} '
                    'reached the bank. The ${money2.format(gap)} gap is not missing money — '
                    '$reason. Every rupee is listed below.',
                    style: const TextStyle(
                        fontSize: 12.5, color: AppColors.ink, height: 1.55),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettlementCard extends StatefulWidget {
  final Settlement settlement;
  const _SettlementCard({required this.settlement});

  @override
  State<_SettlementCard> createState() => _SettlementCardState();
}

class _SettlementCardState extends State<_SettlementCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final st = widget.settlement;
    return PCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            borderRadius: BorderRadius.circular(Tok.radius),
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (st.credited ? AppColors.success : AppColors.warn)
                          .withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      st.credited
                          ? Icons.account_balance_rounded
                          : Icons.hourglass_top_rounded,
                      size: 18,
                      color: st.credited ? AppColors.success : AppColors.warn,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(DateFormat('EEEE, d MMM').format(st.cycleDate),
                            style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.ink)),
                        const SizedBox(height: 3),
                        Text(
                          st.credited
                              ? 'UTR ${st.utr}'
                              : 'Processing — credits by 11:00 am tomorrow',
                          style: const TextStyle(
                              fontSize: 11.5, color: AppColors.inkSoft),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(money0.format(st.netCredited),
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink)),
                      Text('of ${money0.format(st.grossSales)}',
                          style: const TextStyle(
                              fontSize: 10.5, color: AppColors.inkFaint)),
                    ],
                  ),
                  Icon(
                    _open
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: AppColors.inkFaint,
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 200),
            crossFadeState: _open ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Padding(
              padding: const EdgeInsets.fromLTRB(15, 0, 15, 15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(height: 18),
                  _row('Gross sales', st.grossSales, bold: true),
                  const SizedBox(height: 4),
                  for (final l in st.lines) ...[
                    _DeductionRow(line: l),
                    const SizedBox(height: 4),
                  ],
                  const Divider(height: 18),
                  _row('Credited to ${st.bankAccount}', st.netCredited,
                      bold: true, color: AppColors.success),
                  if (st.creditedAt != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Credited ${DateFormat('d MMM, h:mm a').format(st.creditedAt!)}',
                      style: const TextStyle(fontSize: 11, color: AppColors.inkFaint),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String k, double v, {bool bold = false, Color? color}) => Row(
        children: [
          Expanded(
            child: Text(k,
                style: TextStyle(
                    fontSize: 13,
                    color: color ?? AppColors.ink,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
          ),
          Text(money2.format(v),
              style: TextStyle(
                  fontSize: 13.5,
                  color: color ?? AppColors.ink,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
        ],
      );
}

class _DeductionRow extends StatefulWidget {
  final SettlementLine line;
  const _DeductionRow({required this.line});

  @override
  State<_DeductionRow> createState() => _DeductionRowState();
}

class _DeductionRowState extends State<_DeductionRow> {
  bool _why = false;

  @override
  Widget build(BuildContext context) {
    final l = widget.line;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: l.explain.isEmpty ? null : () => setState(() => _why = !_why),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                const Text('− ',
                    style: TextStyle(fontSize: 13, color: AppColors.inkSoft)),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(l.label,
                            style: const TextStyle(
                                fontSize: 12.5, color: AppColors.inkSoft)),
                      ),
                      if (l.explain.isNotEmpty) ...[
                        const SizedBox(width: 5),
                        Icon(
                          _why
                              ? Icons.help_rounded
                              : Icons.help_outline_rounded,
                          size: 13,
                          color: AppColors.munim,
                        ),
                      ],
                    ],
                  ),
                ),
                Text(money2.format(l.amount),
                    style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.inkSoft,
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
        if (_why)
          Container(
            margin: const EdgeInsets.only(top: 4, bottom: 6, left: 14),
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: AppColors.skyTint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const MunimAvatar(size: 20, active: false),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(l.explain,
                      style: const TextStyle(
                          fontSize: 11.5, color: AppColors.ink, height: 1.5)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
