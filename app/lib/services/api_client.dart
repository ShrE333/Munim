import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import '../models/models.dart';

/// The one place that talks to the backend.
///
/// This is the agreed contract with the backend side. Field names are
/// camelCase, timestamps are epoch milliseconds, amounts are rupees. Change a
/// name here and the backend has to change with it, so the DTOs below are
/// written to mirror the spec literally rather than to suit the app's taste.
///
/// Two rules this class keeps:
///
/// 1. **It never throws at the UI.** Every call returns an [ApiResult], and a
///    failed one carries a message a person can act on. Callers fall back to
///    the on-device book, which is what lets the app be demoed before the
///    backend exists and survive a dead network once it does.
/// 2. **It holds no secret of its own.** The API key comes from AppConfig,
///    typed in at runtime. The database password lives on the backend.
class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  static const _timeout = Duration(seconds: 15);

  AppConfig get _cfg => AppConfig.instance;
  bool get live => _cfg.apiLive;

  String? _lastError;

  /// Why the last call failed, for the status panel. Null after a success.
  String? get lastError => _lastError;

  // ─────────────────────────── transport ───────────────────────────

  Map<String, String> get _headers => {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        if (_cfg.apiKey.isNotEmpty) AppConfig.apiKeyHeader: _cfg.apiKey,
      };

  Future<ApiResult<T>> _send<T>(
    String method,
    String path,
    T Function(dynamic json) parse, {
    Object? body,
    Map<String, String>? query,
    String? idempotencyKey,
  }) async {
    if (!live) return ApiResult.offline();

    final uri = Uri.parse('${_cfg.apiUrl}$path')
        .replace(queryParameters: query?.isEmpty ?? true ? null : query);
    try {
      final req = http.Request(method, uri)
        ..headers.addAll(_headers)
        // Anything that adds money carries a key the caller keeps across
        // retries, so a flaky network cannot record the same udhaar twice.
        ..headers.addAll(
          idempotencyKey == null ? const {} : {'Idempotency-Key': idempotencyKey},
        );
      if (body != null) req.body = jsonEncode(body);

      final res = await http.Response.fromStream(await req.send())
          .timeout(_timeout);

      if (res.statusCode >= 200 && res.statusCode < 300) {
        _lastError = null;
        final decoded = res.body.trim().isEmpty ? null : jsonDecode(res.body);
        return ApiResult.ok(parse(decoded));
      }
      return ApiResult.fail(_describe(res));
    } catch (e) {
      return ApiResult.fail(_note(e));
    }
  }

  Future<ApiResult<T>> _get<T>(
    String path,
    T Function(dynamic) parse, {
    Map<String, String>? query,
  }) =>
      _send('GET', path, parse, query: query);

  Future<ApiResult<T>> _post<T>(
    String path,
    T Function(dynamic) parse, {
    Object? body,
    String? idempotencyKey,
  }) =>
      _send('POST', path, parse,
          body: body ?? const {}, idempotencyKey: idempotencyKey);

  Future<ApiResult<T>> _patch<T>(
    String path,
    T Function(dynamic) parse, {
    Object? body,
  }) =>
      _send('PATCH', path, parse, body: body ?? const {});

  /// A key for one form submission. The caller holds on to it so a retry
  /// after a timeout reuses it rather than minting a new one — a fresh key on
  /// retry is exactly the double-entry this is meant to prevent.
  static String newIdempotencyKey() => const Uuid().v4();

  // ─────────────────────────── endpoints ───────────────────────────

  Future<ApiResult<String>> health() =>
      _get('/api/health', (j) => _str(_map(j)['status'], 'unknown'));

  Future<ApiResult<ShopSettings>> shop() =>
      _get('/api/shop', (j) => ShopSettings.fromJson(_map(j)));

  /// Only the fields passed are sent, so a single toggle does not overwrite
  /// everything else the merchant has configured.
  Future<ApiResult<ShopSettings>> updateShop({
    String? name,
    String? type,
    int? toleranceDays,
    bool? autoMode,
    String? openTime,
    String? closeTime,
    String? language,
    String? phone,
    String? autoTime,
  }) =>
      _patch(
        '/api/shop',
        (j) => ShopSettings.fromJson(_map(j)),
        body: {
          if (name != null) 'name': name,
          if (type != null) 'type': type,
          if (toleranceDays != null) 'toleranceDays': toleranceDays,
          if (autoMode != null) 'autoMode': autoMode,
          if (openTime != null) 'openTime': openTime,
          if (closeTime != null) 'closeTime': closeTime,
          if (language != null) 'language': language,
          if (phone != null) 'phone': phone,
          if (autoTime != null) 'autoTime': autoTime,
        },
      );

  Future<ApiResult<DashboardSummary>> dashboard() =>
      _get('/api/dashboard', (j) => DashboardSummary.fromJson(_map(j)));

  Future<ApiResult<List<ApiCustomer>>> customers() => _get(
        '/api/customers',
        (j) => _list(j).map(ApiCustomer.fromJson).toList(),
      );

  /// Every customer with entries and repayments, so the app's own sums match
  /// the soundbox and the calls exactly.
  Future<ApiResult<List<ApiCustomerDetail>>> ledger() => _get(
        '/api/customers',
        (j) => _list(j).map(ApiCustomerDetail.fromJson).toList(),
        query: {'detail': 'true'},
      );

  /// Payments and sales from the shared database, newest first.
  Future<ApiResult<List<Txn>>> transactions() => _get(
        '/api/transactions',
        (j) => _list(j).map(_txn).toList(),
      );

  Future<ApiResult<ApiCustomerDetail>> customer(String id) => _get(
        '/api/customers/$id',
        (j) => ApiCustomerDetail.fromJson(_map(j)),
      );

  Future<ApiResult<ApiCustomer>> addCustomer({
    required String name,
    required String phone,
    required String language,
  }) =>
      _post(
        '/api/customers',
        (j) => ApiCustomer.fromJson(_map(j)),
        body: {'name': name, 'phone': phone, 'language': language},
      );

  Future<ApiResult<ApiCustomer>> updateCustomer(
    String id, {
    String? name,
    String? phone,
    String? language,
    bool? consentGiven,
  }) =>
      _patch(
        '/api/customers/$id',
        (j) => ApiCustomer.fromJson(_map(j)),
        body: {
          if (name != null) 'name': name,
          if (phone != null) 'phone': phone,
          if (language != null) 'language': language,
          if (consentGiven != null) 'consentGiven': consentGiven,
        },
      );

  Future<ApiResult<ApiRepayment>> addRepayment({
    required String customerId,
    required double amount,
    required String via,
    required String idempotencyKey,
  }) =>
      _post(
        '/api/repayments',
        (j) => ApiRepayment.fromJson(_map(j)),
        body: {'customerId': customerId, 'amount': amount, 'via': via},
        idempotencyKey: idempotencyKey,
      );

  /// Record goods taken on credit. [confirmed] is whether the customer has
  /// agreed to it — an unconfirmed overdue entry is never called about, so
  /// this flag decides whether the agent may chase it.
  Future<ApiResult<UdhaarEntry>> addEntry({
    required String customerId,
    required double amount,
    required String items,
    required bool confirmed,
    required String idempotencyKey,
  }) =>
      _post(
        '/api/customers/$customerId/entries',
        (j) => _entry(_map(j)),
        body: {'amount': amount, 'items': items, 'confirmed': confirmed},
        idempotencyKey: idempotencyKey,
      );

  Future<ApiResult<bool>> confirmEntry(String entryId) => _post(
        '/api/entries/$entryId/confirm',
        (j) => _bool(_map(j)['ok'], true),
      );

  Future<ApiResult<List<PaymentLink>>> payments() => _get(
        '/api/payments',
        (j) => _list(j).map(PaymentLink.fromJson).toList(),
      );

  /// Create a payment link. [send] pushes it to the customer on WhatsApp.
  Future<ApiResult<PaymentLink>> createPayment({
    required String customerId,
    required double amount,
    required bool send,
    required String idempotencyKey,
  }) =>
      _post(
        '/api/payments',
        (j) => PaymentLink.fromJson(_map(j)),
        body: {'customerId': customerId, 'amount': amount, 'send': send},
        idempotencyKey: idempotencyKey,
      );

  /// Settle a link by hand, for money that arrived outside it.
  Future<ApiResult<PaymentLink>> markPaid(String id, {required String via}) =>
      _post(
        '/api/payments/$id/mark-paid',
        (j) => PaymentLink.fromJson(_map(j)),
        body: {'via': via},
      );

  /// A counter sale, which the soundbox announces.
  Future<ApiResult<Map<String, dynamic>>> recordSale({
    required double amount,
    String? payerName,
    String? method,
    required String idempotencyKey,
  }) =>
      _post(
        '/api/sales',
        _map,
        body: {
          'amount': amount,
          if (payerName != null && payerName.isNotEmpty) 'payerName': payerName,
          if (method != null) 'method': method,
        },
        idempotencyKey: idempotencyKey,
      );

  Future<ApiResult<InventoryItem>> addInventory({
    required String name,
    required bool available,
    double? quantity,
    double? price,
    DateTime? expiryDate,
  }) =>
      _post(
        '/api/inventory',
        (j) => InventoryItem.fromJson(_map(j)),
        body: _inventoryBody(name, available, quantity, price, expiryDate),
      );

  Future<ApiResult<InventoryItem>> updateInventory(
    String id, {
    required String name,
    required bool available,
    double? quantity,
    double? price,
    DateTime? expiryDate,
  }) =>
      _patch(
        '/api/inventory/$id',
        (j) => InventoryItem.fromJson(_map(j)),
        body: _inventoryBody(name, available, quantity, price, expiryDate),
      );

  static Map<String, Object?> _inventoryBody(
    String name,
    bool available,
    double? quantity,
    double? price,
    DateTime? expiry,
  ) =>
      {
        'name': name,
        'available': available,
        if (quantity != null) 'quantity': quantity,
        if (price != null) 'price': price,
        if (expiry != null) 'expiryDate': _ymd(expiry),
      };

  /// Which services the backend has credentials for. The app shows this rather
  /// than guessing, since it is forbidden from calling any of them itself.
  Future<ApiResult<Map<String, dynamic>>> status() =>
      _get('/api/status', _map);

  /// The backend owns the QR payload now. [KhataQr.qrText] is drawn as-is —
  /// the app must not invent its own, or a scan would resolve against nothing.
  Future<ApiResult<KhataQr>> createKhataQr({
    required String purpose,
    double? amount,
    String? customerId,
  }) =>
      _post(
        '/api/khata/qr',
        (j) => KhataQr.fromJson(_map(j)),
        body: {
          'purpose': purpose,
          if (amount != null) 'amount': amount,
          if (customerId != null) 'customerId': customerId,
        },
      );

  Future<ApiResult<List<KhataRequest>>> khataRequests({
    String status = 'pending_approval',
  }) =>
      _get(
        '/api/khata/requests',
        (j) => _list(j).map(KhataRequest.fromJson).toList(),
        query: {'status': status},
      );

  /// [amount] overrides what the customer entered — the merchant correcting a
  /// figure before it enters the ledger.
  Future<ApiResult<KhataRequest>> approveKhata(String ref, {double? amount}) =>
      _post(
        '/api/khata/requests/$ref/approve',
        (j) => KhataRequest.fromJson(_map(j)),
        body: {if (amount != null) 'amount': amount},
      );

  Future<ApiResult<KhataRequest>> rejectKhata(String ref) => _post(
        '/api/khata/requests/$ref/reject',
        (j) => KhataRequest.fromJson(_map(j)),
      );

  Future<ApiResult<List<QueueEntry>>> queue() => _get(
        '/api/queue',
        (j) => _list(j).map(QueueEntry.fromJson).toList(),
      );

  Future<ApiResult<QueueRun>> runQueue() =>
      _post('/api/queue/run', (j) => QueueRun.fromJson(_map(j)));

  Future<ApiResult<CallRecord>> callCustomer(String id) => _post(
        '/api/customers/$id/call',
        (j) => CallRecord.fromJson(_map(j)),
      );

  Future<ApiResult<List<CallRecord>>> calls() => _get(
        '/api/calls',
        (j) => _list(j).map(CallRecord.fromJson).toList(),
      );

  Future<ApiResult<CallDetail>> call(String id) =>
      _get('/api/calls/$id', (j) => CallDetail.fromJson(_map(j)));

  Future<ApiResult<List<AvailabilityRequest>>> requests({
    String status = 'open',
  }) =>
      _get(
        '/api/requests',
        (j) => _list(j).map(AvailabilityRequest.fromJson).toList(),
        query: {'status': status},
      );

  /// Answer a customer's question.
  ///
  /// Three ways to say when it will be back, because a shopkeeper thinks in
  /// whichever is natural: a date, "in three days", or "in twenty minutes"
  /// while the stock is being unloaded. [readyDate] goes as YYYY-MM-DD, not
  /// epoch milliseconds — the one place in this contract that is not a
  /// timestamp.
  Future<ApiResult<RequestReply>> replyToRequest(
    String id, {
    required bool available,
    DateTime? readyDate,
    int? readyInDays,
    int? readyInMinutes,
    String? note,
  }) =>
      _post(
        '/api/requests/$id/reply',
        (j) => RequestReply.fromJson(_map(j)),
        body: {
          'available': available,
          if (readyDate != null) 'readyDate': _ymd(readyDate),
          if (readyInDays != null) 'readyInDays': readyInDays,
          if (readyInMinutes != null) 'readyInMinutes': readyInMinutes,
          if (note != null && note.isNotEmpty) 'note': note,
        },
      );

  Future<ApiResult<List<AvailabilityRequest>>> inquiries() => _get(
        '/api/inquiries',
        (j) => _list(j).map(AvailabilityRequest.fromJson).toList(),
      );

  Future<ApiResult<List<InventoryItem>>> inventory() => _get(
        '/api/inventory',
        (j) => _list(j).map(InventoryItem.fromJson).toList(),
      );

  Future<ApiResult<Forecast>> forecast() =>
      _get('/api/forecast', (j) => Forecast.fromJson(_map(j)));

  Future<ApiResult<AssistantReply>> assistant(String text,
          {String? language}) =>
      _post(
        '/api/assistant',
        (j) => AssistantReply.fromJson(_map(j)),
        body: {
          'text': text,
          if (language != null) 'language': language,
        },
      );

  /// Everything that has happened since event [after]. The backend is the one
  /// that knows an approval landed or a call finished, so this poll is how the
  /// app hears about work it did not start itself.
  ///
  /// `after: -1` returns only the newest event, which is how a fresh session
  /// finds its starting id without replaying the whole history as if it had
  /// just happened.
  Future<ApiResult<List<ApiEvent>>> events({int after = 0}) => _get(
        '/api/events',
        (j) => _list(j).map(ApiEvent.fromJson).toList(),
        query: {'after': '$after'},
      );

  // ─────────────────────────── plumbing ───────────────────────────

  /// Errors come back as `{"detail": "message"}`. That message is written for
  /// the merchant, so it is shown as-is and preferred over anything this
  /// client could say about the status code.
  String _describe(http.Response r) {
    var detail = '';
    try {
      final j = jsonDecode(r.body);
      if (j is Map) {
        detail = [j['detail'], j['message'], j['error']]
            .map((v) => v is String ? v : (v == null ? '' : v.toString()))
            .where((s) => s.isNotEmpty)
            .join(' — ');
      } else if (j is List && j.isNotEmpty) {
        // FastAPI validation errors arrive as a list of problems.
        detail = j
            .map((e) => e is Map ? _str(e['msg']) : e.toString())
            .where((s) => s.isNotEmpty)
            .join('; ');
      }
    } catch (_) {
      detail = r.body.trim();
    }
    if (detail.length > 200) detail = '${detail.substring(0, 200)}…';

    final msg = detail.isNotEmpty
        ? detail
        : switch (r.statusCode) {
            401 || 403 => 'Rejected — check the API key',
            404 => 'Not found — the backend may not implement this yet',
            _ => 'HTTP ${r.statusCode}',
          };
    _lastError = msg;
    debugPrint('ApiClient: ${r.statusCode} $msg');
    return msg;
  }

  String _note(Object e) {
    final msg = e is TimeoutException
        ? 'Timed out after ${_timeout.inSeconds}s'
        : e.toString().replaceFirst('Exception: ', '');
    _lastError = msg;
    debugPrint('ApiClient: $msg');
    return msg;
  }

  static Map<String, dynamic> _map(dynamic j) =>
      j is Map<String, dynamic> ? j : const {};

  static List<Map<String, dynamic>> _list(dynamic j) => j is List
      ? j.whereType<Map<String, dynamic>>().toList()
      : const <Map<String, dynamic>>[];
}

