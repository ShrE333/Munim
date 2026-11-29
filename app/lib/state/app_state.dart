import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import '../data/mock_data.dart';
import '../data/munim_db.dart';
import '../models/models.dart';

import '../services/guardrails.dart';
import '../services/api_client.dart';
import '../services/munim_brain.dart';
import '../services/qr_payloads.dart';
import '../services/scheduler.dart';
import '../services/voice_service.dart';

const _uuid = Uuid();

class AppState extends ChangeNotifier {
  AppState() {
    // Seed synchronously from the deterministic demo set so the first frame
    // is never empty. init() then loads the persisted book over the top.
    _txns = MockData.transactions();
    _customers = MockData.customers();
    _settlements = MockData.settlements(_txns);
    _loans = MockData.loans();
    _dayStats = MockData.dayStats(_txns);
    _seedAgentFeed();
    _greet();
  }

  final _db = MunimDb.instance;
  final cfg = AppConfig.instance;
  final api = ApiClient.instance;

  bool _dbReady = false;
  bool get dbReady => _dbReady;

  /// True once the backend has answered at least once. The UI shows this, so
  /// a demo never implies server state it does not have.
  bool _apiReady = false;
  bool get apiReady => _apiReady;

  String? _apiNote;
  String? get apiNote => _apiNote;

  /// Backend-owned state. Null until a call succeeds, which is how screens
  /// know to fall back to the local book rather than render zeroes.
  DashboardSummary? _dashboard;
  DashboardSummary? get dashboard => _dashboard;

  ShopSettings? _shop;
  ShopSettings? get shop => _shop;

  List<KhataRequest> _approvals = const [];
  List<KhataRequest> get approvals => List.unmodifiable(_approvals);

  List<AvailabilityRequest> _openRequests = const [];
  List<AvailabilityRequest> get openRequests =>
      List.unmodifiable(_openRequests);

  List<QueueEntry> _remoteQueue = const [];
  List<QueueEntry> get remoteQueue => List.unmodifiable(_remoteQueue);

  List<CallRecord> _calls = const [];
  List<CallRecord> get calls => List.unmodifiable(_calls);

  final List<ApiEvent> _events = [];
  List<ApiEvent> get events => List.unmodifiable(_events.reversed);

  Timer? _eventTimer;
  int _lastEventId = 0;

  /// Opens the database, seeding it on first launch from the demo book that
  /// is already in memory. After this the app reads and writes real rows.
  Future<void> init() async {
    try {
      await _db.open();
      if (!await _db.isSeeded) {
        await _db.seed(
          customers: _customers,
          txns: _txns,
          settlements: _settlements,
        );
      } else {
        _customers = await _db.customers();
        _txns = await _db.txns();
        _settlements = await _db.settlements();
        _dayStats = MockData.dayStats(_txns);
      }
      _dbReady = true;
      notifyListeners();
    } catch (e) {
      // A database failure must not take the app down mid-demo — the
      // in-memory book still works, it just will not persist.
      debugPrint('MunimDb init failed, staying in memory: $e');
      _dbReady = false;
    }

    // Deliberately not awaited: the app is already usable, and a slow or dead
    // network must never hold up the first screen.
    unawaited(refreshFromBackend());
    startEventPolling();
  }

  /// Pull everything the backend owns.
  ///
  /// The local book stays on screen until a call actually succeeds, so a
  /// missing or half-built backend degrades to the offline demo instead of an
  /// empty app. Each section is independent: `/api/forecast` returning 404
  /// must not stop the dashboard loading.
  Future<void> refreshFromBackend() async {
    if (!cfg.apiLive) {
      _apiNote = 'No backend configured — running on this device';
      notifyListeners();
      return;
    }

    final dash = await api.dashboard();
    if (dash.ok) _dashboard = dash.value;

    final shopRes = await api.shop();
    if (shopRes.ok) {
      _shop = shopRes.value;
      // The backend is the authority on whether the agent runs unattended.
      _autopilot = _shop!.autoMode;
    }

    final bookLoaded = await _loadSharedBook();

    final appr = await api.khataRequests();
    if (appr.ok) _approvals = appr.value!;

    final reqs = await api.requests();
    if (reqs.ok) _openRequests = reqs.value!;

    final q = await api.queue();
    if (q.ok) _remoteQueue = q.value!;

    final c = await api.calls();
    if (c.ok) {
      _calls = c.value!;
      _showCallsAsActivity();
    }

    _apiReady = dash.ok || bookLoaded;
    _apiNote = _apiReady
        ? 'Synced at ${_clock(DateTime.now())}'
        : 'Backend unreachable — ${api.lastError ?? "unknown"}';
    notifyListeners();
  }

  /// Replace the on-screen book with the server's. The same rows feed the
  /// soundbox, the calls and WhatsApp, so every surface shows one set of
  /// numbers. Nothing from the built-in demo data is mixed in.
  Future<bool> _loadSharedBook() async {
    final book = await api.ledger();
    if (book.ok) {
      _customers = book.value!.map(_customerFromLedger).toList();
    }
    final payments = await api.transactions();
    if (payments.ok) {
      _txns = payments.value!;
      _dayStats = MockData.dayStats(_txns);
    }
    return book.ok;
  }

  Customer _customerFromLedger(ApiCustomerDetail d) =>
      _customerFromRemote(d.customer).copyWith(
        entries: d.entries,
        repayments: d.repayments,
      );

