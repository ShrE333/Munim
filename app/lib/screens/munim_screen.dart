import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/api_client.dart';
import '../services/munim_brain.dart';
import '../services/scheduler.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'call_detail_screen.dart';
import 'customer_detail_screen.dart';
import 'loans_screen.dart';
import 'settlements_screen.dart';

class MunimScreen extends StatefulWidget {
  const MunimScreen({super.key});

  @override
  State<MunimScreen> createState() => _MunimScreenState();
}

class _MunimScreenState extends State<MunimScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final escalated = s.actions.where((a) => a.status == ActionStatus.escalated).length;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.munim,
        titleSpacing: 16,
        toolbarHeight: 64,
        title: Row(
          children: [
            MunimAvatar(size: 36, speaking: s.munimThinking),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Munim',
                      style: TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -.3)),
                  Text(
                    s.munimThinking
                        ? 'thinking…'
                        : s.listening
                            ? 'listening…'
                            : 'online · ${s.merchant.preferredLanguage}',
                    style: const TextStyle(
                        fontSize: 11.5, color: Colors.white70, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: s.voiceReplies ? 'Voice replies on' : 'Voice replies off',
              onPressed: () => s.setVoiceReplies(!s.voiceReplies),
              icon: Icon(
                s.voiceReplies ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                color: Colors.white,
              ),
            ),
          ],
        ),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: AppColors.gold,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          tabs: [
            const Tab(text: 'Chat'),
            Tab(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('Live feed'),
                  if (escalated > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: AppColors.danger,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('$escalated',
                          style: const TextStyle(
                              fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white)),
                    ),
                  ],
                ],
              ),
            ),
            const Tab(text: 'Queue'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: const [_ChatTab(), _FeedTab(), _QueueTab()],
      ),
    );
  }
}

// ═══════════════════════════ Chat ═══════════════════════════

class _ChatTab extends StatefulWidget {
  const _ChatTab();

  @override
  State<_ChatTab> createState() => _ChatTabState();
}

class _ChatTabState extends State<_ChatTab> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent + 220,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send(String text) async {
    _input.clear();
    final s = context.read<AppState>();
    _scrollDown();
    await s.send(text);
    _scrollDown();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final msgs = s.chat;

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 10),
            itemCount: msgs.length + (s.munimThinking ? 1 : 0),
            itemBuilder: (context, i) {
              if (i >= msgs.length) return const _ThinkingBubble();
              return _Bubble(
                msg: msgs[i],
                onQuickReply: _send,
              );
            },
          ),
        ),
        if (s.listening) _listeningStrip(s),
        _composer(s),
      ],
    );
  }

  Widget _listeningStrip(AppState s) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
      color: AppColors.munim.withValues(alpha: .08),
      child: Row(
        children: [
          const _Pulse(),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              s.partialTranscript.isEmpty
                  ? 'Sun raha hoon… boliye'
                  : s.partialTranscript,
              style: TextStyle(
                fontSize: 13.5,
                color: s.partialTranscript.isEmpty ? AppColors.inkSoft : AppColors.ink,
                fontStyle: s.partialTranscript.isEmpty ? FontStyle.italic : FontStyle.normal,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: () => s.stopListening(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Widget _composer(AppState s) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                textInputAction: TextInputAction.send,
                onSubmitted: (v) => v.trim().isEmpty ? null : _send(v),
                decoration: InputDecoration(
                  hintText: 'Munim se poochiye…',
                  hintStyle: const TextStyle(color: AppColors.inkFaint, fontSize: 14),
                  fillColor: AppColors.canvas,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(26),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(26),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(26),
                    borderSide: const BorderSide(color: AppColors.munim, width: 1.4),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () async {
                if (s.listening) {
                  await s.stopListening();
                } else {
                  final messenger = ScaffoldMessenger.of(context);
                  await s.startListening();
                  if (!s.listening) {
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Mic not available here — type instead. On a phone, '
                          'Munim listens in Hindi, Marathi and English.',
                        ),
                      ),
                    );
                  }
                }
              },
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: s.listening
                      ? const LinearGradient(colors: [AppColors.danger, Color(0xFFFF7A7A)])
                      : AppColors.munimGradient,
                  shape: BoxShape.circle,
                  boxShadow: Tok.soft,
                ),
                child: Icon(
                  s.listening ? Icons.stop_rounded : Icons.mic_rounded,
                  color: Colors.white,
                  size: 23,
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () {
                final t = _input.text.trim();
                if (t.isNotEmpty) _send(t);
              },
              child: Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: AppColors.navy,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 22),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pulse extends StatefulWidget {
  const _Pulse();
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
        ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(4, (i) {
          final t = (_c.value + i * .22) % 1.0;
          return Container(
            width: 3.5,
            height: 8 + t * 16,
            margin: const EdgeInsets.symmetric(horizontal: 1.8),
            decoration: BoxDecoration(
              color: AppColors.munim,
              borderRadius: BorderRadius.circular(3),
            ),
          );
        }),
      ),
    );
  }
}

