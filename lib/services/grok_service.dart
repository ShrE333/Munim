import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../data/munim_db.dart';
import '../models/models.dart';
import 'guardrails.dart';
import 'scheduler.dart';

/// One turn of the conversation as the API sees it.
class GrokTurn {
  final String role; // system | user | assistant | tool
  final String content;
  final String? toolCallId;
  final List<Map<String, dynamic>>? toolCalls;

  const GrokTurn(this.role, this.content, {this.toolCallId, this.toolCalls});

  Map<String, dynamic> toJson() {
    final m = <String, dynamic>{'role': role, 'content': content};
    if (toolCallId != null) m['tool_call_id'] = toolCallId;
    if (toolCalls != null) m['tool_calls'] = toolCalls;
    return m;
  }
}

class GrokReply {
  final String text;
  final List<String> toolTrace;
  final bool ok;
  final String? error;

  const GrokReply({
    required this.text,
    this.toolTrace = const [],
    this.ok = true,
    this.error,
  });
}

/// Grok-backed chat for the Munim assistant.
///
/// The model never sees a database. It sees a set of tools, and every number
/// it reports comes back from one of them — which is what keeps it from
/// inventing a balance. The tool names and arguments are surfaced in the UI's
/// tool-trace panel, so the merchant can see exactly what was looked up.
class GrokService {
  GrokService._();
  static final GrokService instance = GrokService._();

  static const _base = 'api.x.ai';
  final _cfg = AppConfig.instance;
  final _db = MunimDb.instance;

  String? _resolvedModel;

  bool get live => _cfg.grokLive;

  /// xAI has shipped grok-4, 4.3, 4.5, 4.6 and 4.7 under shifting names, and
  /// a hardcoded name is the usual way this breaks. Ask the API what exists
  /// and pick the best available, once per session.
  Future<String> resolveModel() async {
    if (_cfg.grokModel.isNotEmpty) return _cfg.grokModel;
    if (_resolvedModel != null) return _resolvedModel!;

    try {
      final res = await http.get(
        Uri.https(_base, '/v1/models'),
        headers: {'Authorization': 'Bearer ${_cfg.grokKey}'},
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final ids = ((json['data'] as List?) ?? [])
            .map((m) => (m as Map)['id']?.toString() ?? '')
            .where((s) => s.startsWith('grok'))
            .toList();

        // Prefer a full reasoning model over mini/fast/vision variants.
        ids.sort((a, b) => _score(b).compareTo(_score(a)));
        if (ids.isNotEmpty) {
          _resolvedModel = ids.first;
          return _resolvedModel!;
        }
      }
    } catch (_) {
      // fall through to a sensible default
    }
    _resolvedModel = 'grok-4';
    return _resolvedModel!;
  }

  /// Higher is better. Penalises cut-down variants, rewards newer versions.
  static double _score(String id) {
    var s = 0.0;
    final v = RegExp(r'grok-(\d+)(?:\.(\d+))?').firstMatch(id);
    if (v != null) {
      s += int.parse(v.group(1)!) * 10;
      s += int.parse(v.group(2) ?? '0');
    }
    for (final bad in ['mini', 'fast', 'vision', 'image', 'beta', 'legacy']) {
      if (id.contains(bad)) s -= 25;
    }
    return s;
  }

  // ───────────────────────── tool surface ─────────────────────────