/// Rows inside a response object, for fields that carry a list of objects.
List<Map<String, dynamic>> _rows(dynamic v) => v is List
    ? v.whereType<Map<String, dynamic>>().toList()
    : const <Map<String, dynamic>>[];

/// A calendar date, which is what `readyDate` takes — the one field in the
/// contract that is not epoch milliseconds.
String _ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

Txn _txn(Map<String, dynamic> t) => Txn(
      id: _str(t['id']),
      payerName: _str(t['payerName'], 'Customer'),
      payerVpa: _str(t['payerVpa']),
      amount: _dbl(t['amount']),
      at: _time(t['at']) ?? DateTime.now(),
      method: PayMethod.values.firstWhere(
        (m) => m.name == t['method'],
        orElse: () => PayMethod.upi,
      ),
      status: TxnStatus.values.firstWhere(
        (s) => s.name == t['status'],
        orElse: () => TxnStatus.success,
      ),
      rrn: _str(t['rrn']),
      mdrFee: _dbl(t['mdrFee']),
      settled: _bool(t['settled'], true),
      note: t['note'] as String?,
    );

UdhaarEntry _entry(Map<String, dynamic> e) => UdhaarEntry(
      id: _str(e['id']),
      amount: _dbl(e['amount']),
      at: _time(e['at']) ?? DateTime.now(),
      items: _str(e['items']),
      customerConfirmed: _bool(e['customerConfirmed'] ?? e['confirmed']),
      confirmationRef: e['confirmationRef'] as String?,
    );

