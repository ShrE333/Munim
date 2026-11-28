import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

class LoansScreen extends StatelessWidget {
  const LoansScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final monthly = s.txns
        .where((t) =>
            t.status == TxnStatus.success &&
            t.at.isAfter(DateTime.now().subtract(const Duration(days: 30))))
        .fold(0.0, (a, t) => a + t.amount);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: const Text('Business loans')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: AppColors.munimGradient,
              borderRadius: BorderRadius.circular(18),
              boxShadow: Tok.soft,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const MunimAvatar(size: 38, speaking: true),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Munim reads these for you',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(height: 7),
                      Text(
                        'The lender decides, not Munim. What Munim does is tell you plainly '
                        'what an offer costs, whether the EMI fits your '
                        '${money0.format(monthly)} monthly collection, and exactly why '
                        'something was declined.',
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: .88),
                            fontSize: 12.5,
                            height: 1.55),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SectionHeader('Your offers'),
          for (final l in s.loans) ...[
            _LoanCard(loan: l, monthlyCollection: monthly),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 8),
          PCard(
            color: AppColors.warnTint,
            border: Border.all(color: AppColors.warn.withValues(alpha: .3)),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_rounded, size: 18, color: AppColors.warn),
                SizedBox(width: 11),
                Expanded(
                  child: Text(
                    'Munim never advises taking a loan to repay udhaar. If money is stuck '
                    'with customers, collecting it costs nothing — borrowing against it costs interest.',
                    style: TextStyle(fontSize: 12.5, color: AppColors.ink, height: 1.55),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LoanCard extends StatefulWidget {
  final LoanOffer loan;
  final double monthlyCollection;
  const _LoanCard({required this.loan, required this.monthlyCollection});

  @override
  State<_LoanCard> createState() => _LoanCardState();
}

class _LoanCardState extends State<_LoanCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final l = widget.loan;
    final color = switch (l.decision) {
      LoanDecision.offered => AppColors.success,
      LoanDecision.needsInfo => AppColors.warn,
      LoanDecision.declined => AppColors.danger,
      LoanDecision.active => AppColors.munim,
    };
    final label = switch (l.decision) {
      LoanDecision.offered => 'Ready to accept',
      LoanDecision.needsInfo => 'Documents needed',
      LoanDecision.declined => 'Declined',
      LoanDecision.active => 'Active',
    };
    final ratio = widget.monthlyCollection == 0
        ? 0.0
        : l.emi / widget.monthlyCollection * 100;

    return PCard(
      padding: EdgeInsets.zero,
      border: Border.all(color: color.withValues(alpha: .3)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(l.lender,
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink,
                              height: 1.35)),
                    ),
                    const SizedBox(width: 8),
                    Pill(label, color: color),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(money0.format(l.maxAmount),
                        style: const TextStyle(
                            fontSize: 27,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink,
                            letterSpacing: -1.1)),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text('at ${l.interestAnnual}% p.a.',
                          style: const TextStyle(
                              fontSize: 12.5, color: AppColors.inkSoft)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: _kv('EMI', money0.format(l.emi))),
                    Expanded(child: _kv('Tenure', '${l.tenureMonths} mo')),
                    Expanded(
                        child: _kv('Processing', money0.format(l.processingFee))),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.canvas,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Text('You repay in total',
                              style: TextStyle(
                                  fontSize: 12.5, color: AppColors.inkSoft)),
                          const Spacer(),
                          Text(money0.format(l.totalRepayable),
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.ink)),
                        ],
                      ),
                      const SizedBox(height: 7),
                      Row(
                        children: [
                          const Text('Extra you pay as interest',
                              style: TextStyle(
                                  fontSize: 12.5, color: AppColors.inkSoft)),
                          const Spacer(),
                          Text(money0.format(l.totalInterest),
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.danger)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 13),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: AppColors.skyTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const MunimAvatar(size: 24, active: false),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'EMI is ${ratio.toStringAsFixed(0)}% of your monthly collection. '
                          '${ratio < 25 ? 'Comfortable — you can carry this.' : ratio < 40 ? 'Heavy. Take a smaller amount or a longer tenure.' : 'Too heavy. Munim would not take this at this amount.'}',
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.ink, height: 1.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.canvas,
                border: const Border(top: BorderSide(color: AppColors.line)),
                borderRadius: _open
                    ? null
                    : const BorderRadius.only(
                        bottomLeft: Radius.circular(Tok.radius),
                        bottomRight: Radius.circular(Tok.radius),
                      ),
              ),
              child: Row(
                children: [
                  Icon(
                    l.decision == LoanDecision.declined
                        ? Icons.help_outline_rounded
                        : Icons.article_outlined,
                    size: 16,
                    color: AppColors.munim,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    l.decision == LoanDecision.declined
                        ? 'Why was this declined?'
                        : 'Why am I seeing this offer?',
                    style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.munim),
                  ),
                  const Spacer(),
                  Icon(
                    _open
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 19,
                    color: AppColors.munim,
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 200),
            crossFadeState: _open ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              decoration: const BoxDecoration(
                color: AppColors.canvas,
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(Tok.radius),
                  bottomRight: Radius.circular(Tok.radius),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('THE REASONS',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: AppColors.inkFaint,
                          letterSpacing: .8)),
                  const SizedBox(height: 8),
                  for (final r in l.reasons)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            l.decision == LoanDecision.declined
                                ? Icons.remove_circle_outline_rounded
                                : Icons.check_circle_outline_rounded,
                            size: 14,
                            color: l.decision == LoanDecision.declined
                                ? AppColors.danger
                                : AppColors.success,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(r,
                                style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.ink,
                                    height: 1.5)),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  const Text('WHAT TO DO NEXT',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: AppColors.inkFaint,
                          letterSpacing: .8)),
                  const SizedBox(height: 8),
                  for (final r in l.improveSteps)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.arrow_forward_rounded,
                              size: 14, color: AppColors.munim),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(r,
                                style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.ink,
                                    height: 1.5)),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (l.decision == LoanDecision.offered)
                    ElevatedButton(
                      onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                              'Prototype — the lender journey is not wired up in this demo.'),
                        ),
                      ),
                      child: const Text('Accept this offer'),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: () {
                        context.read<AppState>().send(
                            l.decision == LoanDecision.declined
                                ? 'Mera loan application reject kyun hua?'
                                : 'Mujhe loan offer samjhao');
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Munim has answered in Chat')),
                        );
                      },
                      icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                      label: const Text('Ask Munim about this'),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: const TextStyle(fontSize: 11, color: AppColors.inkSoft)),
          const SizedBox(height: 3),
          Text(v,
              style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink)),
        ],
      );
}