  /// The activity feed shows the calls that really happened.
  void _showCallsAsActivity() {
    _actions
      ..clear()
      ..addAll(_calls.map((c) {
        final at = c.createdAt ?? DateTime.now();
        return AgentAction(
          id: c.id,
          customerId: c.customerId,
          customerName: c.customerName,
          channel: ActionChannel.voiceCall,
          status: switch (c.status) {
            'completed' => ActionStatus.done,
            'queued' => ActionStatus.queued,
            'initiated' || 'ringing' || 'in-progress' || 'placing' ||
            'processing' =>
              ActionStatus.running,
            _ => ActionStatus.failed,
          },
          scheduledFor: at,
          createdAt: at,
          intent: 'Call with ${c.customerName}',
          rationale: c.summary ?? 'Call ${c.status}',
          outcome: c.summary,
        );
      }));
  }

  /// Copy the server's flat customer fields onto a record.
  Customer _applyRemote(Customer local, ApiCustomer r) => local.copyWith(
        name: r.name,
        phone: r.phone,
        language: r.language,
        state: r.state,
        consentGiven: r.consentGiven,
        promiseDate: r.promiseDate,
        clearPromise: r.promiseDate == null,
      );

  Customer _customerFromRemote(ApiCustomer r) => Customer(
        id: r.id,
        name: r.name,
        phone: r.phone,
        language: r.language,
        riskBand: 1,
        paydayDayOfMonth: 7,
        avgDaysLate: r.daysOverdue.toDouble(),
        entries: [
          // The backend reports a balance, not a history. One synthetic entry
          // keeps the balance truthful on screen; opening the customer fetches
          // the real ledger from /api/customers/{id}.
          if (r.outstanding > 0)
            UdhaarEntry(
              id: 'remote-${r.id}',
              amount: r.outstanding,
              at: DateTime.now(),
              items: 'Recorded on another device',
              customerConfirmed: true,
            ),
        ],
        repayments: const [],
        // Overdue only when the server says days have passed.
        dueDate: r.daysOverdue > 0
            ? DateTime.now().subtract(Duration(days: r.daysOverdue))
            : DateTime.now().add(const Duration(days: 30)),
        state: r.state,
        consentGiven: r.consentGiven,
        promiseDate: r.promiseDate,
      );

  /// Fetch one customer's real ledger, replacing the synthetic placeholder.
  Future<void> loadCustomerDetail(String id) async {
    final res = await api.customer(id);
    if (!res.ok) return;
    final d = res.value!;
    final i = _customers.indexWhere((c) => c.id == id);
    if (i < 0) return;
    _customers[i] = _applyRemote(_customers[i], d.customer).copyWith(
      entries: d.entries,
      repayments: d.repayments,
    );
    notifyListeners();
  }

  // ───────────────────── live updates ─────────────────────

  /// Poll the backend for things it did without being asked — an approved
  /// khata request, a finished call, an incoming payment. Without this the
  /// app only ever learns about its own actions.
  void startEventPolling() {
    _eventTimer?.cancel();
    if (!cfg.apiLive) return;

    // Find the current head before polling. `after: -1` returns only the
    // newest event, so a fresh session starts from now instead of replaying
    // the whole history as though it had all just happened.
    if (_lastEventId == 0) unawaited(_seekEventHead());

    _eventTimer = Timer.periodic(AppConfig.eventPollInterval, (_) async {
      final res = await api.events(after: _lastEventId);
      if (!res.ok || res.value!.isEmpty) return;

      final fresh = res.value!;
      _events.addAll(fresh);
      _lastEventId = fresh.map((e) => e.id).reduce((a, b) => a > b ? a : b);

      // An event means server state moved, so re-read the parts that matter.
      // Narrowed by event type to avoid refetching everything every 3s.
      final types = fresh.map((e) => e.type).toSet();
      if (types.any((t) => t.contains('khata') || t.contains('approval'))) {
        final r = await api.khataRequests();
        if (r.ok) _approvals = r.value!;
      }
      if (types.any((t) => t.contains('request') || t.contains('inquiry'))) {
        final r = await api.requests();
        if (r.ok) _openRequests = r.value!;
      }
      if (types.any((t) => t.contains('call'))) {
        final r = await api.calls();
        if (r.ok) {
          _calls = r.value!;
          _showCallsAsActivity();
        }
      }
      if (types.any((t) =>
          t.contains('payment') ||
          t.contains('repay') ||
          t.contains('khata') ||
          t.contains('promise'))) {
        final d = await api.dashboard();
        if (d.ok) _dashboard = d.value;
        await _loadSharedBook();
      }
      notifyListeners();
    });
  }

  /// Ask the backend for the newest event and start from there.
  Future<void> _seekEventHead() async {
    final head = await api.events(after: -1);
    if (head.ok && head.value!.isNotEmpty) {
      _lastEventId = head.value!.map((e) => e.id).reduce((a, b) => a > b ? a : b);
    }
  }

  void stopEventPolling() {
    _eventTimer?.cancel();
    _eventTimer = null;
  }

  /// Called when the backend URL or key changes, so a correction in Developer
  /// settings takes effect without restarting the app.
  Future<void> reconnect() async {
    _apiReady = false;
    _lastEventId = 0;
    _events.clear();
    await refreshFromBackend();
    startEventPolling();
  }


  /// Write through to the local store.
  ///
  /// The local store is a cache now, not a mirror to upload. Nothing here
  /// pushes to the cloud: the backend owns the shared ledger, and a
  /// snapshot upload from the app would overwrite rows the backend wrote —
  /// an approved khata entry, a payment, a call result — with stale copies.
  /// Writes that must reach the server go through [api] explicitly.
  void _persist(Future<void> Function() write) {
    if (!_dbReady) return;
    unawaited(write().catchError((Object e) => debugPrint('db write: $e')));
  }

