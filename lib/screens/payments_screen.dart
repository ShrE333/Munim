import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../config/app_config.dart';
import '../services/api_client.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

class PaymentsScreen extends StatefulWidget {
  const PaymentsScreen({super.key});

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> {
  int _filter = 0;
  static const _filters = ['All', 'UPI', 'Card', 'Wallet', 'Failed', 'Refunds'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadLinks());
  }

  /// Payment links the backend has sent out, and whether the money arrived.
  ///
  /// A link that was paid outside it — cash at the counter, a direct UPI
  /// transfer — still has to be closed off, or the customer keeps being chased
  /// for money they already handed over. **Mark as received** is that escape
  /// hatch, and it is the single most important button on this screen.
  List<PaymentLink> _links = const [];
  bool _loadingLinks = false;
  final _settling = <String>{};

  Future<void> _loadLinks() async {
    if (!AppConfig.instance.apiLive) return;
    setState(() => _loadingLinks = true);
    final res = await ApiClient.instance.payments();
    if (!mounted) return;
    setState(() {
      _loadingLinks = false;
      if (res.ok) _links = res.value!;
    });
  }

  Widget _linksSection() {
    final pending = _links.where((l) => !l.isPaid).toList();
    if (pending.isEmpty) {
      if (!_loadingLinks) return const SizedBox.shrink();
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final total = pending.fold<double>(0, (sum, l) => sum + l.amount);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.link_rounded, size: 17, color: AppColors.warn),
              const SizedBox(width: 8),
              Text(
                'Awaiting payment · ${money0.format(total)}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final l in pending) ...[
            PCard(
              padding: const EdgeInsets.all(13),
              child: Row(
                children: [
                  Initials(l.customerName, size: 36),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.customerName,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${money0.format(l.amount)} · ${l.status}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.inkSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_settling.contains(l.id))
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    TextButton(
                      onPressed: () => _markPaid(l),
                      child: const Text('Mark as received'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 9),
          ],
        ],
      ),
    );
  }

