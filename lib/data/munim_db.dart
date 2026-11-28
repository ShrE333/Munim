import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/models.dart';

/// On-device SQLite store for every transaction, khata entry, repayment,
/// settlement and agent action.
///
/// Two jobs:
///   1. Persistence — the book survives app restarts, so a demo can add an
///      udhaar entry, close the app, and still have it there.
///   2. It is the grounding layer for the Grok chat. Every answer the model
///      gives about money is computed by one of the query methods below and
///      handed to the model as JSON, so the model summarises real rows
///      instead of inventing numbers.
class MunimDb {
  MunimDb._();
  static final MunimDb instance = MunimDb._();

  Database? _db;
  Database get db => _db!;
  bool get isOpen => _db != null;

  static const _version = 1;

  Future<void> open() async {
    if (_db != null) return;
    final dir = await getDatabasesPath();
    _db = await openDatabase(
      p.join(dir, 'munim.db'),
      version: _version,
      onCreate: (d, _) async => _createSchema(d),
    );
  }

  Future<void> _createSchema(Database d) async {
    final b = d.batch();

    b.execute('''
      CREATE TABLE customers (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT NOT NULL,
        language TEXT NOT NULL,
        riskBand INTEGER NOT NULL,
        paydayDayOfMonth INTEGER NOT NULL,
        avgDaysLate REAL NOT NULL,
        dueDate INTEGER NOT NULL,
        state TEXT NOT NULL,
        consentGiven INTEGER NOT NULL,
        promiseDate INTEGER,
        remindersSentThisWeek INTEGER NOT NULL DEFAULT 0,
        lastContactedAt INTEGER
      )''');

    b.execute('''
      CREATE TABLE udhaar_entries (
        id TEXT PRIMARY KEY,
        customerId TEXT NOT NULL,
        amount REAL NOT NULL,
        at INTEGER NOT NULL,
        items TEXT NOT NULL,
        customerConfirmed INTEGER NOT NULL DEFAULT 0,
        confirmationRef TEXT,
        FOREIGN KEY (customerId) REFERENCES customers (id) ON DELETE CASCADE
      )''');

    b.execute('''
      CREATE TABLE repayments (
        id TEXT PRIMARY KEY,
        customerId TEXT NOT NULL,
        amount REAL NOT NULL,
        at INTEGER NOT NULL,
        via TEXT NOT NULL,
        FOREIGN KEY (customerId) REFERENCES customers (id) ON DELETE CASCADE
      )''');

    b.execute('''
      CREATE TABLE txns (
        id TEXT PRIMARY KEY,
        payerName TEXT NOT NULL,
        payerVpa TEXT NOT NULL,
        amount REAL NOT NULL,
        at INTEGER NOT NULL,
        method TEXT NOT NULL,
        status TEXT NOT NULL,
        rrn TEXT NOT NULL,
        mdrFee REAL NOT NULL DEFAULT 0,
        settled INTEGER NOT NULL DEFAULT 1,
        note TEXT,
        orderId TEXT,
        source TEXT NOT NULL DEFAULT 'seed'
      )''');

    b.execute('CREATE INDEX idx_txns_at ON txns (at DESC)');
    b.execute('CREATE INDEX idx_entries_cust ON udhaar_entries (customerId)');
    b.execute('CREATE INDEX idx_repay_cust ON repayments (customerId)');

    b.execute('''
      CREATE TABLE settlements (
        id TEXT PRIMARY KEY,
        cycleDate INTEGER NOT NULL,
        creditedAt INTEGER,
        grossSales REAL NOT NULL,
        utr TEXT NOT NULL,
        bankAccount TEXT NOT NULL,
        credited INTEGER NOT NULL
      )''');

    b.execute('''
      CREATE TABLE settlement_lines (
        rowid_ INTEGER PRIMARY KEY AUTOINCREMENT,
        settlementId TEXT NOT NULL,
        label TEXT NOT NULL,
        amount REAL NOT NULL,
        isDeduction INTEGER NOT NULL,
        explain TEXT NOT NULL DEFAULT '',
        FOREIGN KEY (settlementId) REFERENCES settlements (id) ON DELETE CASCADE
      )''');

    b.execute('''
      CREATE TABLE agent_actions (
        id TEXT PRIMARY KEY,
        customerId TEXT NOT NULL,
        customerName TEXT NOT NULL,
        channel TEXT NOT NULL,
        status TEXT NOT NULL,
        scheduledFor INTEGER NOT NULL,
        createdAt INTEGER NOT NULL,
        intent TEXT NOT NULL,
        rationale TEXT NOT NULL,
        outcome TEXT,
        amount REAL,
        guardrails TEXT NOT NULL DEFAULT ''
      )''');

    /// Khata QR codes the merchant has generated, so a scan can be resolved
    /// back to the customer and amount that created it.
    b.execute('''
      CREATE TABLE khata_requests (
        id TEXT PRIMARY KEY,
        customerId TEXT,
        customerName TEXT,
        amount REAL,
        mode TEXT NOT NULL,
        purpose TEXT NOT NULL,
        note TEXT,
        createdAt INTEGER NOT NULL,
        resolvedAt INTEGER,
        resolvedAmount REAL,
        status TEXT NOT NULL DEFAULT 'open'
      )''');

    await b.commit(noResult: true);
  }