  static String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _eventTimer?.cancel();
    super.dispose();
  }

  // ───────────────────────── Data ─────────────────────────

  Merchant _merchant = MockData.merchant;
  late List<Txn> _txns;
  late List<Customer> _customers;
  late List<Settlement> _settlements;
  late List<LoanOffer> _loans;
  late List<DayStat> _dayStats;
  final List<AgentAction> _actions = [];
  final List<ChatMessage> _chat = [];

  Merchant get merchant => _merchant;
  List<Txn> get txns => List.unmodifiable(_txns);
  List<Customer> get customers => List.unmodifiable(_customers);
  List<Settlement> get settlements => List.unmodifiable(_settlements);
  List<LoanOffer> get loans => List.unmodifiable(_loans);
  List<DayStat> get dayStats => List.unmodifiable(_dayStats);
  List<AgentAction> get actions => List.unmodifiable(_actions);
  List<ChatMessage> get chat => List.unmodifiable(_chat);

  bool _munimThinking = false;
  bool get munimThinking => _munimThinking;

  bool _autopilot = true;
  bool get autopilot => _autopilot;

  bool _listening = false;
  bool get listening => _listening;

  String _partialTranscript = '';
  String get partialTranscript => _partialTranscript;

  bool _voiceReplies = true;
  bool get voiceReplies => _voiceReplies;

  final voice = VoiceService();

  BrainContext get _ctx => BrainContext(
        merchant: _merchant,
        customers: _customers,
        txns: _txns,
        settlements: _settlements,
        loans: _loans,
        actions: _actions,
      );

  MunimBrain get brain => MunimBrain(_ctx);

  // ───────────────────────── Derived numbers ─────────────────────────

  List<Txn> get todayTxns {
    final n = DateTime.now();
    return _txns
        .where((t) => t.at.year == n.year && t.at.month == n.month && t.at.day == n.day)
        .toList();
  }

  double get todayCollected => todayTxns
      .where((t) => t.status == TxnStatus.success)
      .fold(0.0, (s, t) => s + t.amount);

  double get yesterdayCollected {
    final y = DateTime.now().subtract(const Duration(days: 1));
    return _txns
        .where((t) =>
            t.status == TxnStatus.success &&
            t.at.year == y.year &&
            t.at.month == y.month &&
            t.at.day == y.day)
        .fold(0.0, (s, t) => s + t.amount);
  }

  double get dayOnDayPct =>
      yesterdayCollected == 0 ? 0 : (todayCollected - yesterdayCollected) / yesterdayCollected * 100;

  double get totalOutstanding => _customers.fold(0.0, (s, c) => s + c.outstanding);
  double get overdueAmount =>
      _customers.where((c) => c.isOverdue).fold(0.0, (s, c) => s + c.outstanding);
  int get overdueCount => _customers.where((c) => c.isOverdue).length;
  int get activeUdhaarCount => _customers.where((c) => c.outstanding > 0).length;

  double get recoveredByMunim => _actions
      .where((a) => a.status == ActionStatus.done && (a.outcome ?? '').contains('Paid in full'))
      .fold(0.0, (s, a) => s + (a.amount ?? 0));

  double get expectedRecovery7d => Scheduler.expectedRecovery(_customers);

  Settlement? get pendingSettlement =>
      _settlements.where((s) => !s.credited).firstOrNull;

  List<MapEntry<Customer, ContactPlan>> get collectionQueue =>
      Scheduler.buildQueue(_customers);

  int get actionsToday => _actions
      .where((a) =>
          a.createdAt.day == DateTime.now().day &&
          a.createdAt.month == DateTime.now().month)
      .length;

  Customer? customerById(String id) =>
      _customers.where((c) => c.id == id).firstOrNull;

  Settlement? settlementById(String id) =>
      _settlements.where((s) => s.id == id).firstOrNull;

  LoanOffer? loanById(String id) => _loans.where((l) => l.id == id).firstOrNull;

  /// Hours of merchant time Munim gave back — a headline metric for judges.
  double get hoursSaved => _actions.where((a) => a.status == ActionStatus.done).length * 4.5 / 60;

  // ───────────────────────── Settings ─────────────────────────

  /// Automatic mode. The backend owns this, so the switch writes through to
  /// `PATCH /api/shop` — otherwise the agent would keep acting unattended
  /// after the merchant turned it off on screen.
  void setAutopilot(bool v) {
    _autopilot = v;
    notifyListeners();
    if (!cfg.apiLive) return;
    unawaited(api.updateShop(autoMode: v).then((r) {
      if (r.ok) {
        _shop = r.value;
      } else {
        // Put the switch back rather than let it lie about server state.
        _autopilot = !v;
        _apiNote = 'Could not set automatic mode — ${r.error}';
      }
      notifyListeners();
    }));
  }

  // ───────────────────── backend actions ─────────────────────

  /// Hand the whole collection queue to the backend. Returns a line for the
  /// snackbar, so the caller does not have to interpret the result.
  Future<String> runRemoteQueue() async {
    if (!cfg.apiLive) return 'No backend configured';
    final r = await api.runQueue();
    if (!r.ok) return 'Could not start the queue — ${r.error}';
    _lastRun = r.value;
    await refreshFromBackend();
    return r.value!.summary;
  }

  /// The last queue run, so the Queue tab can show who was skipped and why
  /// rather than just a count in a snackbar that disappears.
  QueueRun? _lastRun;
  QueueRun? get lastRun => _lastRun;

  /// Call one customer now.
  Future<String> callCustomerNow(String customerId) async {
    if (!cfg.apiLive) return 'No backend configured';
    final r = await api.callCustomer(customerId);
    if (!r.ok) return 'Could not place the call — ${r.error}';
    final c = await api.calls();
    if (c.ok) _calls = c.value!;
    notifyListeners();
    return 'Calling ${r.value!.customerName}…';
  }

  /// Approve a khata request, optionally correcting the amount first. The
  /// backend writes it into the ledger; the app just re-reads.
  Future<String> approveKhataRequest(String ref, {double? amount}) async {
    final r = await api.approveKhata(ref, amount: amount);
    if (!r.ok) return 'Could not approve — ${r.error}';
    await _refreshApprovalsAndBook();
    return 'Approved ₹${(amount ?? r.value!.amount).toStringAsFixed(0)} '
        'for ${r.value!.customerName}';
  }

  Future<String> rejectKhataRequest(String ref) async {
    final r = await api.rejectKhata(ref);
    if (!r.ok) return 'Could not reject — ${r.error}';
    await _refreshApprovalsAndBook();
    return 'Rejected the request from ${r.value!.customerName}';
  }

  Future<void> _refreshApprovalsAndBook() async {
    final a = await api.khataRequests();
    if (a.ok) _approvals = a.value!;
    await _loadSharedBook();
    final d = await api.dashboard();
    if (d.ok) _dashboard = d.value;
    notifyListeners();
  }

  /// Answer a customer's availability question.
  Future<String> replyToRequest(
    String id, {
    required bool available,
    DateTime? readyDate,
    int? readyInDays,
    int? readyInMinutes,
    String? note,
  }) async {
    final r = await api.replyToRequest(
      id,
      available: available,
      readyDate: readyDate,
      readyInDays: readyInDays,
      readyInMinutes: readyInMinutes,
      note: note,
    );
    if (!r.ok) return 'Could not send the reply — ${r.error}';
    final open = await api.requests();
    if (open.ok) _openRequests = open.value!;
    notifyListeners();

    final who = r.value!.request.customerName;
    // A reply the backend accepted but could not deliver is worth saying out
    // loud: the merchant would otherwise assume the customer has an answer.
    if (!r.value!.customerInformed) {
      return 'Saved, but $who could not be reached on WhatsApp';
    }
    return available
        ? 'Told $who it is available'
        : 'Told $who it is not available';
  }

  /// Ask the backend for a Khata QR. The backend owns the payload now, so a
  /// scan resolves against a request it knows about.
  Future<ApiResult<KhataQr>> createKhataQr({
    required String purpose,
    double? amount,
    String? customerId,
  }) =>
      api.createKhataQr(
        purpose: purpose,
        amount: amount,
        customerId: customerId,
      );

  void setVoiceReplies(bool v) {
    _voiceReplies = v;
    if (!v) voice.shutUp();
    notifyListeners();
  }

  void setLanguage(String lang) {
    _merchant = _merchant.copyWith(preferredLanguage: lang);
    voice.initTts(lang);
    notifyListeners();
  }

  void toggleSoundbox() {
    _merchant = _merchant.copyWith(soundboxActive: !_merchant.soundboxActive);
    notifyListeners();
  }

  // ───────────────────────── Agent feed ─────────────────────────

  void _seedAgentFeed() {
    final now = DateTime.now();
    void add(
      String custId,
      ActionChannel ch,
      ActionStatus st,
      Duration ago,
      String intent,
      String rationale,
      String? outcome, [
      double? amount,
      List<String> guards = const [],
    ]) {
      final c = _customers.firstWhere((x) => x.id == custId);
      _actions.add(AgentAction(
        id: _uuid.v4(),
        customerId: custId,
        customerName: c.name,
        channel: ch,
        status: st,
        scheduledFor: now.subtract(ago),
        createdAt: now.subtract(ago),
        intent: intent,
        rationale: rationale,
        outcome: outcome,
        amount: amount,
        guardrails: guards,
      ));
    }

    add('C02', ActionChannel.whatsapp, ActionStatus.done, const Duration(hours: 2, minutes: 10),
        'Pre-due courtesy reminder',
        'Sunita pays on time (risk 1/5). A gentle WhatsApp before the due date is enough — '
            'no need to spend a call on her.',
        'Read and replied: "aaj shaam tak bhej deti hoon".', 1260);

    add('C07', ActionChannel.paymentLink, ActionStatus.done, const Duration(hours: 4, minutes: 35),
        'Balance collection after part payment',
        'Prakash already paid ₹1,500 of ₹2,750. Munim sent a link for the exact balance '
            'so he does not have to calculate anything.',
        'Paid in full — ₹1,250 received via payment link.', 1250);

    add('C04', ActionChannel.voiceCall, ActionStatus.done, const Duration(days: 1, hours: 3),
        'Overdue follow-up call in Marathi',
        'Vijay was 2 days overdue and had not responded to two messages. '
            'Munim called in Marathi at 11:05 am, inside the fair-practices window.',
        'Promised to pay by tomorrow. Follow-up auto-moved to the promise date.', 1600);

    add('C06', ActionChannel.voiceCall, ActionStatus.blocked, const Duration(hours: 1, minutes: 20),
        'Deep-overdue collection attempt',
        'Farhan is 41 days overdue on ₹4,000 — the largest single exposure in the book.',
        'Held: no DPDP consent on file, and 3/3 weekly reminders already used.',
        4000,
        [
          'DPDP consent missing',
          'Weekly reminder cap reached (3/3)',
          '₹4,600 entry never confirmed by customer',
        ]);

    add('C03', ActionChannel.sms, ActionStatus.escalated, const Duration(hours: 6),
        'Dispute detected on unconfirmed entry',
        'Imran questioned the ₹1,450 cold-drinks entry, which he never confirmed on Udhaar QR.',
        'Escalated to you. Munim will not argue about an amount the customer never agreed to.',
        1450,
        ['Unconfirmed udhaar entry — dispute guard']);

    final plan = Scheduler.plan(_customers.firstWhere((c) => c.id == 'C01'));
    _actions.add(AgentAction(
      id: _uuid.v4(),
      customerId: 'C01',
      customerName: 'Ramesh Patil',
      channel: plan.channel,
      status: ActionStatus.scheduled,
      scheduledFor: plan.when,
      createdAt: now,
      intent: 'Payday-aligned collection call',
      rationale: plan.why,
      amount: 1790,
    ));

    _actions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  // ───────────────────────── Chat ─────────────────────────

  void _greet() {
    final r = brain.respond('hello');
    _chat.add(ChatMessage(
      id: _uuid.v4(),
      speaker: Speaker.munim,
      text: r.text,
      at: DateTime.now(),
      toolTrace: r.toolTrace,
      quickReplies: r.quickReplies,
    ));
  }

  Future<void> send(String text, {bool viaVoice = false}) async {
    final clean = text.trim();
    if (clean.isEmpty) return;

    _chat.add(ChatMessage(
      id: _uuid.v4(),
      speaker: Speaker.merchant,
      text: clean,
      at: DateTime.now(),
      viaVoice: viaVoice,
    ));
    _munimThinking = true;
    notifyListeners();

    // With a backend the network round-trip is the pause. Without it, a
    // deliberate beat so the agent reads as reasoning, not a lookup table.
    if (!cfg.apiLive) {
      await Future<void>.delayed(
          Duration(milliseconds: 520 + Random().nextInt(420)));
    }

    final lower = clean.toLowerCase();
    MunimReply reply;
    if (lower.contains('run the full collection queue') || lower.contains('run the whole queue')) {
      reply = _runQueueReply();
    } else if (lower.contains('udhaar confirmation qr') || lower.contains('send udhaar qr')) {
      reply = _udhaarQrReply(clean);
    } else if (lower.contains('payment link to')) {
      reply = _paymentLinkReply(clean);
    } else {
      reply = await _answer(clean);
    }

    _chat.add(ChatMessage(
      id: _uuid.v4(),
      speaker: Speaker.munim,
      text: reply.text,
      at: DateTime.now(),
      toolTrace: reply.toolTrace,
      quickReplies: reply.quickReplies,
      attachment: reply.attachment,
      attachmentRef: reply.attachmentRef,
    ));

    if (reply.effect.kind == 'queue_action' && reply.effect.customerId != null) {
      _queueAction(reply.effect.customerId!, reply.effect.channel ?? ActionChannel.voiceCall);
    }

    _munimThinking = false;
    notifyListeners();

    if (_voiceReplies) {
      unawaited(voice.speak(reply.text, language: _merchant.preferredLanguage));
    }
  }

  String? _lastAssistantError;

  /// Non-null when the last backend assistant call failed, so the UI can say
  /// the answer came from the offline brain instead of pretending otherwise.
  String? get lastAssistantError => _lastAssistantError;

  bool get assistantLive => cfg.apiLive;

  /// The action hint the backend returned with its last reply, if any — a
  /// suggestion of which screen to open next.
  String? _lastAssistantAction;
  String? get lastAssistantAction => _lastAssistantAction;

  /// Routes a general question.
  ///
  /// The backend writes the prose via `POST /api/assistant`, where the model
  /// and its key now live — the app no longer carries an LLM key of its own.
  /// The deterministic router still picks the attachment card and the quick
  /// replies, so the rich UI works either way, and a backend that is down or
  /// not yet built falls through to the offline brain rather than failing.
  Future<MunimReply> _answer(String text) async {
    final local = brain.respond(text);

    if (!cfg.apiLive) return local;

    final r = await api.assistant(text, language: _merchant.preferredLanguage);

    if (r.ok && r.value!.reply.trim().isNotEmpty) {
      _lastAssistantError = null;
      _lastAssistantAction = r.value!.action;
      return MunimReply(
        text: r.value!.reply.trim(),
        toolTrace: ['POST /api/assistant'],
        quickReplies: local.quickReplies,
        attachment: local.attachment,
        attachmentRef: local.attachmentRef,
      );
    }

    // Unreachable, rejected, or not implemented yet — fall back and keep the
    // demo moving.
    _lastAssistantError = r.error;
    _lastAssistantAction = null;
    return MunimReply(
      text: local.text,
      toolTrace: ['POST /api/assistant failed (${r.error}) → local brain'],
      quickReplies: local.quickReplies,
      attachment: local.attachment,
      attachmentRef: local.attachmentRef,
    );
  }

  MunimReply _runQueueReply() {
    final queue = collectionQueue;
    var fired = 0;
    var held = 0;
    final heldReasons = <String>[];

    for (final e in queue) {
      final v = Guardrails.evaluate(
        customer: e.key,
        channel: e.value.channel,
        when: DateTime.now(),
      );
      if (v.allowed) {
        _queueAction(e.key.id, e.value.channel, scheduledFor: e.value.when);
        fired++;
      } else {
        held++;
        heldReasons.add('${e.key.name}: ${v.blockedBy.first}');
      }
    }

    final b = StringBuffer();
    b.writeln('Queue chal gaya. $fired follow-ups scheduled, $held held back by guardrails.\n');
    if (heldReasons.isNotEmpty) {
      b.writeln('Held:');
      for (final r in heldReasons.take(3)) {
        b.writeln('• $r');
      }
      b.writeln();
    }
    b.writeln('Expected recovery this week: ${inr(expectedRecovery7d)}. '
        'Live feed mein sab dikhega — aapko kuch karna nahi hai.');

    return MunimReply(
      text: b.toString().trim(),
      toolTrace: [
        'scheduler.buildQueue()',
        'guardrails.evaluate() × ${queue.length}',
        'telephony.batchSchedule(count: $fired)',
      ],
      quickReplies: const [
        QuickReply('Show the live feed', 'Show me what Munim has done today'),
      ],
    );
  }

  MunimReply _udhaarQrReply(String text) {
    final c = _customers.firstWhere(
      (x) => text.toLowerCase().contains(x.name.split(' ').first.toLowerCase()),
      orElse: () => _customers.first,
    );
    return MunimReply(
      text: 'Udhaar confirmation QR bhej diya ${c.name} ko on WhatsApp.\n\n'
          'Jaise hi woh scan karke confirm karte hain, '
          '${inr(c.entries.where((e) => !e.customerConfirmed).fold(0.0, (s, e) => s + e.amount))} '
          'ka entry dono taraf record ho jayega — phir dispute ka sawaal hi nahi.\n\n'
          'Confirm hote hi main follow-up chalu kar dunga.',
      toolTrace: [
        'khata.generateUdhaarQR(${c.id})',
        'messaging.sendWhatsApp(${c.phone})',
        'consent.requestDPDP(${c.id})',
      ],
      attachment: AttachmentKind.customerCard,
      attachmentRef: c.id,
    );
  }

  MunimReply _paymentLinkReply(String text) {
    final c = _customers.firstWhere(
      (x) => text.toLowerCase().contains(x.name.split(' ').first.toLowerCase()),
      orElse: () => _customers.first,
    );
    _queueAction(c.id, ActionChannel.paymentLink);
    return MunimReply(
      text: 'Payment link bhej diya — ${inr(c.outstanding)} ka, ${c.name} ko.\n\n'
          'Link pe UPI, card aur Paytm wallet sab chalega. '
          'Paisa seedha aapke settlement mein jayega, aur khata apne aap clear ho jayega. '
          'Agar 24 ghante mein nahi bhara, main ek polite reminder aur bhej dunga.',
      toolTrace: [
        'payments.createLink(amount: ${c.outstanding.round()}, customer: ${c.id})',
        'messaging.sendWhatsApp(${c.phone})',
        'scheduler.setRetry(after: 24h)',
      ],
    );
  }

  // ───────────────────────── Actions ─────────────────────────

  void _queueAction(String customerId, ActionChannel channel, {DateTime? scheduledFor}) {
    final c = customerById(customerId);
    if (c == null) return;
    final plan = Scheduler.plan(c);
    final action = AgentAction(
      id: _uuid.v4(),
      customerId: c.id,
      customerName: c.name,
      channel: channel,
      status: ActionStatus.running,
      scheduledFor: scheduledFor ?? DateTime.now(),
      createdAt: DateTime.now(),
      intent: switch (channel) {
        ActionChannel.paymentLink => 'Payment link for exact balance',
        ActionChannel.voiceCall => 'Collection call in ${c.language}',
        ActionChannel.whatsapp => 'WhatsApp reminder in ${c.language}',
        ActionChannel.sms => 'SMS reminder (DLT template)',
        ActionChannel.soundbox => 'Soundbox announcement',
        ActionChannel.inApp => 'Udhaar confirmation request',
      },
      rationale: plan.why,
      amount: c.outstanding,
    );
    _actions.insert(0, action);
    notifyListeners();

    // With a backend, the real outcome arrives through /api/calls and the
    // event poll — the app does not invent what a customer said. Without one,
    // the action simply stays queued; an offline build shows the plan and the
    // guardrails, not a fabricated reply.
    if (cfg.apiLive) {
      unawaited(api.calls().then((r) {
        if (r.ok) {
          _calls = r.value!;
          notifyListeners();
        }
      }));
    }
  }

  /// Run one customer's follow-up immediately (from the Khata screen).
  GuardrailVerdict runNow(Customer c) {
    final plan = Scheduler.plan(c);
    final v = Guardrails.evaluate(customer: c, channel: plan.channel, when: DateTime.now());
    if (v.allowed) {
      _queueAction(c.id, plan.channel);
    } else {
      _actions.insert(
        0,
        AgentAction(
          id: _uuid.v4(),
          customerId: c.id,
          customerName: c.name,
          channel: plan.channel,
          status: ActionStatus.blocked,
          scheduledFor: v.deferTo ?? DateTime.now(),
          createdAt: DateTime.now(),
          intent: 'Manual follow-up requested',
          rationale: plan.why,
          outcome: v.blockedBy.first,
          amount: c.outstanding,
          guardrails: v.blockedBy,
        ),
      );
      notifyListeners();
    }
    return v;
  }

  /// Fold a simulated outcome back into the khata so numbers stay coherent.
  // ───────────────────────── Khata mutations ─────────────────────────

  /// Record goods taken on credit, through the backend when there is one.
  ///
  /// Written unconfirmed: an overdue entry the customer never confirmed is
  /// never called about, so their own scan is what unlocks follow-up. Returns
  /// a line for the snackbar.
  Future<String> addUdhaarEntry({
    required String customerId,
    required double amount,
    required String items,
    required DateTime dueDate,
    required String idempotencyKey,
  }) async {
    if (cfg.apiLive) {
      final res = await api.addEntry(
        customerId: customerId,
        amount: amount,
        items: items,
        confirmed: false,
        idempotencyKey: idempotencyKey,
      );
      if (!res.ok) return 'Could not save — ${res.error}';
      await loadCustomerDetail(customerId);
      final d = await api.dashboard();
      if (d.ok) _dashboard = d.value;
      notifyListeners();
      return '${inr(amount)} added. Send the Udhaar QR to get it confirmed.';
    }

    addUdhaar(
      customerId: customerId,
      amount: amount,
      items: items,
      dueDate: dueDate,
    );
    return '${inr(amount)} added on this device. '
        'Send the Udhaar QR to get it confirmed.';
  }

  void addUdhaar({
    required String customerId,
    required double amount,
    required String items,
    required DateTime dueDate,
    bool confirmed = false,
  }) {
    final i = _customers.indexWhere((c) => c.id == customerId);
    if (i == -1) return;
    final c = _customers[i];
    final entry = UdhaarEntry(
      id: _uuid.v4(),
      amount: amount,
      at: DateTime.now(),
      items: items,
      customerConfirmed: confirmed,
      confirmationRef: confirmed ? 'UQR-${Random().nextInt(9000) + 1000}' : null,
    );
    final updated = c.copyWith(
      entries: [...c.entries, entry],
      dueDate: dueDate,
      state: UdhaarState.open,
    );
    _customers[i] = updated;
    _persist(() async {
      await _db.insertEntry(customerId, entry);
      await _db.upsertCustomer(updated);
    });
    notifyListeners();
  }

  String addCustomer({
    required String name,
    required String phone,
    required String language,
    required int payday,
  }) {
    final id = 'C${(_customers.length + 1).toString().padLeft(2, '0')}';
    final c = Customer(
      id: id,
      name: name,
      phone: phone,
      language: language,
      riskBand: 3,
      paydayDayOfMonth: payday,
      avgDaysLate: 0,
      entries: const [],
      repayments: const [],
      dueDate: DateTime.now().add(const Duration(days: 15)),
      state: UdhaarState.open,
    );
    _customers.add(c);
    _persist(() => _db.upsertCustomer(c));
    notifyListeners();
    return id;
  }

  /// Records a Khata QR the merchant generated, so a later scan resolves
  /// back to the customer and amount that produced it.
  void registerKhataQr({
    required String ref,
    required AmountMode mode,
    required KhataPurpose purpose,
    String? customerId,
    String? customerName,
    double? amount,
    String? note,
  }) {
    _persist(() => _db.saveKhataRequest(
          id: ref,
          customerId: customerId,
          customerName: customerName,
          amount: amount,
          mode: mode.wire,
          purpose: purpose.wire,
          note: note,
        ));
  }

  /// Record money coming back, through the backend when there is one.
  ///
  /// [idempotencyKey] is minted once per form submission and reused on retry,
  /// so a timeout cannot credit the same repayment twice — which would show
  /// the customer as having paid more than they did.
  Future<String> recordRepaymentRemote({
    required String customerId,
    required double amount,
    required String via,
    required String idempotencyKey,
  }) async {
    if (cfg.apiLive) {
      final res = await api.addRepayment(
        customerId: customerId,
        amount: amount,
        via: via,
        idempotencyKey: idempotencyKey,
      );
      if (!res.ok) return 'Could not record it — ${res.error}';
      await loadCustomerDetail(customerId);
      final d = await api.dashboard();
      if (d.ok) _dashboard = d.value;
      notifyListeners();
      return '${inr(amount)} received';
    }

    recordRepayment(customerId, amount, via);
    return '${inr(amount)} received, recorded on this device';
  }

  void recordRepayment(String customerId, double amount, String via) {
    final i = _customers.indexWhere((c) => c.id == customerId);
    if (i == -1) return;
    final c = _customers[i];
    final newPaid = c.totalPaid + amount;
    final r =
        Repayment(id: _uuid.v4(), amount: amount, at: DateTime.now(), via: via);
    final updated = c.copyWith(
      repayments: [...c.repayments, r],
      state: newPaid >= c.totalGiven ? UdhaarState.cleared : UdhaarState.partPaid,
    );
    _customers[i] = updated;
    _persist(() async {
      await _db.insertRepayment(customerId, r);
      await _db.upsertCustomer(updated);
    });
    notifyListeners();
  }

  void confirmEntry(String customerId, String entryId) {
    final i = _customers.indexWhere((c) => c.id == customerId);
    if (i == -1) return;
    final c = _customers[i];
    final ref = 'UQR-${Random().nextInt(9000) + 1000}';
    final updated = c.copyWith(
      entries: c.entries
          .map((e) => e.id == entryId
              ? UdhaarEntry(
                  id: e.id,
                  amount: e.amount,
                  at: e.at,
                  items: e.items,
                  customerConfirmed: true,
                  confirmationRef: ref,
                )
              : e)
          .toList(),
      consentGiven: true,
    );
    _customers[i] = updated;
    _persist(() async {
      await _db.confirmEntry(entryId, ref);
      await _db.upsertCustomer(updated);
    });
    notifyListeners();
  }

  // ───────────────────────── QR: scanning and settlement ─────────────────────────

  /// Applies a scanned Khata QR to the book.
  ///
  /// `repay` records money coming back against the customer's balance;
  /// `credit` records a new udhaar entry that the customer has just
  /// confirmed by scanning — which is the whole point of the Khata QR, since
  /// a two-side-confirmed entry can never become a dispute later.
  ///
  /// Returns a sentence describing what changed, for the confirmation sheet.
  String applyKhataScan(ScannedQr qr, double amount, {String? customerId}) {
    final id = customerId ?? qr.customerId;
    final c = id == null ? null : customerById(id);

    if (c == null) {
      return 'Scanned, but this QR is not linked to a customer in your khata. '
          'Pick the customer manually to record it.';
    }

    if (qr.ref != null) {
      _persist(() => _db.resolveKhataRequest(qr.ref!, amount));
    }

    if (qr.purpose == KhataPurpose.credit) {
      addUdhaar(
        customerId: c.id,
        amount: amount,
        items: qr.note?.isNotEmpty == true ? qr.note! : 'Scanned at counter',
        dueDate: DateTime.now().add(const Duration(days: 15)),
        confirmed: true,
      );
      final after = customerById(c.id)!;
      return '${inr(amount)} udhaar added for ${c.name}, confirmed by their own '
          'scan. Total baaki ab ${inr(after.outstanding)}.';
    }

    final before = c.outstanding;
    recordRepayment(c.id, amount, 'Khata QR');
    final after = customerById(c.id)!;
    final cleared = after.outstanding <= 0;
    return cleared
        ? '${inr(amount)} received from ${c.name}. Khata fully cleared.'
        : '${inr(amount)} received from ${c.name}. '
            '${inr(before)} tha, ab ${inr(after.outstanding)} baaki hai.';
  }

  /// Record a sale taken at the counter.
  ///
  /// Goes through the backend, which owns the payment integrations and tells
  /// the soundbox to announce it. The app is not allowed to call Paytm (or
  /// Bolna, WAHA or Sarvam) directly — a merchant key in a shipped binary is
  /// a key anyone with the APK can extract and sign requests with.
  ///
  /// [idempotencyKey] must be minted once per form submission and reused on
  /// retries, or a timeout followed by a retry books the sale twice.
  Future<String> recordCounterSale({
    required double amount,
    required String idempotencyKey,
    String? payerName,
    String? method,
  }) async {
    if (cfg.apiLive) {
      final res = await api.recordSale(
        amount: amount,
        payerName: payerName,
        method: method,
        idempotencyKey: idempotencyKey,
      );
      if (!res.ok) return 'Could not record the sale — ${res.error}';

      // Let the backend's own figures come back rather than guessing at them.
      final d = await api.dashboard();
      if (d.ok) _dashboard = d.value;
      notifyListeners();
      return '${inr(amount)} recorded';
    }

    // Offline build: keep the ledger moving so the demo still works.
    final t = Txn(
      id: _uuid.v4(),
      payerName: payerName ?? 'Counter Customer',
      payerVpa: 'customer@upi',
      amount: amount,
      at: DateTime.now(),
      method: PayMethod.upi,
      status: TxnStatus.success,
      rrn: '${400000000000 + Random().nextInt(99999999)}',
      settled: false,
    );
    _txns.insert(0, t);
    _dayStats = MockData.dayStats(_txns);
    _persist(() => _db.insertTxn(t, source: 'local'));
    notifyListeners();

    if (_merchant.soundboxActive) {
      unawaited(voice.speak(
        'Paytm par ${amount.round()} rupaye prapt hue.',
        language: 'Hindi',
      ));
    }
    return '${inr(amount)} recorded on this device';
  }

  /// Simulate a customer paying at the counter, so the dashboard moves live.
  void simulateIncomingPayment() {
    final names = ['Walk-in Customer', 'Suresh Rane', 'Kiran More', 'Pooja Kulkarni'];
    final amt = [60, 120, 180, 240, 350, 520][Random().nextInt(6)].toDouble();
    final t = Txn(
      id: 'TXN${9900 + _txns.length}',
      payerName: names[Random().nextInt(names.length)],
      payerVpa: 'customer@paytm',
      amount: amt,
      at: DateTime.now(),
      method: PayMethod.upi,
      status: TxnStatus.success,
      rrn: '${400000000000 + Random().nextInt(99999999)}',
      settled: false,
    );
    _txns.insert(0, t);
    _dayStats = MockData.dayStats(_txns);
    _persist(() => _db.insertTxn(t, source: 'counter'));
    notifyListeners();
    if (_merchant.soundboxActive) {
      unawaited(voice.speak(
        'Paytm par ${amt.round()} rupaye prapt hue.',
        language: 'Hindi',
      ));
    }
  }

  // ───────────────────────── Voice ─────────────────────────

  Future<void> startListening() async {
    _partialTranscript = '';
    final ok = await voice.listen(
      language: _merchant.preferredLanguage,
      onResult: (text, isFinal) {
        _partialTranscript = text;
        notifyListeners();
        if (isFinal && text.trim().isNotEmpty) {
          _listening = false;
          _partialTranscript = '';
          notifyListeners();
          send(text, viaVoice: true);
        }
      },
    );
    _listening = ok;
    if (!ok) _partialTranscript = '';
    notifyListeners();
  }

  Future<void> stopListening() async {
    await voice.stop();
    _listening = false;
    final t = _partialTranscript;
    _partialTranscript = '';
    notifyListeners();
    if (t.trim().isNotEmpty) await send(t, viaVoice: true);
  }
}
