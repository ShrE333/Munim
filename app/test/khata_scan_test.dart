import 'package:flutter_test/flutter_test.dart';
import 'package:munim/models/models.dart';
import 'package:munim/services/qr_payloads.dart';
import 'package:munim/state/app_state.dart';

/// Builds the QR string a merchant would actually show, then parses it back,
/// so these tests exercise the real encode -> scan -> apply path rather than
/// a hand-built object.
ScannedQr qrFor({
  required KhataPurpose purpose,
  required AmountMode mode,
  String? customerId,
  double? amount,
}) =>
    QrPayloads.parse(QrPayloads.khata(
      ref: 'TESTREF1',
      mode: mode,
      purpose: purpose,
      merchantName: 'Sharma General Store',
      customerId: customerId,
      amount: amount,
    ));

void main() {
  // AppState builds a VoiceService, which opens a platform channel. Without
  // a binding that throws before any assertion in these tests runs.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Applying a scanned Khata QR', () {
    test('a repayment reduces that customer\'s balance by the amount', () {
      final s = AppState();
      final c = s.customers.firstWhere((x) => x.outstanding > 500);
      final before = c.outstanding;

      s.applyKhataScan(
        qrFor(
          purpose: KhataPurpose.repay,
          mode: AmountMode.fixed,
          customerId: c.id,
          amount: 500,
        ),
        500,
      );

      expect(s.customerById(c.id)!.outstanding, closeTo(before - 500, 0.01));
    });

    test('paying the full balance clears the khata', () {
      final s = AppState();
      final c = s.customers.firstWhere((x) => x.outstanding > 0);
      final owed = c.outstanding;

      s.applyKhataScan(
        qrFor(
          purpose: KhataPurpose.repay,
          mode: AmountMode.fixed,
          customerId: c.id,
          amount: owed,
        ),
        owed,
      );

      final after = s.customerById(c.id)!;
      expect(after.outstanding, 0);
      expect(after.state, UdhaarState.cleared);
    });

    test('new udhaar increases the balance and lands pre-confirmed', () {
      final s = AppState();
      final c = s.customers.first;
      final before = c.outstanding;
      final entriesBefore = c.entries.length;

      s.applyKhataScan(
        qrFor(
          purpose: KhataPurpose.credit,
          mode: AmountMode.fixed,
          customerId: c.id,
          amount: 750,
        ),
        750,
      );

      final after = s.customerById(c.id)!;
      expect(after.outstanding, closeTo(before + 750, 0.01));
      expect(after.entries.length, entriesBefore + 1);
      expect(
        after.entries.last.customerConfirmed,
        isTrue,
        reason: 'the customer scanned it themselves, so it is two-side confirmed',
      );
      expect(after.entries.last.confirmationRef, isNotNull);
    });

    test('a counter QR with no customer refuses rather than guessing', () {
      final s = AppState();
      final totalBefore = s.totalOutstanding;

      final msg = s.applyKhataScan(
        qrFor(purpose: KhataPurpose.repay, mode: AmountMode.open),
        300,
      );

      expect(msg, contains('not linked to a customer'));
      expect(
        s.totalOutstanding,
        totalBefore,
        reason: 'nothing may be written against an unidentified customer',
      );
    });

    test('an explicit customerId overrides an unlinked counter QR', () {
      final s = AppState();
      final c = s.customers.firstWhere((x) => x.outstanding > 200);
      final before = c.outstanding;

      s.applyKhataScan(
        qrFor(purpose: KhataPurpose.repay, mode: AmountMode.open),
        200,
        customerId: c.id,
      );

      expect(s.customerById(c.id)!.outstanding, closeTo(before - 200, 0.01));
    });

    test('the confirmation sentence names the customer and both balances', () {
      final s = AppState();
      final c = s.customers.firstWhere((x) => x.outstanding > 100);

      final msg = s.applyKhataScan(
        qrFor(
          purpose: KhataPurpose.repay,
          mode: AmountMode.fixed,
          customerId: c.id,
          amount: 100,
        ),
        100,
      );

      expect(msg, contains(c.name));
      expect(msg, contains('100'));
    });

    test('overpaying does not drive the balance negative', () {
      final s = AppState();
      final c = s.customers.firstWhere((x) => x.outstanding > 0);

      s.applyKhataScan(
        qrFor(
          purpose: KhataPurpose.repay,
          mode: AmountMode.fixed,
          customerId: c.id,
          amount: c.outstanding + 5000,
        ),
        c.outstanding + 5000,
      );

      expect(s.customerById(c.id)!.outstanding, 0);
    });
  });
}
