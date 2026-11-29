import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:munim/models/models.dart';
import 'package:munim/services/guardrails.dart';
import 'package:munim/services/munim_brain.dart';
import 'package:munim/services/scheduler.dart';
import 'package:munim/state/app_state.dart';
import 'package:munim/widgets/common.dart';

Customer _customer({
  int riskBand = 2,
  int payday = 1,
  double avgDaysLate = 2,
  bool consent = true,
  bool confirmed = true,
  int remindersThisWeek = 0,
  DateTime? lastContacted,
  DateTime? promiseDate,
  DateTime? dueDate,
}) {
  return Customer(
    id: 'T1',
    name: 'Test Customer',
    phone: '90000 00000',
    language: 'Hindi',
    riskBand: riskBand,
    paydayDayOfMonth: payday,
    avgDaysLate: avgDaysLate,
    consentGiven: consent,
    remindersSentThisWeek: remindersThisWeek,
    lastContactedAt: lastContacted,
    promiseDate: promiseDate,
    dueDate: dueDate ?? DateTime.now().subtract(const Duration(days: 3)),
    state: UdhaarState.open,
    entries: [
      UdhaarEntry(
        id: 'E1',
        amount: 2000,
        at: DateTime.now().subtract(const Duration(days: 10)),
        items: 'Groceries',
        customerConfirmed: confirmed,
      ),
    ],
    repayments: const [],
  );
}