/// A result that is safe to ignore. [offline] separates "no backend
/// configured", a normal state, from a genuine failure.
class ApiResult<T> {
  const ApiResult._(this.value, this.error, {this.offline = false});

  factory ApiResult.ok(T v) => ApiResult._(v, null);
  factory ApiResult.fail(String e) => ApiResult._(null, e);
  factory ApiResult.offline() =>
      ApiResult._(null, 'No backend configured', offline: true);

  final T? value;
  final String? error;
  final bool offline;

  bool get ok => error == null;

  /// The value, or [fallback] when the call did not succeed. Keeps call sites
  /// free of null handling where a local default exists.
  T or(T fallback) => value ?? fallback;
}

// ──────────────────────────── parsing helpers ────────────────────────────
//
// Written defensively on purpose: the backend does not exist yet, so a field
// may be absent, null, or a string where a number was expected. A screen must
// not crash because of that.

double _dbl(Object? v, [double or = 0]) => switch (v) {
      num n => n.toDouble(),
      String s => double.tryParse(s) ?? or,
      _ => or,
    };

int _int(Object? v, [int or = 0]) => switch (v) {
      int n => n,
      num n => n.toInt(),
      String s => int.tryParse(s) ?? or,
      _ => or,
    };

bool _bool(Object? v, [bool or = false]) => switch (v) {
      bool b => b,
      num n => n != 0,
      String s => s == 'true' || s == '1',
      _ => or,
    };

