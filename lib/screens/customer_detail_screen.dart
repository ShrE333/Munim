import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/models.dart';
import '../services/api_client.dart';
import '../services/guardrails.dart';
import '../services/munim_brain.dart';
import '../services/scheduler.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

class CustomerDetailScreen extends StatefulWidget {
  final String customerId;
  const CustomerDetailScreen({super.key, required this.customerId});

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  @override
  void initState() {
    super.initState();
    // The customer list carries a balance, not a history. Opening the screen
    // fetches the real entries and repayments, which is what the ledger below
    // is built from.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<AppState>().loadCustomerDetail(widget.customerId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final customerId = widget.customerId;
    final s = context.watch<AppState>();
    final c = s.customerById(customerId);
    if (c == null) {
      return const Scaffold(body: Center(child: Text('Customer not found')));
    }

    final plan = Scheduler.plan(c);
    final verdict =
        Guardrails.evaluate(customer: c, channel: plan.channel, when: DateTime.now());

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: Text(c.name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          _balanceHeader(context, c),
          const SectionHeader('Munim\'s plan', icon: Icons.psychology_rounded),
          _planCard(context, s, c, plan, verdict),
          const SectionHeader('Customer profile'),
          _profileCard(c),
          const SectionHeader('Udhaar entries'),
          _entries(context, s, c),
          if (c.repayments.isNotEmpty) ...[
            const SectionHeader('Repayments received'),
            _repayments(c),
          ],
          const SizedBox(height: 18),
          _actionRow(context, s, c),
        ],
      ),
    );
  }

  // ───────────────────────── Header ─────────────────────────

  Widget _balanceHeader(BuildContext context, Customer c) {
    final color = udhaarColor(c);
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withValues(alpha: .10), color.withValues(alpha: .03)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: .25)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Initials(c.name, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.name,
                        style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink,
                            letterSpacing: -.4)),
                    const SizedBox(height: 2),
                    Text('+91 ${c.phone}',
                        style: const TextStyle(fontSize: 12.5, color: AppColors.inkSoft)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Outstanding',
                        style: TextStyle(fontSize: 11.5, color: AppColors.inkSoft)),
                    const SizedBox(height: 3),
                    Text(
                      money0.format(c.outstanding),
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: color,
                        letterSpacing: -1.2,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Pill(
                    c.outstanding <= 0
                        ? 'Cleared'
                        : c.isOverdue
                            ? '${daysLabel(c.daysOverdue)} overdue'
                            : 'Due ${DateFormat('d MMM').format(c.dueDate)}',
                    color: color,
                    fontSize: 11.5,
                  ),
                  const SizedBox(height: 7),
                  Text('Given ${money0.format(c.totalGiven)}',
                      style: const TextStyle(fontSize: 11, color: AppColors.inkSoft)),
                  Text('Paid ${money0.format(c.totalPaid)}',
                      style: const TextStyle(fontSize: 11, color: AppColors.inkSoft)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: c.totalGiven == 0 ? 0 : (c.totalPaid / c.totalGiven).clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: color.withValues(alpha: .15),
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────── Plan ─────────────────────────

  Widget _planCard(BuildContext context, AppState s, Customer c, ContactPlan plan,
      GuardrailVerdict verdict) {
    return PCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(15),
            decoration: const BoxDecoration(
              gradient: AppColors.munimGradient,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(Tok.radius),
                topRight: Radius.circular(Tok.radius),
              ),
            ),
            child: Row(
              children: [
                const MunimAvatar(size: 34, speaking: true),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        verdict.allowed
                            ? '${plan.channel.label} · ${MunimBrain.friendlyWhen(plan.when)}'
                            : 'Holding back on purpose',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        verdict.allowed
                            ? '${(plan.recoveryProbability * 100).round()}% chance this converts to money'
                            : '${verdict.blockedBy.length} guardrail${verdict.blockedBy.length == 1 ? '' : 's'} triggered',
                        style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('WHY THIS TIMING',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkFaint,
                        letterSpacing: .8)),
                const SizedBox(height: 7),
                Text(plan.why,
                    style: const TextStyle(
                        fontSize: 13, color: AppColors.ink, height: 1.55)),
                const SizedBox(height: 16),
                const Text('WHAT MUNIM WILL SAY',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkFaint,
                        letterSpacing: .8)),
                const SizedBox(height: 7),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: AppColors.canvas,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.graphic_eq_rounded,
                              size: 13, color: AppColors.munim),
                          const SizedBox(width: 6),
                          Text('in ${c.language}',
                              style: const TextStyle(
                                  fontSize: 10.5,
                                  color: AppColors.munim,
                                  fontWeight: FontWeight.w700)),
                          const Spacer(),
                          InkWell(
                            onTap: () => s.voice.speak(
                              plan.channel == ActionChannel.voiceCall
                                  ? MunimBrain.callScript(c)
                                  : MunimBrain.messageScript(c),
                              language: c.language,
                            ),
                            child: const Row(
                              children: [
                                Icon(Icons.play_circle_fill_rounded,
                                    size: 15, color: AppColors.munim),
                                SizedBox(width: 4),
                                Text('Play',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.munim,
                                        fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        plan.channel == ActionChannel.voiceCall
                            ? MunimBrain.callScript(c)
                            : MunimBrain.messageScript(c),
                        style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.ink,
                            height: 1.6,
                            fontStyle: FontStyle.italic),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const Text('COMPLIANCE CHECKS',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkFaint,
                        letterSpacing: .8)),
                const SizedBox(height: 8),
                for (final p in verdict.passed)
                  _check(p, ok: true),
                for (final b in verdict.blockedBy)
                  _check(b, ok: false),
                if (verdict.deferTo != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: AppColors.warnTint,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.update_rounded, size: 15, color: AppColors.warn),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Rescheduled to ${whenLabel(verdict.deferTo!)}',
                            style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.ink,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _check(String text, {required bool ok}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.cancel_rounded,
            size: 15,
            color: ok ? AppColors.success : AppColors.warn,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: const TextStyle(
                    fontSize: 12, color: AppColors.inkSoft, height: 1.45)),
          ),
        ],
      ),
    );
  }

  // ───────────────────────── Profile ─────────────────────────

  Widget _profileCard(Customer c) {
    final payday = Scheduler.nextPayday(c, DateTime.now());
    return PCard(
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _stat('Risk band', '${c.riskBand}/5', _riskColor(c.riskBand))),
              Expanded(
                  child: _stat('Avg days late', c.avgDaysLate.toStringAsFixed(1),
                      c.avgDaysLate > 7 ? AppColors.danger : AppColors.success)),
              Expanded(
                  child: _stat('Next payday', DateFormat('d MMM').format(payday),
                      AppColors.munim)),
            ],
          ),
          const Divider(height: 24),
          Row(
            children: [
              Icon(
                c.consentGiven ? Icons.verified_user_rounded : Icons.gpp_maybe_rounded,
                size: 17,
                color: c.consentGiven ? AppColors.success : AppColors.warn,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  c.consentGiven
                      ? 'DPDP consent on file — Munim may contact this customer.'
                      : 'No DPDP consent. Munim will not send automated reminders until '
                          'the customer confirms once.',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.inkSoft, height: 1.45),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Color _riskColor(int band) => switch (band) {
        1 || 2 => AppColors.success,
        3 => AppColors.warn,
        _ => AppColors.danger,
      };

  Widget _stat(String k, String v, Color c) => Column(
        children: [
          Text(v,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c)),
          const SizedBox(height: 3),
          Text(k,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 10.5, color: AppColors.inkSoft)),
        ],
      );

  // ───────────────────────── Entries ─────────────────────────

  Widget _entries(BuildContext context, AppState s, Customer c) {
    return PCard(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < c.entries.length; i++) ...[
            if (i > 0) const Divider(indent: 16, endIndent: 16),
            _entryRow(context, s, c, c.entries[i]),
          ],
        ],
      ),
    );
  }

  Widget _entryRow(BuildContext context, AppState s, Customer c, UdhaarEntry e) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(e.items,
                    style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink)),
              ),
              Text(money0.format(e.amount),
                  style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink)),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(DateFormat('d MMM, h:mm a').format(e.at),
                  style: const TextStyle(fontSize: 11, color: AppColors.inkFaint)),
              const Spacer(),
              if (e.customerConfirmed)
                Pill('Confirmed · ${e.confirmationRef}',
                    color: AppColors.success,
                    icon: Icons.verified_rounded,
                    fontSize: 10)
              else
                InkWell(
                  onTap: () => _showUdhaarQr(context, s, c, e),
                  child: const Pill('Not confirmed — tap to send QR',
                      color: AppColors.warn,
                      icon: Icons.qr_code_rounded,
                      fontSize: 10),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ───────────────────────── Repayments ─────────────────────────

  Widget _repayments(Customer c) {
    return PCard(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < c.repayments.length; i++) ...[
            if (i > 0) const Divider(indent: 16, endIndent: 16),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: AppColors.successTint,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.south_west_rounded,
                        size: 15, color: AppColors.success),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.repayments[i].via,
                            style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink)),
                        Text(DateFormat('d MMM, h:mm a').format(c.repayments[i].at),
                            style: const TextStyle(
                                fontSize: 11, color: AppColors.inkFaint)),
                      ],
                    ),
                  ),
                  Text('+ ${money0.format(c.repayments[i].amount)}',
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.success)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ───────────────────────── Actions ─────────────────────────

  Widget _actionRow(BuildContext context, AppState s, Customer c) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _recordPayment(context, s, c),
                icon: const Icon(Icons.payments_rounded, size: 17),
                label: const Text('Record payment'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () {
                  final v = s.runNow(c);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(v.allowed
                          ? 'Munim is contacting ${c.name} now'
                          : v.blockedBy.first),
                      backgroundColor: v.allowed ? AppColors.ink : AppColors.warn,
                    ),
                  );
                },
                icon: const Icon(Icons.auto_awesome, size: 17),
                label: const Text('Munim, chase'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => _showUdhaarQr(context, s, c, null),
          icon: const Icon(Icons.qr_code_2_rounded, size: 18),
          label: const Text('Show Udhaar confirmation QR'),
        ),
      ],
    );
  }

  void _recordPayment(BuildContext context, AppState s, Customer c) {
    final ctrl = TextEditingController(text: c.outstanding.round().toString());
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Record a payment from ${c.name}',
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink)),
            const SizedBox(height: 16),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              autofocus: true,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              decoration: const InputDecoration(prefixText: '₹ '),
            ),
            const SizedBox(height: 18),
            ElevatedButton(
              onPressed: () async {
                final amt = double.tryParse(ctrl.text) ?? 0;
                if (amt <= 0) return;
                final messenger = ScaffoldMessenger.of(context);
                Navigator.pop(ctx);
                final msg = await s.recordRepaymentRemote(
                  customerId: c.id,
                  amount: amt,
                  via: 'cash',
                  // One key for this submission; a retry reuses it rather
                  // than crediting the repayment twice.
                  idempotencyKey: ApiClient.newIdempotencyKey(),
                );
                messenger
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(content: Text(msg)));
              },
              child: const Text('Save to khata'),
            ),
          ],
        ),
      ),
    );
  }

  void _showUdhaarQr(BuildContext context, AppState s, Customer c, UdhaarEntry? entry) {
    final amount = entry?.amount ?? c.outstanding;
    final payload =
        'upi://pay?pa=${s.merchant.upiId}&pn=${Uri.encodeComponent(s.merchant.shopName)}'
        '&am=${amount.toStringAsFixed(2)}&cu=INR&tn=Udhaar-${c.id}';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.line,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 20),
              const Text('Smart Udhaar QR',
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                      letterSpacing: -.5)),
              const SizedBox(height: 7),
              Text(
                'The customer scans this once. That single scan records the udhaar on '
                'both sides and captures consent — so the amount can never be disputed later.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 12.5, color: AppColors.inkSoft, height: 1.5),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.line, width: 1.5),
                  boxShadow: Tok.soft,
                ),
                child: Column(
                  children: [
                    QrImageView(
                      data: payload,
                      size: 184,
                      backgroundColor: Colors.white,
                      eyeStyle: const QrEyeStyle(
                        eyeShape: QrEyeShape.square,
                        color: AppColors.navy,
                      ),
                      dataModuleStyle: const QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const PaytmLogo(size: 18),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.skyTint,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Text('Customer',
                            style: TextStyle(
                                fontSize: 12.5, color: AppColors.inkSoft)),
                        const Spacer(),
                        Text(c.name,
                            style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.ink)),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        const Text('Amount',
                            style: TextStyle(
                                fontSize: 12.5, color: AppColors.inkSoft)),
                        const Spacer(),
                        Text(money0.format(amount),
                            style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: AppColors.navy)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        s.send('Send udhaar confirmation QR to ${c.name}');
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Sent to ${c.name} on WhatsApp')),
                        );
                      },
                      icon: const Icon(Icons.send_rounded, size: 16),
                      label: const Text('Send'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: entry == null
                          ? null
                          : () {
                              s.confirmEntry(c.id, entry.id);
                              Navigator.pop(ctx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Customer confirmed. Munim can now follow up on this amount.'),
                                ),
                              );
                            },
                      icon: const Icon(Icons.check_rounded, size: 17),
                      label: const Text('Simulate scan'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
