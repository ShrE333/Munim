import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import '../data/mock_data.dart';
import '../data/munim_db.dart';
import '../models/models.dart';
import '../services/grok_service.dart';
import '../services/guardrails.dart';
import '../services/munim_brain.dart';
import '../services/neon_sync.dart';
import '../services/paytm_gateway.dart';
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
  final _grok = GrokService.instance;
  final cfg = AppConfig.instance;
  final gateway = PaytmGateway.instance;
  final neon = NeonSync.instance;

  bool _dbReady = false;
  bool get dbReady => _dbReady;

  /// True once this device has agreed a book with Neon — either adopted the
  /// shared one or seeded it. The UI shows this so a demo never implies cloud
  /// state it does not have.
  bool _cloudReady = false;
  bool get cloudReady => _cloudReady;

  String? _cloudNote;
  String? get cloudNote => _cloudNote;

  Timer? _cloudDebounce;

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
    unawaited(syncWithCloud());
  }

  /// Reconcile this device with the shared book on Neon.
  ///
  /// First device to arrive seeds the cloud; every device after that adopts
  /// what is already there. Pulled rows go through the local store rather than
  /// straight into memory, so MunimDb's existing mappers remain the only code
  /// that interprets a row.
  Future<void> syncWithCloud() async {
    if (!_dbReady || !cfg.neonLive) return;
    try {
      final counts = await neon.counts();
      if (counts.isEmpty) {
        _cloudNote = neon.lastError ?? 'Could not reach Neon';
        notifyListeners();
        return;
      }

      if ((counts['customers'] ?? 0) == 0) {
        final log = await neon.pushSnapshot(await _db.snapshot());
        _cloudNote = 'Seeded the shared book · ${log.length} table(s)';
      } else {
        var pulled = 0;
        for (final t in MunimDb.syncTables) {
          final rows = await neon.pull(t);
          if (rows.isNotEmpty) pulled += await _db.ingest(t, rows);
        }
        _customers = await _db.customers();
        _txns = await _db.txns();
        _settlements = await _db.settlements();
        _dayStats = MockData.dayStats(_txns);
        _cloudNote = 'Loaded the shared book · $pulled row(s)';
      }
      _cloudReady = true;
      notifyListeners();
    } catch (e) {
      // Same contract as the local store: the book on screen still works,
      // it just is not shared.
      debugPrint('Neon sync failed, staying local: $e');
      _cloudNote = 'Working offline — $e';
      notifyListeners();
    }
  }

  void _persist(Future<void> Function() write) {
    if (!_dbReady) return;
    unawaited(
      write()
          .catchError((Object e) => debugPrint('db write: $e'))
          .whenComplete(_scheduleCloudPush),
    );
  }

  /// Mirror to Neon shortly after a local write settles.
  ///
  /// Every mutation already funnels through [_persist], so hooking here covers
  /// all of them and no new call site can forget to sync. The debounce
  /// collapses a burst — running the whole agent queue, say — into one upload,
  /// and the whole demo book is a few hundred rows, so pushing a full snapshot
  /// is cheaper than tracking per-row dirty state.
  void _scheduleCloudPush() {
    if (!cfg.neonLive) return;
    _cloudDebounce?.cancel();
    _cloudDebounce = Timer(const Duration(seconds: 2), () async {
      if (!_dbReady || neon.busy) return;
      final log = await neon.pushSnapshot(await _db.snapshot());
      debugPrint('Neon push: ${log.join(' | ')}');
      _cloudNote = neon.lastError == null
          ? 'Synced at ${_clock(DateTime.now())}'
          : 'Sync failed — ${neon.lastError}';
      notifyListeners();
    });
  }

  /// This device's rows, for the "Upload my book" button in Developer
  /// settings. Empty when the local store never opened, so the caller gets an
  /// honest "nothing to send" rather than a silent no-op.
  Future<Map<String, List<Map<String, Object?>>>> localSnapshot() async =>
      _dbReady ? _db.snapshot() : const {};

  static String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _cloudDebounce?.cancel();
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

  void setAutopilot(bool v) {
    _autopilot = v;
    notifyListeners();
  }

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

    // With Grok live the network round-trip is the pause. Without it, a
    // deliberate beat so the agent reads as reasoning, not a lookup table.
    if (!_grok.live) {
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

  String? _lastGrokError;

  /// Non-null when the last Grok call failed, so the UI can say the answer
  /// came from the offline brain instead of silently pretending otherwise.
  String? get lastGrokError => _lastGrokError;

  bool get grokLive => _grok.live;

  /// Routes a general question. Grok writes the prose when a key is present;
  /// the deterministic router still picks the attachment card and the quick
  /// replies, so the rich UI works either way.
  Future<MunimReply> _answer(String text) async {
    final local = brain.respond(text);

    if (!_grok.live) return local;

    final r = await _grok.ask(
      userMessage: text,
      history: _grokHistory(),
      shopName: _merchant.shopName,
      ownerName: _merchant.ownerName,
    );

    if (r.ok && r.text.trim().isNotEmpty) {
      _lastGrokError = null;
      return MunimReply(
        text: r.text.trim(),
        toolTrace: r.toolTrace,
        quickReplies: local.quickReplies,
        attachment: local.attachment,
        attachmentRef: local.attachmentRef,
      );
    }

    // Key wrong, rate limited, offline — fall back and keep the demo moving.
    _lastGrokError = r.error;
    return MunimReply(
      text: local.text,
      toolTrace: [...r.toolTrace, 'grok.failed(${r.error}) → local brain'],
      quickReplies: local.quickReplies,
      attachment: local.attachment,
      attachmentRef: local.attachmentRef,
    );
  }

  /// Last few turns, so follow-up questions like "and Ramesh?" make sense.
  List<GrokTurn> _grokHistory({int turns = 8}) {
    final recent = _chat.length <= turns
        ? _chat
        : _chat.sublist(_chat.length - turns);
    return recent
        .where((m) => m.text.trim().isNotEmpty)
        .map((m) => GrokTurn(
              m.speaker == Speaker.merchant ? 'user' : 'assistant',
              m.text,
            ))
        .toList();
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

    // Resolve it shortly after, so the feed visibly moves during a demo.
    Timer(Duration(milliseconds: 2600 + Random().nextInt(2200)), () {
      final i = _actions.indexWhere((a) => a.id == action.id);
      if (i == -1) return;
      final outcome = MunimBrain.simulateOutcome(c, channel);
      _actions[i] = _actions[i].copyWith(
        status: outcome.contains('Escalated') ? ActionStatus.escalated : ActionStatus.done,
        outcome: outcome,
      );
      _applyOutcome(c, outcome);
      notifyListeners();
    });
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
  void _applyOutcome(Customer c, String outcome) {
    final i = _customers.indexWhere((x) => x.id == c.id);
    if (i == -1) return;
    final cur = _customers[i];

    if (outcome.contains('Paid in full')) {
      _customers[i] = cur.copyWith(
        repayments: [
          ...cur.repayments,
          Repayment(
            id: _uuid.v4(),
            amount: cur.outstanding,
            at: DateTime.now(),
            via: 'Munim payment link',
          ),
        ],
        state: UdhaarState.cleared,
        lastContactedAt: DateTime.now(),
        remindersSentThisWeek: cur.remindersSentThisWeek + 1,
      );
    } else if (outcome.contains('Part payment')) {
      final part = (cur.outstanding * 0.4);
      _customers[i] = cur.copyWith(
        repayments: [
          ...cur.repayments,
          Repayment(
            id: _uuid.v4(),
            amount: part,
            at: DateTime.now(),
            via: 'Munim payment link',
          ),
        ],
        state: UdhaarState.partPaid,
        lastContactedAt: DateTime.now(),
        remindersSentThisWeek: cur.remindersSentThisWeek + 1,
      );
    } else if (outcome.contains('Promised')) {
      _customers[i] = cur.copyWith(
        state: UdhaarState.promised,
        promiseDate: DateTime.now().add(const Duration(days: 2)),
        lastContactedAt: DateTime.now(),
        remindersSentThisWeek: cur.remindersSentThisWeek + 1,
      );
    } else {
      _customers[i] = cur.copyWith(
        lastContactedAt: DateTime.now(),
        remindersSentThisWeek: cur.remindersSentThisWeek + 1,
      );
    }
    notifyListeners();
  }

  // ───────────────────────── Khata mutations ─────────────────────────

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

  /// Creates a real order on the Paytm gateway (staging when configured,
  /// local sandbox otherwise) and records it as a transaction.
  Future<GatewayResult> createPaytmOrder({
    required double amount,
    String? payerName,
    String? note,
  }) async {
    final orderId = gateway.newOrderId();
    final res = await gateway.initiateTransaction(
      amount: amount,
      orderId: orderId,
      note: note,
    );

    if (res.ok) {
      final t = Txn(
        id: orderId,
        payerName: payerName ?? 'QR Customer',
        payerVpa: 'customer@paytm',
        amount: amount,
        at: DateTime.now(),
        method: PayMethod.upi,
        status: TxnStatus.success,
        rrn: res.txnId ?? '${400000000000 + Random().nextInt(99999999)}',
        settled: false,
        note: note,
      );
      _txns.insert(0, t);
      _dayStats = MockData.dayStats(_txns);
      _persist(() => _db.insertTxn(t,
          source: res.simulated ? 'sandbox' : 'paytm', orderId: orderId));
      notifyListeners();

      if (_merchant.soundboxActive) {
        unawaited(voice.speak(
          'Paytm par ${amount.round()} rupaye prapt hue.',
          language: 'Hindi',
        ));
      }
    }
    return res;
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
