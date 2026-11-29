import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../services/api_client.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';

/// Where the merchant points the app at a backend and pastes live credentials.
///
/// Values live in SharedPreferences rather than in the binary, so the same APK
/// can be handed to a judge, have a URL and key pasted in, and go live on the
/// spot — no rebuild, and no secrets committed to the repo.
///
/// Nothing here holds a database password. The app talks to the backend; the
/// backend holds Postgres.
class DevSettingsScreen extends StatefulWidget {
  const DevSettingsScreen({super.key});

  @override
  State<DevSettingsScreen> createState() => _DevSettingsScreenState();
}

class _DevSettingsScreenState extends State<DevSettingsScreen> {
  final _cfg = AppConfig.instance;

  late final _apiUrl = TextEditingController(text: _cfg.apiUrl);
  late final _apiKey = TextEditingController(text: _cfg.apiKey);
  late final _vpa = TextEditingController(text: _cfg.upiVpa);

  bool _showApiKey = false;
  bool _testingApi = false;
  String? _apiResult;
  bool _apiOk = false;

  /// Which contract endpoints answered, for the readiness list. The backend is
  /// being built to the contract, so knowing *which* parts exist yet is the
  /// most useful thing this screen can tell either side.
  Map<String, String>? _probe;

  @override
  void dispose() {
    for (final c in [_apiUrl, _apiKey, _vpa]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppConfig>();
    final app = context.watch<AppState>();

    return Scaffold(
      appBar: AppBar(title: const Text('Developer settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 36),
        children: [
          _StatusBanner(cfg: _cfg, app: app),
          const SizedBox(height: 20),

          // ── Backend ──
          _section(
            'Munim backend',
            'The app reads and writes everything through this server — the '
                'khata, approvals, calls and the agent. Without it the app '
                'falls back to the demo book stored on this device.',
            Icons.dns_rounded,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _apiUrl,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Backend URL',
              hintText: 'https://munim-api.onrender.com',
              helperText: 'No trailing slash needed',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _apiKey,
            obscureText: !_showApiKey,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'API key',
              helperText: 'Sent as the ${AppConfig.apiKeyHeader} header',
              suffixIcon: IconButton(
                icon: Icon(
                  _showApiKey
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                  size: 19,
                ),
                onPressed: () => setState(() => _showApiKey = !_showApiKey),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _testingApi ? null : _saveApi,
                  icon: const Icon(Icons.save_rounded, size: 18),
                  label: const Text('Save'),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _testingApi ? null : _testApi,
                  icon: _testingApi
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(Colors.white),
                          ),
                        )
                      : const Icon(Icons.bolt_rounded, size: 18),
                  label: const Text('Save & test'),
                ),
              ),
            ],
          ),
          if (_apiResult != null) ...[
            const SizedBox(height: 12),
            _result(_apiResult!, _apiOk),
          ],
          if (_probe != null) ...[
            const SizedBox(height: 12),
            _probePanel(),
          ],

          const SizedBox(height: 28),
          const Divider(),
          const SizedBox(height: 20),

          // ── UPI ──
          _section(
            'Merchant UPI handle',
            'The VPA encoded into your payment QR. Set this to your own UPI ID '
                'to make the code actually payable from any UPI app.',
            Icons.qr_code_2_rounded,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _vpa,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'UPI ID',
              hintText: 'yourname@paytm',
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () async {
              await _cfg.setUpiVpa(_vpa.text.trim());
              if (mounted) _toast('UPI handle saved');
            },
            icon: const Icon(Icons.save_rounded, size: 18),
            label: const Text('Save UPI handle'),
          ),

          const SizedBox(height: 30),
          TextButton.icon(
            onPressed: _confirmClear,
            icon: const Icon(Icons.delete_outline_rounded,
                size: 18, color: AppColors.danger),
            label: const Text(
              'Clear all saved settings',
              style: TextStyle(color: AppColors.danger),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.warnTint,
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.shield_outlined, size: 18, color: AppColors.warn),
                SizedBox(width: 11),
                Expanded(
                  child: Text(
                    'Only the backend URL, its API key and your UPI handle are '
                    'stored on this device. Payments, calls, WhatsApp and '
                    'speech all run on the backend, so no third-party '
                    'credential ships inside the app — a key in an APK is a '
                    'key anyone who receives the file can extract.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFF7A5200),
                      height: 1.55,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── backend actions ──

  Future<void> _saveApi() async {
    await _cfg.setApi(url: _apiUrl.text.trim(), key: _apiKey.text.trim());
    if (!mounted) return;
    await context.read<AppState>().reconnect();
    if (mounted) _toast('Backend saved');
  }

  Future<void> _testApi() async {
    final app = context.read<AppState>();
    await _cfg.setApi(url: _apiUrl.text.trim(), key: _apiKey.text.trim());
    setState(() {
      _testingApi = true;
      _apiResult = null;
      _probe = null;
    });

    final api = ApiClient.instance;
    final health = await api.health();

    Map<String, String>? probe;
    if (health.ok) {
      // Touch each section the app depends on, so both sides can see what is
      // built. A 404 here is information, not a crash.
      probe = {
        'GET /api/shop': _verdict(await api.shop()),
        'GET /api/dashboard': _verdict(await api.dashboard()),
        'GET /api/customers': _verdict(await api.customers()),
        'GET /api/khata/requests': _verdict(await api.khataRequests()),
        'GET /api/queue': _verdict(await api.queue()),
        'GET /api/calls': _verdict(await api.calls()),
        'GET /api/requests': _verdict(await api.requests()),
        'GET /api/forecast': _verdict(await api.forecast()),
        'GET /api/events': _verdict(await api.events(after: -1)),
        'GET /api/payments': _verdict(await api.payments()),
        'GET /api/status': _verdict(await api.status()),
      };
      await app.reconnect();
    }

    if (!mounted) return;
    setState(() {
      _testingApi = false;
      _apiOk = health.ok;
      _apiResult = health.ok
          ? 'Reachable · status "${health.value}"'
          : (health.error ?? 'Unreachable');
      _probe = probe;
    });
  }

  static String _verdict(ApiResult<Object?> r) =>
      r.ok ? 'ok' : (r.error ?? 'failed');

  Widget _probePanel() => Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: AppColors.skyTint,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Endpoints answering',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 8),
            for (final e in _probe!.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      e.value == 'ok'
                          ? Icons.check_circle_rounded
                          : Icons.remove_circle_outline_rounded,
                      size: 14,
                      color: e.value == 'ok'
                          ? AppColors.success
                          : AppColors.inkFaint,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        e.key,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    if (e.value != 'ok')
                      Flexible(
                        child: Text(
                          e.value,
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.inkSoft,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      );

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Clear all saved settings?'),
        content: const Text(
          'Removes the backend URL, API key and UPI handle from this device. '
          'The app falls back to the offline demo book.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final app = context.read<AppState>();
    await _cfg.clearAll();
    app.stopEventPolling();
    if (!mounted) return;
    setState(() {
      _apiUrl.text = '';
      _apiKey.text = '';
      _vpa.text = '';
      _apiResult = null;
      _probe = null;
    });
    _toast('Cleared');
  }

  // ── shared bits ──

  Widget _section(String title, String blurb, IconData icon) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: AppColors.skyTint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: AppColors.navy),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  blurb,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.inkSoft,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      );

  Widget _result(String msg, bool ok) => Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: ok ? AppColors.successTint : AppColors.dangerTint,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
              size: 18,
              color: ok ? AppColors.success : AppColors.danger,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                msg,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                  color: ok ? AppColors.success : AppColors.danger,
                ),
              ),
            ),
          ],
        ),
      );

  void _toast(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));
}

class _StatusBanner extends StatelessWidget {
  final AppConfig cfg;
  final AppState app;
  const _StatusBanner({required this.cfg, required this.app});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppColors.munimGradient,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Running in ${cfg.modeLabel} mode',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          _row(
            'Backend',
            app.apiReady,
            cfg.apiLive
                ? (app.apiReady ? Uri.parse(cfg.apiUrl).host : 'not answering')
                : 'offline book',
          ),
          const SizedBox(height: 7),
          _row('Munim agent', cfg.apiLive,
              cfg.apiLive ? 'backend assistant' : 'on-device brain'),
          if (app.apiNote != null) ...[
            const SizedBox(height: 11),
            Text(
              app.apiNote!,
              style: TextStyle(
                color: Colors.white.withValues(alpha: .9),
                fontSize: 11.5,
                height: 1.45,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            'Every feature works in either mode. The app always labels which '
            'one it used, so a demo never implies a live call it did not make.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: .82),
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, bool live, String detail) => Row(
        children: [
          Icon(
            live ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            size: 16,
            color: live ? AppColors.gold : Colors.white54,
          ),
          const SizedBox(width: 9),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              detail,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: .85),
                fontSize: 11.5,
              ),
            ),
          ),
        ],
      );
}