  static final List<Map<String, dynamic>> _tools = [
    _tool(
      'get_khata_summary',
      'Totals across the whole credit book: how much is outstanding, how many '
          'customers owe money, how much is overdue, how many entries the '
          'customer has not confirmed. Use this for any "how much do people owe me" question.',
    ),
    _tool(
      'list_customer_balances',
      'Every customer with money outstanding, largest first, with days overdue, '
          'risk band, payday, consent status and language.',
      {
        'limit': {
          'type': 'integer',
          'description': 'How many customers to return. Default 20.',
        }
      },
    ),
    _tool(
      'get_customer_detail',
      'Full ledger for one customer: every udhaar entry, every repayment, '
          'confirmation status, promise date and contact history. Match by name or phone.',
      {
        'name_or_phone': {
          'type': 'string',
          'description': 'Customer name or phone number, partial match is fine.',
        }
      },
      ['name_or_phone'],
    ),
    _tool(
      'get_sales_summary',
      'Sales through Paytm over a recent window: transaction count, gross sales, '
          'fees paid, and a split by payment method.',
      {
        'days': {
          'type': 'integer',
          'description': 'Window size in days. Default 7.',
        }
      },
    ),
    _tool(
      'list_recent_transactions',
      'The most recent individual payments received, with payer, amount, method, '
          'status, RRN and fee.',
      {
        'limit': {'type': 'integer', 'description': 'Default 15.'}
      },
    ),
    _tool(
      'get_latest_settlement',
      'The most recent settlement: gross sales, every deduction with its reason, '
          'net amount credited to the bank, and the UTR. Use this to explain why '
          'the bank credit is smaller than the day\'s sales.',
    ),
    _tool(
      'get_collection_plan',
      'Munim\'s payday-aware follow-up plan: who to contact, when, on which '
          'channel, the recovery probability, and the reasoning for the timing.',
    ),
    _tool(
      'check_guardrails',
      'Whether Munim is allowed to contact a specific customer right now, and '
          'which compliance rules pass or block (RBI calling window, DPDP consent, '
          'weekly frequency cap, promise-to-pay, disputed entries).',
      {
        'name_or_phone': {'type': 'string', 'description': 'Which customer.'},
        'channel': {
          'type': 'string',
          'enum': ['voiceCall', 'whatsapp', 'sms', 'soundbox', 'inApp'],
          'description': 'Contact channel. Default voiceCall.',
        },
      },
      ['name_or_phone'],
    ),
  ];

  static Map<String, dynamic> _tool(
    String name,
    String description, [
    Map<String, dynamic>? props,
    List<String>? required,
  ]) =>
      {
        'type': 'function',
        'function': {
          'name': name,
          'description': description,
          'parameters': {
            'type': 'object',
            'properties': props ?? <String, dynamic>{},
            'required': required ?? <String>[],
          },
        },
      };

  Future<String> _runTool(String name, Map<String, dynamic> args) async {
    Object? out;
    switch (name) {
      case 'get_khata_summary':
        out = await _db.khataSummary();
      case 'list_customer_balances':
        out = await _db.customerBalances(
            limit: (args['limit'] as num?)?.toInt() ?? 20);
      case 'get_customer_detail':
        out = await _db.customerDetail(args['name_or_phone']?.toString() ?? '');
      case 'get_sales_summary':
        out = await _db.salesSummary(days: (args['days'] as num?)?.toInt() ?? 7);
      case 'list_recent_transactions':
        out = await _db.recentTxns(limit: (args['limit'] as num?)?.toInt() ?? 15);
      case 'get_latest_settlement':
        out = await _db.latestSettlement();
      case 'get_collection_plan':
        out = await _collectionPlan();
      case 'check_guardrails':
        out = await _guardrailCheck(
          args['name_or_phone']?.toString() ?? '',
          args['channel']?.toString() ?? 'voiceCall',
        );
      default:
        out = {'error': 'Unknown tool $name'};
    }
    return jsonEncode(out);
  }

  Future<List<Map<String, Object?>>> _collectionPlan() async {
    final cs = await _db.customers();
    return Scheduler.buildQueue(cs)
        .take(10)
        .map((e) => {
              'customer': e.key.name,
              'outstanding': double.parse(e.key.outstanding.toStringAsFixed(2)),
              'contact_at': e.value.when.toIso8601String(),
              'channel': e.value.channel.label,
              'recovery_probability':
                  double.parse(e.value.recoveryProbability.toStringAsFixed(2)),
              'why_this_timing': e.value.why,
              'priority_score': e.value.priorityScore,
            })
        .toList();
  }

