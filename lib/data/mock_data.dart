import 'dart:math';

import '../models/models.dart';

/// Deterministic seed data so every demo run looks identical.
class MockData {
  static final DateTime now = DateTime.now();
  static DateTime _d(int daysAgo, [int hour = 10, int min = 0]) {
    final b = DateTime(now.year, now.month, now.day, hour, min);
    return b.subtract(Duration(days: daysAgo));
  }

  static const merchant = Merchant(
    id: 'MID7748213',
    shopName: 'Sharma General Store',
    ownerName: 'Rajesh Sharma',
    phone: '98201 44872',
    address: 'Shop 14, Sadashiv Peth, Pune 411030',
    upiId: 'sharmastore@paytm',
    category: 'Kirana & General Store',
  );

  // ─────────────────────── Customers with udhaar ───────────────────────

  static List<Customer> customers() => [
        Customer(
          id: 'C01',
          name: 'Ramesh Patil',
          phone: '98220 31145',
          language: 'Marathi',
          riskBand: 2,
          paydayDayOfMonth: 1,
          avgDaysLate: 4.2,
          dueDate: _d(6),
          state: UdhaarState.overdue,
          remindersSentThisWeek: 1,
          lastContactedAt: _d(2, 11),
          entries: [
            UdhaarEntry(
              id: 'E1',
              amount: 1850,
              at: _d(21),
              items: 'Rice 10kg, dal 3kg, oil 2L',
              customerConfirmed: true,
              confirmationRef: 'UQR-7741',
            ),
            UdhaarEntry(
              id: 'E2',
              amount: 940,
              at: _d(12),
              items: 'Atta 10kg, sugar 2kg, tea',
              customerConfirmed: true,
              confirmationRef: 'UQR-7788',
            ),
          ],
          repayments: [
            Repayment(id: 'R1', amount: 1000, at: _d(9), via: 'UPI'),
          ],
        ),
        Customer(
          id: 'C02',
          name: 'Sunita Deshmukh',
          phone: '99603 77210',
          language: 'Marathi',
          riskBand: 1,
          paydayDayOfMonth: 7,
          avgDaysLate: 0.8,
          dueDate: _d(-3),
          state: UdhaarState.open,
          entries: [
            UdhaarEntry(
              id: 'E3',
              amount: 1260,
              at: _d(8),
              items: 'Monthly grocery list',
              customerConfirmed: true,
              confirmationRef: 'UQR-7802',
            ),
          ],
          repayments: const [],
        ),
        Customer(
          id: 'C03',
          name: 'Imran Shaikh',
          phone: '70301 99847',
          language: 'Hindi',
          riskBand: 4,
          paydayDayOfMonth: 10,
          avgDaysLate: 12.6,
          dueDate: _d(19),
          state: UdhaarState.overdue,
          remindersSentThisWeek: 2,
          lastContactedAt: _d(1, 18),
          entries: [
            UdhaarEntry(
              id: 'E4',
              amount: 3200,
              at: _d(34),
              items: 'Bulk order — shop restock',
              customerConfirmed: true,
              confirmationRef: 'UQR-7612',
            ),
            UdhaarEntry(
              id: 'E5',
              amount: 1450,
              at: _d(26),
              items: 'Cold drinks crate, snacks',
              customerConfirmed: false,
            ),
          ],
          repayments: [
            Repayment(id: 'R2', amount: 1200, at: _d(22), via: 'Cash'),
          ],
        ),
        Customer(
          id: 'C04',
          name: 'Vijay Kamble',
          phone: '88061 23390',
          language: 'Marathi',
          riskBand: 3,
          paydayDayOfMonth: 5,
          avgDaysLate: 6.1,
          dueDate: _d(2),
          state: UdhaarState.promised,
          promiseDate: _d(-1),
          remindersSentThisWeek: 1,
          lastContactedAt: _d(1, 11),
          entries: [
            UdhaarEntry(
              id: 'E6',
              amount: 2100,
              at: _d(15),
              items: 'Diwali stock — dry fruits, ghee',
              customerConfirmed: true,
              confirmationRef: 'UQR-7725',
            ),
          ],
          repayments: [
            Repayment(id: 'R3', amount: 500, at: _d(5), via: 'UPI'),
          ],
        ),
        Customer(
          id: 'C05',
          name: 'Anita Jadhav',
          phone: '93711 60524',
          language: 'Hindi',
          riskBand: 1,
          paydayDayOfMonth: 1,
          avgDaysLate: 0.0,
          dueDate: _d(-8),
          state: UdhaarState.open,
          entries: [
            UdhaarEntry(
              id: 'E7',
              amount: 680,
              at: _d(3),
              items: 'Weekly vegetables, milk packets',
              customerConfirmed: true,
              confirmationRef: 'UQR-7840',
            ),
          ],
          repayments: const [],
        ),
        Customer(
          id: 'C06',
          name: 'Farhan Qureshi',
          phone: '82910 44718',
          language: 'Hindi',
          riskBand: 5,
          paydayDayOfMonth: 15,
          avgDaysLate: 24.0,
          dueDate: _d(41),
          state: UdhaarState.overdue,
          consentGiven: false,
          remindersSentThisWeek: 3,
          lastContactedAt: _d(4, 19),
          entries: [
            UdhaarEntry(
              id: 'E8',
              amount: 4600,
              at: _d(62),
              items: 'Event catering supplies',
              customerConfirmed: false,
            ),
          ],
          repayments: [
            Repayment(id: 'R4', amount: 600, at: _d(48), via: 'Cash'),
          ],
        ),
        Customer(
          id: 'C07',
          name: 'Prakash Bhosale',
          phone: '94224 11863',
          language: 'Marathi',
          riskBand: 2,
          paydayDayOfMonth: 30,
          avgDaysLate: 2.4,
          dueDate: _d(0),
          state: UdhaarState.partPaid,
          entries: [
            UdhaarEntry(
              id: 'E9',
              amount: 2750,
              at: _d(18),
              items: 'Cement bags, hardware',
              customerConfirmed: true,
              confirmationRef: 'UQR-7719',
            ),
          ],
          repayments: [
            Repayment(id: 'R5', amount: 1500, at: _d(7), via: 'UPI'),
          ],
        ),
        Customer(
          id: 'C08',
          name: 'Meena Gaikwad',
          phone: '77098 52140',
          language: 'Marathi',
          riskBand: 1,
          paydayDayOfMonth: 7,
          avgDaysLate: 1.1,
          dueDate: _d(30),
          state: UdhaarState.cleared,
          entries: [
            UdhaarEntry(
              id: 'E10',
              amount: 1500,
              at: _d(45),
              items: 'Festival order',
              customerConfirmed: true,
              confirmationRef: 'UQR-7555',
            ),
          ],
          repayments: [
            Repayment(id: 'R6', amount: 1500, at: _d(31), via: 'UPI'),
          ],
        ),
      ];

