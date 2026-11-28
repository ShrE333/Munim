import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../services/grok_service.dart';
import '../services/neon_sync.dart';
import '../services/paytm_gateway.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';

/// Where the merchant pastes live API credentials.
///
/// Keys live in SharedPreferences rather than in the binary, so the same APK
/// can be handed to a judge, have a key pasted in, and go live on the spot —
/// no rebuild, and no secrets committed to the repo.
class DevSettingsScreen extends StatefulWidget {
  const DevSettingsScreen({super.key});

  @override
  State<DevSettingsScreen> createState() => _DevSettingsScreenState();
}

class _DevSettingsScreenState extends State<DevSettingsScreen> {
  final _cfg = AppConfig.instance;

  late final _mid = TextEditingController(text: _cfg.paytmMid);
  late final _key = TextEditingController(text: _cfg.paytmKey);
  late final _grok = TextEditingController(text: _cfg.grokKey);
  late final _model = TextEditingController(text: _cfg.grokModel);
  late final _vpa = TextEditingController(text: _cfg.upiVpa);
  late final _conn = TextEditingController(text: _cfg.neonConnUri);
  late final _merchant = TextEditingController(text: _cfg.merchantId);
  late String _host = _cfg.paytmHost;

  bool _showKey = false;
  bool _showGrok = false;
  bool _showConn = false;
  bool _testingPaytm = false;
  bool _testingGrok = false;
  bool _busyNeon = false;
  String? _paytmResult;
  bool _paytmOk = false;
  String? _grokResult;
  String? _neonResult;
  bool _neonOk = false;
  Map<String, int> _counts = const {};

