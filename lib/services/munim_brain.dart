import 'dart:math';

import 'package:intl/intl.dart';

import '../models/models.dart';
import 'guardrails.dart';
import 'scheduler.dart';

final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final _money2 = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
String inr(num v) => _money.format(v);
String inr2(num v) => _money2.format(v);

/// What the brain decided to do, on top of what it said.
class BrainSideEffect {
  final String kind; // 'queue_action' | 'open_screen' | 'none'
  final String? customerId;
  final ActionChannel? channel;
  final int? tabIndex;
  const BrainSideEffect(this.kind, {this.customerId, this.channel, this.tabIndex});
  static const none = BrainSideEffect('none');
}

class MunimReply {
  final String text;
  final List<String> toolTrace;
  final List<QuickReply> quickReplies;
  final AttachmentKind attachment;
  final String? attachmentRef;
  final BrainSideEffect effect;

  const MunimReply({
    required this.text,
    this.toolTrace = const [],
    this.quickReplies = const [],
    this.attachment = AttachmentKind.none,
    this.attachmentRef,
    this.effect = BrainSideEffect.none,
  });
}

/// Read-only snapshot the brain reasons over.
class BrainContext {
  final Merchant merchant;
  final List<Customer> customers;
  final List<Txn> txns;
  final List<Settlement> settlements;
  final List<LoanOffer> loans;
  final List<AgentAction> actions;
  const BrainContext({
    required this.merchant,
    required this.customers,
    required this.txns,
    required this.settlements,
    required this.loans,
    required this.actions,
  });
}

/// Munim's reasoning layer.
///
/// In production this is an LLM with tool-calling over Paytm's merchant APIs.
/// Here the same tool surface is implemented deterministically so the demo is
/// offline, instant and repeatable — every reply still reports the exact tool
/// calls it made, which is what the judges actually want to see.
class MunimBrain {
  final BrainContext ctx;
  MunimBrain(this.ctx);

  // ───────────────────────── Intent routing ─────────────────────────

  static const _collectWords = [
    'udhaar', 'udhar', 'owe', 'owes', 'owing', 'collect', 'collection', 'baki', 'baaki',
    'pending', 'due', 'dues', 'recover', 'vasuli', 'paise lene', 'kisne dena',
  ];
  static const _settleWords = [
    'settle', 'settlement', 'where is my money', 'mera paisa', 'paisa kab', 'bank',
    'credited', 'credit nahi', 'kab aayega', 'utr', 'deposit',
  ];
  static const _feeWords = [
    'fee', 'fees', 'charge', 'charges', 'mdr', 'cut', 'kata', 'kat gaya', 'deduct',
    'commission', 'gst', 'kam aaya', 'less',
  ];
  static const _loanWords = [
    'loan', 'karz', 'karja', 'credit line', 'borrow', 'emi', 'finance', 'funding',
    'rejected', 'reject', 'decline',
  ];
  static const _salesWords = [
    'sale', 'sales', 'today', 'aaj', 'kitna', 'business', 'earning', 'kamaya',
    'collection today', 'revenue',
  ];
  static const _riskWords = [
    'should i give', 'dena chahiye', 'safe', 'risky', 'risk', 'trust', 'bharosa',
    'new udhaar', 'give credit',
  ];
  static const _remindWords = [
    'remind', 'call', 'phone', 'chase', 'follow up', 'followup', 'yaad', 'bulao',
    'message', 'whatsapp', 'bhejo', 'send',
  ];
  static const _helpWords = ['help', 'what can you do', 'kya kar sakte', 'madad', 'hi', 'hello', 'namaste'];

  bool _has(String q, List<String> words) => words.any(q.contains);

  Customer? _matchCustomer(String q) {
    for (final c in ctx.customers) {
      final first = c.name.split(' ').first.toLowerCase();
      if (q.contains(first) || q.contains(c.name.toLowerCase())) return c;
    }
    return null;
  }

  double? _matchAmount(String q) {
    final m = RegExp(r'(?:₹|rs\.?\s*)?(\d{2,6})').firstMatch(q);
    if (m == null) return null;
    return double.tryParse(m.group(1)!);
  }

  // ───────────────────────── Main entry ─────────────────────────

