import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/scheduler.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'add_udhaar_screen.dart';
import 'customer_detail_screen.dart';

class KhataScreen extends StatefulWidget {
  const KhataScreen({super.key});

  @override
  State<KhataScreen> createState() => _KhataScreenState();
}

class _KhataScreenState extends State<KhataScreen> {
  int _filter = 0;
  String _query = '';

  static const _filters = ['All', 'Overdue', 'Due soon', 'Cleared'];

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();

    var list = s.customers.where((c) {
      if (_query.isNotEmpty &&
          !c.name.toLowerCase().contains(_query.toLowerCase()) &&
          !c.phone.contains(_query)) {
        return false;
      }
      return switch (_filter) {
        1 => c.isOverdue,
        2 => c.outstanding > 0 && !c.isOverdue,
        3 => c.outstanding <= 0,
        _ => true,
      };
    }).toList()
      ..sort((a, b) {
        if (a.outstanding == 0 && b.outstanding > 0) return 1;
        if (b.outstanding == 0 && a.outstanding > 0) return -1;
        return b.outstanding.compareTo(a.outstanding);
      });

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: const Row(
          children: [
            Text('Paytm Khata'),
            SizedBox(width: 8),
            Icon(Icons.menu_book_rounded, size: 18),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Add udhaar',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AddUdhaarScreen()),
            ),
            icon: const Icon(Icons.add_circle_outline_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const AddUdhaarScreen()),
        ),
        backgroundColor: AppColors.navy,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New udhaar', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: Column(
        children: [
          _summary(s),
          _searchAndFilters(),
          Expanded(
            child: list.isEmpty
                ? const EmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'Nothing here',
                    body: 'No customers match this filter.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) => _CustomerCard(customer: list[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _summary(AppState s) {
    return Container(
      color: AppColors.navy,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Total udhaar outstanding',
                        style: TextStyle(color: Colors.white70, fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(
                      money0.format(s.totalOutstanding),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${s.activeUdhaarCount} customers  ·  ${s.overdueCount} overdue',
                      style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    const MunimAvatar(size: 30),
                    const SizedBox(height: 6),
                    Text(money0.format(s.expectedRecovery7d),
                        style: const TextStyle(
                            color: AppColors.gold,
                            fontSize: 14,
                            fontWeight: FontWeight.w800)),
                    const Text('coming back',
                        style: TextStyle(color: Colors.white60, fontSize: 9.5)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _searchAndFilters() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        children: [
          TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              hintText: 'Search by name or phone',
              hintStyle: const TextStyle(fontSize: 14, color: AppColors.inkFaint),
              prefixIcon: const Icon(Icons.search_rounded, size: 20, color: AppColors.inkFaint),
              fillColor: AppColors.canvas,
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 11),
          SizedBox(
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
        ],
      ),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  final Customer customer;
  const _CustomerCard({required this.customer});

  @override
  Widget build(BuildContext context) {
    final c = customer;
    final cleared = c.outstanding <= 0;
    final plan = cleared ? null : Scheduler.plan(c);

    return PCard(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => CustomerDetailScreen(customerId: c.id)),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              Initials(c.name, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            c.name,
                            style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.ink),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (!c.consentGiven) ...[
                          const SizedBox(width: 6),
                          const Icon(Icons.shield_outlined,
                              size: 14, color: AppColors.warn),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      cleared
                          ? 'Cleared · ${c.language}'
                          : 'Due ${DateFormat('d MMM').format(c.dueDate)} · ${c.language}',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.inkSoft),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    cleared ? '—' : money0.format(c.outstanding),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: udhaarColor(c),
                      letterSpacing: -.4,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Pill(
                    cleared
                        ? 'Cleared'
                        : (c.isOverdue ? '${c.daysOverdue}d overdue' : c.state.label),
                    color: udhaarColor(c),
                    fontSize: 10,
                  ),
                ],
              ),
            ],
          ),
          if (plan != null) ...[
            const SizedBox(height: 11),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: AppColors.munim.withValues(alpha: .06),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const MunimAvatar(size: 20, active: false),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Munim: ${plan.channel.label} scheduled, '
                      '${(plan.recoveryProbability * 100).round()}% likely to pay',
                      style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.munim,
                          fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded,
                      size: 18, color: AppColors.munim),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