class _ThinkingBubble extends StatelessWidget {
  const _ThinkingBubble();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const MunimAvatar(size: 32, speaking: true),
          const SizedBox(width: 9),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(16),
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(16),
              ),
              border: Border.all(color: AppColors.line),
            ),
            child: const _Pulse(),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatefulWidget {
  final ChatMessage msg;
  final void Function(String) onQuickReply;
  const _Bubble({required this.msg, required this.onQuickReply});

  @override
  State<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<_Bubble> {
  bool _showTrace = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.msg;
    final mine = m.speaker == Speaker.merchant;

    if (mine) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14, left: 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
              decoration: BoxDecoration(
                color: AppColors.navy,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(m.text,
                      style: const TextStyle(
                          color: Colors.white, fontSize: 14, height: 1.45)),
                  if (m.viaVoice) ...[
                    const SizedBox(height: 4),
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.graphic_eq_rounded, size: 11, color: Colors.white54),
                        SizedBox(width: 4),
                        Text('spoken',
                            style: TextStyle(fontSize: 9.5, color: Colors.white54)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 3),
            Text(DateFormat('h:mm a').format(m.at),
                style: const TextStyle(fontSize: 10, color: AppColors.inkFaint)),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16, right: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const MunimAvatar(size: 32),
              const SizedBox(width: 9),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(15, 12, 15, 12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: const BorderRadius.only(
                      topRight: Radius.circular(16),
                      bottomLeft: Radius.circular(16),
                      bottomRight: Radius.circular(16),
                    ),
                    border: Border.all(color: AppColors.line),
                    boxShadow: Tok.soft,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.text,
                        style: const TextStyle(
                            fontSize: 14, height: 1.55, color: AppColors.ink),
                      ),
                      if (m.toolTrace.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        InkWell(
                          onTap: () => setState(() => _showTrace = !_showTrace),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _showTrace
                                    ? Icons.keyboard_arrow_down_rounded
                                    : Icons.keyboard_arrow_right_rounded,
                                size: 16,
                                color: AppColors.munim,
                              ),
                              Text(
                                '${m.toolTrace.length} tool call${m.toolTrace.length == 1 ? '' : 's'}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.munim,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_showTrace) ...[
                          const SizedBox(height: 7),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0B1020),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: m.toolTrace
                                  .map((t) => Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 1.5),
                                        child: Text(
                                          '› $t',
                                          style: const TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 10.5,
                                            color: Color(0xFF7BE8C0),
                                            height: 1.4,
                                          ),
                                        ),
                                      ))
                                  .toList(),
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (m.attachment != AttachmentKind.none)
            Padding(
              padding: const EdgeInsets.only(left: 41, top: 10),
              child: _Attachment(kind: m.attachment, refId: m.attachmentRef),
            ),
          if (m.quickReplies.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 41, top: 11),
              child: Wrap(
                spacing: 7,
                runSpacing: 7,
                children: m.quickReplies
                    .map(
                      (q) => InkWell(
                        onTap: () => widget.onQuickReply(q.send),
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.munim.withValues(alpha: .07),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                                color: AppColors.munim.withValues(alpha: .28)),
                          ),
                          child: Text(
                            q.label,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.munim,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
        ],
      ),
    );
  }
}

/// Rich cards Munim attaches under an answer.
class _Attachment extends StatelessWidget {
  final AttachmentKind kind;
  final String? refId;
  const _Attachment({required this.kind, this.refId});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();

