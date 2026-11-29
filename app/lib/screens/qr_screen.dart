import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/api_client.dart';
import '../services/munim_brain.dart';
import '../services/qr_payloads.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'scan_screen.dart';

/// Short random reference for a Khata QR.
///
/// A full uuid adds 28 characters to the payload, which pushes the QR into a
/// denser version that is noticeably slower to scan across a counter.
String _newRef() {
  final r = Random();
  const hex = '0123456789ABCDEF';
  return List.generate(8, (_) => hex[r.nextInt(16)]).join();
}

class QrScreen extends StatefulWidget {
  const QrScreen({super.key});

  @override
  State<QrScreen> createState() => _QrScreenState();
}

class _QrScreenState extends State<QrScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this)
    ..addListener(() => setState(() {}));

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy,
      appBar: AppBar(
        title: const Text('QR codes'),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: 'Scan a QR',
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ScanScreen()),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(52),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .13),
                borderRadius: BorderRadius.circular(11),
              ),
              child: TabBar(
                controller: _tabs,
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(11),
                ),
                labelColor: AppColors.navy,
                unselectedLabelColor: Colors.white70,
                labelStyle:
                    const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                unselectedLabelStyle:
                    const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                tabs: const [
                  Tab(height: 40, text: 'Payment QR'),
                  Tab(height: 40, text: 'Khata QR'),
                ],
              ),
            ),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: const [_PaymentQrTab(), _KhataQrTab()],
      ),
    );
  }
}

// ═══════════════════════════ shared pieces ═══════════════════════════

/// The white QR standee card. Looks like the laminated card on a shop counter.
class _QrCard extends StatelessWidget {
  final String payload;
  final String title;
  final Widget badge;
  final String primaryLine;
  final String? secondaryLine;
  final VoidCallback? onCopySecondary;
  final Color accent;
  final Widget? footer;

  /// When false the modules are replaced by a placeholder. A QR that encodes
  /// an incomplete request is worse than no QR — a customer would scan it and
  /// get a meaningless result.
  final bool ready;
  final String notReadyHint;

  const _QrCard({
    required this.payload,
    required this.title,
    required this.badge,
    required this.primaryLine,
    this.secondaryLine,
    this.onCopySecondary,
    this.accent = AppColors.navy,
    this.footer,
    this.ready = true,
    this.notReadyHint = '',
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: Tok.lift,
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const PaytmLogo(size: 24),
              const SizedBox(width: 8),
              Text(
                title,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          badge,
          const SizedBox(height: 14),
          // A quiet zone around the modules is what makes a QR scan fast.
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.line),
            ),
            child: ready
                ? QrImageView(
                    data: payload,
                    size: 220,
                    backgroundColor: Colors.white,
                    padding: EdgeInsets.zero,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                    eyeStyle: QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: accent,
                    ),
                    dataModuleStyle: QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: accent,
                    ),
                  )
                : SizedBox(
                    width: 220,
                    height: 220,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.qr_code_2_rounded,
                          size: 58,
                          color: accent.withValues(alpha: .18),
                        ),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: Text(
                            notReadyHint,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              height: 1.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.inkFaint,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          Text(
            primaryLine,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          if (secondaryLine != null) ...[
            const SizedBox(height: 5),
            InkWell(
              onTap: onCopySecondary,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        secondaryLine!,
                        style: const TextStyle(
                            fontSize: 12.5, color: AppColors.inkSoft),
                      ),
                    ),
                    if (onCopySecondary != null) ...[
                      const SizedBox(width: 5),
                      const Icon(Icons.copy_rounded,
                          size: 13, color: AppColors.inkFaint),
                    ],
                  ],
                ),
              ),
            ),
          ],
          if (footer != null) ...[const SizedBox(height: 14), footer!],
        ],
      ),
    );
  }
}

/// Two-option segmented switch used for both the amount mode and purpose.
class _Segmented<T> extends StatelessWidget {
  final List<({T value, String label, IconData icon})> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final Color accent;

