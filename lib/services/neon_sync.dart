import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';

/// Shared Postgres on Neon, reached over Neon's SQL-over-HTTPS endpoint.
///
/// Why HTTP and not a Postgres driver: the same code then runs on Android and
/// on the web build, where raw TCP is not available at all. Neon's Data API
/// (PostgREST) was the first choice, but it requires a JWT from a configured
/// auth provider and this prototype has no login to issue one.
///
/// The rule this class follows, the same one PaytmGateway and GrokService
/// follow: **it must never be able to break the app.** SQLite stays the local
/// store and the source of truth for what is on screen; Neon is a mirror.
/// Every method swallows its failures, records them in [lastError], and
/// returns something the caller can ignore. A dead venue wifi costs you the
/// shared book, not the demo.
class NeonSync {
  NeonSync._();
  static final NeonSync instance = NeonSync._();

  /// Pushed and pulled in dependency order, so a foreign key never points at
  /// a row that has not arrived yet.
  static const tables = <String>[
    'customers',
    'udhaar_entries',
    'repayments',
    'txns',
    'settlements',
    'settlement_lines',
    'agent_actions',
    'khata_requests',
  ];

  /// `settlement_lines` has a generated BIGSERIAL id, so there is no stable
  /// key from the app to upsert against. It is replaced wholesale instead.
  static const _generatedIdTables = {'settlement_lines'};

  /// Columns stored as BIGINT. Neon sends int8 as a *string* so no precision
  /// is lost in JSON, while int4 and float8 arrive as numbers — so these are
  /// the only ones needing coercion, and getting it wrong would blow up every
  /// DateTime.fromMillisecondsSinceEpoch on the way back in. Named rather than
  /// sniffed, because `phone` is digits too and must stay a String.
  static const _bigIntCols = <String>{
    'at',
    'dueDate',
    'promiseDate',
    'lastContactedAt',
    'cycleDate',
    'creditedAt',
    'scheduledFor',
    'createdAt',
    'resolvedAt',
  };

  static const _timeout = Duration(seconds: 15);

  String? _lastError;
  DateTime? _lastSyncAt;
  bool _busy = false;

  /// Why the last call failed, shown in Developer settings. Null when the last
  /// call succeeded.
  String? get lastError => _lastError;
  DateTime? get lastSyncAt => _lastSyncAt;
  bool get busy => _busy;

  AppConfig get _cfg => AppConfig.instance;
  bool get live => _cfg.neonLive;

  // ───────────────────────────── transport ─────────────────────────────