String _str(Object? v, [String or = '']) => v is String ? v : (v?.toString() ?? or);

/// Epoch milliseconds, per the contract.
DateTime? _time(Object? v) {
  if (v == null) return null;
  final ms = _int(v, -1);
  return ms < 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms);
}

// ──────────────────────────── DTOs ────────────────────────────

class ShopSettings {
  const ShopSettings({
    required this.name,
    required this.type,
    required this.toleranceDays,
    required this.autoMode,
    required this.openTime,
    required this.closeTime,
    required this.language,
    required this.phone,
    required this.autoTime,
  });

  factory ShopSettings.fromJson(Map<String, dynamic> j) => ShopSettings(
        name: _str(j['name']),
        type: _str(j['type'], 'kirana'),
        toleranceDays: _int(j['toleranceDays'], 7),
        autoMode: _bool(j['autoMode']),
        openTime: _str(j['openTime'], '08:00'),
        closeTime: _str(j['closeTime'], '21:00'),
        language: _str(j['language'], 'hi'),
        phone: _str(j['phone']),
        autoTime: _str(j['autoTime'], '10:00'),
      );

  final String name;

  /// `kirana` or `medical`. Decides whether the inventory section shows.
  final String type;

  /// Days past due before Munim starts chasing.
  final int toleranceDays;