  const _Segmented({
    required this.options,
    required this.selected,
    required this.onChanged,
    this.accent = AppColors.navy,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .13),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: options.map((o) {
          final on = o.value == selected;
          return Expanded(
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                onChanged(o.value);
              },
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(
                  color: on ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(o.icon,
                        size: 15,
                        color: on ? accent : Colors.white.withValues(alpha: .8)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        o.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                          color:
                              on ? accent : Colors.white.withValues(alpha: .85),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// Dark translucent panel used for the explanatory copy on the navy canvas.
class _InfoPanel extends StatelessWidget {
  final IconData? icon;
  final Widget? leading;
  final String text;
  final Color? tint;

  const _InfoPanel({this.icon, this.leading, required this.text, this.tint});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tint ?? Colors.white.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          leading ??
              Icon(icon ?? Icons.info_outline_rounded,
                  size: 19, color: Colors.white.withValues(alpha: .85)),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: Colors.white.withValues(alpha: .9),
                fontSize: 12.5,
                height: 1.55,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Amount entry styled for the dark canvas.
class _AmountField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final ValueChanged<String>? onChanged;

  const _AmountField({
    required this.controller,
    required this.label,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
        LengthLimitingTextInputFormatter(9),
      ],
      style: const TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w800,
        color: AppColors.ink,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: AppColors.inkSoft, fontSize: 14),
        prefixIcon: const Padding(
          padding: EdgeInsets.fromLTRB(16, 13, 6, 13),
          child: Text(
            '₹',
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              color: AppColors.inkSoft,
            ),
          ),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0),
        hintText: '0',
      ),
    );
  }
}

Widget _tile(IconData icon, String label, VoidCallback onTap) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(13),
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .13),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        children: [
          Icon(icon, color: Colors.white, size: 20),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _pill(String text, Color bg, Color fg, IconData icon) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );

// ═══════════════════════════ tab 1 — payment QR ═══════════════════════════

class _PaymentQrTab extends StatefulWidget {
  const _PaymentQrTab();

  @override
  State<_PaymentQrTab> createState() => _PaymentQrTabState();
}

class _PaymentQrTabState extends State<_PaymentQrTab> {
  AmountMode _mode = AmountMode.open;
  final _amount = TextEditingController();
  bool _charging = false;

  /// Held across retries of one submission. See [_recordSale].
  String? _saleKey;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  double? get _value {
    final v = double.tryParse(_amount.text.trim());
    return (v != null && v > 0) ? v : null;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final vpa = s.cfg.upiVpa.isNotEmpty ? s.cfg.upiVpa : s.merchant.upiId;
    final fixed = _mode == AmountMode.fixed;

    final payload = QrPayloads.upiPayment(
      vpa: vpa,
      merchantName: s.merchant.shopName,
      amount: fixed ? _value : null,
      note: fixed && _value != null ? 'Payment to ${s.merchant.shopName}' : null,
      txnRef: fixed && _value != null
          ? 'MUN${DateTime.now().millisecondsSinceEpoch ~/ 1000}'
          : null,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      children: [
        _Segmented<AmountMode>(
          selected: _mode,
          onChanged: (m) => setState(() => _mode = m),
          options: const [
            (
              value: AmountMode.open,
              label: 'Any amount',
              icon: Icons.all_inclusive_rounded
            ),
            (
              value: AmountMode.fixed,
              label: 'Fixed amount',
              icon: Icons.push_pin_rounded
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (fixed) ...[
          Material(
            color: Colors.transparent,
            child: _AmountField(
              controller: _amount,
              label: 'Amount to charge',
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(height: 14),
        ],
        _QrCard(
          payload: payload,
          title: 'Scan & Pay',
          accent: AppColors.navy,
          badge: fixed && _value != null
              ? _pill('₹${_value!.toStringAsFixed(0)} will be pre-filled',
                  AppColors.skyTint, AppColors.navy, Icons.lock_rounded)
              : _pill('Customer enters the amount', AppColors.skyTint,
                  AppColors.navy, Icons.edit_rounded),
          primaryLine: s.merchant.shopName,
          secondaryLine: vpa,
          onCopySecondary: () {
            Clipboard.setData(ClipboardData(text: vpa));
            _toast(context, 'UPI ID copied');
          },
          footer: _pill('Zero fee on every UPI payment', AppColors.successTint,
              AppColors.success, Icons.verified_rounded),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _tile(Icons.qr_code_scanner_rounded, 'Scan', () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ScanScreen()),
                );
              }),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _tile(Icons.volume_up_rounded, 'Soundbox', () {
                s.simulateIncomingPayment();
                _toast(context, 'Soundbox announced a payment');
              }),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _tile(
                _charging ? Icons.hourglass_top_rounded : Icons.bolt_rounded,
                'Record sale',
                _charging ? () {} : () => _recordSale(s),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _InfoPanel(
          leading: const MunimAvatar(size: 30),
          text: 'Munim watches this QR all day. The moment a payment lands it '
              'reconciles against any open udhaar and clears the khata on its '
              'own — aapko entry nahi karni padegi.',
        ),
        const SizedBox(height: 12),
        _InfoPanel(
          icon: s.cfg.apiLive
              ? Icons.cloud_done_rounded
              : Icons.phone_android_rounded,
          tint: s.cfg.apiLive
              ? AppColors.success.withValues(alpha: .22)
              : Colors.white.withValues(alpha: .1),
          text: s.cfg.apiLive
              ? 'The backend records payments and announces them on the '
                  'soundbox. "Record sale" books a counter sale through it.'
              : 'No backend configured, so "Record sale" writes to this '
                  'device only. Add a backend URL in Profile → Developer '
                  'settings to make it real.',
        ),
      ],
    );
  }

  /// Book a sale taken at the counter.
  ///
  /// The key is minted once here and reused if the call is retried, so a
  /// timeout cannot book the same sale twice.
  Future<void> _recordSale(AppState s) async {
    final amount = _value ?? 1.0;
    _saleKey ??= ApiClient.newIdempotencyKey();

    setState(() => _charging = true);
    final msg = await s.recordCounterSale(
      amount: amount,
      payerName: 'Counter Customer',
      method: 'upi',
      idempotencyKey: _saleKey!,
    );
    if (!mounted) return;
    setState(() {
      _charging = false;
      // Succeeded, so the next sale is a new submission and needs a new key.
      _saleKey = null;
    });

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 4),
      ));
  }
}

// ═══════════════════════════ tab 2 — khata QR ═══════════════════════════

class _KhataQrTab extends StatefulWidget {
  const _KhataQrTab();

