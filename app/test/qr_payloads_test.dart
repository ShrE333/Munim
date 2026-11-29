import 'package:flutter_test/flutter_test.dart';
import 'package:munim/services/qr_payloads.dart';

void main() {
  group('UPI payment QR', () {
    test('omits the amount field entirely when open', () {
      final s = QrPayloads.upiPayment(
        vpa: 'sharmastore@paytm',
        merchantName: 'Sharma General Store',
      );
      expect(s, startsWith('upi://pay?'));
      expect(s, contains('pa=sharmastore%40paytm'));
      expect(s, contains('cu=INR'));
      expect(
        s,
        isNot(contains('am=')),
        reason: 'an open QR must carry no amount, not am=0',
      );
    });

    test('carries the amount to two decimals when fixed', () {
      final s = QrPayloads.upiPayment(
        vpa: 'a@b',
        merchantName: 'Shop',
        amount: 450,
      );
      expect(s, contains('am=450.00'));
    });

    test('a shop name with spaces and & stays parseable', () {
      final s = QrPayloads.upiPayment(
        vpa: 'a@b',
        merchantName: 'Raj & Sons Kirana',
        amount: 99.5,
      );
      final back = QrPayloads.parse(s);
      expect(back.kind, QrKind.upiPayment);
      expect(back.merchantName, 'Raj & Sons Kirana');
      expect(back.amount, 99.5);
    });

    test('round-trips back as a fixed-amount payment', () {
      final s = QrPayloads.upiPayment(
        vpa: 'sharmastore@paytm',
        merchantName: 'Sharma General Store',
        amount: 1250,
        note: 'Counter sale',
        txnRef: 'MUN123',
      );
      final q = QrPayloads.parse(s);
      expect(q.kind, QrKind.upiPayment);
      expect(q.mode, AmountMode.fixed);
      expect(q.vpa, 'sharmastore@paytm');
      expect(q.amount, 1250);
      expect(q.note, 'Counter sale');
      expect(q.ref, 'MUN123');
    });

    test('an open payment QR decodes as open mode', () {
      final q = QrPayloads.parse(
        QrPayloads.upiPayment(vpa: 'a@b', merchantName: 'Shop'),
      );
      expect(q.mode, AmountMode.open);
      expect(q.hasAmount, isFalse);
    });
  });

  group('Khata QR', () {
    String build({
      AmountMode mode = AmountMode.fixed,
      KhataPurpose purpose = KhataPurpose.repay,
      double? amount = 450,
    }) =>
        QrPayloads.khata(
          ref: 'abc-123-def',
          mode: mode,
          purpose: purpose,
          merchantName: 'Sharma General Store',
          merchantId: 'MID7748213',
          customerId: 'C01',
          customerName: 'Ramesh Patil',
          amount: amount,
          vpa: 'sharmastore@paytm',
        );

    test('is distinguishable from a payment QR', () {
      expect(QrPayloads.parse(build()).kind, QrKind.khata);
      expect(
        QrPayloads.parse(
          QrPayloads.upiPayment(vpa: 'a@b', merchantName: 'S'),
        ).kind,
        QrKind.upiPayment,
      );
    });

    test('fixed mode carries the amount so it appears on scan', () {
      final q = QrPayloads.parse(build(amount: 450));
      expect(q.mode, AmountMode.fixed);
      expect(q.hasAmount, isTrue);
      expect(q.amount, 450);
    });

    test('open mode carries no amount even if one is passed', () {
      final q = QrPayloads.parse(build(mode: AmountMode.open, amount: 450));
      expect(q.mode, AmountMode.open);
      expect(
        q.hasAmount,
        isFalse,
        reason: 'an open QR must never pin an amount the customer did not type',
      );
    });

    test('carries the customer so a scan resolves to the right khata', () {
      final q = QrPayloads.parse(build());
      expect(q.customerId, 'C01');
      expect(q.customerName, 'Ramesh Patil');
      expect(q.merchantName, 'Sharma General Store');
      expect(q.ref, 'abc-123-def');
    });

    test('both purposes round-trip', () {
      expect(
        QrPayloads.parse(build(purpose: KhataPurpose.repay)).purpose,
        KhataPurpose.repay,
      );
      expect(
        QrPayloads.parse(build(purpose: KhataPurpose.credit)).purpose,
        KhataPurpose.credit,
      );
    });

    test('a counter QR with no customer still parses', () {
      final s = QrPayloads.khata(
        ref: 'r1',
        mode: AmountMode.open,
        purpose: KhataPurpose.repay,
        merchantName: 'Shop',
      );
      final q = QrPayloads.parse(s);
      expect(q.kind, QrKind.khata);
      expect(q.customerId, isNull);
      expect(q.customerName, isNull);
    });

    test('paise survive the round trip', () {
      final q = QrPayloads.parse(build(amount: 1663.70));
      expect(q.amount, closeTo(1663.70, 0.001));
    });
  });

  group('Parsing junk', () {
    test('plain text is unknown, not a false payment', () {
      final q = QrPayloads.parse('just some text on a poster');
      expect(q.kind, QrKind.unknown);
      expect(q.hasAmount, isFalse);
    });

    test('a website QR is not mistaken for a Munim code', () {
      expect(QrPayloads.parse('https://paytm.com').kind, QrKind.unknown);
    });

    test('empty input does not throw', () {
      expect(QrPayloads.parse('').kind, QrKind.unknown);
    });

    test('whitespace around a real payload is tolerated', () {
      final raw = '  ${QrPayloads.upiPayment(vpa: 'a@b', merchantName: 'S')}  ';
      expect(QrPayloads.parse(raw).kind, QrKind.upiPayment);
    });
  });

  group('shortRef', () {
    test('gives a stable 8-character tail for a uuid', () {
      final r = QrPayloads.shortRef('3f2a1b9c-4d5e-6f70-8192-a3b4c5d6e7f8');
      expect(r, 'C5D6E7F8');
    });

    test('two different refs do not collide on their tail', () {
      expect(
        QrPayloads.shortRef('aaaaaaaa-0000-0000-0000-111111111111'),
        isNot(QrPayloads.shortRef('aaaaaaaa-0000-0000-0000-222222222222')),
      );
    });

    test('leaves a short ref alone', () {
      expect(QrPayloads.shortRef('ab12'), 'AB12');
    });
  });
}