    switch (kind) {
      case AttachmentKind.customerCard:
        final c = s.customerById(refId ?? '');
        if (c == null) return const SizedBox();
        return _CustomerMiniCard(customer: c);

      case AttachmentKind.settlement:
        final st = s.settlementById(refId ?? '') ?? s.settlements.first;
        return PCard(
          onTap: () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => const SettlementsScreen())),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.account_balance_rounded,
                      size: 16, color: AppColors.success),
                  const SizedBox(width: 7),
                  Text(DateFormat('d MMM').format(st.cycleDate),
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 13, color: AppColors.ink)),
                  const Spacer(),
                  Pill(st.credited ? 'Credited' : 'Processing',
                      color: st.credited ? AppColors.success : AppColors.warn),
                ],
              ),
              const SizedBox(height: 12),
              _line('Gross sales', money2.format(st.grossSales), bold: true),
              for (final l in st.lines)
                _line('− ${l.label}', money2.format(l.amount), muted: true),
              const Divider(height: 18),
              _line('Credited to bank', money2.format(st.netCredited),
                  bold: true, color: AppColors.success),
              const SizedBox(height: 6),
              Text('Tap to see the full explanation',
                  style: TextStyle(fontSize: 11, color: AppColors.munim.withValues(alpha: .9))),
            ],
          ),
        );

      case AttachmentKind.loan:
        final l = s.loanById(refId ?? '') ?? s.loans.first;
        return PCard(
          onTap: () =>
              Navigator.push(context, MaterialPageRoute(builder: (_) => const LoansScreen())),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.lender,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 12.5, color: AppColors.ink)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _kv('Amount', money0.format(l.maxAmount))),
                  Expanded(child: _kv('Rate', '${l.interestAnnual}%')),
                  Expanded(child: _kv('EMI', money0.format(l.emi))),
                ],
              ),
              const SizedBox(height: 10),
              Pill(
                switch (l.decision) {
                  LoanDecision.offered => 'Ready to accept',
                  LoanDecision.needsInfo => 'Documents needed',
                  LoanDecision.declined => 'Declined — reason shown',
                  LoanDecision.active => 'Active loan',
                },
                color: switch (l.decision) {
                  LoanDecision.offered => AppColors.success,
                  LoanDecision.needsInfo => AppColors.warn,
                  LoanDecision.declined => AppColors.danger,
                  LoanDecision.active => AppColors.munim,
                },
              ),
            ],
          ),
        );

      case AttachmentKind.collectionPlan:
        final q = s.collectionQueue.take(3).toList();
        return PCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.route_rounded, size: 16, color: AppColors.munim),
                  SizedBox(width: 7),
                  Text("Today's collection plan",
                      style: TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 13, color: AppColors.ink)),
                ],
              ),
              const SizedBox(height: 12),
              for (final e in q) ...[
                _QueueMiniRow(customer: e.key, plan: e.value),
                if (e != q.last) const Divider(height: 18),
              ],
            ],
          ),
        );

      case AttachmentKind.chart:
        final stats = s.dayStats.sublist(s.dayStats.length - 7);
        final maxV = stats.fold(0.0, (m, d) => d.collected > m ? d.collected : m);
        return PCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Last 7 days',
                  style: TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 13, color: AppColors.ink)),
              const SizedBox(height: 14),
              SizedBox(
                height: 70,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: stats.map((d) {
                    final h = maxV == 0 ? 0.0 : (d.collected / maxV) * 60;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Container(
                              height: h.clamp(4, 60),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.topCenter,
                                  colors: [AppColors.navy, AppColors.cyan],
                                ),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(DateFormat('E').format(d.day).substring(0, 1),
                                style: const TextStyle(
                                    fontSize: 9.5, color: AppColors.inkFaint)),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        );

      case AttachmentKind.none:
        return const SizedBox();
    }
  }

  Widget _line(String k, String v,
      {bool bold = false, bool muted = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        children: [
          Expanded(
            child: Text(k,
                style: TextStyle(
                    fontSize: 12,
                    color: muted ? AppColors.inkSoft : AppColors.ink,
                    fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
          ),
          Text(v,
              style: TextStyle(
                  fontSize: 12.5,
                  color: color ?? (muted ? AppColors.inkSoft : AppColors.ink),
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: const TextStyle(fontSize: 10.5, color: AppColors.inkSoft)),
          const SizedBox(height: 2),
          Text(v,
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.ink)),
        ],
      );
}

class _CustomerMiniCard extends StatelessWidget {
  final Customer customer;
  const _CustomerMiniCard({required this.customer});

  @override
  Widget build(BuildContext context) {
    final c = customer;
    return PCard(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => CustomerDetailScreen(customerId: c.id)),
      ),
      padding: const EdgeInsets.all(13),
      child: Row(
        children: [
          Initials(c.name, size: 40),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.name,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.ink)),
                const SizedBox(height: 3),
                Text(
                  '${c.language} · risk ${c.riskBand}/5 · payday ${c.paydayDayOfMonth}'
                  '${c.paydayDayOfMonth == 1 ? 'st' : c.paydayDayOfMonth == 2 ? 'nd' : c.paydayDayOfMonth == 3 ? 'rd' : 'th'}',
                  style: const TextStyle(fontSize: 11, color: AppColors.inkSoft),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(money0.format(c.outstanding),
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: udhaarColor(c))),
              if (c.daysOverdue > 0)
                Text('${c.daysOverdue}d overdue',
                    style: const TextStyle(fontSize: 10.5, color: AppColors.danger)),
            ],
          ),
        ],
      ),
    );
  }
}