  // ─────────────────────── Transactions ───────────────────────

  static const _payers = [
    ['Ramesh Patil', 'rameshp@okaxis'],
    ['Sunita Deshmukh', 'sunita.d@ybl'],
    ['Walk-in Customer', 'customer@paytm'],
    ['Imran Shaikh', 'imran1990@okhdfcbank'],
    ['Vijay Kamble', 'vijaykamble@ibl'],
    ['Anita Jadhav', 'anitaj@okicici'],
    ['Prakash Bhosale', 'pbhosale@ybl'],
    ['Meena Gaikwad', 'meena.g@paytm'],
    ['Suresh Rane', 'sureshrane@okaxis'],
    ['Kiran More', 'kiranmore@upi'],
    ['Nitin Salunke', 'nitin.s@ybl'],
    ['Pooja Kulkarni', 'poojak@okicici'],
  ];

  static List<Txn> transactions() {
    final rnd = Random(42);
    final out = <Txn>[];
    var seq = 9100;
    for (var day = 0; day < 30; day++) {
      final count = day == 0 ? 11 : 8 + rnd.nextInt(10);
      for (var i = 0; i < count; i++) {
        final p = _payers[rnd.nextInt(_payers.length)];
        final hour = 8 + rnd.nextInt(13);
        final minute = rnd.nextInt(60);
        final amount =
            [40, 60, 85, 120, 150, 180, 240, 310, 420, 560, 720, 980, 1250][rnd.nextInt(13)]
                .toDouble();
        final method = switch (rnd.nextInt(10)) {
          0 || 1 => PayMethod.wallet,
          2 => PayMethod.card,
          3 => PayMethod.netbanking,
          _ => PayMethod.upi,
        };
        var status = TxnStatus.success;
        final roll = rnd.nextInt(100);
        if (roll > 96) {
          status = TxnStatus.failed;
        } else if (roll > 93 && day < 2) {
          status = TxnStatus.pending;
        } else if (roll > 92 && day >= 2) {
          status = TxnStatus.refunded;
        }
        final mdr = method == PayMethod.card
            ? amount * 0.0118
            : method == PayMethod.wallet
                ? amount * 0.0059
                : 0.0;
        out.add(
          Txn(
            id: 'TXN${seq++}',
            payerName: p[0],
            payerVpa: p[1],
            amount: amount,
            at: _d(day, hour, minute),
            method: method,
            status: status,
            rrn: '${400000000000 + rnd.nextInt(99999999)}',
            mdrFee: double.parse(mdr.toStringAsFixed(2)),
            settled: day > 0 && status == TxnStatus.success,
          ),
        );
      }
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  // ─────────────────────── Settlements ───────────────────────

  static List<Settlement> settlements(List<Txn> txns) {
    final out = <Settlement>[];
    for (var day = 0; day < 7; day++) {
      final dayTxns = txns.where((t) {
        final d = t.at;
        final target = _d(day);
        return d.year == target.year && d.month == target.month && d.day == target.day;
      }).toList();
      final gross = dayTxns
          .where((t) => t.status == TxnStatus.success)
          .fold(0.0, (s, t) => s + t.amount);
      final mdr = dayTxns.fold(0.0, (s, t) => s + t.mdrFee);
      final refunds = dayTxns
          .where((t) => t.status == TxnStatus.refunded)
          .fold(0.0, (s, t) => s + t.amount);
      final gst = mdr * 0.18;
      final onHold = day == 1 ? 1200.0 : 0.0;
      final rent = day == 2 ? 199.0 : 0.0;
      out.add(
        Settlement(
          id: 'STL${7700 + day}',
          cycleDate: _d(day),
          creditedAt: day == 0 ? null : _d(day - 1, 11, 30),
          grossSales: gross,
          credited: day != 0,
          utr: day == 0 ? '—' : '${322000000 + day * 7717}',
          bankAccount: 'HDFC ••••4412',
          lines: [
            SettlementLine(
              'Payment gateway fee (MDR)',
              double.parse(mdr.toStringAsFixed(2)),
              isDeduction: true,
              explain:
                  'Charged only on card and wallet payments. UPI collections carry zero MDR, '
                  'so a day with more UPI leaves you with more money.',
            ),
            SettlementLine(
              'GST on fee (18%)',
              double.parse(gst.toStringAsFixed(2)),
              isDeduction: true,
              explain:
                  'Statutory 18% GST applied on the gateway fee above. You can claim this as '
                  'input credit when filing returns.',
            ),
            if (refunds > 0)
              SettlementLine(
                'Refunds issued',
                double.parse(refunds.toStringAsFixed(2)),
                isDeduction: true,
                explain:
                    'Money returned to customers for cancelled or duplicate payments on this day. '
                    'It leaves your settlement, not your sales total.',
              ),
            if (onHold > 0)
              const SettlementLine(
                'Amount on risk hold',
                1200,
                isDeduction: true,
                explain:
                    'One high-value payment was held for 24 hours by the risk system because it '
                    'was unusually large for your store. It is released into the next cycle, not lost.',
              ),
            if (rent > 0)
              const SettlementLine(
                'Soundbox rental',
                199,
                isDeduction: true,
                explain: 'Monthly Paytm Soundbox rental, deducted once a month from a settlement.',
              ),
          ],
        ),
      );
    }
    return out;
  }

  // ─────────────────────── Loan offers ───────────────────────

  static List<LoanOffer> loans() => const [
        LoanOffer(
          id: 'L01',
          lender: 'Paytm partner NBFC — Aditya Birla Finance',
          maxAmount: 180000,
          interestAnnual: 19.5,
          tenureMonths: 12,
          processingFeePct: 2.0,
          decision: LoanDecision.offered,
          emi: 16640,
          reasons: [
            'Your store has taken digital payments for 26 of the last 30 days.',
            'Average monthly collection of ₹1.42L has stayed stable for 6 months.',
            'No chargeback or dispute in the last 12 months.',
          ],
          improveSteps: [
            'Keep daily collections above ₹4,000 to qualify for a lower rate next cycle.',
            'Clearing ₹8,000+ of pending udhaar improves your working-capital ratio.',
          ],
        ),
        LoanOffer(
          id: 'L02',
          lender: 'Paytm partner NBFC — Hero FinCorp',
          maxAmount: 250000,
          interestAnnual: 16.8,
          tenureMonths: 18,
          processingFeePct: 1.5,
          decision: LoanDecision.needsInfo,
          emi: 15890,
          reasons: [
            'This lender needs GST returns for the last 2 quarters before approving.',
            'Your bank statement is verified, but business vintage proof is missing.',
          ],
          improveSteps: [
            'Upload GSTR-3B for the last two quarters.',
            'Add your Udyam registration certificate in Profile → Documents.',
          ],
        ),
        LoanOffer(
          id: 'L03',
          lender: 'Paytm partner NBFC — Clix Capital',
          maxAmount: 300000,
          interestAnnual: 15.2,
          tenureMonths: 24,
          processingFeePct: 1.0,
          decision: LoanDecision.declined,
          emi: 14560,
          reasons: [
            'Declined because the requested amount is 2.1x your average monthly turnover; '
                'this lender caps at 1.5x.',
            'Three months in the last year showed collections below ₹80,000.',
          ],
          improveSteps: [
            'Apply for ₹2,10,000 or lower — that falls inside this lender\'s 1.5x cap.',
            'Six consecutive months above ₹1L collection makes you eligible at the full amount.',
          ],
        ),
      ];

  // ─────────────────────── Daily stats ───────────────────────

  static List<DayStat> dayStats(List<Txn> txns) {
    final out = <DayStat>[];
    for (var day = 13; day >= 0; day--) {
      final target = _d(day);
      final collected = txns
          .where((t) =>
              t.status == TxnStatus.success &&
              t.at.year == target.year &&
              t.at.month == target.month &&
              t.at.day == target.day)
          .fold(0.0, (s, t) => s + t.amount);
      final rnd = Random(day * 13);
      out.add(DayStat(target, collected, 300.0 + rnd.nextInt(2200)));
    }
    return out;
  }
}
