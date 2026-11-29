import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/munim_brain.dart';
import '../services/qr_payloads.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Camera scanner that understands both QR kinds this app produces.
///
/// A Khata QR carrying a fixed amount drops the merchant straight onto a
/// confirm screen with the figure already filled. A Khata QR without one
/// opens the keypad instead. A plain UPI QR is shown as a payment.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );

  bool _handled = false;
  bool _torch = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handled) return;
    final raw = capture.barcodes
        .map((b) => b.rawValue)
        .firstWhere((v) => v != null && v.trim().isNotEmpty, orElse: () => null);
    if (raw == null) return;

    _handled = true;
    HapticFeedback.mediumImpact();
    await _controller.stop();

    if (!mounted) return;
    final scanned = QrPayloads.parse(raw);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ResultSheet(scanned: scanned),
    );

    if (!mounted) return;
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: const Text('Scan a QR'),
        actions: [
          IconButton(
            icon: Icon(
              _torch ? Icons.flash_on_rounded : Icons.flash_off_rounded,
            ),
            onPressed: () async {
              await _controller.toggleTorch();
              if (mounted) setState(() => _torch = !_torch);
            },
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => _CameraProblem(error: error),
          ),
          const _ScanOverlay(),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 44),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: .62),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Row(
                  children: [
                    MunimAvatar(size: 30),
                    SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        'Point at a Munim Khata QR to settle or record udhaar, '
                        'or at any UPI QR to read the payment.',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CameraProblem extends StatelessWidget {
  final MobileScannerException error;
  const _CameraProblem({required this.error});

  @override
  Widget build(BuildContext context) {
    final denied =
        error.errorCode == MobileScannerErrorCode.permissionDenied;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              denied ? Icons.no_photography_rounded : Icons.videocam_off_rounded,
              color: Colors.white54,
              size: 46,
            ),
            const SizedBox(height: 16),
            Text(
              denied ? 'Camera permission is off' : 'Camera unavailable',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              denied
                  ? 'Allow camera access for Munim in Settings, then come back '
                      'to this screen.'
                  : error.errorDetails?.message ??
                      'The camera could not be started on this device.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 13.5,
                height: 1.55,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dimmed surround with a clear square cutout and corner brackets.
class _ScanOverlay extends StatelessWidget {
  const _ScanOverlay();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final side = c.maxWidth * 0.72;
        return Stack(
          alignment: Alignment.center,
          children: [
            ColorFiltered(
              colorFilter: ColorFilter.mode(
                Colors.black.withValues(alpha: .58),
                BlendMode.srcOut,
              ),
              child: Stack(
                children: [
                  Container(
                    decoration: const BoxDecoration(
                      color: Colors.black,
                      backgroundBlendMode: BlendMode.dstOut,
                    ),
                  ),
                  Center(
                    child: Container(
                      width: side,
                      height: side,
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: side,
              height: side,
              child: CustomPaint(painter: _BracketPainter()),
            ),
          ],
        );
      },
    );
  }
}

class _BracketPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.cyan
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    const arm = 30.0;
    const r = 22.0;
    final w = size.width, h = size.height;

    void corner(double x, double y, int sx, int sy) {
      final path = Path()
        ..moveTo(x + sx * arm, y)
        ..lineTo(x + sx * r * .4, y)
        ..quadraticBezierTo(x, y, x, y + sy * r * .4)
        ..lineTo(x, y + sy * arm);
      canvas.drawPath(path, paint);
    }

    corner(2, 2, 1, 1);
    corner(w - 2, 2, -1, 1);
    corner(2, h - 2, 1, -1);
    corner(w - 2, h - 2, -1, -1);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ═══════════════════════════ result sheet ═══════════════════════════

class _ResultSheet extends StatefulWidget {
  final ScannedQr scanned;
  const _ResultSheet({required this.scanned});

  @override
  State<_ResultSheet> createState() => _ResultSheetState();
}

class _ResultSheetState extends State<_ResultSheet> {
  late final TextEditingController _amount = TextEditingController(
    text: widget.scanned.hasAmount
        ? widget.scanned.amount!.toStringAsFixed(0)
        : '',
  );
  String? _customerId;
  bool _done = false;
  String _result = '';

  @override
  void initState() {
    super.initState();
    _customerId = widget.scanned.customerId;
  }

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
    final q = widget.scanned;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 26),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.line,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              if (_done)
                _success()
              else
                switch (q.kind) {
                  QrKind.khata => _khata(q),
                  QrKind.upiPayment => _upi(q),
                  QrKind.unknown => _unknown(q),
                },
            ],
          ),
        ),
      ),
    );
  }

  // ── khata ──

  Widget _khata(ScannedQr q) {
    final s = context.watch<AppState>();
    final customer = _customerId == null ? null : s.customerById(_customerId!);
    final repay = q.purpose == KhataPurpose.repay;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                gradient: AppColors.munimGradient,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                repay ? Icons.south_west_rounded : Icons.north_east_rounded,
                color: Colors.white,
                size: 19,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    repay ? 'Repay udhaar' : 'New udhaar',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  Text(
                    q.merchantName ?? 'Munim Khata QR',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // The fixed-amount path: nothing to type, the figure is already here.
        if (q.mode == AmountMode.fixed && q.hasAmount) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 20),
            decoration: BoxDecoration(
              color: AppColors.munim.withValues(alpha: .07),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.munim.withValues(alpha: .22)),
            ),
            child: Column(
              children: [
                Text(
                  inr(q.amount!),
                  style: const TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w800,
                    color: AppColors.munim,
                    letterSpacing: -1.4,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Amount carried inside the QR',
                  style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft),
                ),
              ],
            ),
          ),
        ] else ...[
          const Text(
            'This QR has no amount on it — enter what is being paid.',
            style: TextStyle(fontSize: 13.5, color: AppColors.inkSoft, height: 1.5),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              LengthLimitingTextInputFormatter(9),
            ],
            onChanged: (_) => setState(() {}),
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
            decoration: const InputDecoration(
              prefixIcon: Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 6, 14),
                child: Text(
                  '₹',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: AppColors.inkSoft,
                  ),
                ),
              ),
              prefixIconConstraints: BoxConstraints(minWidth: 0),
              hintText: '0',
            ),
          ),
        ],

        const SizedBox(height: 16),
        if (customer != null)
          _customerRow(customer, repay)
        else
          _pickCustomer(s),

        const SizedBox(height: 20),
        ElevatedButton(
          onPressed: (_value == null || _customerId == null)
              ? null
              : () => _confirm(s, q),
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.munim),
          child: Text(
            _value == null
                ? 'Enter an amount'
                : _customerId == null
                    ? 'Pick a customer'
                    : repay
                        ? 'Record ${inr(_value!)} received'
                        : 'Add ${inr(_value!)} to khata',
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ),
      ],
    );
  }

  Widget _customerRow(Customer c, bool repay) {
    final after = repay
        ? (c.outstanding - (_value ?? 0)).clamp(0, double.infinity)
        : c.outstanding + (_value ?? 0);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 19,
            backgroundColor: AppColors.navy,
            child: Text(
              c.name.isNotEmpty ? c.name[0].toUpperCase() : '?',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _value == null
                      ? '${inr(c.outstanding)} baaki'
                      : '${inr(c.outstanding)} → ${inr(after.toDouble())}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _value == null
                        ? AppColors.inkSoft
                        : (repay ? AppColors.success : AppColors.warn),
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _customerId = null),
            child: const Text('Change'),
          ),
        ],
      ),
    );
  }

  Widget _pickCustomer(AppState s) {
    final list = [...s.customers]
      ..sort((a, b) => b.outstanding.compareTo(a.outstanding));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Which customer?',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 9),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final c = list[i];
              return ActionChip(
                label: Text(c.name.split(' ').first),
                onPressed: () => setState(() => _customerId = c.id),
              );
            },
          ),
        ),
      ],
    );
  }

  void _confirm(AppState s, ScannedQr q) {
    final msg = s.applyKhataScan(q, _value!, customerId: _customerId);
    HapticFeedback.heavyImpact();
    setState(() {
      _done = true;
      _result = msg;
    });
  }

  // ── upi ──

  Widget _upi(ScannedQr q) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: AppColors.navy,
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(Icons.account_balance_wallet_rounded,
                  color: Colors.white, size: 19),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'UPI payment QR',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _kv('Pay to', q.merchantName ?? '—'),
        _kv('UPI ID', q.vpa ?? '—'),
        _kv(
          'Amount',
          q.hasAmount ? inr(q.amount!) : 'Not set — payer chooses',
        ),
        if (q.note != null) _kv('Note', q.note!),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: AppColors.skyTint,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Text(
            'This is a standard UPI QR. Munim reads it so you can check the '
            'details, but paying out happens in your UPI app — this prototype '
            'does not move money.',
            style: TextStyle(fontSize: 12.5, color: AppColors.navy, height: 1.5),
          ),
        ),
        const SizedBox(height: 18),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }

  Widget _unknown(ScannedQr q) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Not a Munim or UPI code',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: AppColors.canvas,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            q.raw.length > 220 ? '${q.raw.substring(0, 220)}…' : q.raw,
            style: const TextStyle(
              fontSize: 12,
              fontFamily: 'monospace',
              color: AppColors.inkSoft,
              height: 1.5,
            ),
          ),
        ),
        const SizedBox(height: 18),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 86,
              child: Text(
                k,
                style: const TextStyle(fontSize: 13, color: AppColors.inkFaint),
              ),
            ),
            Expanded(
              child: Text(
                v,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
            ),
          ],
        ),
      );

  // ── success ──

  Widget _success() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(15),
          decoration: const BoxDecoration(
            color: AppColors.successTint,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.check_rounded,
              color: AppColors.success, size: 34),
        ),
        const SizedBox(height: 16),
        const Text(
          'Recorded in the khata',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 9),
        Text(
          _result,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13.5,
            color: AppColors.inkSoft,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 22),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