class _QueueMiniRow extends StatelessWidget {
  final Customer customer;
  final ContactPlan plan;
  const _QueueMiniRow({required this.customer, required this.plan});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: AppColors.munim.withValues(alpha: .1),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(plan.channel.icon, size: 14, color: AppColors.munim),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(customer.name,
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.ink)),
              Text(MunimBrain.friendlyWhen(plan.when),
                  style: const TextStyle(fontSize: 10.5, color: AppColors.inkSoft)),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(money0.format(customer.outstanding),
                style: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
            Text('${(plan.recoveryProbability * 100).round()}% likely',
                style: const TextStyle(fontSize: 10, color: AppColors.success)),
          ],
        ),
      ],
    );
  }
}

// ═══════════════════════════ Live feed ═══════════════════════════

class _FeedTab extends StatelessWidget {
  const _FeedTab();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final actions = s.actions;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        _summaryStrip(s),
        // Real calls from the backend come first — they carry a summary, a
        // promised date and the recording, which is what a merchant actually
        // wants to check. The local action feed below shows planning and
        // guardrail decisions.
        if (s.calls.isNotEmpty) ...[
          const SectionHeader('Calls Munim placed', icon: Icons.phone_rounded),
          for (final c in s.calls) ...[
            _CallRow(call: c),
            const SizedBox(height: 10),
          ],
        ],
        const SectionHeader('Everything Munim did for you'),
        if (actions.isEmpty)
          const PCard(
            child: EmptyState(
              icon: Icons.auto_awesome,
              title: 'No activity yet',
              body: 'Ask Munim to chase your udhaar and every step appears here.',
            ),
          ),
        for (final a in actions) ...[
          _ActionCard(action: a),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _summaryStrip(AppState s) {
    final done = s.actions.where((a) => a.status == ActionStatus.done).length;
    final held = s.actions
        .where((a) => a.status == ActionStatus.blocked || a.status == ActionStatus.escalated)
        .length;
    return Row(
      children: [
        Expanded(
          child: StatTile(
            label: 'Completed',
            value: '$done',
            sub: 'without you',
            icon: Icons.check_circle_rounded,
            color: AppColors.success,
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: StatTile(
            label: 'Held by rules',
            value: '$held',
            sub: 'compliance',
            icon: Icons.shield_rounded,
            color: AppColors.warn,
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: StatTile(
            label: 'Time saved',
            value: '${s.hoursSaved.toStringAsFixed(1)}h',
            sub: 'today',
            icon: Icons.timer_rounded,
            color: AppColors.munim,
          ),
        ),
      ],
    );
  }
}

/// A call the backend placed, tappable through to its transcript and
/// recording. Shows the promised date inline, because that is the one field
/// the merchant plans around.
class _CallRow extends StatelessWidget {
  const _CallRow({required this.call});

  final CallRecord call;

  @override
  Widget build(BuildContext context) {
    return PCard(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CallDetailScreen(
            callId: call.id,
            knownName: call.customerName,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Initials(call.customerName, size: 38),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      call.customerName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    if (call.createdAt != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        DateFormat('d MMM, h:mm a').format(call.createdAt!),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Pill(
                call.status,
                color: switch (call.status) {
                  'completed' || 'answered' || 'paid' => AppColors.success,
                  'promised' => AppColors.cyanDark,
                  'no_answer' || 'failed' => AppColors.warn,
                  'escalated' || 'disputed' => AppColors.danger,
                  _ => AppColors.inkFaint,
                },
              ),
            ],
          ),
          if (call.summary != null && call.summary!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              call.summary!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.inkSoft,
                height: 1.5,
              ),
            ),
          ],
          if (call.promiseDate != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.handshake_rounded,
                    size: 15, color: AppColors.success),
                const SizedBox(width: 7),
                Text(
                  'Promised by ${DateFormat('d MMM').format(call.promiseDate!)}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.success,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 9),
          const Row(
            children: [
              Icon(Icons.play_circle_outline_rounded,
                  size: 15, color: AppColors.munim),
              SizedBox(width: 7),
              Text(
                'Open transcript and recording',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.munim,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionCard extends StatefulWidget {
  final AgentAction action;
  const _ActionCard({required this.action});

  @override
  State<_ActionCard> createState() => _ActionCardState();
}

class _ActionCardState extends State<_ActionCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final a = widget.action;
    final c = statusColor(a.status);
    final live = a.status == ActionStatus.running;

    return PCard(
      padding: EdgeInsets.zero,
      border: Border.all(
        color: a.status == ActionStatus.escalated
            ? AppColors.danger.withValues(alpha: .35)
            : AppColors.line,
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            borderRadius: BorderRadius.circular(Tok.radius),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: c.withValues(alpha: .11),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(a.channel.icon, size: 17, color: c),
                      ),
                      if (live)
                        const SizedBox(
                          width: 38,
                          height: 38,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(AppColors.cyanDark),
                          ),
                        ),
                    ],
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
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.ink),
                              ),
                            ),
                            Text(relTime(a.createdAt),
                                style: const TextStyle(
                                    fontSize: 10.5, color: AppColors.inkFaint)),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(a.intent,
                            style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.inkSoft,
                                fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Pill(a.status.label, color: c, icon: _statusIcon(a.status)),
                            const SizedBox(width: 6),
                            Pill(a.channel.label,
                                color: AppColors.inkSoft, bg: AppColors.canvas),
                            if (a.amount != null) ...[
                              const SizedBox(width: 6),
                              Pill(money0.format(a.amount!), color: AppColors.navy),
                            ],
                          ],
                        ),
                        if (a.outcome != null) ...[
                          const SizedBox(height: 9),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: c.withValues(alpha: .07),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text(
                              a.outcome!,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: c == AppColors.inkSoft ? AppColors.ink : c,
                                  height: 1.4,
                                  fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ],
                    ),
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
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(height: 18),
                  const Text('Why Munim did this',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.inkFaint,
                          letterSpacing: .5)),
                  const SizedBox(height: 6),
                  Text(a.rationale,
                      style: const TextStyle(
                          fontSize: 12.5, color: AppColors.inkSoft, height: 1.5)),
                  if (a.guardrails.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('Guardrails applied',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppColors.inkFaint,
                            letterSpacing: .5)),
                    const SizedBox(height: 6),
                    for (final g in a.guardrails)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.shield_rounded, size: 13, color: AppColors.warn),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(g,
                                  style: const TextStyle(
                                      fontSize: 12, color: AppColors.ink, height: 1.4)),
                            ),
                          ],
                        ),
                      ),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => CustomerDetailScreen(customerId: a.customerId)),
                    ),
                    icon: const Icon(Icons.person_rounded, size: 17),
                    label: Text('Open ${a.customerName.split(' ').first}\'s khata'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  IconData _statusIcon(ActionStatus s) => switch (s) {
        ActionStatus.done => Icons.check_rounded,
        ActionStatus.running => Icons.sync_rounded,
        ActionStatus.scheduled => Icons.schedule_rounded,
        ActionStatus.queued => Icons.hourglass_empty_rounded,
        ActionStatus.blocked => Icons.shield_rounded,
        ActionStatus.escalated => Icons.priority_high_rounded,
        ActionStatus.failed => Icons.close_rounded,
      };
}