  @override
  void dispose() {
    for (final c in [_mid, _key, _grok, _model, _vpa, _conn, _merchant]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppConfig>();

    return Scaffold(
      appBar: AppBar(title: const Text('Developer settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 36),
        children: [
          _StatusBanner(cfg: _cfg),
          const SizedBox(height: 20),

          // ── Paytm ──
          _section(
            'Paytm Payment Gateway',
            'Creates real orders on Paytm staging. Your staging MID and key '
                'come from the Paytm Business dashboard — they are different '
                'from your production ones.',
            Icons.account_balance_rounded,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _mid,
            decoration: const InputDecoration(
              labelText: 'Merchant ID (MID)',
              hintText: 'e.g. ABCdef12345678901234',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _key,
            obscureText: !_showKey,
            decoration: InputDecoration(
              labelText: 'Merchant key',
              hintText: '16-character key',
              suffixIcon: IconButton(
                icon: Icon(_showKey
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded),
                onPressed: () => setState(() => _showKey = !_showKey),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: AppConfig.knownHosts.contains(_host)
                ? _host
                : AppConfig.stagingHost,
            decoration: const InputDecoration(labelText: 'Gateway host'),
            items: const [
              DropdownMenuItem(
                value: AppConfig.stagingHost,
                child: Text('Staging · paytm.in'),
              ),
              DropdownMenuItem(
                value: AppConfig.stagingHostAlt,
                child: Text('Staging · paytmpayments.com'),
              ),
              DropdownMenuItem(
                value: AppConfig.productionHost,
                child: Text('Production · real money'),
              ),
            ],
            onChanged: (v) => setState(() => _host = v ?? AppConfig.stagingHost),
          ),
          if (_host == AppConfig.productionHost) ...[
            const SizedBox(height: 10),
            _warn(
              'Production moves real money. For a hackathon demo, stay on a '
              'staging host.',
            ),
          ],
          const SizedBox(height: 10),
          const Text(
            'Newer MIDs are provisioned on paytmpayments.com and older ones on '
            'paytm.in. They are not interchangeable — use whichever host your '
            'dashboard shows. If signing fails on one, try the other.',
            style: TextStyle(fontSize: 12, color: AppColors.inkSoft, height: 1.5),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _testingPaytm ? null : _savePaytm,
                  icon: const Icon(Icons.save_rounded, size: 18),
                  label: const Text('Save'),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _testingPaytm ? null : _testPaytm,
                  icon: _testingPaytm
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
          if (_paytmResult != null) ...[
            const SizedBox(height: 12),
            _result(_paytmResult!, _paytmOk),
          ],

          const SizedBox(height: 28),
          const Divider(),
          const SizedBox(height: 20),

          // ── Grok ──
          _section(
            'Grok (xAI) chat',
            'Powers the Munim chat. Grok answers only from your real khata and '
                'transaction rows, through tool calls you can see in the tool '
                'trace under every reply.',
            Icons.auto_awesome_rounded,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _grok,
            obscureText: !_showGrok,
            decoration: InputDecoration(
              labelText: 'xAI API key',
              hintText: 'xai-...',
              suffixIcon: IconButton(
                icon: Icon(_showGrok
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded),
                onPressed: () => setState(() => _showGrok = !_showGrok),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _model,
            decoration: const InputDecoration(
              labelText: 'Model (optional)',
              hintText: 'Leave blank to auto-pick the best available',
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'xAI renames models often. Left blank, Munim asks /v1/models what '
            'exists and picks the strongest one, which is why a stale model '
            'name cannot break the demo.',
            style: TextStyle(fontSize: 12, color: AppColors.inkSoft, height: 1.5),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _testingGrok ? null : _saveGrok,
                  icon: const Icon(Icons.save_rounded, size: 18),
                  label: const Text('Save'),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _testingGrok ? null : _testGrok,
                  icon: _testingGrok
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
          if (_grokResult != null) ...[
            const SizedBox(height: 12),
            _result(_grokResult!, _grokResult!.startsWith('Key valid')),
          ],

          const SizedBox(height: 28),
          const Divider(),
          const SizedBox(height: 20),

          // ── Neon ──
          _section(
            'Shared database (Neon)',
            'Postgres in the cloud, so every phone running Munim reads and '
                'writes the same book. The device keeps its own copy too, so '
                'the app still works with no network.',
            Icons.cloud_sync_rounded,
          ),
          const SizedBox(height: 14),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _cfg.cloudEnabled,
            onChanged: (v) async {
              await _cfg.setNeon(enabled: v);
              if (!mounted) return;
              setState(() => _neonResult = null);
              _toast(v ? 'Cloud sync on' : 'Cloud sync off — local only');
            },
            title: const Text(
              'Sync with the shared book',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              _cfg.cloudEnabled
                  ? 'On · changes upload a couple of seconds after you make them'
                  : 'Off · this device stays local, nothing leaves the phone',
              style: const TextStyle(fontSize: 12, color: AppColors.inkSoft),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _conn,
            obscureText: !_showConn,
            maxLines: 1,
            style: const TextStyle(fontSize: 12.5, fontFamily: 'monospace'),
            decoration: InputDecoration(
              labelText: 'Neon connection string',
              hintText: 'postgresql://user:password@host/db?sslmode=require',
              suffixIcon: IconButton(
                icon: Icon(
                  _showConn
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                  size: 19,
                ),
                onPressed: () => setState(() => _showConn = !_showConn),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _merchant,
            decoration: const InputDecoration(
              labelText: 'Book ID',
              hintText: 'demo-merchant',
              helperText: 'Phones sharing a Book ID share a ledger. '
                  'Change it to work in isolation.',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: _busyNeon ? null : _testNeon,
                icon: _busyNeon
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(Colors.white),
                        ),
                      )
                    : const Icon(Icons.wifi_tethering_rounded, size: 18),
                label: const Text('Save & test'),
              ),
              OutlinedButton.icon(
                onPressed: _busyNeon ? null : _pushNow,
                icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                label: const Text('Upload my book'),
              ),
              OutlinedButton.icon(
                onPressed: _busyNeon ? null : _pullNow,
                icon: const Icon(Icons.cloud_download_rounded, size: 18),
                label: const Text('Load shared book'),
              ),
            ],
          ),
          if (_neonResult != null) ...[
            const SizedBox(height: 12),
            _result(_neonResult!, _neonOk),
          ],
          if (_counts.isNotEmpty) ...[
            const SizedBox(height: 12),
            _countsPanel(),
          ],
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: _busyNeon ? null : _confirmResetCloud,
            icon: const Icon(Icons.cleaning_services_rounded,
                size: 17, color: AppColors.danger),
            label: const Text(
              'Reset the shared book',
              style: TextStyle(color: AppColors.danger, fontSize: 13),
            ),
          ),

          const SizedBox(height: 20),
          const Divider(),
          const SizedBox(height: 20),

          // ── UPI ──
          _section(
            'Merchant UPI handle',
            'The VPA encoded into your payment QR. Set this to your own UPI ID '
                'to make the Scan & Pay code actually payable from any UPI app.',
            Icons.qr_code_2_rounded,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _vpa,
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
              'Clear all saved credentials',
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
                    'These keys are stored on this device and the Paytm '
                    'checksum is signed on-device, because this prototype has '
                    'no backend. In production the merchant key must live on a '
                    'server — anyone holding it can sign requests as this '
                    'merchant. Use staging keys here, never production ones.',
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

  // ── actions ──

  Future<void> _savePaytm() async {
    await _cfg.setPaytm(
      mid: _mid.text.trim(),
      key: _key.text.trim(),
      host: _host,
    );
    if (mounted) _toast('Paytm credentials saved');
  }

  Future<void> _testPaytm() async {
    await _savePaytm();
    setState(() {
      _testingPaytm = true;
      _paytmResult = null;
    });
    final r = await PaytmGateway.instance.testCredentials();
    if (!mounted) return;
    setState(() {
      _testingPaytm = false;
      _paytmOk = r.ok;
      _paytmResult = r.message;
    });
  }

  Future<void> _saveGrok() async {
    await _cfg.setGrok(key: _grok.text.trim(), model: _model.text.trim());
    if (mounted) _toast('Grok key saved');
  }

  Future<void> _testGrok() async {
    await _saveGrok();
    setState(() {
      _testingGrok = true;
      _grokResult = null;
    });
    final r = await GrokService.instance.testKey();
    if (!mounted) return;
    setState(() {
      _testingGrok = false;
      _grokResult = r;
    });
  }

  // ── Neon actions ──

  Future<void> _saveNeon() => _cfg.setNeon(
        connUri: _conn.text.trim(),
        merchantId: _merchant.text.trim(),
      );

  Future<void> _testNeon() async {
    await _saveNeon();
    setState(() {
      _busyNeon = true;
      _neonResult = null;
    });
    final res = await NeonSync.instance.ping();
    final counts = res.ok ? await NeonSync.instance.counts() : const <String, int>{};
    if (!mounted) return;
    setState(() {
      _busyNeon = false;
      _neonOk = res.ok;
      _neonResult = res.message;
      _counts = counts;
    });
  }

  Future<void> _pushNow() async {
    // Read before the first await: the widget may not be mounted after one.
    final app = context.read<AppState>();
    await _saveNeon();
    setState(() {
      _busyNeon = true;
      _neonResult = null;
    });
    final log = await NeonSync.instance.pushSnapshot(await app.localSnapshot());
    final counts = await NeonSync.instance.counts();
    if (!mounted) return;
    setState(() {
      _busyNeon = false;
      _neonOk = NeonSync.instance.lastError == null;
      _neonResult = log.join('\n');
      _counts = counts;
    });
  }

  Future<void> _pullNow() async {
    final app = context.read<AppState>();
    await _saveNeon();
    setState(() {
      _busyNeon = true;
      _neonResult = null;
    });
    await app.syncWithCloud();
    final counts = await NeonSync.instance.counts();
    if (!mounted) return;
    setState(() {
      _busyNeon = false;
      _neonOk = NeonSync.instance.lastError == null;
      _neonResult = app.cloudNote ?? 'Done';
      _counts = counts;
    });
  }

  Future<void> _confirmResetCloud() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Reset the shared book?'),
        content: Text(
          'Deletes every row under "${_cfg.merchantId}" on Neon, for everyone '
          'using that Book ID. This phone keeps its own copy, so you can '
          'upload a clean book again straight after.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busyNeon = true);
    final res = await NeonSync.instance.wipeMine();
    final counts = await NeonSync.instance.counts();
    if (!mounted) return;
    setState(() {
      _busyNeon = false;
      _neonOk = res.ok;
      _neonResult = res.message;
      _counts = counts;
    });
  }

  /// What is actually in the cloud, table by table. The quickest way to show
  /// someone the data really left the phone.
  Widget _countsPanel() => Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: AppColors.skyTint,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'In the cloud · ${_cfg.merchantId}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 8),
            for (final e in _counts.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      e.key.replaceAll('_', ' '),
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.inkSoft),
                    ),
                    Text(
                      '${e.value}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );

  Future<void> _confirmClear() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Clear saved credentials?'),
        content: const Text(
          'Paytm and Grok keys will be removed from this device. The app keeps '
          'working — it falls back to the local sandbox and the offline brain.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep them'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear',
                style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await _cfg.clearAll();
    if (!mounted) return;
    setState(() {
      _mid.text = '';
      _key.text = '';
      _grok.text = '';
      _model.text = '';
      _vpa.text = '';
      _host = AppConfig.stagingHost;
      _paytmResult = null;
      _grokResult = null;
    });
    _toast('Credentials cleared');
  }

  // ── bits ──

  Widget _section(String title, String blurb, IconData icon) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: AppColors.skyTint,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 19, color: AppColors.navy),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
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

  Widget _warn(String msg) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.dangerTint,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_rounded,
                size: 18, color: AppColors.danger),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                msg,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                  height: 1.5,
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
  const _StatusBanner({required this.cfg});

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
          _row('Paytm gateway', cfg.paytmLive, cfg.paytmLive ? cfg.paytmHost : 'local sandbox'),
          const SizedBox(height: 7),
          _row('Grok chat', cfg.grokLive, cfg.grokLive ? 'api.x.ai' : 'offline brain'),
          const SizedBox(height: 7),
          _row(
            'Shared database',
            cfg.neonLive,
            cfg.neonLive ? 'Neon · ${cfg.merchantId}' : 'this device only',
          ),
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
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: .8),
                fontSize: 11.5,
              ),
            ),
          ),
        ],
      );
}