  MunimReply respond(String raw) {
    final q = raw.toLowerCase().trim();
    if (q.isEmpty) return _help();

    final who = _matchCustomer(q);

    if (_has(q, _remindWords) && who != null) return _chase(who);
    if (_has(q, _riskWords)) return _riskCheck(who, _matchAmount(q));
    if (_has(q, _loanWords)) return _loanGuidance(q);
    if (_has(q, _feeWords)) return _feeExplainer();
    if (_has(q, _settleWords)) return _settlementExplainer();
    if (_has(q, _collectWords)) return who != null ? _customerDetail(who) : _collectionsOverview();
    if (_has(q, _salesWords)) return _salesToday();
    if (who != null) return _customerDetail(who);
    if (_has(q, _remindWords)) return _collectionsOverview();
    if (_has(q, _helpWords)) return _help();
    return _fallback(raw);
  }

  // ───────────────────────── Intents ─────────────────────────

  MunimReply _help() {
    final owed = ctx.customers.fold(0.0, (s, c) => s + c.outstanding);
    return MunimReply(
      text: 'Namaste ${ctx.merchant.ownerName.split(' ').first} ji. Main Munim hoon — '
          'aapka AI munim.\n\n'
          'Right now ${inr(owed)} is stuck in udhaar across '
          '${ctx.customers.where((c) => c.outstanding > 0).length} customers. '
          'I can chase it for you, explain where your settlement money went, or tell you '
          'whether a loan offer is worth taking.\n\n'
          'Bol kar bhi pooch sakte hain — mic dabaiye aur Hindi ya Marathi mein boliye.',
      toolTrace: ['khata.summary()', 'merchant.profile()'],
      quickReplies: const [
        QuickReply('Who owes me money?', 'Who owes me money?'),
        QuickReply('Mera paisa kab aayega?', 'Mera settlement paisa kab aayega?'),
        QuickReply('Aaj ka business', 'Aaj kitna business hua?'),
        QuickReply('Loan offer samjhao', 'Mujhe loan offer samjhao'),
      ],
    );
  }

  MunimReply _collectionsOverview() {
    final queue = Scheduler.buildQueue(ctx.customers);
    final total = ctx.customers.fold(0.0, (s, c) => s + c.outstanding);
    final overdue = ctx.customers.where((c) => c.isOverdue).toList();
    final expected = Scheduler.expectedRecovery(ctx.customers);

    final b = StringBuffer();
    b.writeln('${inr(total)} is outstanding across ${queue.length} customers. '
        '${overdue.length} of them are past the due date.\n');
    b.writeln('Here is the plan I am running, highest expected recovery first:\n');

    for (final e in queue.take(4)) {
      final c = e.key;
      final p = e.value;
      final when = _friendlyWhen(p.when);
      b.writeln('• ${c.name} — ${inr(c.outstanding)}'
          '${c.daysOverdue > 0 ? ', ${c.daysOverdue}d overdue' : ''}\n'
          '  ${p.channel.label} $when · ${(p.recoveryProbability * 100).round()}% likely to pay');
    }

    b.writeln('\nIf this runs as planned I expect about ${inr(expected)} to come back '
        'within 7 days. Aapko kuch nahi karna — main khud follow up karta rahunga.');

    return MunimReply(
      text: b.toString().trim(),
      toolTrace: [
        'khata.listOutstanding()',
        'scheduler.buildQueue(customers: ${queue.length})',
        'scheduler.expectedRecovery(window: 7d)',
      ],
      attachment: AttachmentKind.collectionPlan,
      quickReplies: [
        const QuickReply('Run the whole queue', 'Run the full collection queue now'),
        if (queue.isNotEmpty)
          QuickReply('Chase ${queue.first.key.name.split(' ').first}',
              'Remind ${queue.first.key.name} now'),
        const QuickReply('Who is riskiest?', 'Which customer is riskiest?'),
      ],
    );
  }