// ═══════════════════════════ Queue ═══════════════════════════

class _QueueTab extends StatefulWidget {
  const _QueueTab();

  @override
  State<_QueueTab> createState() => _QueueTabState();
}

class _QueueTabState extends State<_QueueTab> {
  bool _running = false;

  /// Customer ids with a call in flight, so a second tap cannot dial twice.
  final _calling = <String>{};

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();

    // The backend ranks the queue once it is answering — it has the full
    // history and the guardrail state. The local scheduler stands in until
    // then, so this tab is never empty on an offline build.
    final remote = s.remoteQueue;
    final useRemote = remote.isNotEmpty;
    final local = s.collectionQueue;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        _planCard(context, s, useRemote ? remote.length : local.length),
        const SizedBox(height: 14),
        _autoModeCard(s),
        if (s.lastRun != null) ...[
          const SizedBox(height: 12),
          _lastRunCard(s.lastRun!),
        ],
        const SectionHeader('In priority order'),
        if (useRemote)
          for (final e in remote) ...[
            _RemoteQueueCard(
              entry: e,
              busy: _calling.contains(e.customerId),
              onCall: () => _call(e.customerId),
            ),
            const SizedBox(height: 10),
          ]
        else if (local.isEmpty)
          const PCard(
            child: EmptyState(
              icon: Icons.celebration_rounded,
              title: 'Khata is clear',
              body: 'Nobody owes you money right now. Munim will watch for new udhaar.',
            ),
          )
        else
          for (final e in local) ...[
            _QueueCard(customer: e.key, plan: e.value),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _planCard(BuildContext context, AppState s, int count) {
    final d = s.dashboard;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppColors.munimGradient,
        borderRadius: BorderRadius.circular(16),
        boxShadow: Tok.soft,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.route_rounded, color: Colors.white, size: 19),
              SizedBox(width: 8),
              Text('Payday-aware collection plan',
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 15)),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            'Munim contacts each customer on the day money actually reaches them — '
            'not on a fixed date that suits nobody.',
            style: TextStyle(
                color: Colors.white.withValues(alpha: .85),
                fontSize: 12.5,
                height: 1.5),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(money0.format(d?.totalOutstanding ?? s.totalOutstanding),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800)),
                    const Text('outstanding',
                        style: TextStyle(color: Colors.white60, fontSize: 11)),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$count',
                        style: const TextStyle(
                            color: AppColors.gold,
                            fontSize: 20,
                            fontWeight: FontWeight.w800)),
                    const Text('in the queue',
                        style: TextStyle(color: Colors.white60, fontSize: 11)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _running ? null : () => _runQueue(s),
              icon: _running
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        valueColor: AlwaysStoppedAnimation(AppColors.munim),
                      ),
                    )
                  : const Icon(Icons.play_arrow_rounded, size: 20),
              label: const Text('Run the whole queue'),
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
    );
  }

  /// Whether the agent acts unattended. The backend owns this setting, so the
  /// switch writes through and reverts itself if the server refuses — a
  /// switch that lied here would leave Munim calling customers the merchant
  /// believes it has stopped calling.
  Widget _autoModeCard(AppState s) {
    return PCard(
      padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
      child: SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        value: s.autopilot,
        onChanged: s.setAutopilot,
        title: const Text(
          'Automatic mode',
          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          s.autopilot
              ? 'Munim works the queue on its own, within the guardrails'
              : 'Munim waits for you to press Run or Call',
          style: const TextStyle(fontSize: 12, color: AppColors.inkSoft),
        ),
      ),
    );
  }

  /// What the last run actually did. The skipped list matters more than the
  /// queued one: it is the agent declining to act, with its reason, which is
  /// the thing a merchant needs to be able to audit.
  Widget _lastRunCard(QueueRun run) {
    return PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.history_rounded, size: 16, color: AppColors.navy),
              const SizedBox(width: 8),
              Text(
                'Last run · ${run.summary}',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
          for (final sk in run.skipped) ...[
            const SizedBox(height: 9),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.block_rounded, size: 14, color: AppColors.danger),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: sk.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink,
                          ),
                        ),
                        TextSpan(
                          text: ' — ${sk.reason}',
                          style: const TextStyle(color: AppColors.inkSoft),
                        ),
                      ],
                    ),
                    style: const TextStyle(fontSize: 12, height: 1.45),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _runQueue(AppState s) async {
    final messenger = ScaffoldMessenger.of(context);

    if (!s.cfg.apiLive) {
      // Offline build: the on-device agent still demonstrates the flow.
      s.send('Run the full collection queue now');
      messenger.showSnackBar(
        const SnackBar(content: Text('Munim is running the queue — see Chat')),
      );
      return;
    }

    setState(() => _running = true);
    final msg = await s.runRemoteQueue();
    if (!mounted) return;
    setState(() => _running = false);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _call(String customerId) async {
    final s = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _calling.add(customerId));
    final msg = await s.callCustomerNow(customerId);
    if (!mounted) return;
    setState(() => _calling.remove(customerId));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }
}