  @override
  State<_KhataQrTab> createState() => _KhataQrTabState();
}

class _KhataQrTabState extends State<_KhataQrTab> {
  KhataPurpose _purpose = KhataPurpose.repay;
  AmountMode _mode = AmountMode.fixed;
  final _amount = TextEditingController();
  String? _customerId;
  late String _ref = _newRef();

  /// The payload the backend issued, which takes precedence over anything the
  /// app can build. The backend records the request, so a scan resolves
  /// against something it knows about — a locally invented code would resolve
  /// against nothing and the approval would never arrive.
  String? _remotePayload;
  String? _remoteRef;
  bool _fetching = false;
  String? _remoteError;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _requestRemote());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _amount.dispose();
    super.dispose();
  }

  double? get _value {
    final v = double.tryParse(_amount.text.trim());
    return (v != null && v > 0) ? v : null;
  }

  /// A new ref each time the QR's meaning changes, so two scans are never
  /// recorded against the same request.
  void _rotate() {
    _ref = _newRef();
    _remotePayload = null;
    _remoteRef = null;
    _remoteError = null;
    _requestRemote();
  }

  /// Ask the backend for a code. Debounced, because the amount field changes
  /// on every keystroke and each call creates a request server-side.
  void _requestRemote() {
    _debounce?.cancel();
    final s = context.read<AppState>();
    if (!s.cfg.apiLive) return;

    _debounce = Timer(const Duration(milliseconds: 600), () async {
      if (!mounted) return;
      final customer = _customerId == null ? null : s.customerById(_customerId!);
      final fixed = _mode == AmountMode.fixed;
      final amount = fixed
          ? (_value ??
              (_purpose == KhataPurpose.repay ? customer?.outstanding : null))
          : null;

      // Fixed mode with no figure yet is not a request worth making.
      if (fixed && (amount == null || amount <= 0)) return;

      setState(() {
        _fetching = true;
        _remoteError = null;
      });

      final res = await s.createKhataQr(
        purpose: _purpose == KhataPurpose.credit ? 'credit' : 'repay',
        amount: amount,
        customerId: customer?.id,
      );

      if (!mounted) return;
      setState(() {
        _fetching = false;
        if (res.ok && res.value!.qrText.isNotEmpty) {
          _remotePayload = res.value!.qrText;
          _remoteRef = res.value!.ref;
        } else {
          _remoteError = res.offline ? null : res.error;
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final customer = _customerId == null ? null : s.customerById(_customerId!);
    final fixed = _mode == AmountMode.fixed;

    // Repayment defaults to the exact balance — the number the customer
    // actually owes, so there is nothing to work out at the counter.
    final effective = fixed
        ? (_value ??
            (_purpose == KhataPurpose.repay ? customer?.outstanding : null))
        : null;

    // Backend code when it issued one, locally built code otherwise, so an
    // offline build still demonstrates the whole flow.
    final payload = _remotePayload ??
        QrPayloads.khata(
          ref: _ref,
          mode: _mode,
          purpose: _purpose,
          merchantName: s.merchant.shopName,
          merchantId: s.merchant.id,
          customerId: customer?.id,
          customerName: customer?.name,
          amount: effective,
          vpa: s.cfg.upiVpa.isNotEmpty ? s.cfg.upiVpa : s.merchant.upiId,
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      children: [
        _Segmented<KhataPurpose>(
          selected: _purpose,
          accent: AppColors.munim,
          onChanged: (p) => setState(() {
            _purpose = p;
            _amount.clear();
            _rotate();
          }),
          options: const [
            (
              value: KhataPurpose.repay,
              label: 'Repay udhaar',
              icon: Icons.south_west_rounded
            ),
            (
              value: KhataPurpose.credit,
              label: 'New udhaar',
              icon: Icons.north_east_rounded
            ),
          ],
        ),
        const SizedBox(height: 10),
        _Segmented<AmountMode>(
          selected: _mode,
          accent: AppColors.munim,
          onChanged: (m) => setState(() {
            _mode = m;
            _rotate();
          }),
          options: const [
            (
              value: AmountMode.fixed,
              label: 'Fixed amount',
              icon: Icons.lock_rounded
            ),
            (
              value: AmountMode.open,
              label: 'They type it',
              icon: Icons.keyboard_rounded
            ),
          ],
        ),
        const SizedBox(height: 14),
        _CustomerPicker(
          selectedId: _customerId,
          onPick: (id) => setState(() {
            _customerId = id;
            _amount.clear();
            _rotate();
          }),
        ),
        if (fixed) ...[
          const SizedBox(height: 12),
          Material(
            color: Colors.transparent,
            child: _AmountField(
              controller: _amount,
              label: _purpose == KhataPurpose.repay
                  ? 'Amount being repaid'
                  : 'Value of goods taken',
              onChanged: (_) {
                // A different amount is a different request, so the issued
                // code has to be replaced rather than reused.
                setState(() {
                  _remotePayload = null;
                  _remoteRef = null;
                });
                _requestRemote();
              },
            ),
          ),
          if (_purpose == KhataPurpose.repay &&
              customer != null &&
              _value == null &&
              customer.outstanding > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Left blank, so the QR carries their full balance of '
                '${inr(customer.outstanding)}.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: .75),
                  fontSize: 12,
                ),
              ),
            ),
        ],
        const SizedBox(height: 16),
        _QrCard(
          payload: payload,
          title: 'Munim Khata QR',
          accent: AppColors.munim,
          ready: !fixed || (effective != null && effective > 0),
          notReadyHint: _purpose == KhataPurpose.repay
              ? 'Enter an amount, or pick a customer to use their balance.'
              : 'Enter the value of the goods being taken.',
          badge: fixed
              ? _pill(
                  effective != null
                      ? '${inr(effective)} appears on scan'
                      : 'Enter an amount above',
                  AppColors.munim.withValues(alpha: .1),
                  AppColors.munim,
                  Icons.lock_rounded,
                )
              : _pill(
                  'Customer types the amount',
                  AppColors.munim.withValues(alpha: .1),
                  AppColors.munim,
                  Icons.keyboard_rounded,
                ),
          primaryLine: customer?.name ?? 'Any customer',
          secondaryLine: customer != null
              ? '${_purpose.label} · ${inr(customer.outstanding)} currently baaki'
              : '${_purpose.label} · not linked to one customer yet',
          footer: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.canvas,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _fetching
                  ? 'ISSUING…'
                  : 'REF ${QrPayloads.shortRef(_remoteRef ?? _ref)}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11,
                letterSpacing: 1.4,
                fontWeight: FontWeight.w700,
                color: AppColors.inkFaint,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ),
        // Says plainly whether this code is one the backend will recognise.
        // A merchant printing a code that resolves nowhere is the kind of
        // failure that only shows up in front of a customer.
        if (s.cfg.apiLive) ...[
          const SizedBox(height: 10),
          _pill(
            _remotePayload != null
                ? 'Registered with the backend — a scan comes to you for approval'
                : _remoteError != null
                    ? 'Backend did not issue a code: $_remoteError'
                    : 'Waiting for the backend to issue a code',
            _remotePayload != null
                ? AppColors.successTint
                : _remoteError != null
                    ? AppColors.dangerTint
                    : AppColors.canvas,
            _remotePayload != null
                ? AppColors.success
                : _remoteError != null
                    ? AppColors.danger
                    : AppColors.inkSoft,
            _remotePayload != null
                ? Icons.cloud_done_rounded
                : _remoteError != null
                    ? Icons.cloud_off_rounded
                    : Icons.cloud_sync_rounded,
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _tile(Icons.qr_code_scanner_rounded, 'Scan this', () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ScanScreen()),
                );
              }),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _tile(Icons.refresh_rounded, 'New code',
                  () => setState(_rotate)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _tile(Icons.copy_rounded, 'Copy link', () {
                Clipboard.setData(ClipboardData(text: payload));
                _toast(context, 'Khata QR link copied');
              }),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _InfoPanel(
          leading: const MunimAvatar(size: 30),
          text: _purpose == KhataPurpose.repay
              ? 'When they scan this, the repayment is written straight into '
                  'the khata and their balance drops on the spot. Munim cancels '
                  'any follow-up it had scheduled for them.'
              : 'When they scan this, the udhaar entry is recorded with their '
                  'own confirmation attached. A two-side-confirmed entry can '
                  'never turn into "maine toh liya hi nahi tha" three weeks later.',
        ),
        const SizedBox(height: 12),
        _InfoPanel(
          icon: fixed ? Icons.lock_rounded : Icons.keyboard_rounded,
          text: _mode.blurb,
        ),
      ],
    );
  }
}

/// Horizontal customer strip. Shows balance so the merchant picks the right
/// person without opening the khata.
class _CustomerPicker extends StatelessWidget {
  final String? selectedId;
  final ValueChanged<String?> onPick;

  const _CustomerPicker({required this.selectedId, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final list = [...s.customers]
      ..sort((a, b) => b.outstanding.compareTo(a.outstanding));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'LINK TO A CUSTOMER',
          style: TextStyle(
            fontSize: 10.5,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w800,
            color: Colors.white.withValues(alpha: .6),
          ),
        ),
        const SizedBox(height: 9),
        SizedBox(
          height: 62,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: list.length + 1,
            separatorBuilder: (_, __) => const SizedBox(width: 9),
            itemBuilder: (_, i) {
              if (i == 0) {
                return _chip(
                  context,
                  label: 'Anyone',
                  sub: 'counter QR',
                  on: selectedId == null,
                  onTap: () => onPick(null),
                );
              }
              final c = list[i - 1];
              return _chip(
                context,
                label: c.name.split(' ').first,
                sub: c.outstanding > 0 ? inr(c.outstanding) : 'clear',
                on: selectedId == c.id,
                onTap: () => onPick(c.id),
                alert: c.isOverdue,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _chip(
    BuildContext context, {
    required String label,
    required String sub,
    required bool on,
    required VoidCallback onTap,
    bool alert = false,
  }) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: on ? Colors.white : Colors.white.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: on ? Colors.white : Colors.white.withValues(alpha: .18),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: on ? AppColors.munim : Colors.white,
                  ),
                ),
                if (alert) ...[
                  const SizedBox(width: 5),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: AppColors.danger,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Text(
              sub,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: on
                    ? AppColors.inkSoft
                    : Colors.white.withValues(alpha: .7),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}