void main() {
  group('Udhaar arithmetic', () {
    test('outstanding is given minus paid, floored at zero', () {
      final c = Customer(
        id: 'X',
        name: 'A B',
        phone: '1',
        language: 'Hindi',
        riskBand: 1,
        paydayDayOfMonth: 1,
        avgDaysLate: 0,
        dueDate: DateTime.now(),
        state: UdhaarState.open,
        entries: [
          UdhaarEntry(id: 'e', amount: 1000, at: DateTime.now(), items: 'x'),
        ],
        repayments: [
          Repayment(id: 'r', amount: 1500, at: DateTime.now(), via: 'UPI'),
        ],
      );
      expect(c.totalGiven, 1000);
      expect(c.totalPaid, 1500);
      expect(c.outstanding, 0, reason: 'overpayment must not go negative');
    });
  });

  group('Guardrails', () {
    test('blocks outbound contact when DPDP consent is missing', () {
      final v = Guardrails.evaluate(
        customer: _customer(consent: false),
        channel: ActionChannel.voiceCall,
        when: DateTime(2026, 1, 5, 11),
      );
      expect(v.allowed, isFalse);
      expect(v.escalate, isTrue);
      expect(v.blockedBy.any((b) => b.contains('DPDP')), isTrue);
    });

    test('defers a call placed outside the RBI calling window', () {
      final v = Guardrails.evaluate(
        customer: _customer(),
        channel: ActionChannel.voiceCall,
        when: DateTime(2026, 1, 5, 22),
      );
      expect(v.allowed, isFalse);
      expect(v.deferTo, isNotNull);
      expect(v.deferTo!.hour, inInclusiveRange(8, 18));
    });

    test('allows a call inside the window for a clean customer', () {
      final v = Guardrails.evaluate(
        customer: _customer(),
        channel: ActionChannel.voiceCall,
        when: DateTime(2026, 1, 5, 11),
      );
      expect(v.allowed, isTrue);
      expect(v.passed, isNotEmpty);
    });

    test('enforces the weekly frequency cap', () {
      final v = Guardrails.evaluate(
        customer: _customer(remindersThisWeek: Guardrails.maxRemindersPerWeek),
        channel: ActionChannel.whatsapp,
        when: DateTime(2026, 1, 5, 11),
      );
      expect(v.allowed, isFalse);
      expect(v.blockedBy.any((b) => b.contains('cap')), isTrue);
    });

    test('never chases an amount the customer never confirmed', () {
      final v = Guardrails.evaluate(
        customer: _customer(confirmed: false),
        channel: ActionChannel.voiceCall,
        when: DateTime(2026, 1, 5, 11),
      );
      expect(v.allowed, isFalse);
      expect(v.blockedBy.any((b) => b.contains('unconfirmed')), isTrue);
    });

    test('allows an in-app confirmation request on an unconfirmed entry', () {
      final v = Guardrails.evaluate(
        customer: _customer(confirmed: false),
        channel: ActionChannel.inApp,
        when: DateTime(2026, 1, 5, 11),
      );
      expect(v.allowed, isTrue,
          reason: 'asking for confirmation is not chasing payment');
      expect(
        v.passed.any((p) => p.contains('All udhaar entries are two-side confirmed')),
        isFalse,
        reason: 'must not claim entries are confirmed when they are not',
      );
    });

    test('honours a promise-to-pay until the date lapses', () {
      final future = DateTime.now().add(const Duration(days: 3));
      final v = Guardrails.evaluate(
        customer: _customer(promiseDate: future),
        channel: ActionChannel.whatsapp,
        when: DateTime.now(),
      );
      expect(v.allowed, isFalse);
      expect(v.blockedBy.any((b) => b.contains('promised')), isTrue);
    });
  });

  group('Payday-aware scheduler', () {
    test('nextPayday never lands in the past', () {
      final c = _customer(payday: 15);
      final now = DateTime(2026, 3, 20);
      final p = Scheduler.nextPayday(c, now);
      expect(p.isBefore(DateTime(now.year, now.month, now.day)), isFalse);
      expect(p.day, 15);
    });

    test('nextPayday clamps day 30 to a short month', () {
      final c = _customer(payday: 30);
      final p = Scheduler.nextPayday(c, DateTime(2026, 2, 1));
      expect(p.month, 2);
      expect(p.day, 28, reason: 'February has no 30th');
    });

    test('recovery probability is higher on payday than far from it', () {
      final c = _customer(payday: 10, riskBand: 3);
      final onPayday = Scheduler.recoveryProbability(c, DateTime(2026, 3, 10));
      final farOff = Scheduler.recoveryProbability(c, DateTime(2026, 3, 25));
      expect(onPayday, greaterThan(farOff));
    });

    test('probability always stays within bounds', () {
      for (var band = 1; band <= 5; band++) {
        final p = Scheduler.recoveryProbability(
            _customer(riskBand: band), DateTime.now());
        expect(p, inInclusiveRange(0.05, 0.97));
      }
    });

    test('queue is ordered by priority and excludes cleared customers', () {
      final queue = Scheduler.buildQueue([
        _customer(),
        Customer(
          id: 'CLEARED',
          name: 'Paid Up',
          phone: '1',
          language: 'Hindi',
          riskBand: 1,
          paydayDayOfMonth: 1,
          avgDaysLate: 0,
          dueDate: DateTime.now(),
          state: UdhaarState.cleared,
          entries: [
            UdhaarEntry(id: 'e', amount: 500, at: DateTime.now(), items: 'x'),
          ],
          repayments: [
            Repayment(id: 'r', amount: 500, at: DateTime.now(), via: 'UPI'),
          ],
        ),
      ]);
      expect(queue.length, 1);
      expect(queue.first.key.id, 'T1');
    });
  });

  group('Munim brain', () {
    late MunimBrain brain;

    setUp(() {
      final s = AppState();
      brain = s.brain;
    });

    test('routes a collections question to the collection plan', () {
      final r = brain.respond('Who owes me money?');
      expect(r.attachment, AttachmentKind.collectionPlan);
      expect(r.toolTrace, isNotEmpty);
    });

    test('routes a Hinglish settlement question correctly', () {
      final r = brain.respond('mera paisa kab aayega');
      expect(r.attachment, AttachmentKind.settlement);
    });

    test('routes a fee question to the fee explainer', () {
      final r = brain.respond('mujhse kitna charge kata');
      expect(r.text.toLowerCase(), contains('gst'));
    });

    test('explains a loan rejection with reasons and next steps', () {
      final r = brain.respond('mera loan reject kyun hua');
      expect(r.attachment, AttachmentKind.loan);
      expect(r.text.toLowerCase(), contains('reason'));
    });

    test('falls back with a menu rather than guessing', () {
      final r = brain.respond('zzzz qqqq blah');
      expect(r.quickReplies, isNotEmpty);
      expect(r.toolTrace.first, contains('low confidence'));
    });

    test('call script is written in the customer\'s own language', () {
      final marathi = MunimBrain.callScript(
        _customerWithLanguage('Marathi'),
      );
      final hindi = MunimBrain.callScript(_customerWithLanguage('Hindi'));
      expect(marathi, contains('Namaskar'));
      expect(hindi, contains('Namaste'));
      expect(marathi, isNot(equals(hindi)));
    });

    test('scripts never threaten and always offer a way to pay', () {
      for (final lang in ['Hindi', 'Marathi', 'English']) {
        final script = MunimBrain.callScript(_customerWithLanguage(lang));
        expect(script.toLowerCase(), isNot(contains('legal')));
        expect(script.toLowerCase(), isNot(contains('police')));
        expect(
          script.toLowerCase().contains('link') ||
              script.toLowerCase().contains('payment'),
          isTrue,
        );
      }
    });
  });

  group('AppState', () {
    test('seeds a coherent demo book', () {
      final s = AppState();
      expect(s.customers, isNotEmpty);
      expect(s.txns, isNotEmpty);
      expect(s.settlements, isNotEmpty);
      expect(s.totalOutstanding, greaterThan(0));
      expect(s.chat, isNotEmpty, reason: 'Munim greets on launch');
      expect(s.actions, isNotEmpty, reason: 'the live feed is pre-seeded');
    });

    test('recording a repayment reduces the outstanding balance', () {
      final s = AppState();
      final c = s.customers.firstWhere((x) => x.outstanding > 0);
      final before = c.outstanding;
      s.recordRepayment(c.id, 100, 'Cash');
      expect(s.customerById(c.id)!.outstanding, before - 100);
    });

    test('confirming an entry also grants consent', () {
      final s = AppState();
      final c = s.customers.firstWhere((x) => x.unconfirmedCount > 0);
      final entry = c.entries.firstWhere((e) => !e.customerConfirmed);
      s.confirmEntry(c.id, entry.id);
      final after = s.customerById(c.id)!;
      expect(after.entries.firstWhere((e) => e.id == entry.id).customerConfirmed, isTrue);
      expect(after.consentGiven, isTrue);
    });

    test('a blocked follow-up is logged rather than silently dropped', () {
      final s = AppState();
      final blocked = s.customers.firstWhere((x) => !x.consentGiven);
      final before = s.actions.length;
      final v = s.runNow(blocked);
      expect(v.allowed, isFalse);
      expect(s.actions.length, before + 1);
      expect(s.actions.first.status, ActionStatus.blocked);
    });
  });

  group('Widgets', () {
    testWidgets('MunimAvatar renders without overflow', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Center(child: MunimAvatar(size: 48)))),
      );
      expect(find.byType(MunimAvatar), findsOneWidget);
    });

    testWidgets('PaytmLogo renders both wordmark halves', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Center(child: PaytmLogo()))),
      );
      expect(find.byType(PaytmLogo), findsOneWidget);
    });
  });
}

Customer _customerWithLanguage(String lang) => Customer(
      id: 'L',
      name: 'Ramesh Patil',
      phone: '1',
      language: lang,
      riskBand: 2,
      paydayDayOfMonth: 1,
      avgDaysLate: 1,
      dueDate: DateTime.now(),
      state: UdhaarState.open,
      entries: [
        UdhaarEntry(id: 'e', amount: 900, at: DateTime.now(), items: 'x'),
      ],
      repayments: const [],
    );