  /// Whether the agent acts on its own or waits to be told.
  final bool autoMode;
  final String openTime;
  final String closeTime;
  final String language;
  final String phone;

  /// When the unattended run happens, if [autoMode] is on.
  final String autoTime;

  bool get isMedical => type == 'medical';
}

class DashboardSummary {
  const DashboardSummary({
    required this.todayCollected,
    required this.yesterdayCollected,
    required this.totalOutstanding,
    required this.overdueAmount,
    required this.overdueCount,
    required this.pendingApprovals,
    required this.pendingRequests,
  });

  factory DashboardSummary.fromJson(Map<String, dynamic> j) =>
      DashboardSummary(
        todayCollected: _dbl(j['todayCollected']),
        yesterdayCollected: _dbl(j['yesterdayCollected']),
        totalOutstanding: _dbl(j['totalOutstanding']),
        overdueAmount: _dbl(j['overdueAmount']),
        overdueCount: _int(j['overdueCount']),
        pendingApprovals: _int(j['pendingApprovals']),
        pendingRequests: _int(j['pendingRequests']),
      );

  final double todayCollected;
  final double yesterdayCollected;
  final double totalOutstanding;
  final double overdueAmount;
  final int overdueCount;
  final int pendingApprovals;
  final int pendingRequests;
}

class ApiCustomer {
  const ApiCustomer({
    required this.id,
    required this.name,
    required this.phone,
    required this.language,
    required this.outstanding,
    required this.daysOverdue,
    required this.consentGiven,
    this.promiseDate,
  });

  factory ApiCustomer.fromJson(Map<String, dynamic> j) => ApiCustomer(
        id: _str(j['id']),
        name: _str(j['name']),
        phone: _str(j['phone']),
        language: _str(j['language'], 'hi'),
        outstanding: _dbl(j['outstanding']),
        daysOverdue: _int(j['daysOverdue']),
        consentGiven: _bool(j['consentGiven']),
        promiseDate: _time(j['promiseDate']),
      );