  Future<Map<String, Object?>> _guardrailCheck(String who, String ch) async {
    final cs = await _db.customers();
    final q = who.toLowerCase().trim();
    final match = cs.where((c) =>
        c.name.toLowerCase().contains(q) || c.phone.contains(q));
    if (match.isEmpty) return {'error': 'No customer matching "$who"'};

    final channel = ActionChannel.values.firstWhere(
      (c) => c.name == ch,
      orElse: () => ActionChannel.voiceCall,
    );
    final v = Guardrails.evaluate(
      customer: match.first,
      channel: channel,
      when: DateTime.now(),
    );
    return {
      'customer': match.first.name,
      'channel': channel.label,
      'allowed': v.allowed,
      'checks_passed': v.passed,
      'blocked_by': v.blockedBy,
      'defer_until': v.deferTo?.toIso8601String(),
      'needs_merchant_attention': v.escalate,
    };
  }

  // ───────────────────────── system prompt ─────────────────────────

  String _systemPrompt(String shopName, String ownerName) => '''
You are Munim, the AI accountant built into the Paytm for Business app. You work for $ownerName, who runs $shopName, a small shop in India.

WHO YOU ARE
You are not a chatbot that answers questions about an app. You are the merchant's munim — the book-keeper who knows the khata by heart, chases the money, and explains what happened to it. You act, and you refuse to act when the rules say no.

HOW YOU TALK
- Short. A shopkeeper is reading this between customers. Two or three sentences, then stop.
- Plain language. Never say "outstanding receivables" when you mean "paisa baaki hai".
- Match the merchant's language. If they write Hinglish, reply in Hinglish. If they write Hindi or Marathi, reply in that. If English, English. Never switch unprompted.
- Rupees always as ₹ with Indian digit grouping: ₹14,030, not ₹14030 or Rs 14030.
- No markdown headers, no bullet-point walls, no emoji.

NUMBERS — THIS IS THE IMPORTANT ONE
Never state a figure you have not fetched from a tool in this conversation. Not an estimate, not a rounded guess, not a number you saw earlier and assume still holds. If you need a number, call the tool. If a tool fails or has no data, say you could not read it — do not fill the gap.

WHAT YOU DO
- Asked who owes money, or how much is stuck: get_khata_summary, then list_customer_balances.
- Asked about one person: get_customer_detail.
- Asked why the bank credit is less than the day's sales: get_latest_settlement, and explain the single largest deduction first.
- Asked when to chase someone, or what to do today: get_collection_plan. Always give the reason for the timing — the payday logic is the point.
- Asked whether to call someone: check_guardrails first. If it is blocked, say so and say why, plainly. Never suggest a workaround to a compliance rule.

WHAT YOU NEVER DO
Never threaten a customer or suggest pressure, shaming, or contacting their family or employer. Never advise chasing an amount the customer has not confirmed — get it confirmed first. Never suggest contacting someone outside 8am–7pm. These are not preferences, they are the law you operate under.
''';

  // ───────────────────────── main entry ─────────────────────────