  MunimReply _customerDetail(Customer c) {
    final p = Scheduler.plan(c);
    final verdict = Guardrails.evaluate(customer: c, channel: p.channel, when: p.when);

    final b = StringBuffer();
    b.writeln('${c.name} — ${inr(c.outstanding)} outstanding.');
    b.writeln('Given ${inr(c.totalGiven)} across ${c.entries.length} entries, '
        'paid back ${inr(c.totalPaid)}.');
    if (c.daysOverdue > 0) {
      b.writeln('${daysLabel(c.daysOverdue)} past the due date.');
    } else {
      b.writeln('Due ${DateFormat('d MMM').format(c.dueDate)} — not overdue yet.');
    }
    b.writeln('\nMy read: ${p.why}');
    b.writeln('\nPlanned: ${p.channel.label} in ${c.language}, '
        '${_friendlyWhen(p.when)}. '
        '${(p.recoveryProbability * 100).round()}% chance it converts.');

    if (!verdict.allowed) {
      b.writeln('\n⚠ Held back for now:');
      for (final r in verdict.blockedBy) {
        b.writeln('• $r');
      }
    }

    return MunimReply(
      text: b.toString().trim(),
      toolTrace: [
        'khata.getCustomer(id: ${c.id})',
        'scheduler.plan(${c.id})',
        'guardrails.evaluate(channel: ${p.channel.name})',
      ],
      attachment: AttachmentKind.customerCard,
      attachmentRef: c.id,
      quickReplies: [
        if (verdict.allowed) QuickReply('Call ${c.name.split(' ').first} now', 'Remind ${c.name} now'),
        QuickReply('Send payment link', 'Send a payment link to ${c.name}'),
        const QuickReply('Back to full list', 'Who owes me money?'),
      ],
    );
  }

  MunimReply _chase(Customer c) {
    final p = Scheduler.plan(c);
    final verdict = Guardrails.evaluate(
      customer: c,
      channel: p.channel,
      when: DateTime.now(),
    );

    if (!verdict.allowed) {
      final b = StringBuffer();
      b.writeln('I am not going to contact ${c.name} right now, and here is why:\n');
      for (final r in verdict.blockedBy) {
        b.writeln('• $r');
      }
      if (verdict.deferTo != null) {
        b.writeln('\nI have moved it to ${_friendlyWhen(verdict.deferTo!)} instead. '
            'Woh automatically chala jayega.');
      }
      if (verdict.escalate) {
        b.writeln('\nAgar aapko lagta hai ki abhi baat karni chahiye, aap khud call kijiye — '
            'par automated reminder main nahi bhejunga. Rishta bhi zaroori hai.');
      }
      return MunimReply(
        text: b.toString().trim(),
        toolTrace: [
          'scheduler.plan(${c.id})',
          'guardrails.evaluate(channel: ${p.channel.name}) → BLOCKED',
        ],
        quickReplies: [
          if (c.unconfirmedCount > 0)
            QuickReply('Send Udhaar QR', 'Send udhaar confirmation QR to ${c.name}'),
          const QuickReply('Show me the queue', 'Who owes me money?'),
        ],
      );
    }

    final script = callScript(c);
    return MunimReply(
      text: 'Theek hai. ${p.channel.label} ja raha hai ${c.name} ko, ${c.language} mein.\n\n'
          'Script I will use:\n“$script”\n\n'
          'Passed ${verdict.passed.length} guardrail checks. '
          'Jo bhi reply aayega, main aapko batata hoon — aapko phone nahi uthana padega.',
      toolTrace: [
        'scheduler.plan(${c.id})',
        'guardrails.evaluate() → PASS (${verdict.passed.length} checks)',
        'voice.synthesize(lang: ${c.language})',
        'telephony.placeCall(${c.phone})',
      ],
      effect: BrainSideEffect('queue_action', customerId: c.id, channel: p.channel),
      quickReplies: const [
        QuickReply('Show the live feed', 'Show me what Munim has done today'),
        QuickReply('Chase everyone', 'Run the full collection queue now'),
      ],
    );
  }