/// A queue entry as the backend ranked it, with the guardrail verdict shown
/// rather than hidden — a refusal the merchant can read is the whole point of
/// the feature.
class _RemoteQueueCard extends StatelessWidget {
  const _RemoteQueueCard({
    required this.entry,
    required this.busy,
    required this.onCall,
  });

  final QueueEntry entry;
  final bool busy;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    final blocked = !entry.canContact;

    return PCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Initials(entry.name, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.name,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      entry.daysOverdue > 0
                          ? '${entry.daysOverdue} days overdue · ${entry.language}'
                          : 'Not yet due · ${entry.language}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                money0.format(entry.amount),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
          if (entry.reason.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: blocked ? AppColors.dangerTint : AppColors.skyTint,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    blocked ? Icons.block_rounded : Icons.schedule_rounded,
                    size: 15,
                    color: blocked ? AppColors.danger : AppColors.navy,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      entry.reason,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        fontWeight: FontWeight.w600,
                        color: blocked ? AppColors.danger : AppColors.navy,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: blocked
                ? OutlinedButton.icon(
                    onPressed: null,
                    icon: const Icon(Icons.phone_disabled_rounded, size: 18),
                    label: const Text('Blocked by a guardrail'),
                  )
                : FilledButton.icon(
                    onPressed: busy ? null : onCall,
                    icon: busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation(Colors.white),
                            ),
                          )
                        : const Icon(Icons.phone_in_talk_rounded, size: 18),
                    label: Text(busy ? 'Calling…' : 'Call now'),
                  ),
          ),
        ],
      ),
    );
  }
}