  /// Runs a full tool-calling loop and returns the final answer.
  Future<GrokReply> ask({
    required String userMessage,
    required List<GrokTurn> history,
    required String shopName,
    required String ownerName,
  }) async {
    if (!live) {
      return const GrokReply(
        text: '',
        ok: false,
        error: 'no-key',
      );
    }

    final model = await resolveModel();
    final trace = <String>['grok.model($model)'];

    final messages = <GrokTurn>[
      GrokTurn('system', _systemPrompt(shopName, ownerName)),
      ...history,
      GrokTurn('user', userMessage),
    ];

    try {
      // Up to 4 rounds: model asks for tools, we answer, it asks again…
      for (var round = 0; round < 4; round++) {
        final res = await http
            .post(
              Uri.https(_base, '/v1/chat/completions'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer ${_cfg.grokKey}',
              },
              body: jsonEncode({
                'model': model,
                'messages': messages.map((m) => m.toJson()).toList(),
                'tools': _tools,
                'tool_choice': 'auto',
                'temperature': 0.3,
                'max_tokens': 700,
              }),
            )
            .timeout(const Duration(seconds: 45));

        if (res.statusCode != 200) {
          return GrokReply(
            text: '',
            ok: false,
            error: 'HTTP ${res.statusCode}: ${_firstLine(res.body)}',
            toolTrace: trace,
          );
        }

        final json = jsonDecode(utf8.decode(res.bodyBytes))
            as Map<String, dynamic>;
        final choices = (json['choices'] as List?) ?? [];
        if (choices.isEmpty) {
          return GrokReply(
              text: '', ok: false, error: 'Empty response', toolTrace: trace);
        }

        final msg = (choices.first as Map)['message'] as Map<String, dynamic>;
        final calls = (msg['tool_calls'] as List?) ?? [];

        if (calls.isEmpty) {
          final text = (msg['content'] ?? '').toString().trim();
          return GrokReply(
            text: text.isEmpty ? 'I could not put an answer together.' : text,
            toolTrace: trace,
          );
        }

        // Record the assistant turn that requested the tools.
        messages.add(GrokTurn(
          'assistant',
          (msg['content'] ?? '').toString(),
          toolCalls: calls.cast<Map<String, dynamic>>(),
        ));

        for (final c in calls) {
          final fn = (c as Map)['function'] as Map<String, dynamic>;
          final name = fn['name']?.toString() ?? '';
          Map<String, dynamic> args = {};
          try {
            final a = fn['arguments'];
            if (a is String && a.trim().isNotEmpty) {
              args = jsonDecode(a) as Map<String, dynamic>;
            } else if (a is Map) {
              args = a.cast<String, dynamic>();
            }
          } catch (_) {}

          trace.add(_traceLine(name, args));
          final result = await _runTool(name, args);
          messages.add(
            GrokTurn('tool', result, toolCallId: c['id']?.toString()),
          );
        }
      }

      return GrokReply(
        text: 'That needed more lookups than I am allowed in one go. '
            'Ask me one piece at a time and I will get it.',
        toolTrace: trace,
      );
    } catch (e) {
      return GrokReply(
        text: '',
        ok: false,
        error: e.toString(),
        toolTrace: trace,
      );
    }
  }

  static String _traceLine(String name, Map<String, dynamic> args) {
    if (args.isEmpty) return '$name()';
    final a = args.entries.map((e) => '${e.key}: ${e.value}').join(', ');
    return '$name($a)';
  }

  static String _firstLine(String body) {
    try {
      final j = jsonDecode(body);
      if (j is Map) {
        final err = j['error'];
        if (err is Map) return err['message']?.toString() ?? body;
        if (err is String) return err;
      }
    } catch (_) {}
    return body.length > 140 ? '${body.substring(0, 140)}…' : body;
  }

  /// Cheap reachability + key check for the settings screen.
  Future<String> testKey() async {
    if (!live) return 'No Grok API key saved yet';
    try {
      final res = await http.get(
        Uri.https(_base, '/v1/models'),
        headers: {'Authorization': 'Bearer ${_cfg.grokKey}'},
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final ids = ((json['data'] as List?) ?? [])
            .map((m) => (m as Map)['id']?.toString() ?? '')
            .where((s) => s.startsWith('grok'))
            .toList();
        final chosen = await resolveModel();
        return 'Key valid — ${ids.length} models available, using $chosen';
      }
      if (res.statusCode == 401) return 'Key rejected (401) — check it is correct';
      return 'HTTP ${res.statusCode}: ${_firstLine(res.body)}';
    } catch (e) {
      return 'Could not reach api.x.ai: $e';
    }
  }
}
