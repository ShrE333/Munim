import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_client.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Shop configuration the backend holds: what kind of shop it is, how long a
/// customer gets before Munim chases, when it is allowed to call, and which
/// language it speaks.
///
/// These are the settings that change the agent's behaviour, so they live on
/// the server rather than on one phone — otherwise the agent would behave
/// differently depending on which device last edited it.
class ShopSettingsScreen extends StatefulWidget {
  const ShopSettingsScreen({super.key});

  @override
  State<ShopSettingsScreen> createState() => _ShopSettingsScreenState();
}

class _ShopSettingsScreenState extends State<ShopSettingsScreen> {
  late final _name = TextEditingController();
  late final _phone = TextEditingController();

  String _type = 'kirana';
  int _tolerance = 7;
  String _language = 'hi';
  TimeOfDay _open = const TimeOfDay(hour: 8, minute: 0);
  TimeOfDay _close = const TimeOfDay(hour: 21, minute: 0);
  TimeOfDay _auto = const TimeOfDay(hour: 10, minute: 0);

  bool _loading = true;
  bool _saving = false;
  String? _error;

  static const _languages = {
    'hi': 'Hindi',
    'mr': 'Marathi',
    'en': 'English',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final res = await ApiClient.instance.shop();
    if (!mounted) return;

    final s = res.value;
    setState(() {
      _loading = false;
      _error = res.ok ? null : res.error;
      if (s != null) {
        _name.text = s.name;
        _phone.text = s.phone;
        _type = s.type;
        _tolerance = s.toleranceDays;
        _language = _languages.containsKey(s.language) ? s.language : 'hi';
        _open = _parse(s.openTime) ?? _open;
        _close = _parse(s.closeTime) ?? _close;
        _auto = _parse(s.autoTime) ?? _auto;
      }
    });
  }

  /// "HH:mm" as the contract sends it. Anything unparseable keeps the default
  /// rather than throwing on a screen the merchant is trying to fix.
  static TimeOfDay? _parse(String v) {
    final parts = v.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h > 23 || m > 59) return null;
    return TimeOfDay(hour: h, minute: m);
  }

  static String _fmt(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();

    if (!app.cfg.apiLive) {
      return Scaffold(
        appBar: AppBar(title: const Text('Shop settings')),
        body: const EmptyState(
          icon: Icons.storefront_outlined,
          title: 'Needs the backend',
          body: 'These settings are stored on the server, so the agent behaves '
              'the same on every device. Set a backend URL in Developer '
              'settings first.',
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: const Text('Shop settings'),
        actions: [
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
              children: [
                if (_error != null) ...[
                  _banner(_error!),
                  const SizedBox(height: 16),
                ],
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Shop name'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Shop phone',
                    helperText: 'The number customers message on WhatsApp',
                  ),
                ),
                const SizedBox(height: 20),
                const SectionHeader('Kind of shop'),
                _typePicker(),
                const SizedBox(height: 20),
                const SectionHeader('Grace period'),
                _tolerancePicker(),
                const SizedBox(height: 20),
                const SectionHeader('Calling hours'),
                _hours(),
                const SizedBox(height: 20),
                const SectionHeader('Automatic run'),
                _autoTime(),
                const SizedBox(height: 20),
                const SectionHeader('Language'),
                _languagePicker(),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(Colors.white),
                          ),
                        )
                      : const Icon(Icons.save_rounded, size: 18),
                  label: const Text('Save settings'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _banner(String msg) => Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: AppColors.dangerTint,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline_rounded,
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

  Widget _typePicker() => Row(
        children: [
          Expanded(
            child: _choice(
              label: 'Kirana',
              body: 'General store',
              icon: Icons.storefront_rounded,
              on: _type == 'kirana',
              onTap: () => setState(() => _type = 'kirana'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _choice(
              label: 'Medical',
              body: 'Pharmacy, tracks stock',
              icon: Icons.medical_services_rounded,
              on: _type == 'medical',
              onTap: () => setState(() => _type = 'medical'),
            ),
          ),
        ],
      );

  Widget _choice({
    required String label,
    required String body,
    required IconData icon,
    required bool on,
    required VoidCallback onTap,
  }) =>
      PCard(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        color: on ? AppColors.skyTint : null,
        border: Border.all(
          color: on ? AppColors.navy : AppColors.line,
          width: on ? 1.6 : 1,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 21, color: on ? AppColors.navy : AppColors.inkFaint),
            const SizedBox(height: 9),
            Text(
              label,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: on ? AppColors.navy : AppColors.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              body,
              style: const TextStyle(fontSize: 11.5, color: AppColors.inkSoft),
            ),
          ],
        ),
      );

  Widget _tolerancePicker() => PCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _tolerance == 0
                  ? 'Chase from the day it is due'
                  : '$_tolerance day${_tolerance == 1 ? '' : 's'} after the due date',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              'How long a customer gets before Munim starts following up. '
              'Longer is friendlier; shorter collects faster.',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.inkSoft,
                height: 1.45,
              ),
            ),
            Slider(
              value: _tolerance.clamp(0, 30).toDouble(),
              min: 0,
              max: 30,
              divisions: 30,
              label: '$_tolerance d',
              onChanged: (v) => setState(() => _tolerance = v.round()),
            ),
          ],
        ),
      );

  Widget _hours() => PCard(
        child: Column(
          children: [
            _timeRow('Opens', _open, (t) => setState(() => _open = t)),
            const Divider(height: 20),
            _timeRow('Closes', _close, (t) => setState(() => _close = t)),
            const SizedBox(height: 6),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Munim never calls outside these hours, and the RBI Fair '
                'Practices window of 08:00 to 19:00 still applies on top.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.inkSoft,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _timeRow(String label, TimeOfDay v, ValueChanged<TimeOfDay> onPick) =>
      Row(
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const Spacer(),
          OutlinedButton(
            onPressed: () async {
              final picked =
                  await showTimePicker(context: context, initialTime: v);
              if (picked != null) onPick(picked);
            },
            child: Text(_fmt(v)),
          ),
        ],
      );

  /// When the unattended run happens, if automatic mode is on. Worth setting
  /// deliberately: mid-morning tends to catch people after the bank opens and
  /// before the shop gets busy.
  Widget _autoTime() => PCard(
        child: Column(
          children: [
            _timeRow('Runs at', _auto, (t) => setState(() => _auto = t)),
            const SizedBox(height: 6),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'With automatic mode on, Munim works the collection queue at '
                'this time each day. The switch itself is on the Munim queue '
                'tab.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.inkSoft,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _languagePicker() => PCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        // RadioGroup rather than per-tile groupValue: the older API is
        // deprecated from Flutter 3.32 on.
        child: RadioGroup<String>(
          groupValue: _language,
          onChanged: (v) => setState(() => _language = v ?? _language),
          child: Column(
            children: [
              for (final e in _languages.entries)
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  value: e.key,
                  title: Text(
                    e.value,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );

  Future<void> _save() async {
    setState(() => _saving = true);
    final res = await ApiClient.instance.updateShop(
      name: _name.text.trim(),
      type: _type,
      toleranceDays: _tolerance,
      openTime: _fmt(_open),
      closeTime: _fmt(_close),
      language: _language,
      phone: _phone.text.trim(),
      autoTime: _fmt(_auto),
    );
    if (!mounted) return;
    setState(() => _saving = false);

    if (res.ok) {
      // Pull the shop back into app state so the rest of the UI (the medical
      // inventory tab, the agent's language) follows immediately.
      await context.read<AppState>().refreshFromBackend();
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(res.ok ? 'Settings saved' : 'Could not save — ${res.error}'),
      ));
  }
}