class _QueueCard extends StatelessWidget {
  final Customer customer;
  final ContactPlan plan;
  const _QueueCard({required this.customer, required this.plan});

  @override
  Widget build(BuildContext context) {
    final c = customer;
    final s = context.read<AppState>();
    final p = (plan.recoveryProbability * 100).round();

    return PCard(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => CustomerDetailScreen(customerId: c.id)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Initials(c.name, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.name,
                        style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink)),
                    const SizedBox(height: 2),
                    Text(
                      '${c.language}  ·  pays ${c.avgDaysLate.toStringAsFixed(1)}d late on average',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.inkSoft),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(money0.format(c.outstanding),
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: udhaarColor(c))),
                  if (c.daysOverdue > 0)
                    Text('${daysLabel(c.daysOverdue)} overdue',
                        style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.danger,
                            fontWeight: FontWeight.w700)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 13),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.skyTint,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.psychology_rounded, size: 15, color: AppColors.munim),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    plan.why,
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.ink, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Pill(plan.channel.label, color: AppColors.munim, icon: plan.channel.icon),
              const SizedBox(width: 6),
              Pill(MunimBrain.friendlyWhen(plan.when),
                  color: AppColors.inkSoft, bg: AppColors.canvas, icon: Icons.schedule_rounded),
              const Spacer(),
              Text('$p%',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: p > 70
                        ? AppColors.success
                        : p > 45
                            ? AppColors.warn
                            : AppColors.danger,
                  )),
              const Text(' likely',
                  style: TextStyle(fontSize: 10.5, color: AppColors.inkFaint)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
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
                  icon: const Icon(Icons.send_rounded, size: 16),
                  label: const Text('Run now'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => CustomerDetailScreen(customerId: c.id)),
                  ),
                  icon: const Icon(Icons.menu_book_rounded, size: 16),
                  label: const Text('Khata'),
                  style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