  /// One SQL statement with bound parameters. Neon returns `{fields, rows}`.
  Future<List<Map<String, dynamic>>> _sql(
    String query, [
    List<Object?> params = const [],
  ]) async {
    final host = _cfg.neonHost;
    if (host.isEmpty) throw const _NeonOff();

    final r = await http
        .post(
          Uri.parse('https://$host/sql'),
          headers: {
            'Content-Type': 'application/json',
            'Neon-Connection-String': _cfg.neonConnUri,
            // Ask for text form for every type, so we parse numbers ourselves
            // rather than depending on Neon's JSON type coercion.
            'Neon-Raw-Text-Output': 'false',
          },
          body: jsonEncode({'query': query, 'params': params}),
        )
        .timeout(_timeout);

    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw _NeonError(_describe(r));
    }
    final body = jsonDecode(r.body);
    if (body is Map && body['rows'] is List) {
      return (body['rows'] as List).whereType<Map<String, dynamic>>().toList();
    }
    return const [];
  }

  /// Several statements in one round trip, inside a single transaction, so a
  /// half-applied snapshot is not a state the database can end up in.
  Future<void> _batch(List<({String q, List<Object?> p})> stmts) async {
    final host = _cfg.neonHost;
    if (host.isEmpty) throw const _NeonOff();
    if (stmts.isEmpty) return;

    final r = await http
        .post(
          Uri.parse('https://$host/sql'),
          headers: {
            'Content-Type': 'application/json',
            'Neon-Connection-String': _cfg.neonConnUri,
            'Neon-Batch-Isolation-Level': 'ReadCommitted',
          },
          body: jsonEncode({
            'queries': [
              for (final s in stmts) {'query': s.q, 'params': s.p},
            ],
          }),
        )
        .timeout(_timeout);

    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw _NeonError(_describe(r));
    }
  }

  // ───────────────────────────── operations ────────────────────────────

  /// Can we reach the database, and will it answer? Behind the "Test
  /// connection" button, so a broken setup surfaces before a demo rather than
  /// during one.
  Future<NeonResult> ping() async {
    if (!live) return NeonResult.off();
    return _guard(() async {
      final rows = await _sql(
        'select current_database() as db, '
        '(select count(*) from customers where "merchantId" = \$1) as mine',
        [_cfg.merchantId],
      );
      final db = rows.isEmpty ? '?' : rows.first['db'];
      final mine = rows.isEmpty ? 0 : _int(rows.first['mine']);
      return NeonResult.ok('Connected to $db · $mine customer(s) in your book');
    });
  }

  /// Upsert [rows] into [table], keyed on `id`, so pushing the same row twice
  /// is harmless and the app never has to track what it has already sent.
  Future<NeonResult> push(
    String table,
    List<Map<String, Object?>> rows,
  ) async {
    if (!live) return NeonResult.off();
    if (rows.isEmpty) return NeonResult.ok('nothing to send');
    return _guard(() async {
      await _batch(_upsertStatements(table, rows));
      _lastSyncAt = DateTime.now();
      return NeonResult.ok('${rows.length} row(s) → $table');
    });
  }

  /// Build one statement per row. Per-row rather than one multi-row VALUES
  /// list because the rows in a batch can carry different keys — a nullable
  /// column omitted on one row and present on another would otherwise shift
  /// every later placeholder.
  List<({String q, List<Object?> p})> _upsertStatements(
    String table,
    List<Map<String, Object?>> rows,
  ) {
    final out = <({String q, List<Object?> p})>[];

    if (_generatedIdTables.contains(table)) {
      // No stable key: replace this merchant's rows outright.
      out.add((
        q: 'delete from $table where "merchantId" = \$1',
        p: [_cfg.merchantId],
      ));
    }

    for (final row in rows) {
      final stamped = {...row, 'merchantId': _cfg.merchantId}
        ..removeWhere((k, v) => _generatedIdTables.contains(table) && k == 'id');

      final cols = stamped.keys.toList();
      final quoted = cols.map((c) => '"$c"').join(', ');
      final holders = [for (var i = 1; i <= cols.length; i++) '\$$i'].join(', ');
      final values = cols.map((c) => stamped[c]).toList();

      if (_generatedIdTables.contains(table)) {
        out.add((q: 'insert into $table ($quoted) values ($holders)', p: values));
      } else {
        // Everything but the primary key is refreshed on conflict, so an edit
        // made on one phone overwrites the stale copy on another.
        final updates = cols
            .where((c) => c != 'id')
            .map((c) => '"$c" = excluded."$c"')
            .join(', ');
        out.add((
          q: 'insert into $table ($quoted) values ($holders) '
              'on conflict (id) do update set $updates',
          p: values,
        ));
      }
    }
    return out;
  }

  /// Read back every row this merchant owns from [table].
  Future<List<Map<String, dynamic>>> pull(String table) async {
    if (!live) return const [];
    try {
      final rows = await _sql(
        'select * from $table where "merchantId" = \$1',
        [_cfg.merchantId],
      );
      return rows.map(_normalise).toList();
    } catch (e) {
      _note(e);
      return const [];
    }
  }

  /// Make a Neon row look exactly like the sqflite row the models already
  /// parse, so MunimDb's existing mappers work unchanged on either source.
  static Map<String, dynamic> _normalise(Map<String, dynamic> row) {
    final out = <String, dynamic>{};
    for (final e in row.entries) {
      out[e.key] = _bigIntCols.contains(e.key) && e.value is String
          ? int.tryParse(e.value as String)
          : e.value;
    }
    return out;
  }

  /// Row counts per table — the cheap read behind the status panel, and the
  /// fastest way to show a judge the data really is in the cloud.
  Future<Map<String, int>> counts() async {
    if (!live) return const {};
    try {
      final union = tables
          .map((t) =>
              "select '$t' as t, count(*) as n from $t where \"merchantId\" = \$1")
          .join(' union all ');
      final rows = await _sql(union, [_cfg.merchantId]);
      return {
        for (final r in rows) (r['t'] as String): _int(r['n']),
      };
    } catch (e) {
      _note(e);
      return const {};
    }
  }

  /// Push a whole snapshot in dependency order, returning one line per table
  /// so Developer settings can show exactly what happened.
  Future<List<String>> pushSnapshot(
    Map<String, List<Map<String, Object?>>> byTable,
  ) async {
    if (!live) return const ['Cloud sync is off'];
    _busy = true;
    final log = <String>[];
    try {
      for (final t in tables) {
        final rows = byTable[t];
        if (rows == null || rows.isEmpty) continue;
        final res = await push(t, rows);
        log.add('${res.ok ? "ok " : "err"}  $t — ${res.message}');
        // Carry on after a failure: a partial mirror beats an empty one, and
        // the log says which table was the problem.
      }
      if (log.isEmpty) log.add('Nothing local to send yet');
    } finally {
      _busy = false;
    }
    return log;
  }

  /// Delete every row belonging to this merchant, so a demo book somebody has
  /// scribbled in can be reset. Reverse order to respect foreign keys.
  Future<NeonResult> wipeMine() async {
    if (!live) return NeonResult.off();
    return _guard(() async {
      await _batch([
        for (final t in tables.reversed)
          (q: 'delete from $t where "merchantId" = \$1', p: [_cfg.merchantId]),
      ]);
      return NeonResult.ok('Cleared "${_cfg.merchantId}" from Neon');
    });
  }

  // ───────────────────────────── plumbing ──────────────────────────────

  /// Runs [body], turning anything thrown into a failed result. Nothing in
  /// this class is allowed to propagate an exception to the UI.
  Future<NeonResult> _guard(Future<NeonResult> Function() body) async {
    try {
      final r = await body();
      if (r.ok) _lastError = null;
      return r;
    } catch (e) {
      return NeonResult.fail(_note(e));
    }
  }

  String _note(Object e) {
    final msg = switch (e) {
      _NeonOff() => 'No connection string configured',
      _NeonError(:final message) => message,
      TimeoutException() =>
        'Timed out after ${_timeout.inSeconds}s — check the network',
      _ => e.toString().replaceFirst('Exception: ', ''),
    };
    _lastError = msg;
    debugPrint('NeonSync: $msg');
    return msg;
  }

  /// Neon returns JSON errors carrying the Postgres message, which is far more
  /// actionable than a status code on its own.
  String _describe(http.Response r) {
    var detail = r.body.trim();
    try {
      final j = jsonDecode(r.body);
      if (j is Map) {
        detail = [j['message'], j['detail'], j['hint']]
            .whereType<String>()
            .where((s) => s.isNotEmpty)
            .join(' — ');
      }
    } catch (_) {
      // Not JSON; the raw body is the best available.
    }
    if (detail.length > 240) detail = '${detail.substring(0, 240)}…';
    return 'HTTP ${r.statusCode}${detail.isEmpty ? '' : ': $detail'}';
  }

  /// Postgres `count(*)` is int8, which Neon sends as a string to avoid
  /// precision loss in JSON.
  static int _int(Object? v) => switch (v) {
        int v => v,
        num v => v.toInt(),
        String v => int.tryParse(v) ?? 0,
        _ => 0,
      };
}

/// A result that is safe to ignore. [disabled] separates "sync is off", which
/// is a normal state, from a real failure.
class NeonResult {
  const NeonResult(this.ok, this.message, {this.disabled = false});

  factory NeonResult.ok(String m) => NeonResult(true, m);
  factory NeonResult.fail(String m) => NeonResult(false, m);
  factory NeonResult.off() =>
      const NeonResult(false, 'Cloud sync is off', disabled: true);

  final bool ok;
  final String message;
  final bool disabled;
}

class _NeonOff implements Exception {
  const _NeonOff();
}

class _NeonError implements Exception {
  const _NeonError(this.message);
  final String message;
}