  final String id;
  final String name;
  final String phone;
  final String language;
  final double outstanding;
  final int daysOverdue;
  final bool consentGiven;
  final DateTime? promiseDate;

  /// The backend reports a flat balance and days overdue rather than the
  /// state machine the local model carries, so it is derived here.
  UdhaarState get state {
    if (outstanding <= 0) return UdhaarState.cleared;
    if (promiseDate != null) return UdhaarState.promised;
    if (daysOverdue > 0) return UdhaarState.overdue;
    return UdhaarState.open;
  }
}

class ApiCustomerDetail {
  const ApiCustomerDetail({
    required this.customer,
    required this.entries,
    required this.repayments,
  });

  factory ApiCustomerDetail.fromJson(Map<String, dynamic> j) =>
      ApiCustomerDetail(
        customer: ApiCustomer.fromJson(j),
        entries: _rows(j['entries']).map(_entry).toList(),
        repayments: (j['repayments'] is List ? j['repayments'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map((r) => Repayment(
                  id: _str(r['id']),
                  amount: _dbl(r['amount']),
                  at: _time(r['at']) ?? DateTime.now(),
                  via: _str(r['via'], 'cash'),
                ))
            .toList(),
      );

  final ApiCustomer customer;
  final List<UdhaarEntry> entries;
  final List<Repayment> repayments;
}

class ApiRepayment {
  const ApiRepayment({
    required this.id,
    required this.customerId,
    required this.amount,
    required this.via,
    this.at,
  });

  factory ApiRepayment.fromJson(Map<String, dynamic> j) => ApiRepayment(
        id: _str(j['id']),
        customerId: _str(j['customerId']),
        amount: _dbl(j['amount']),
        via: _str(j['via'], 'cash'),
        at: _time(j['at']),
      );

  final String id;
  final String customerId;
  final double amount;
  final String via;
  final DateTime? at;
}

class KhataQr {
  const KhataQr({
    required this.ref,
    required this.qrText,
    required this.status,
    this.amount,
  });

  factory KhataQr.fromJson(Map<String, dynamic> j) => KhataQr(
        ref: _str(j['ref']),
        qrText: _str(j['qrText']),
        status: _str(j['status'], 'open'),
        amount: j['amount'] == null ? null : _dbl(j['amount']),
      );

  final String ref;

  /// Drawn verbatim. The backend decides what a scan resolves to.
  final String qrText;
  final String status;
  final double? amount;
}

class KhataRequest {
  const KhataRequest({
    required this.ref,
    required this.customerId,
    required this.customerName,
    required this.phone,
    required this.amount,
    required this.purpose,
    required this.status,
    this.createdAt,
  });

  factory KhataRequest.fromJson(Map<String, dynamic> j) => KhataRequest(
        ref: _str(j['ref']),
        customerId: _str(j['customerId']),
        customerName: _str(j['customerName'], 'Unknown'),
        phone: _str(j['phone']),
        amount: _dbl(j['amount']),
        purpose: _str(j['purpose'], 'credit'),
        status: _str(j['status']),
        createdAt: _time(j['createdAt']),
      );

  final String ref;
  final String customerId;
  final String customerName;
  final String phone;
  final double amount;

  /// `credit` (goods taken) or `repay` (money coming back).
  final String purpose;
  final String status;
  final DateTime? createdAt;

  bool get isCredit => purpose == 'credit';
}

class QueueEntry {
  const QueueEntry({
    required this.customerId,
    required this.name,
    required this.phone,
    required this.amount,
    required this.daysOverdue,
    required this.language,
    required this.canContact,
    required this.reason,
  });

  factory QueueEntry.fromJson(Map<String, dynamic> j) => QueueEntry(
        customerId: _str(j['customerId']),
        name: _str(j['name']),
        phone: _str(j['phone']),
        amount: _dbl(j['amount']),
        daysOverdue: _int(j['daysOverdue']),
        language: _str(j['language'], 'hi'),
        canContact: _bool(j['canContact'], true),
        reason: _str(j['reason']),
      );

  final String customerId;
  final String name;
  final String phone;
  final double amount;
  final int daysOverdue;
  final String language;

  /// False when a guardrail blocks contact. [reason] says which, and the UI
  /// shows it — a refusal the merchant can read is the point of the feature.
  final bool canContact;
  final String reason;
}

/// The result of handing the queue to the backend.
///
/// `queued` and `skipped` are lists, not counts, so the merchant can be told
/// *who* was skipped and why — the refusals are the interesting half.
class QueueRun {
  const QueueRun({
    required this.runId,
    required this.queued,
    required this.skipped,
  });

  factory QueueRun.fromJson(Map<String, dynamic> j) => QueueRun(
        runId: _str(j['runId']),
        queued: _rows(j['queued'])
            .map((e) => QueuedCall(
                  customerId: _str(e['customerId']),
                  name: _str(e['name'], 'Unknown'),
                  amount: _dbl(e['amount']),
                  callId: e['callId'] == null ? null : _str(e['callId']),
                ))
            .toList(),
        skipped: _rows(j['skipped'])
            .map((e) => SkippedCall(
                  customerId: _str(e['customerId']),
                  name: _str(e['name'], 'Unknown'),
                  reason: _str(e['reason']),
                ))
            .toList(),
      );

  final String runId;
  final List<QueuedCall> queued;
  final List<SkippedCall> skipped;

  /// One line for a snackbar.
  String get summary {
    if (queued.isEmpty && skipped.isEmpty) return 'Nothing to do';
    if (skipped.isEmpty) return '${queued.length} call(s) queued';
    if (queued.isEmpty) {
      return 'Nothing queued — ${skipped.length} held by guardrails';
    }
    return '${queued.length} queued, ${skipped.length} held by guardrails';
  }
}

class QueuedCall {
  const QueuedCall({
    required this.customerId,
    required this.name,
    required this.amount,
    this.callId,
  });

  final String customerId;
  final String name;
  final double amount;

  /// Lets the feed open the call straight away rather than waiting for the
  /// next poll of /api/calls.
  final String? callId;
}

class SkippedCall {
  const SkippedCall({
    required this.customerId,
    required this.name,
    required this.reason,
  });

  final String customerId;
  final String name;
  final String reason;
}

/// A payment link, and whether the money actually arrived.
class PaymentLink {
  const PaymentLink({
    required this.id,
    required this.customerName,
    required this.amount,
    required this.status,
    this.link,
    this.paidAt,
  });

  factory PaymentLink.fromJson(Map<String, dynamic> j) => PaymentLink(
        id: _str(j['id']),
        customerName: _str(j['customerName'], 'Unknown'),
        amount: _dbl(j['amount']),
        status: _str(j['status'], 'pending'),
        link: j['link'] as String?,
        paidAt: _time(j['paidAt']),
      );

  final String id;
  final String customerName;
  final double amount;
  final String status;
  final String? link;
  final DateTime? paidAt;

  bool get isPaid => paidAt != null || status == 'paid';
}

/// A reply to an availability question, plus whether the customer was
/// actually told. A reply the backend could not deliver is worth knowing
/// about: the merchant thinks the customer has an answer, and they do not.
class RequestReply {
  const RequestReply({required this.request, required this.customerInformed});

  factory RequestReply.fromJson(Map<String, dynamic> j) => RequestReply(
        request: AvailabilityRequest.fromJson(j),
        customerInformed: _bool(j['customerInformed'], true),
      );

  final AvailabilityRequest request;
  final bool customerInformed;
}

class CallRecord {
  const CallRecord({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.status,
    this.createdAt,
    this.summary,
    this.promiseDate,
  });

  factory CallRecord.fromJson(Map<String, dynamic> j) => CallRecord(
        id: _str(j['id']),
        customerId: _str(j['customerId']),
        customerName: _str(j['customerName'], 'Unknown'),
        status: _str(j['status']),
        createdAt: _time(j['createdAt']),
        summary: j['summary'] as String?,
        promiseDate: _time(j['promiseDate']),
      );

  final String id;
  final String customerId;
  final String customerName;
  final String status;
  final DateTime? createdAt;
  final String? summary;
  final DateTime? promiseDate;
}

class CallDetail {
  const CallDetail({
    required this.call,
    required this.transcript,
    this.paymentStatus,
    this.error,
    this.recordingUrl,
    this.paymentLink,
  });

  factory CallDetail.fromJson(Map<String, dynamic> j) => CallDetail(
        call: CallRecord.fromJson(j),
        transcript: switch (j['transcript']) {
          String s => [TranscriptLine(speaker: '', text: s)],
          List l => l
              .map((e) => e is Map<String, dynamic>
                  ? TranscriptLine(
                      speaker: _str(e['speaker']),
                      text: _str(e['text']),
                    )
                  : TranscriptLine(speaker: '', text: _str(e)))
              .toList(),
          _ => const <TranscriptLine>[],
        },
        recordingUrl: j['recordingUrl'] as String?,
        paymentLink: j['paymentLink'] as String?,
        paymentStatus: j['paymentStatus'] as String?,
        error: j['error'] as String?,
      );

  final CallRecord call;

  /// Accepts a plain string or a list of turns, since the contract does not
  /// pin the shape and a transcript is worth showing either way.
  final List<TranscriptLine> transcript;
  final String? recordingUrl;
  final String? paymentLink;

  /// Whether the link sent during the call was paid.
  final String? paymentStatus;

  /// Why the call failed, when it did. Shown rather than swallowed — a call
  /// that silently never happened is worse than one that reports why.
  final String? error;

  bool get paid => paymentStatus == 'paid';
}

class TranscriptLine {
  const TranscriptLine({required this.speaker, required this.text});
  final String speaker;
  final String text;

  bool get isAgent {
    final s = speaker.toLowerCase();
    return s.contains('munim') || s.contains('agent') || s.contains('bot');
  }
}

class AvailabilityRequest {
  const AvailabilityRequest({
    required this.id,
    required this.customerName,
    required this.phone,
    required this.item,
    required this.status,
    this.createdAt,
  });

  factory AvailabilityRequest.fromJson(Map<String, dynamic> j) =>
      AvailabilityRequest(
        id: _str(j['id']),
        customerName: _str(j['customerName'], 'Unknown'),
        phone: _str(j['phone']),
        item: _str(j['item']),
        status: _str(j['status'], 'open'),
        createdAt: _time(j['createdAt']),
      );

  final String id;
  final String customerName;
  final String phone;

  /// What the customer asked for over WhatsApp.
  final String item;
  final String status;
  final DateTime? createdAt;

  bool get isOpen => status == 'open';
}

class InventoryItem {
  const InventoryItem({
    required this.name,
    required this.stock,
    this.unit,
    this.price,
    this.expiry,
  });

  factory InventoryItem.fromJson(Map<String, dynamic> j) => InventoryItem(
        // The backend reads this from a spreadsheet, so the key for a name is
        // not guaranteed. Try the likely ones before giving up.
        name: _str(j['name'] ?? j['item'] ?? j['medicine'], 'Unknown'),
        stock: _dbl(j['stock'] ?? j['quantity'] ?? j['qty']),
        unit: j['unit'] as String?,
        price: j['price'] == null ? null : _dbl(j['price']),
        expiry: _time(j['expiry']),
      );

  final String name;
  final double stock;
  final String? unit;
  final double? price;
  final DateTime? expiry;

  bool get isLow => stock > 0 && stock <= 10;
  bool get isOut => stock <= 0;
}

class Forecast {
  const Forecast({
    required this.todaySales,
    required this.monthSales,
    required this.nextMonthSales,
    required this.daily,
  });

  factory Forecast.fromJson(Map<String, dynamic> j) => Forecast(
        todaySales: _dbl(j['todaySales']),
        monthSales: _dbl(j['monthSales']),
        nextMonthSales: _dbl(j['nextMonthSales']),
        daily: (j['daily'] is List ? j['daily'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map(ForecastPoint.fromJson)
            .toList(),
      );

  final double todaySales;
  final double monthSales;
  final double nextMonthSales;
  final List<ForecastPoint> daily;

  /// Month-on-month change, for the headline. Null when there is no base to
  /// compare against, so the UI shows nothing rather than a fake 0%.
  double? get growthPct =>
      monthSales <= 0 ? null : (nextMonthSales - monthSales) / monthSales * 100;
}

class ForecastPoint {
  const ForecastPoint({
    required this.date,
    required this.amount,
    required this.predicted,
  });

  factory ForecastPoint.fromJson(Map<String, dynamic> j) => ForecastPoint(
        date: _time(j['date']) ?? DateTime.now(),
        amount: _dbl(j['amount']),
        predicted: _bool(j['predicted']),
      );

  final DateTime date;
  final double amount;

  /// True for the forecast tail, drawn dashed so a judge can see where
  /// measurement stops and prediction starts.
  final bool predicted;
}

class AssistantReply {
  const AssistantReply({required this.reply, this.action});

  factory AssistantReply.fromJson(Map<String, dynamic> j) => AssistantReply(
        reply: _str(j['reply']),
        action: j['action'] == null ? null : _str(j['action']),
      );

  final String reply;

  /// An optional hint from the backend about what the app should open next.
  final String? action;
}

class ApiEvent {
  const ApiEvent({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    this.refId,
    this.createdAt,
  });

  factory ApiEvent.fromJson(Map<String, dynamic> j) => ApiEvent(
        id: _int(j['id']),
        type: _str(j['type']),
        title: _str(j['title']),
        body: _str(j['body']),
        refId: j['refId'] == null ? null : _str(j['refId']),
        createdAt: _time(j['createdAt']),
      );

  final int id;
  final String type;
  final String title;
  final String body;
  final String? refId;
  final DateTime? createdAt;
}
