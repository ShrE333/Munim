import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_client.dart';
import '../services/munim_brain.dart' show inr;
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Customer questions arriving over WhatsApp — "do you have Crocin?" —
/// answered here instead of in the separate web admin panel this replaces.
///
/// The merchant taps Yes, No, or picks a date it will be back in. The backend
/// sends the reply, so the merchant never leaves the app to answer a customer.
///
/// Three tabs: the queue of open questions, the history of what was answered,
/// and (medical shops only) the stock the answers are based on.
class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key});

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;
  final _busy = <String>{};

  List<AvailabilityRequest>? _history;
  List<InventoryItem>? _stock;
  bool _loadingExtras = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AppState>().refreshFromBackend();
      _loadExtras();
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  /// History and inventory are only needed when their tab is looked at, but
  /// they are cheap and loading them up front keeps tab switches instant.
  Future<void> _loadExtras() async {
    if (_loadingExtras) return;
    setState(() => _loadingExtras = true);
    final api = ApiClient.instance;
    final inq = await api.inquiries();
    final inv = await api.inventory();
    if (!mounted) return;
    setState(() {
      _loadingExtras = false;
      if (inq.ok) _history = inq.value;
      if (inv.ok) _stock = inv.value;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final open = app.openRequests;
    final medical = app.shop?.isMedical ?? false;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: const Text('Customer requests'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              app.refreshFromBackend();
              _loadExtras();
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: open.isEmpty ? 'Open' : 'Open (${open.length})'),
            const Tab(text: 'Answered'),
            Tab(text: medical ? 'Stock' : 'Inventory'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _openTab(app, open),
          _historyTab(),
          _stockTab(medical),
        ],
      ),
    );
  }

  Widget _openTab(AppState app, List<AvailabilityRequest> open) {
    if (open.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 40),
          EmptyState(
            icon: Icons.chat_bubble_outline_rounded,
            title: app.apiReady ? 'No questions waiting' : 'Needs the backend',
            body: app.apiReady
                ? 'When a customer messages your shop asking whether you have '
                    'something, it appears here for a one-tap answer.'
                : 'Set a backend URL in Profile → Developer settings to '
                    'receive customer questions.',
          ),
        ],
      );
    }

    return RefreshIndicator(
      onRefresh: app.refreshFromBackend,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        itemCount: open.length,
        separatorBuilder: (_, __) => const SizedBox(height: 11),
        itemBuilder: (c, i) => _OpenCard(
          req: open[i],
          busy: _busy.contains(open[i].id),
          onReply: (available, date, days, minutes, note) =>
              _reply(open[i], available, date, days, minutes, note),
        ),
      ),
    );
  }

  Widget _historyTab() {
    final h = _history;
    if (h == null) {
      return Center(
        child: _loadingExtras
            ? const CircularProgressIndicator()
            : const EmptyState(
                icon: Icons.history_rounded,
                title: 'History unavailable',
                body: 'The backend has not answered /api/inquiries yet.',
              ),
      );
    }
    if (h.isEmpty) {
      return const EmptyState(
        icon: Icons.history_rounded,
        title: 'Nothing answered yet',
        body: 'Questions you have replied to will be listed here.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      itemCount: h.length,
      separatorBuilder: (_, __) => const SizedBox(height: 9),
      itemBuilder: (c, i) {
        final r = h[i];
        return PCard(
          padding: const EdgeInsets.all(13),
          child: Row(
            children: [
              Initials(r.customerName, size: 36),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.item,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      r.customerName,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              Pill(
                r.status,
                color: switch (r.status) {
                  'available' || 'answered' => AppColors.success,
                  'unavailable' => AppColors.danger,
                  _ => AppColors.inkFaint,
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _stockTab(bool medical) {
    final s = _stock;
    if (s == null) {
      return Center(
        child: _loadingExtras
            ? const CircularProgressIndicator()
            : EmptyState(
                icon: Icons.inventory_2_outlined,
                title: medical ? 'Stock unavailable' : 'No inventory',
                body: medical
                    ? 'The backend has not answered /api/inventory yet.'
                    : 'Inventory is tracked for medical shops. Switch the shop '
                        'type in Settings if this is a pharmacy.',
              ),
      );
    }
    if (s.isEmpty) {
      return const EmptyState(
        icon: Icons.inventory_2_outlined,
        title: 'Nothing in stock list',
        body: 'The backend returned an empty inventory.',
      );
    }

    final out = s.where((i) => i.isOut).length;
    final low = s.where((i) => i.isLow).length;

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      itemCount: s.length + 1,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (c, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                Expanded(
                  child: StatTile(
                    label: 'Items',
                    value: '${s.length}',
                    icon: Icons.inventory_2_rounded,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatTile(
                    label: 'Low stock',
                    value: '$low',
                    icon: Icons.trending_down_rounded,
                    color: AppColors.warn,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatTile(
                    label: 'Out',
                    value: '$out',
                    icon: Icons.remove_shopping_cart_rounded,
                    color: AppColors.danger,
                  ),
                ),
              ],
            ),
          );
        }
        final item = s[i - 1];
        return PCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    if (item.price != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        inr(item.price!),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (item.isOut)
                const Pill('Out of stock', color: AppColors.danger)
              else if (item.isLow)
                Pill('${_qty(item)} left', color: AppColors.warn)
              else
                Text(
                  _qty(item),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  static String _qty(InventoryItem i) {
    final n = i.stock == i.stock.roundToDouble()
        ? i.stock.toStringAsFixed(0)
        : i.stock.toStringAsFixed(1);
    return i.unit == null ? n : '$n ${i.unit}';
  }

  Future<void> _reply(
    AvailabilityRequest req,
    bool available,
    DateTime? date,
    int? days,
    int? minutes,
    String? note,
  ) async {
    setState(() => _busy.add(req.id));
    final app = context.read<AppState>();
    final msg = await app.replyToRequest(
      req.id,
      available: available,
      readyDate: date,
      readyInDays: days,
      readyInMinutes: minutes,
      note: note,
    );
    if (!mounted) return;
    setState(() => _busy.remove(req.id));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
    _loadExtras();
  }
}

class _OpenCard extends StatelessWidget {
  const _OpenCard({
    required this.req,
    required this.busy,
    required this.onReply,
  });

  final AvailabilityRequest req;
  final bool busy;
  /// Three ways to say when it is back, because a shopkeeper thinks in
  /// whichever is natural at the time: a date, a number of days, or minutes
  /// while the stock is still being unloaded.
  final void Function(
    bool available,
    DateTime? readyDate,
    int? readyInDays,
    int? readyInMinutes,
    String? note,
  ) onReply;

  @override
  Widget build(BuildContext context) {
    return PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Initials(req.customerName, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      req.customerName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      req.phone.isEmpty ? 'WhatsApp' : req.phone,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: AppColors.skyTint,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Asking about',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.inkSoft,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  req.item,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed:
                      busy ? null : () => onReply(true, null, null, null, null),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.success,
                  ),
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: const Text('Yes'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => onReply(false, null, null, null, null),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    side: const BorderSide(color: AppColors.danger),
                  ),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text('No'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => onReply(false, null, null, 30,
                          'Back in about half an hour'),
                  child: const Text('30 min'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => onReply(
                          false, null, 1, null, 'Back tomorrow'),
                  child: const Text('Tomorrow'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy ? null : () => _pickDate(context),
                  icon: busy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.event_rounded, size: 16),
                  label: const Text('Date'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// "Not today, but Thursday" is the honest answer more often than a flat
  /// yes or no, and it is the one that keeps the customer from going
  /// elsewhere.
  Future<void> _pickDate(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 2)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 90)),
      helpText: 'When will it be available?',
    );
    if (picked == null) return;
    onReply(false, picked, null, null, 'Back in stock on this date');
  }
}
