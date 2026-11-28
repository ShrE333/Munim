import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../services/api_client.dart';
import '../services/munim_brain.dart' show inr;
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Khata requests waiting on the merchant.
///
/// This is the gate that makes the two-sided khata trustworthy. A customer
/// scans the QR and states an amount; nothing reaches the ledger until the
/// merchant approves it here. An entry both sides agreed to cannot become a
/// dispute three weeks later, which is the single most common way a small
/// merchant loses money.
///
/// The merchant can also correct the figure before approving — the common
/// real case being a customer who types 500 for goods worth 550.
class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({super.key});

  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  /// Refs currently being sent, so a double tap cannot approve twice.
  final _busy = <String>{};

  @override
  void initState() {
    super.initState();
    // Fresh on open: an approval may have landed while another screen was up.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppState>().refreshFromBackend();
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final pending = app.approvals;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: const Text('Approvals'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => app.refreshFromBackend(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: app.refreshFromBackend,
        child: pending.isEmpty
            ? ListView(
                children: [
                  const SizedBox(height: 40),
                  EmptyState(
                    icon: Icons.verified_outlined,
                    title: app.apiReady
                        ? 'Nothing waiting'
                        : 'Approvals need the backend',
                    body: app.apiReady
                        ? 'When a customer scans your Khata QR and enters an '
                            'amount, it lands here for you to approve before '
                            'it touches the ledger.'
                        : 'Set a backend URL in Profile → Developer settings. '
                            'Until then the app runs on its offline book.',
                  ),
                ],
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
                itemCount: pending.length + 1,
                separatorBuilder: (_, __) => const SizedBox(height: 11),
                itemBuilder: (c, i) {
                  if (i == 0) return _header(pending);
                  return _RequestCard(
                    req: pending[i - 1],
                    busy: _busy.contains(pending[i - 1].ref),
                    onApprove: (amount) =>
                        _act(pending[i - 1], amount: amount, approve: true),
                    onReject: () => _act(pending[i - 1], approve: false),
                  );
                },
              ),
      ),
    );
  }

  Widget _header(List<KhataRequest> pending) {
    final total = pending.fold<double>(0, (s, r) => s + r.amount);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: PCard(
        color: AppColors.skyTint,
        child: Row(
          children: [
            const MunimAvatar(size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${pending.length} waiting · ${inr(total)}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    'Nothing here is in your khata yet. Approve to record it, '
                    'reject if the customer has it wrong.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.inkSoft,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _act(
    KhataRequest req, {
    double? amount,
    required bool approve,
  }) async {
    if (_busy.contains(req.ref)) return;
    // Read before the confirm dialog: the widget may be gone after an await.
    final app = context.read<AppState>();

    if (!approve) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Reject this request?'),
          content: Text(
            '${req.customerName} asked to record ${inr(req.amount)}. '
            'Rejecting records nothing and tells them it was declined.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Reject'),
            ),
          ],
        ),
      );
      if (sure != true) return;
    }

    setState(() => _busy.add(req.ref));
    final msg = approve
        ? await app.approveKhataRequest(req.ref, amount: amount)
        : await app.rejectKhataRequest(req.ref);
    if (!mounted) return;
    setState(() => _busy.remove(req.ref));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }
}

class _RequestCard extends StatefulWidget {
  const _RequestCard({
    required this.req,
    required this.busy,
    required this.onApprove,
    required this.onReject,
  });

  final KhataRequest req;
  final bool busy;
  final void Function(double? amount) onApprove;
  final VoidCallback onReject;

  @override
  State<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<_RequestCard> {
  bool _editing = false;
  late final _amount = TextEditingController(
    text: widget.req.amount.toStringAsFixed(0),
  );

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  double? get _corrected {
    final v = double.tryParse(_amount.text.trim());
    if (v == null || v <= 0) return null;
    return v == widget.req.amount ? null : v;
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.req;
    final credit = r.isCredit;

    return PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Initials(r.customerName, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.customerName,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      r.phone.isEmpty ? 'No number on file' : r.phone,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              Pill(
                credit ? 'New udhaar' : 'Repayment',
                color: credit ? AppColors.warn : AppColors.success,
                icon: credit
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: AppColors.canvas,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        credit
                            ? 'Goods taken on credit'
                            : 'Money coming back to you',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.inkSoft,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (_editing)
                        TextField(
                          controller: _amount,
                          autofocus: true,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            prefixText: '₹ ',
                            border: UnderlineInputBorder(),
                          ),
                        )
                      else
                        Text(
                          inr(r.amount),
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink,
                            letterSpacing: -.5,
                          ),
                        ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: widget.busy
                      ? null
                      : () => setState(() => _editing = !_editing),
                  icon: Icon(
                    _editing ? Icons.check_rounded : Icons.edit_outlined,
                    size: 16,
                  ),
                  label: Text(_editing ? 'Done' : 'Correct'),
                ),
              ],
            ),
          ),
          if (_editing && _corrected != null) ...[
            const SizedBox(height: 9),
            Text(
              'Will be recorded as ${inr(_corrected!)} instead of '
              '${inr(r.amount)}.',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.warn,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: widget.busy ? null : widget.onReject,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    side: const BorderSide(color: AppColors.danger),
                  ),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text('Reject'),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed:
                      widget.busy ? null : () => widget.onApprove(_corrected),
                  icon: widget.busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(Colors.white),
                          ),
                        )
                      : const Icon(Icons.check_rounded, size: 18),
                  label: Text(
                    _corrected == null
                        ? 'Approve'
                        : 'Approve ${inr(_corrected!)}',
                  ),
                ),
              ),
            ],
          ),
          if (r.createdAt != null) ...[
            const SizedBox(height: 9),
            Text(
              'Asked ${_ago(r.createdAt!)}',
              style: const TextStyle(fontSize: 11.5, color: AppColors.inkFaint),
            ),
          ],
        ],
      ),
    );
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} hr ago';
    return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago';
  }
}
