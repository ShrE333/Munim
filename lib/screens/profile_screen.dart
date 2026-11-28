import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../services/guardrails.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'approvals_screen.dart';
import 'dev_settings_screen.dart';
import 'forecast_screen.dart';
import 'loans_screen.dart';
import 'qr_screen.dart';
import 'requests_screen.dart';
import 'scan_screen.dart';
import 'shop_settings_screen.dart';
import 'settlements_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: const Text('Profile & settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: AppColors.brandGradient,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.storefront_rounded,
                      color: Colors.white, size: 27),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.merchant.shopName,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.4)),
                      const SizedBox(height: 3),
                      Text(s.merchant.ownerName,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13)),
                      const SizedBox(height: 2),
                      Text('+91 ${s.merchant.phone}',
                          style: const TextStyle(
                              color: Colors.white60, fontSize: 11.5)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SectionHeader('Munim settings', icon: Icons.auto_awesome),
          PCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  value: s.autopilot,
                  onChanged: s.setAutopilot,
                  activeThumbColor: AppColors.munim,
                  title: const Text('Autopilot',
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700)),
                  subtitle: const Text(
                    'Munim follows up on its own. Turn off to approve every message first.',
                    style: TextStyle(fontSize: 12, height: 1.4),
                  ),
                ),
                const Divider(indent: 16, endIndent: 16),
                SwitchListTile(
                  value: s.voiceReplies,
                  onChanged: s.setVoiceReplies,
                  activeThumbColor: AppColors.munim,
                  title: const Text('Speak answers out loud',
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700)),
                  subtitle: const Text(
                    'Munim reads replies aloud, so you can keep working at the counter.',
                    style: TextStyle(fontSize: 12, height: 1.4),
                  ),
                ),
                const Divider(indent: 16, endIndent: 16),
                SwitchListTile(
                  value: s.merchant.soundboxActive,
                  onChanged: (_) => s.toggleSoundbox(),
                  activeThumbColor: AppColors.munim,
                  title: const Text('Paytm Soundbox',
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700)),
                  subtitle: const Text(
                    'Announce every payment aloud at the counter.',
                    style: TextStyle(fontSize: 12, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
          const SectionHeader('Language'),
          PCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Munim talks to you in this language, and to each customer in theirs.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft, height: 1.5),
                ),
                const SizedBox(height: 13),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ['Hinglish', 'Hindi', 'Marathi', 'English', 'Tamil', 'Bengali']
                      .map((l) {
                    final on = s.merchant.preferredLanguage == l;
                    return InkWell(
                      onTap: () => s.setLanguage(l),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 15, vertical: 9),
                        decoration: BoxDecoration(
                          color: on ? AppColors.munim : AppColors.canvas,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: on ? AppColors.munim : AppColors.line),
                        ),
                        child: Text(l,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: on ? Colors.white : AppColors.inkSoft,
                            )),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          const SectionHeader('How Munim stays fair', icon: Icons.shield_rounded),
          PCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _rule(
                  Icons.schedule_rounded,
                  'Calling hours',
                  'No collection call before ${Guardrails.callWindowStart}:00 or after '
                      '${Guardrails.callWindowEnd}:00, per the RBI Fair Practices Code.',
                ),
                _rule(
                  Icons.repeat_rounded,
                  'Frequency cap',
                  'At most ${Guardrails.maxRemindersPerWeek} reminders a week per customer, '
                      'with a ${Guardrails.minHoursBetweenContacts}-hour gap between any two.',
                ),
                _rule(
                  Icons.verified_user_rounded,
                  'Consent first',
                  'No automated contact without DPDP consent, captured when the customer '
                      'scans the Udhaar QR.',
                ),
                _rule(
                  Icons.handshake_rounded,
                  'Promises are honoured',
                  'Once a customer promises a date, Munim goes quiet until that date passes.',
                ),
                _rule(
                  Icons.gavel_rounded,
                  'Never chase a disputed amount',
                  'If an entry was never confirmed by the customer, Munim asks you to settle '
                      'it rather than pressing them.',
                  last: true,
                ),
              ],
            ),
          ),
          const SectionHeader('Run the shop', icon: Icons.storefront_rounded),
          PCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _link(context, Icons.verified_outlined, 'Khata approvals',
                    const ApprovalsScreen()),
                const Divider(indent: 56),
                _link(context, Icons.chat_bubble_outline_rounded,
                    'Customer requests', const RequestsScreen()),
                const Divider(indent: 56),
                _link(context, Icons.insights_rounded, 'Sales forecast',
                    const ForecastScreen()),
                const Divider(indent: 56),
                _link(context, Icons.tune_rounded, 'Shop settings',
                    const ShopSettingsScreen()),
              ],
            ),
          ),
          const SectionHeader('Business'),
          PCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _link(context, Icons.qr_code_2_rounded, 'QR code & UPI ID',
                    const QrScreen()),
                const Divider(indent: 56),
                _link(context, Icons.account_balance_rounded,
                    'Settlements & bank account', const SettlementsScreen()),
                const Divider(indent: 56),
                _link(context, Icons.credit_score_rounded, 'Business loans',
                    const LoansScreen()),
                const Divider(indent: 56),
                _link(context, Icons.qr_code_scanner_rounded, 'Scan a QR',
                    const ScanScreen()),
              ],
            ),
          ),
          const SectionHeader('Integrations', icon: Icons.settings_ethernet_rounded),
          PCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      gradient: AppColors.munimGradient,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.vpn_key_rounded,
                        size: 16, color: Colors.white),
                  ),
                  title: const Text(
                    'Developer settings',
                    style: TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Backend, Paytm gateway, UPI handle · ${AppConfig.instance.modeLabel}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded,
                      color: AppColors.inkFaint),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => const DevSettingsScreen()),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          Center(
            child: Column(
              children: [
                const MunimAvatar(size: 36, active: false),
                const SizedBox(height: 10),
                const Text('Munim · v1.0 prototype',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkSoft)),
                const SizedBox(height: 4),
                const Text(
                  'Built for the Paytm AI Hackathon.\nAll data on this screen is simulated.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: AppColors.inkFaint, height: 1.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _rule(IconData icon, String title, String body, {bool last = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.successTint,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 15, color: AppColors.success),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink)),
                const SizedBox(height: 3),
                Text(body,
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.inkSoft, height: 1.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _link(BuildContext context, IconData icon, String label, Widget page) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.skyTint,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Icon(icon, size: 17, color: AppColors.navy),
      ),
      title: Text(label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
      trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.inkFaint),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
    );
  }
}