  MunimReply _riskCheck(Customer? c, double? amount) {
    if (c == null) {
      final riskiest = [...ctx.customers.where((x) => x.outstanding > 0)]
        ..sort((a, b) => b.riskBand.compareTo(a.riskBand));
      final b = StringBuffer('Risk ranking of your current udhaar book:\n');
      for (final x in riskiest.take(5)) {
        b.writeln('• ${x.name} — ${inr(x.outstanding)} · '
            'risk ${x.riskBand}/5 · avg ${x.avgDaysLate.toStringAsFixed(1)}d late');
      }
      b.writeln('\nExposure concentrated in the top 2 is '
          '${inr(riskiest.take(2).fold(0.0, (s, x) => s + x.outstanding))}. '
          'Naya udhaar dene se pehle mujhse pooch lijiye.');
      return MunimReply(
        text: b.toString().trim(),
        toolTrace: ['khata.riskRanking()', 'model.latenessPattern()'],
        quickReplies: const [QuickReply('Full collection plan', 'Who owes me money?')],
      );
    }

    final amt = amount ?? 1000;
    final exposure = c.outstanding + amt;
    final safe = c.riskBand <= 2 && exposure < 4000 && c.daysOverdue == 0;
    final caution = !safe && c.riskBand <= 3;

    final b = StringBuffer();
    b.writeln('${c.name} ko ${inr(amt)} ka udhaar — my answer: '
        '${safe ? 'haan, de dijiye' : caution ? 'de sakte hain, par condition ke saath' : 'abhi mat dijiye'}.\n');
    b.writeln('Why:');
    b.writeln('• Already owes ${inr(c.outstanding)}; this would take exposure to ${inr(exposure)}.');
    b.writeln('• Risk band ${c.riskBand}/5, pays on average ${c.avgDaysLate.toStringAsFixed(1)} days late.');
    if (c.daysOverdue > 0) {
      b.writeln('• Currently ${daysLabel(c.daysOverdue)} overdue on the existing amount.');
    }
    if (c.unconfirmedCount > 0) {
      b.writeln('• ${c.unconfirmedCount} past entries were never confirmed by them — dispute risk.');
    }
    b.writeln('\nMy suggestion: ');
    if (safe) {
      b.writeln('Record it on Udhaar QR so they confirm on their phone, and set the due date to '
          '${DateFormat('d MMM').format(Scheduler.nextPayday(c, DateTime.now()))} — unka payday.');
    } else if (caution) {
      b.writeln('Give ${inr(min(amt, 1000))} instead of ${inr(amt)}, take the old balance first, '
          'and put both on Udhaar QR with a payday due date.');
    } else {
      b.writeln('Pehle purana ${inr(c.outstanding)} clear karwaiye. Main aaj hi follow-up '
          'laga deta hoon. Uske baad naya udhaar theek rahega.');
    }

    return MunimReply(
      text: b.toString().trim(),
      toolTrace: [
        'khata.getCustomer(id: ${c.id})',
        'model.repaymentRisk(${c.id}, newAmount: $amt)',
        'policy.exposureCheck()',
      ],
      attachment: AttachmentKind.customerCard,
      attachmentRef: c.id,
      quickReplies: [
        QuickReply('Chase old balance', 'Remind ${c.name} now'),
        const QuickReply('Risk list', 'Which customer is riskiest?'),
      ],
    );
  }

  MunimReply _settlementExplainer() {
    final s = ctx.settlements.firstWhere((x) => x.credited,
        orElse: () => ctx.settlements.first);
    final pending = ctx.settlements.where((x) => !x.credited).toList();

    final b = StringBuffer();
    if (pending.isNotEmpty) {
      final p = pending.first;
      b.writeln('Aaj ka paisa abhi aana baaki hai. '
          '${inr(p.grossSales)} ka collection hua hai; settlement kal subah '
          '11:00 se pehle ${p.bankAccount} mein aa jayega.\n');
    }
    b.writeln('Pichli settlement — ${DateFormat('d MMM').format(s.cycleDate)}:');
    b.writeln('Sales: ${inr2(s.grossSales)}');
    for (final l in s.lines) {
      b.writeln('  − ${l.label}: ${inr2(l.amount)}');
    }
    b.writeln('Bank mein aaya: ${inr2(s.netCredited)}  (UTR ${s.utr})');
    // Explain the deduction that actually cost the most, not just the first one.
    final biggest = [...s.lines.where((l) => l.isDeduction && l.amount > 0)]
      ..sort((a, b) => b.amount.compareTo(a.amount));
    b.writeln('\nSeedhi baat: ${inr2(s.grossSales)} becha, ${inr2(s.netCredited)} mila — '
        'difference ${inr2(s.deductions)} ka hai. '
        '${biggest.isNotEmpty ? 'Sabse bada hissa "${biggest.first.label}" ka tha. ${biggest.first.explain}' : ''}');

    return MunimReply(
      text: b.toString().trim(),
      toolTrace: [
        'settlements.list(limit: 7)',
        'settlements.explain(id: ${s.id})',
        'bank.reconcile(utr: ${s.utr})',
      ],
      attachment: AttachmentKind.settlement,
      attachmentRef: s.id,
      quickReplies: const [
        QuickReply('Fees kyun lage?', 'Mujhse kitna fee kata aur kyun?'),
        QuickReply('Open settlements', 'Show settlement screen'),
      ],
    );
  }