  Future<void> _markPaid(PaymentLink l) async {
    final via = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('How did ${l.customerName} pay?'),
        content: Text(
          '${money0.format(l.amount)} will be recorded against their khata '
          'and Munim will stop chasing it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 'cash'),
            child: const Text('Cash'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, 'upi'),
            child: const Text('UPI'),
          ),
        ],
      ),
    );
    if (via == null || !mounted) return;

    setState(() => _settling.add(l.id));
    final res = await ApiClient.instance.markPaid(l.id, via: via);
    if (!mounted) return;
    setState(() => _settling.remove(l.id));

    if (res.ok) {
      await _loadLinks();
      if (mounted) await context.read<AppState>().refreshFromBackend();
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(res.ok
            ? '${money0.format(l.amount)} received from ${l.customerName}'
            : 'Could not update — ${res.error}'),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();

    final list = s.txns.where((t) {
      return switch (_filter) {
        1 => t.method == PayMethod.upi,
        2 => t.method == PayMethod.card,
        3 => t.method == PayMethod.wallet,
        4 => t.status == TxnStatus.failed,
        5 => t.status == TxnStatus.refunded,
        _ => true,
      };
    }).toList();

    // Group by day.
    final groups = <String, List<Txn>>{};
    for (final t in list) {
      final key = DateFormat('yyyy-MM-dd').format(t.at);
      groups.putIfAbsent(key, () => []).add(t);
    }

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: const Text('Payments'),
        actions: [
          if (s.cfg.apiLive)
            IconButton(
              tooltip: 'Refresh',
              onPressed: () {
                _loadLinks();
                s.refreshFromBackend();
              },
              icon: const Icon(Icons.refresh_rounded),
            )
          else
            IconButton(
              tooltip: 'Simulate a payment',
              onPressed: () {
                s.simulateIncomingPayment();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('New payment received')),
                );
              },
              icon: const Icon(Icons.add_circle_outline_rounded),
            ),
        ],
      ),
      body: Column(
        children: [
          _summary(s),
          _linksSection(),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: SizedBox(
              height: 32,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _filters.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final on = _filter == i;
                  return InkWell(
                    onTap: () => setState(() => _filter = i),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
                      decoration: BoxDecoration(
                        color: on ? AppColors.navy : AppColors.canvas,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _filters[i],
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: on ? Colors.white : AppColors.inkSoft,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          Expanded(
            child: groups.isEmpty
                ? const EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No payments',
                    body: 'Nothing matches this filter yet.',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                    itemCount: groups.length,
                    itemBuilder: (context, i) {
                      final key = groups.keys.elementAt(i);
                      final items = groups[key]!;
                      final day = DateTime.parse(key);
                      final total = items
                          .where((t) => t.status == TxnStatus.success)
                          .fold(0.0, (a, t) => a + t.amount);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 16, 4, 9),
                            child: Row(
                              children: [
                                Text(
                                  _dayLabel(day),
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.ink),
                                ),
                                const Spacer(),
                                Text(
                                  money0.format(total),
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.inkSoft),
                                ),
                              ],
                            ),
                          ),
                          PCard(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              children: [
                                for (var j = 0; j < items.length; j++) ...[
                                  if (j > 0) const Divider(indent: 60),
                                  _row(context, items[j]),
                                ],
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  String _dayLabel(DateTime d) {
    final n = DateTime.now();
    final diff = DateTime(n.year, n.month, n.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return DateFormat('EEEE, d MMM').format(d);
  }

  Widget _summary(AppState s) {
    final month = s.txns.where((t) =>
        t.status == TxnStatus.success &&
        t.at.isAfter(DateTime.now().subtract(const Duration(days: 30))));
    final total = month.fold(0.0, (a, t) => a + t.amount);
    final fees = s.txns
        .where((t) => t.at.isAfter(DateTime.now().subtract(const Duration(days: 30))))
        .fold(0.0, (a, t) => a + t.mdrFee);

    return Container(
      color: AppColors.navy,
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Last 30 days',
                    style: TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 4),
                Text(money0.format(total),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.1)),
                const SizedBox(height: 2),
                Text('${month.length} successful payments',
                    style: const TextStyle(color: Colors.white60, fontSize: 11.5)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Text(money2.format(fees),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                const Text('fees charged',
                    style: TextStyle(color: Colors.white60, fontSize: 10)),
                const SizedBox(height: 4),
                Text('${(fees / (total == 0 ? 1 : total) * 100).toStringAsFixed(2)}% of sales',
                    style: const TextStyle(color: AppColors.gold, fontSize: 9.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, Txn t) {
    final ok = t.status == TxnStatus.success;
    final color = switch (t.status) {
      TxnStatus.success => AppColors.success,
      TxnStatus.pending => AppColors.warn,
      TxnStatus.refunded => AppColors.munim,
      TxnStatus.failed => AppColors.danger,
    };
    return InkWell(
      onTap: () => _detail(context, t),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Initials(t.payerName, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.payerName,
                      style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink)),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(t.method.icon, size: 11, color: AppColors.inkFaint),
                      const SizedBox(width: 4),
                      Text(
                        '${t.method.label} · ${DateFormat('h:mm a').format(t.at)}',
                        style: const TextStyle(fontSize: 11.5, color: AppColors.inkSoft),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${t.status == TxnStatus.refunded ? '− ' : '+ '}${money0.format(t.amount)}',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: ok ? AppColors.ink : AppColors.inkFaint,
                    decoration:
                        t.status == TxnStatus.failed ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 3),
                if (!ok)
                  Pill(t.status.label, color: color, fontSize: 9.5)
                else if (!t.settled)
                  const Pill('Settling', color: AppColors.cyanDark, fontSize: 9.5),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _detail(BuildContext context, Txn t) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: AppColors.line, borderRadius: BorderRadius.circular(4)),
            ),
            const SizedBox(height: 22),
            Initials(t.payerName, size: 56),
            const SizedBox(height: 12),
            Text(money2.format(t.amount),
                style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                    letterSpacing: -1.2)),
            const SizedBox(height: 5),
            Text(t.payerName,
                style: const TextStyle(fontSize: 14, color: AppColors.inkSoft)),
            const SizedBox(height: 12),
            Pill(t.status.label,
                color: switch (t.status) {
                  TxnStatus.success => AppColors.success,
                  TxnStatus.pending => AppColors.warn,
                  TxnStatus.refunded => AppColors.munim,
                  TxnStatus.failed => AppColors.danger,
                },
                fontSize: 12),
            const SizedBox(height: 22),
            _kv('Paid via', t.method.label),
            _kv('From', t.payerVpa),
            _kv('Date', DateFormat('d MMM yyyy, h:mm a').format(t.at)),
            _kv('Transaction ID', t.id),
            _kv('RRN / UTR', t.rrn),
            _kv('Fee charged', t.mdrFee == 0 ? 'Zero — UPI is free' : money2.format(t.mdrFee)),
            _kv('Settlement', t.settled ? 'Credited to HDFC ••••4412' : 'Next cycle, 11:00 am'),
          ],
        ),
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Text(k, style: const TextStyle(fontSize: 13, color: AppColors.inkSoft)),
            const Spacer(),
            Flexible(
              child: Text(v,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink)),
            ),
          ],
        ),
      );
}
