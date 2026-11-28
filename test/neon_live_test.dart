import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:munim/config/app_config.dart';
import 'package:munim/services/neon_sync.dart';

/// Exercises the real Neon database through the real sync code — the only test
/// here that proves the Dart layer and the Postgres schema actually agree.
///
/// Skipped unless NEON_LIVE=1, so `flutter test` stays offline and fast:
///
///   NEON_LIVE=1 flutter test test/neon_live_test.dart
///
/// It works in its own book ("ci-probe"), never 'demo-merchant', so running it
/// can never disturb the demo data.
void main() {
  final enabled = Platform.environment['NEON_LIVE'] == '1';
  final cfg = AppConfig.instance;
  final neon = NeonSync.instance;

  setUpAll(() async {
    await cfg.setNeon(
      connUri: AppConfig.defaultNeonConnUri,
      merchantId: 'ci-probe',
      enabled: true,
    );
    await neon.wipeMine();
  });

  tearDownAll(() async {
    await neon.wipeMine();
    await cfg.setNeon(merchantId: 'demo-merchant');
  });

  group('Live Neon round trip', () {
    test('reaches the database', () async {
      final r = await neon.ping();
      expect(r.ok, isTrue, reason: r.message);
    });

    test('a pushed customer comes back with its types intact', () async {
      final due = DateTime(2026, 12, 11);
      final push = await neon.push('customers', [
        {
          'id': 'live-1',
          'name': 'Integration Kumar',
          'phone': '9820144872',
          'language': 'hi',
          'riskBand': 2,
          'paydayDayOfMonth': 7,
          'avgDaysLate': 4.5,
          'dueDate': due.millisecondsSinceEpoch,
          'state': 'overdue',
          'consentGiven': 1,
          'promiseDate': null,
          'remindersSentThisWeek': 1,
          'lastContactedAt': null,
        }
      ]);
      expect(push.ok, isTrue, reason: push.message);

      final rows = await neon.pull('customers');
      expect(rows, hasLength(1));
      final r = rows.single;

      expect(r['name'], 'Integration Kumar');
      expect(r['phone'], '9820144872',
          reason: 'a digit string must not be coerced to a number');
      expect(r['riskBand'], 2);
      expect(r['avgDaysLate'], 4.5);
      expect(r['promiseDate'], isNull);

      // The real point of this test: Postgres sends BIGINT as a string, so an
      // uncoerced read would make every DateTime parse blow up on device.
      expect(r['dueDate'], isA<int>());
      expect(
        DateTime.fromMillisecondsSinceEpoch(r['dueDate'] as int),
        due,
      );
    });

    test('pushing the same id twice updates rather than duplicating', () async {
      Map<String, Object?> row(String name) => {
            'id': 'live-1',
            'name': name,
            'phone': '9820144872',
            'language': 'hi',
            'riskBand': 1,
            'paydayDayOfMonth': 7,
            'avgDaysLate': 0,
            'dueDate': 0,
            'state': 'active',
            'consentGiven': 1,
            'remindersSentThisWeek': 0,
          };

      await neon.push('customers', [row('First Write')]);
      await neon.push('customers', [row('Second Write')]);

      final rows = await neon.pull('customers');
      expect(rows, hasLength(1), reason: 'upsert, not insert');
      expect(rows.single['name'], 'Second Write');
    });

    test('a child row survives the foreign key to its customer', () async {
      final res = await neon.push('udhaar_entries', [
        {
          'id': 'live-entry-1',
          'customerId': 'live-1',
          'amount': 240.5,
          'at': DateTime(2026, 11, 20).millisecondsSinceEpoch,
          'items': 'atta, oil',
          'customerConfirmed': 1,
          'confirmationRef': 'ABCD1234',
        }
      ]);
      expect(res.ok, isTrue, reason: res.message);

      final rows = await neon.pull('udhaar_entries');
      expect(rows.single['amount'], 240.5);
      expect(rows.single['at'], isA<int>());
    });

    test('counts report what is actually stored', () async {
      final c = await neon.counts();
      expect(c['customers'], 1);
      expect(c['udhaar_entries'], 1);
      expect(c['txns'], 0);
    });

    test('a table with a generated id is replaced, not duplicated', () async {
      Future<void> pushLines() => neon.push('settlements', [
            {
              'id': 'live-set-1',
              'cycleDate': DateTime(2026, 11, 27).millisecondsSinceEpoch,
              'creditedAt': null,
              'grossSales': 2870,
              'utr': 'UTR123',
              'bankAccount': 'HDFC ****4412',
              'credited': 0,
            }
          ]).then((_) => neon.push('settlement_lines', [
                {
                  'settlementId': 'live-set-1',
                  'label': 'MDR',
                  'amount': 12.4,
                  'isDeduction': 1,
                  'explain': 'card fee',
                }
              ]));

      await pushLines();
      await pushLines();

      final lines = await neon.pull('settlement_lines');
      expect(
        lines,
        hasLength(1),
        reason: 'BIGSERIAL rows must be replaced wholesale, not appended',
      );
    });

    test('wiping clears this book and leaves the schema alone', () async {
      final r = await neon.wipeMine();
      expect(r.ok, isTrue, reason: r.message);
      expect(await neon.counts(), {
        for (final t in NeonSync.tables) t: 0,
      });
    });
  }, skip: enabled ? false : 'set NEON_LIVE=1 to run against the real database');
}