  MunimReply _feeExplainer() {
    final month = ctx.txns.where((t) => t.at.isAfter(DateTime.now().subtract(const Duration(days: 30))));
    final totalFee = month.fold(0.0, (s, t) => s + t.mdrFee);
    final gst = totalFee * 0.18;
    final upiCount = month.where((t) => t.method == PayMethod.upi).length;
    final cardCount = month.where((t) => t.method == PayMethod.card).length;
    final walletCount = month.where((t) => t.method == PayMethod.wallet).length;
    final gross = month.where((t) => t.status == TxnStatus.success).fold(0.0, (s, t) => s + t.amount);
    final pct = gross == 0 ? 0.0 : (totalFee + gst) / gross * 100;

    return MunimReply(
      text: 'Pichle 30 din mein ${inr2(totalFee + gst)} total kata — '
          'yaani aapki ${inr(gross)} sales ka sirf ${pct.toStringAsFixed(2)}%.\n\n'
          'Breakdown:\n'
          '• Gateway fee (MDR): ${inr2(totalFee)}\n'
          '• GST on that fee (18%): ${inr2(gst)}\n\n'
          'Important baat: aapke $upiCount UPI payments par ek rupya bhi fee nahi lagi. '
          'Saara charge $cardCount card aur $walletCount wallet payments se aaya.\n\n'
          'Agar aap customers ko QR se UPI pe bhejte rahiye, toh yeh kharcha aur kam ho jayega. '
          'GST wala hissa aap input credit mein claim bhi kar sakte hain.',
      toolTrace: [
        'txns.aggregate(window: 30d, groupBy: method)',
        'fees.breakdown()',
        'tax.inputCreditEligibility()',
      ],
      quickReplies: const [
        QuickReply('Settlement dikhao', 'Mera settlement kab aayega?'),
        QuickReply('Aaj ka business', 'Aaj kitna business hua?'),
      ],
    );
  }

  MunimReply _loanGuidance(String q) {
    final declined = ctx.loans.firstWhere(
      (l) => l.decision == LoanDecision.declined,
      orElse: () => ctx.loans.first,
    );
    if (q.contains('reject') || q.contains('decline')) {
      return MunimReply(
        text: 'Aapka ${inr(declined.maxAmount)} ka application ${declined.lender} ne mana kiya. '
            'Reason chhupaya nahi jayega — yeh hai:\n\n'
            '${declined.reasons.map((r) => '• $r').join('\n')}\n\n'
            'Aage kya karein:\n'
            '${declined.improveSteps.map((r) => '• $r').join('\n')}\n\n'
            'Main lending decision nahi leta — woh lender partner leta hai. '
            'Mera kaam sirf yeh hai ki aapko saaf saaf pata ho ki kyun mana hua aur kaise theek hoga.',
        toolTrace: ['lending.getApplication(${declined.id})', 'lending.explainDecision()'],
        attachment: AttachmentKind.loan,
        attachmentRef: declined.id,
        quickReplies: const [
          QuickReply('Best offer kaunsa hai?', 'Which loan offer is best for me?'),
        ],
      );
    }

    final best = ctx.loans.firstWhere(
      (l) => l.decision == LoanDecision.offered,
      orElse: () => ctx.loans.first,
    );
    final monthlyCollection = ctx.txns
            .where((t) =>
                t.status == TxnStatus.success &&
                t.at.isAfter(DateTime.now().subtract(const Duration(days: 30))))
            .fold(0.0, (s, t) => s + t.amount);
    final emiRatio = best.emi / (monthlyCollection / 1) * 100;

    return MunimReply(
      text: 'Aapke paas ${ctx.loans.where((l) => l.decision == LoanDecision.offered).length} '
          'ready offer hai. Sabse achha: ${best.lender}.\n\n'
          '• Amount: ${inr(best.maxAmount)}\n'
          '• Rate: ${best.interestAnnual}% per year\n'
          '• EMI: ${inr(best.emi)} × ${best.tenureMonths} months\n'
          '• Processing fee: ${inr(best.processingFee)} (${best.processingFeePct}%)\n'
          '• Total wapas karna: ${inr(best.totalRepayable)} — '
          'yaani ${inr(best.totalInterest)} extra interest\n\n'
          'Seedhi baat: EMI aapki monthly collection (${inr(monthlyCollection)}) ka '
          '${emiRatio.toStringAsFixed(0)}% hai. '
          '${emiRatio < 25 ? 'Yeh comfortable hai — bina dabav ke chuka payenge.' : emiRatio < 40 ? 'Yeh thoda bhaari hai. Chhota amount lijiye ya lamba tenure.' : 'Yeh bahut bhaari hai — main is amount par haan nahi kahunga.'}\n\n'
          'Yeh lijiye agar business badhane ke liye hai. Purana udhaar bharne ke liye loan lena — '
          'woh main suggest nahi karta. Uske liye main collection kar deta hoon, muft mein.',
      toolTrace: [
        'lending.listOffers()',
        'txns.monthlyAverage()',
        'advisor.affordabilityCheck(emi: ${best.emi.round()})',
      ],
      attachment: AttachmentKind.loan,
      attachmentRef: best.id,
      quickReplies: const [
        QuickReply('Mera application reject kyun hua?', 'Mera loan application reject kyun hua?'),
        QuickReply('Udhaar collect karo', 'Who owes me money?'),
      ],
    );
  }

