import 'package:flutter_test/flutter_test.dart';
import 'package:munim/config/app_config.dart';
import 'package:munim/models/models.dart';
import 'package:munim/services/api_client.dart';

/// Covers the two things that have to hold before the backend exists:
///
/// 1. The DTOs survive whatever the backend actually sends. It is being built
///    to the contract, not from it, so a field will be missing, null, or a
///    string where a number was promised. A screen must not crash for that.
/// 2. Nothing touches the network or throws when no backend is configured.
void main() {
  final cfg = AppConfig.instance;

  group('Degrading without a backend', () {
    setUp(() => cfg.setApi(url: '', key: ''));

    test('apiLive is false and modeLabel says so', () {
      expect(cfg.apiLive, isFalse);
      expect(cfg.modeLabel, 'Offline demo');
    });

    test('every call returns an offline result rather than throwing', () async {
      final api = ApiClient.instance;
      for (final r in [
        await api.health(),
        await api.shop(),
        await api.dashboard(),
        await api.customers(),
        await api.dashboard(),
        await api.khataRequests(),
        await api.queue(),
        await api.calls(),
        await api.requests(),
        await api.inventory(),
        await api.forecast(),
        await api.events(),
        await api.assistant('who owes me money'),
      ]) {
        expect(r.ok, isFalse);
        expect(r.offline, isTrue,
            reason: 'offline is a normal state, not an error to report');
        expect(r.value, isNull);
      }
    });

    test('or() hands back the caller\'s fallback', () async {
      final r = await ApiClient.instance.customers();
      expect(r.or(const []), isEmpty);
    });
  });

  group('Backend URL handling', () {
    test('a trailing slash is trimmed so paths do not double up', () async {
      await cfg.setApi(url: 'https://munim.example.com///');
      expect(cfg.apiUrl, 'https://munim.example.com');
      expect(cfg.apiLive, isTrue);
    });

    test('a key is optional — a dev backend may run without auth', () async {
      await cfg.setApi(url: 'https://munim.example.com', key: '');
      expect(cfg.apiLive, isTrue);
      expect(cfg.apiKey, isEmpty);
    });

    tearDown(() => cfg.setApi(url: '', key: ''));
  });

  group('Parsing what the backend sends', () {
    test('a customer maps across, including a null promise date', () {
      final c = ApiCustomer.fromJson({
        'id': 'c1',
        'name': 'Ramesh Patil',
        'phone': '9820144872',
        'language': 'mr',
        'outstanding': 1790.5,
        'daysOverdue': 12,
        'consentGiven': true,
        'promiseDate': null,
      });

      expect(c.name, 'Ramesh Patil');
      expect(c.phone, '9820144872',
          reason: 'a digit string must stay a String, not become a number');
      expect(c.outstanding, 1790.5);
      expect(c.promiseDate, isNull);
      expect(c.state, UdhaarState.overdue);
    });

    test('state is derived from balance, promise and overdue days', () {
      ApiCustomer make({double owed = 100, int late = 0, int? promise}) =>
          ApiCustomer.fromJson({
            'id': 'x',
            'name': 'X',
            'outstanding': owed,
            'daysOverdue': late,
            'promiseDate': promise,
          });

      expect(make(owed: 0).state, UdhaarState.cleared);
      expect(make(late: 5).state, UdhaarState.overdue);
      expect(make(promise: 1800000000000).state, UdhaarState.promised,
          reason: 'a promise outranks being overdue — Munim stays quiet');
      expect(make().state, UdhaarState.open);
    });

    test('numbers arriving as strings still parse', () {
      final d = DashboardSummary.fromJson({
        'todayCollected': '2870.50',
        'totalOutstanding': 14030,
        'overdueCount': '4',
      });
      expect(d.todayCollected, 2870.5);
      expect(d.totalOutstanding, 14030);
      expect(d.overdueCount, 4);
      expect(d.pendingApprovals, 0, reason: 'absent fields fall back to zero');
    });

    test('an empty response does not crash a screen', () {
      expect(DashboardSummary.fromJson(const {}).totalOutstanding, 0);
      expect(ShopSettings.fromJson(const {}).type, 'kirana');
      expect(ShopSettings.fromJson(const {}).toleranceDays, 7);
      expect(Forecast.fromJson(const {}).daily, isEmpty);
      expect(KhataRequest.fromJson(const {}).customerName, 'Unknown');
      expect(QueueEntry.fromJson(const {}).canContact, isTrue);
    });

    test('epoch milliseconds become the right DateTime', () {
      final at = DateTime(2026, 11, 28, 14, 30);
      final r = KhataRequest.fromJson({
        'ref': 'A1B2',
        'createdAt': at.millisecondsSinceEpoch,
      });
      expect(r.createdAt, at);
    });

    test('a customer detail carries its entries and repayments', () {
      final d = ApiCustomerDetail.fromJson({
        'id': 'c1',
        'name': 'Imran Shaikh',
        'outstanding': 3450,
        'entries': [
          {
            'id': 'e1',
            'amount': 450,
            'at': DateTime(2026, 11, 20).millisecondsSinceEpoch,
            'items': 'atta, oil',
            'customerConfirmed': true,
            'confirmationRef': 'ABCD1234',
          }
        ],
        'repayments': [
          {
            'id': 'r1',
            'amount': 200,
            'at': DateTime(2026, 11, 25).millisecondsSinceEpoch,
            'via': 'upi',
          }
        ],
      });

      expect(d.entries.single.items, 'atta, oil');
      expect(d.entries.single.customerConfirmed, isTrue);
      expect(d.repayments.single.amount, 200);
      expect(d.customer.outstanding, 3450);
    });

    test('a transcript parses whether it is a string or a list of turns', () {
      final asList = CallDetail.fromJson({
        'id': 'k1',
        'transcript': [
          {'speaker': 'Munim', 'text': 'Namaste'},
          {'speaker': 'Ramesh', 'text': 'Kal doonga'},
        ],
      });
      expect(asList.transcript, hasLength(2));
      expect(asList.transcript.first.isAgent, isTrue);
      expect(asList.transcript.last.isAgent, isFalse);

      final asString = CallDetail.fromJson({
        'id': 'k1',
        'transcript': 'Munim: Namaste',
      });
      expect(asString.transcript.single.text, 'Munim: Namaste');

      expect(CallDetail.fromJson(const {'id': 'k1'}).transcript, isEmpty);
    });

    test('inventory accepts the various keys a spreadsheet might use', () {
      expect(InventoryItem.fromJson({'item': 'Crocin', 'qty': 4}).name, 'Crocin');
      expect(InventoryItem.fromJson({'medicine': 'Dolo'}).name, 'Dolo');

      final low = InventoryItem.fromJson({'name': 'Crocin', 'stock': 4});
      expect(low.isLow, isTrue);
      expect(low.isOut, isFalse);

      final out = InventoryItem.fromJson({'name': 'Crocin', 'stock': 0});
      expect(out.isOut, isTrue);
      expect(out.isLow, isFalse, reason: 'out of stock is not low stock');
    });

    test('forecast growth is null rather than a fake zero with no base', () {
      expect(
        Forecast.fromJson({'monthSales': 0, 'nextMonthSales': 5000}).growthPct,
        isNull,
      );
      expect(
        Forecast.fromJson({'monthSales': 1000, 'nextMonthSales': 1200})
            .growthPct,
        closeTo(20, 0.001),
      );
    });

    test('a forecast point knows whether it is measured or predicted', () {
      final pts = Forecast.fromJson({
        'daily': [
          {'date': DateTime(2026, 11, 27).millisecondsSinceEpoch, 'amount': 2870},
          {
            'date': DateTime(2026, 11, 29).millisecondsSinceEpoch,
            'amount': 3100,
            'predicted': true,
          },
        ],
      }).daily;

      expect(pts.first.predicted, isFalse);
      expect(pts.last.predicted, isTrue);
    });

    test('a khata request knows credit from repayment', () {
      expect(KhataRequest.fromJson({'purpose': 'credit'}).isCredit, isTrue);
      expect(KhataRequest.fromJson({'purpose': 'repay'}).isCredit, isFalse);
    });

    test('shop type drives whether inventory is shown', () {
      expect(ShopSettings.fromJson({'type': 'medical'}).isMedical, isTrue);
      expect(ShopSettings.fromJson({'type': 'kirana'}).isMedical, isFalse);
    });

    test('shop carries the automatic run time', () {
      expect(ShopSettings.fromJson({'autoTime': '11:30'}).autoTime, '11:30');
      expect(ShopSettings.fromJson(const {}).autoTime, '10:00');
    });

    test('a queue run reports who was queued and who was held', () {
      final run = QueueRun.fromJson({
        'runId': 'r1',
        'queued': [
          {'customerId': 'c1', 'name': 'Ramesh', 'amount': 1790, 'callId': 'k1'},
          {'customerId': 'c2', 'name': 'Imran', 'amount': 3450},
        ],
        'skipped': [
          {'customerId': 'c3', 'name': 'Farhan', 'reason': 'No DPDP consent'},
        ],
      });

      expect(run.queued, hasLength(2));
      expect(run.queued.first.callId, 'k1');
      expect(run.queued.last.callId, isNull);
      expect(run.skipped.single.reason, 'No DPDP consent');
      expect(run.summary, '2 queued, 1 held by guardrails');
    });

    test('a run that queued nothing says so rather than reading as success', () {
      final run = QueueRun.fromJson({
        'skipped': [
          {'name': 'Farhan', 'reason': 'Weekly cap reached'},
        ],
      });
      expect(run.queued, isEmpty);
      expect(run.summary, 'Nothing queued — 1 held by guardrails');

      expect(QueueRun.fromJson(const {}).summary, 'Nothing to do');
    });

    test('a payment link knows whether the money arrived', () {
      final pending = PaymentLink.fromJson({
        'id': 'p1',
        'customerName': 'Vijay',
        'amount': 1600,
        'status': 'pending',
      });
      expect(pending.isPaid, isFalse);

      final paidByStatus = PaymentLink.fromJson({'status': 'paid'});
      expect(paidByStatus.isPaid, isTrue);

      final paidByTime = PaymentLink.fromJson({
        'status': 'sent',
        'paidAt': DateTime(2026, 11, 29).millisecondsSinceEpoch,
      });
      expect(paidByTime.isPaid, isTrue,
          reason: 'a paidAt timestamp settles it whatever status says');
    });

    test('a reply reports whether the customer was actually told', () {
      final ok = RequestReply.fromJson({
        'id': 'q1',
        'customerName': 'Anita',
        'customerInformed': true,
      });
      expect(ok.customerInformed, isTrue);
      expect(ok.request.customerName, 'Anita');

      final undelivered = RequestReply.fromJson({'customerInformed': false});
      expect(undelivered.customerInformed, isFalse);
    });

    test('a call detail carries the failure reason and payment status', () {
      final failed = CallDetail.fromJson({
        'id': 'k1',
        'error': 'Customer did not pick up after 3 rings',
        'paymentStatus': 'pending',
      });
      expect(failed.error, contains('did not pick up'));
      expect(failed.paid, isFalse);

      expect(CallDetail.fromJson({'paymentStatus': 'paid'}).paid, isTrue);
      expect(CallDetail.fromJson(const {}).error, isNull);
    });
  });

  group('Idempotency keys', () {
    test('each one is distinct, so separate submissions stay separate', () {
      final keys = {for (var i = 0; i < 50; i++) ApiClient.newIdempotencyKey()};
      expect(keys, hasLength(50));
      expect(keys.every((k) => k.length >= 32), isTrue);
    });
  });
}