  // ───────────────────────────── seeding ─────────────────────────────

  Future<bool> get isSeeded async {
    final r = await db.rawQuery('SELECT COUNT(*) c FROM customers');
    return (Sqflite.firstIntValue(r) ?? 0) > 0;
  }

  /// Writes the starting book. Called once, on first launch.
  Future<void> seed({
    required List<Customer> customers,
    required List<Txn> txns,
    required List<Settlement> settlements,
  }) async {
    final b = db.batch();
    for (final c in customers) {
      b.insert('customers', _customerRow(c),
          conflictAlgorithm: ConflictAlgorithm.replace);
      for (final e in c.entries) {
        b.insert('udhaar_entries', _entryRow(c.id, e),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final r in c.repayments) {
        b.insert('repayments', _repayRow(c.id, r),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    }
    for (final t in txns) {
      b.insert('txns', _txnRow(t), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    for (final s in settlements) {
      b.insert('settlements', {
        'id': s.id,
        'cycleDate': s.cycleDate.millisecondsSinceEpoch,
        'creditedAt': s.creditedAt?.millisecondsSinceEpoch,
        'grossSales': s.grossSales,
        'utr': s.utr,
        'bankAccount': s.bankAccount,
        'credited': s.credited ? 1 : 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      for (final l in s.lines) {
        b.insert('settlement_lines', {
          'settlementId': s.id,
          'label': l.label,
          'amount': l.amount,
          'isDeduction': l.isDeduction ? 1 : 0,
          'explain': l.explain,
        });
      }
    }
    await b.commit(noResult: true);
  }

  // ───────────────────────────── row mappers ─────────────────────────────

  Map<String, Object?> _customerRow(Customer c) => {
        'id': c.id,
        'name': c.name,
        'phone': c.phone,
        'language': c.language,
        'riskBand': c.riskBand,
        'paydayDayOfMonth': c.paydayDayOfMonth,
        'avgDaysLate': c.avgDaysLate,
        'dueDate': c.dueDate.millisecondsSinceEpoch,
        'state': c.state.name,
        'consentGiven': c.consentGiven ? 1 : 0,
        'promiseDate': c.promiseDate?.millisecondsSinceEpoch,
        'remindersSentThisWeek': c.remindersSentThisWeek,
        'lastContactedAt': c.lastContactedAt?.millisecondsSinceEpoch,
      };

  Map<String, Object?> _entryRow(String custId, UdhaarEntry e) => {
        'id': e.id,
        'customerId': custId,
        'amount': e.amount,
        'at': e.at.millisecondsSinceEpoch,
        'items': e.items,
        'customerConfirmed': e.customerConfirmed ? 1 : 0,
        'confirmationRef': e.confirmationRef,
      };

  Map<String, Object?> _repayRow(String custId, Repayment r) => {
        'id': r.id,
        'customerId': custId,
        'amount': r.amount,
        'at': r.at.millisecondsSinceEpoch,
        'via': r.via,
      };

  Map<String, Object?> _txnRow(Txn t, {String source = 'seed'}) => {
        'id': t.id,
        'payerName': t.payerName,
        'payerVpa': t.payerVpa,
        'amount': t.amount,
        'at': t.at.millisecondsSinceEpoch,
        'method': t.method.name,
        'status': t.status.name,
        'rrn': t.rrn,
        'mdrFee': t.mdrFee,
        'settled': t.settled ? 1 : 0,
        'note': t.note,
        'source': source,
      };

  static DateTime _dt(Object? v) =>
      DateTime.fromMillisecondsSinceEpoch((v as num).toInt());
  static DateTime? _dtn(Object? v) =>
      v == null ? null : DateTime.fromMillisecondsSinceEpoch((v as num).toInt());

  static T _enumOf<T extends Enum>(List<T> values, Object? name, T fallback) =>
      values.firstWhere((e) => e.name == name, orElse: () => fallback);

  // ───────────────────────────── reads ─────────────────────────────

  Future<List<Customer>> customers() async {
    final rows = await db.query('customers', orderBy: 'name ASC');
    final entries = await db.query('udhaar_entries', orderBy: 'at ASC');
    final repays = await db.query('repayments', orderBy: 'at ASC');

    return rows.map((r) {
      final id = r['id'] as String;
      return Customer(
        id: id,
        name: r['name'] as String,
        phone: r['phone'] as String,
        language: r['language'] as String,
        riskBand: (r['riskBand'] as num).toInt(),
        paydayDayOfMonth: (r['paydayDayOfMonth'] as num).toInt(),
        avgDaysLate: (r['avgDaysLate'] as num).toDouble(),
        dueDate: _dt(r['dueDate']),
        state: _enumOf(UdhaarState.values, r['state'], UdhaarState.open),
        consentGiven: (r['consentGiven'] as num) == 1,
        promiseDate: _dtn(r['promiseDate']),
        remindersSentThisWeek: (r['remindersSentThisWeek'] as num).toInt(),
        lastContactedAt: _dtn(r['lastContactedAt']),
        entries: entries
            .where((e) => e['customerId'] == id)
            .map((e) => UdhaarEntry(
                  id: e['id'] as String,
                  amount: (e['amount'] as num).toDouble(),
                  at: _dt(e['at']),
                  items: e['items'] as String,
                  customerConfirmed: (e['customerConfirmed'] as num) == 1,
                  confirmationRef: e['confirmationRef'] as String?,
                ))
            .toList(),
        repayments: repays
            .where((e) => e['customerId'] == id)
            .map((e) => Repayment(
                  id: e['id'] as String,
                  amount: (e['amount'] as num).toDouble(),
                  at: _dt(e['at']),
                  via: e['via'] as String,
                ))
            .toList(),
      );
    }).toList();
  }

  Future<List<Txn>> txns({int limit = 500}) async {
    final rows = await db.query('txns', orderBy: 'at DESC', limit: limit);
    return rows
        .map((r) => Txn(
              id: r['id'] as String,
              payerName: r['payerName'] as String,
              payerVpa: r['payerVpa'] as String,
              amount: (r['amount'] as num).toDouble(),
              at: _dt(r['at']),
              method: _enumOf(PayMethod.values, r['method'], PayMethod.upi),
              status: _enumOf(TxnStatus.values, r['status'], TxnStatus.success),
              rrn: r['rrn'] as String,
              mdrFee: (r['mdrFee'] as num).toDouble(),
              settled: (r['settled'] as num) == 1,
              note: r['note'] as String?,
            ))
        .toList();
  }

  Future<List<Settlement>> settlements() async {
    final rows = await db.query('settlements', orderBy: 'cycleDate DESC');
    final lines = await db.query('settlement_lines');
    return rows.map((r) {
      final id = r['id'] as String;
      return Settlement(
        id: id,
        cycleDate: _dt(r['cycleDate']),
        creditedAt: _dtn(r['creditedAt']),
        grossSales: (r['grossSales'] as num).toDouble(),
        utr: r['utr'] as String,
        bankAccount: r['bankAccount'] as String,
        credited: (r['credited'] as num) == 1,
        lines: lines
            .where((l) => l['settlementId'] == id)
            .map((l) => SettlementLine(
                  l['label'] as String,
                  (l['amount'] as num).toDouble(),
                  isDeduction: (l['isDeduction'] as num) == 1,
                  explain: l['explain'] as String,
                ))
            .toList(),
      );
    }).toList();
  }

  // ───────────────────────────── writes ─────────────────────────────

  Future<void> upsertCustomer(Customer c) async {
    await db.insert('customers', _customerRow(c),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> insertEntry(String customerId, UdhaarEntry e) async {
    await db.insert('udhaar_entries', _entryRow(customerId, e),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> insertRepayment(String customerId, Repayment r) async {
    await db.insert('repayments', _repayRow(customerId, r),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> confirmEntry(String entryId, String ref) async {
    await db.update(
      'udhaar_entries',
      {'customerConfirmed': 1, 'confirmationRef': ref},
      where: 'id = ?',
      whereArgs: [entryId],
    );
  }

  Future<void> insertTxn(Txn t, {String source = 'app', String? orderId}) async {
    final row = _txnRow(t, source: source);
    row['orderId'] = orderId;
    await db.insert('txns', row, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> logAction(AgentAction a) async {
    await db.insert(
      'agent_actions',
      {
        'id': a.id,
        'customerId': a.customerId,
        'customerName': a.customerName,
        'channel': a.channel.name,
        'status': a.status.name,
        'scheduledFor': a.scheduledFor.millisecondsSinceEpoch,
        'createdAt': a.createdAt.millisecondsSinceEpoch,
        'intent': a.intent,
        'rationale': a.rationale,
        'outcome': a.outcome,
        'amount': a.amount,
        'guardrails': a.guardrails.join('||'),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ───────────────────────────── khata QR requests ─────────────────────────────

  Future<void> saveKhataRequest({
    required String id,
    String? customerId,
    String? customerName,
    double? amount,
    required String mode,
    required String purpose,
    String? note,
  }) async {
    await db.insert(
      'khata_requests',
      {
        'id': id,
        'customerId': customerId,
        'customerName': customerName,
        'amount': amount,
        'mode': mode,
        'purpose': purpose,
        'note': note,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
        'status': 'open',
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, Object?>?> khataRequest(String id) async {
    final r = await db.query('khata_requests',
        where: 'id = ?', whereArgs: [id], limit: 1);
    return r.isEmpty ? null : r.first;
  }

  Future<void> resolveKhataRequest(String id, double amount) async {
    await db.update(
      'khata_requests',
      {
        'status': 'resolved',
        'resolvedAt': DateTime.now().millisecondsSinceEpoch,
        'resolvedAmount': amount,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ─────────────── aggregate queries — the Grok tool surface ───────────────
  //
  // Each returns plain JSON-safe maps. These are the ONLY way the chat model
  // learns anything about money, which is what stops it hallucinating totals.

  Future<Map<String, Object?>> khataSummary() async {
    final cs = await customers();
    final live = cs.where((c) => c.outstanding > 0).toList();
    final overdue = live.where((c) => c.isOverdue).toList();
    return {
      'total_customers': cs.length,
      'customers_with_balance': live.length,
      'total_outstanding': _r(live.fold(0.0, (s, c) => s + c.outstanding)),
      'overdue_customers': overdue.length,
      'overdue_amount': _r(overdue.fold(0.0, (s, c) => s + c.outstanding)),
      'unconfirmed_entries': cs.fold<int>(0, (s, c) => s + c.unconfirmedCount),
      'customers_without_consent':
          cs.where((c) => !c.consentGiven).map((c) => c.name).toList(),
    };
  }

  Future<List<Map<String, Object?>>> customerBalances({int limit = 20}) async {
    final cs = await customers();
    final live = cs.where((c) => c.outstanding > 0).toList()
      ..sort((a, b) => b.outstanding.compareTo(a.outstanding));
    return live
        .take(limit)
        .map((c) => {
              'name': c.name,
              'phone': c.phone,
              'outstanding': _r(c.outstanding),
              'days_overdue': c.daysOverdue,
              'is_overdue': c.isOverdue,
              'risk_band': c.riskBand,
              'payday_day_of_month': c.paydayDayOfMonth,
              'avg_days_late': c.avgDaysLate,
              'unconfirmed_entries': c.unconfirmedCount,
              'consent_given': c.consentGiven,
              'language': c.language,
              'state': c.state.label,
            })
        .toList();
  }

  Future<Map<String, Object?>> salesSummary({int days = 7}) async {
    final since = DateTime.now()
        .subtract(Duration(days: days))
        .millisecondsSinceEpoch;
    final r = await db.rawQuery('''
      SELECT COUNT(*) n, COALESCE(SUM(amount),0) gross, COALESCE(SUM(mdrFee),0) fees
      FROM txns WHERE at >= ? AND status = 'success' ''', [since]);
    final byMethod = await db.rawQuery('''
      SELECT method, COUNT(*) n, COALESCE(SUM(amount),0) total
      FROM txns WHERE at >= ? AND status = 'success'
      GROUP BY method ORDER BY total DESC''', [since]);
    final row = r.first;
    return {
      'window_days': days,
      'transaction_count': (row['n'] as num).toInt(),
      'gross_sales': _r((row['gross'] as num).toDouble()),
      'total_fees': _r((row['fees'] as num).toDouble()),
      'by_method': byMethod
          .map((m) => {
                'method': m['method'],
                'count': (m['n'] as num).toInt(),
                'total': _r((m['total'] as num).toDouble()),
              })
          .toList(),
    };
  }

  Future<List<Map<String, Object?>>> recentTxns({int limit = 15}) async {
    final rows = await db.query('txns', orderBy: 'at DESC', limit: limit);
    return rows
        .map((r) => {
              'payer': r['payerName'],
              'amount': _r((r['amount'] as num).toDouble()),
              'method': r['method'],
              'status': r['status'],
              'rrn': r['rrn'],
              'at': _dt(r['at']).toIso8601String(),
              'fee': _r((r['mdrFee'] as num).toDouble()),
            })
        .toList();
  }

  Future<Map<String, Object?>> latestSettlement() async {
    final all = await settlements();
    if (all.isEmpty) return {'error': 'no settlements recorded'};
    final s = all.first;
    return {
      'cycle_date': s.cycleDate.toIso8601String(),
      'credited': s.credited,
      'gross_sales': _r(s.grossSales),
      'total_deductions': _r(s.deductions),
      'net_credited': _r(s.netCredited),
      'utr': s.utr,
      'bank_account': s.bankAccount,
      'deduction_lines': s.lines
          .where((l) => l.isDeduction)
          .map((l) => {
                'label': l.label,
                'amount': _r(l.amount),
                'explanation': l.explain,
              })
          .toList(),
    };
  }

  Future<Map<String, Object?>> customerDetail(String nameOrPhone) async {
    final cs = await customers();
    final q = nameOrPhone.toLowerCase().trim();
    final match = cs.where((c) =>
        c.name.toLowerCase().contains(q) ||
        c.phone.replaceAll(' ', '').contains(q.replaceAll(' ', '')));
    if (match.isEmpty) {
      return {
        'error': 'No customer matching "$nameOrPhone"',
        'known_customers': cs.map((c) => c.name).toList(),
      };
    }
    final c = match.first;
    return {
      'name': c.name,
      'phone': c.phone,
      'language': c.language,
      'outstanding': _r(c.outstanding),
      'total_given': _r(c.totalGiven),
      'total_paid': _r(c.totalPaid),
      'due_date': c.dueDate.toIso8601String(),
      'days_overdue': c.daysOverdue,
      'risk_band': c.riskBand,
      'payday_day_of_month': c.paydayDayOfMonth,
      'avg_days_late': c.avgDaysLate,
      'consent_given': c.consentGiven,
      'reminders_sent_this_week': c.remindersSentThisWeek,
      'promise_date': c.promiseDate?.toIso8601String(),
      'entries': c.entries
          .map((e) => {
                'amount': _r(e.amount),
                'items': e.items,
                'at': e.at.toIso8601String(),
                'confirmed_by_customer': e.customerConfirmed,
              })
          .toList(),
      'repayments': c.repayments
          .map((r) => {
                'amount': _r(r.amount),
                'via': r.via,
                'at': r.at.toIso8601String(),
              })
          .toList(),
    };
  }

  static double _r(double v) => double.parse(v.toStringAsFixed(2));

  Future<void> wipe() async {
    final b = db.batch();
    for (final t in [
      'customers',
      'udhaar_entries',
      'repayments',
      'txns',
      'settlements',
      'settlement_lines',
      'agent_actions',
      'khata_requests',
    ]) {
      b.delete(t);
    }
    await b.commit(noResult: true);
  }

  // ─────────────────────── cloud mirror (Neon) ───────────────────────
  //
  // The local store stays authoritative for what is on screen. These two
  // methods are the only bridge to it: one reads raw rows out, one writes
  // raw rows in. Deliberately untyped, so the sync layer never has to know
  // about the domain models and the model mappers above stay the single
  // place that interprets a row.

  static const syncTables = [
    'customers',
    'udhaar_entries',
    'repayments',
    'txns',
    'settlements',
    'settlement_lines',
    'agent_actions',
    'khata_requests',
  ];

  /// Every local row, ready to push. `rowid_` is dropped because it is a
  /// SQLite autoincrement key with no counterpart in Postgres, where that
  /// table uses a BIGSERIAL the server assigns.
  Future<Map<String, List<Map<String, Object?>>>> snapshot() async {
    final out = <String, List<Map<String, Object?>>>{};
    for (final t in syncTables) {
      final rows = await db.query(t);
      out[t] = [
        for (final r in rows)
          {
            for (final e in r.entries)
              if (e.key != 'rowid_') e.key: e.value,
          }
      ];
    }
    return out;
  }

  /// Write pulled rows into the local store, replacing any row with the same
  /// primary key.
  ///
  /// Columns are filtered against the live table definition rather than a
  /// hardcoded list, so Postgres-only columns (`merchantId`, `updatedAt`) are
  /// dropped automatically and adding a column on one side cannot break the
  /// other with "no such column".
  Future<int> ingest(String table, List<Map<String, Object?>> rows) async {
    if (!syncTables.contains(table)) {
      throw ArgumentError.value(table, 'table', 'not a sync table');
    }
    if (rows.isEmpty) return 0;

    final info = await db.rawQuery('PRAGMA table_info($table)');
    final valid = {for (final c in info) c['name'] as String};

    final b = db.batch();
    var n = 0;
    for (final row in rows) {
      final filtered = <String, Object?>{
        for (final e in row.entries)
          if (valid.contains(e.key)) e.key: e.value,
      };
      if (filtered.isEmpty) continue;
      b.insert(table, filtered, conflictAlgorithm: ConflictAlgorithm.replace);
      n++;
    }
    await b.commit(noResult: true);
    return n;
  }
}