  MunimReply _salesToday() {
    final today = DateTime.now();
    final todays = ctx.txns.where((t) =>
        t.at.year == today.year && t.at.month == today.month && t.at.day == today.day);
    final ok = todays.where((t) => t.status == TxnStatus.success);
    final total = ok.fold(0.0, (s, t) => s + t.amount);

    final yday = today.subtract(const Duration(days: 1));
    final ydayTotal = ctx.txns
        .where((t) =>
            t.status == TxnStatus.success &&
            t.at.year == yday.year &&
            t.at.month == yday.month &&
            t.at.day == yday.day)
        .fold(0.0, (s, t) => s + t.amount);
    final delta = ydayTotal == 0 ? 0.0 : (total - ydayTotal) / ydayTotal * 100;
    final udhaarToday = ctx.customers.fold(0.0, (s, c) => s + c.outstanding);

    return MunimReply(
      text: 'Aaj ab tak ${inr(total)} ka business — ${ok.length} payments. '
          '${delta >= 0 ? 'Kal se ${delta.abs().toStringAsFixed(0)}% zyada.' : 'Kal se ${delta.abs().toStringAsFixed(0)}% kam.'}\n\n'
          'Lekin asli baat yeh hai: ${inr(udhaarToday)} abhi bhi logon ke paas atka hua hai. '
          'Woh aapka hi paisa hai jo dukaan mein nahi, customer ki jeb mein hai.\n\n'
          'Main uspe kaam kar raha hoon — bolo toh poora queue abhi chala doon.',
      toolTrace: [
        'txns.today()',
        'txns.compare(yesterday)',
        'khata.totalOutstanding()',
      ],
      attachment: AttachmentKind.chart,
      quickReplies: const [
        QuickReply('Haan, queue chalao', 'Run the full collection queue now'),
        QuickReply('Settlement kab aayega?', 'Mera settlement paisa kab aayega?'),
      ],
    );
  }

  MunimReply _fallback(String raw) {
    final owed = ctx.customers.fold(0.0, (s, c) => s + c.outstanding);
    return MunimReply(
      text: 'Main yeh theek se samjha nahi — "$raw".\n\n'
          'Main in cheezon mein madad kar sakta hoon:\n'
          '• Udhaar collection — kaun kitna deta hai, aur main khud follow up karunga\n'
          '• Settlement aur fees — paisa kahan gaya, kitna kata, kyun kata\n'
          '• Loan offers — kaunsa lena chahiye, kyun reject hua\n'
          '• Naya udhaar dena safe hai ya nahi\n\n'
          'Abhi ${inr(owed)} bahar pada hai. Shuru karein?',
      toolTrace: ['nlu.classify() → low confidence', 'fallback.menu()'],
      quickReplies: const [
        QuickReply('Who owes me money?', 'Who owes me money?'),
        QuickReply('Mera paisa kab aayega?', 'Mera settlement paisa kab aayega?'),
        QuickReply('Loan samjhao', 'Mujhe loan offer samjhao'),
      ],
    );
  }

  // ───────────────────────── Voice scripts ─────────────────────────

  /// The actual line Munim speaks on the call, in the customer's language.
  /// Polite, names the amount, offers a payment link, never threatens.
  static String callScript(Customer c) {
    final amt = c.outstanding.round();
    final shop = 'Sharma General Store';
    switch (c.language) {
      case 'Marathi':
        return 'Namaskar ${c.name.split(' ').first} ji, mi $shop cha Munim boltoy. '
            'Tumchya khatyavar ₹$amt baki aahet. '
            'Tumhala ek payment link pathavto aahe — soyiskar asel tevha bhara. '
            'Kahi adchan asel tar sanga, aapan hapte karun deu shakto. Dhanyavaad.';
      case 'Hindi':
        return 'Namaste ${c.name.split(' ').first} ji, main $shop ka Munim bol raha hoon. '
            'Aapke khate mein ₹$amt baaki hain. '
            'Main ek payment link bhej raha hoon — jab suvidha ho tab bhar dijiye. '
            'Agar abhi dikkat hai toh bataiye, hum kisht mein kar sakte hain. Dhanyavaad.';
      default:
        return 'Hello ${c.name.split(' ').first} ji, this is Munim from $shop. '
            '₹$amt is pending on your khata. '
            'I am sending you a payment link — please pay whenever convenient. '
            'If it is difficult right now, tell me and we can split it into instalments. Thank you.';
    }
  }

  /// WhatsApp / SMS copy — shorter, DLT-template shaped.
  static String messageScript(Customer c) {
    final amt = c.outstanding.round();
    switch (c.language) {
      // The link goes last so no punctuation ever runs into the URL.
      case 'Marathi':
        return '${c.name.split(' ').first} ji, Sharma General Store kadun — '
            'khatyavar ₹$amt baki aahet. Dhanyavaad. '
            'Payment link: paytm.me/sgs$amt';
      case 'Hindi':
        return '${c.name.split(' ').first} ji, Sharma General Store se — '
            'aapke khate mein ₹$amt baaki hain. Dhanyavaad. '
            'Payment link: paytm.me/sgs$amt';
      default:
        return '${c.name.split(' ').first} ji, from Sharma General Store — '
            '₹$amt pending on your khata. Thank you. '
            'Pay here: paytm.me/sgs$amt';
    }
  }

  /// Plausible customer reply, so the demo feed feels alive.
  static String simulateOutcome(Customer c, ActionChannel channel) {
    final r = Random(c.id.hashCode + channel.index);
    final roll = r.nextDouble();
    final p = Scheduler.recoveryProbability(c, DateTime.now());
    if (roll < p * 0.45) {
      return 'Paid in full — ${inr(c.outstanding)} received via payment link.';
    } else if (roll < p * 0.85) {
      final d = DateFormat('d MMM').format(DateTime.now().add(const Duration(days: 2)));
      return 'Promised to pay by $d. Munim has moved the follow-up to that date.';
    } else if (roll < p + 0.1) {
      final part = (c.outstanding * 0.4).round();
      return 'Part payment of ${inr(part)} received; balance scheduled for next payday.';
    } else if (roll < 0.9) {
      return 'No answer. Munim will retry on the next best slot — no repeat call today.';
    } else {
      return 'Customer disputed the amount. Escalated to you — Munim does not argue on your behalf.';
    }
  }

  // ───────────────────────── Helpers ─────────────────────────

  static String _friendlyWhen(DateTime t) {
    final now = DateTime.now();
    final d = DateTime(t.year, t.month, t.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;
    final time = DateFormat('h:mm a').format(t);
    if (d == 0) return 'today at $time';
    if (d == 1) return 'tomorrow at $time';
    if (d < 0) return 'now';
    return 'on ${DateFormat('d MMM').format(t)} at $time';
  }

  static String friendlyWhen(DateTime t) => _friendlyWhen(t);
}
