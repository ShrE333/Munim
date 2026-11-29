/// Encoding and decoding for the two kinds of QR this app produces.
///
///  1. **Payment QR** — a standards-compliant NPCI UPI string
///     (`upi://pay?pa=…`). This is literally what a Paytm merchant QR
///     contains, so any real UPI app — GPay, PhonePe, Paytm — will scan it
///     and open a payment screen.
///
///  2. **Khata QR** — a Munim-specific code (`munim://khata?…`) that carries
///     *credit book* intent rather than a payment. Scanning it in the Munim
///     app records udhaar or settles it, with the customer's own confirmation
///     attached. This is the piece Paytm does not have today.
///
/// Both QR kinds support two amount modes:
///   • **fixed** — the merchant sets the amount, and it appears already filled
///     in the moment the customer scans.
///   • **open** — the QR carries no amount; the customer types it themselves.
library;

enum QrKind { upiPayment, khata, unknown }

enum AmountMode {
  /// Amount baked into the QR — appears automatically on scan.
  fixed,

  /// Customer enters the amount after scanning.
  open,
}

extension AmountModeX on AmountMode {
  String get wire => name;
  String get label =>
      this == AmountMode.fixed ? 'Fixed amount' : 'Customer enters amount';
  String get blurb => this == AmountMode.fixed
      ? 'The amount is inside the QR. It shows up filled in the moment they scan — nothing to type, nothing to mistype.'
      : 'No amount in the QR. Print it once, stick it on the counter, and the customer types whatever they are paying.';
}

/// What the khata QR is for.
enum KhataPurpose {
  /// Customer is paying back what they owe.
  repay,

  /// Customer is taking goods on credit now, and confirming the amount.
  credit,
}

extension KhataPurposeX on KhataPurpose {
  String get wire => name;
  String get label =>
      this == KhataPurpose.repay ? 'Repay udhaar' : 'Take new udhaar';
  String get verb => this == KhataPurpose.repay ? 'paying back' : 'taking';
}

/// A decoded QR of either kind.
class ScannedQr {
  final QrKind kind;
  final AmountMode mode;
  final KhataPurpose purpose;
  final double? amount;
  final String? customerId;
  final String? customerName;
  final String? merchantName;
  final String? vpa;
  final String? ref;
  final String? note;
  final String raw;

  const ScannedQr({
    required this.kind,
    required this.raw,
    this.mode = AmountMode.open,
    this.purpose = KhataPurpose.repay,
    this.amount,
    this.customerId,
    this.customerName,
    this.merchantName,
    this.vpa,
    this.ref,
    this.note,
  });

  bool get hasAmount => amount != null && amount! > 0;
}

class QrPayloads {
  static const khataScheme = 'munim';
  static const khataHost = 'khata';
  static const version = '1';

  // ───────────────────────── build: payment QR ─────────────────────────

  /// NPCI-spec UPI intent string. Omitting `am` makes it a static QR the
  /// customer types an amount into; including it makes it a dynamic QR.
  static String upiPayment({
    required String vpa,
    required String merchantName,
    double? amount,
    String? note,
    String? txnRef,
    String? merchantCode,
  }) {
    final q = <String, String>{
      'pa': vpa,
      'pn': merchantName,
      'cu': 'INR',
    };
    if (amount != null && amount > 0) q['am'] = amount.toStringAsFixed(2);
    if (note != null && note.isNotEmpty) q['tn'] = note;
    if (txnRef != null && txnRef.isNotEmpty) q['tr'] = txnRef;
    if (merchantCode != null && merchantCode.isNotEmpty) q['mc'] = merchantCode;

    final qs = q.entries
        .map((e) =>
            '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    return 'upi://pay?$qs';
  }

  // ───────────────────────── build: khata QR ─────────────────────────

  static String khata({
    required String ref,
    required AmountMode mode,
    required KhataPurpose purpose,
    required String merchantName,
    String? merchantId,
    String? customerId,
    String? customerName,
    double? amount,
    String? vpa,
    String? note,
  }) {
    final q = <String, String>{
      'v': version,
      'ref': ref,
      'mode': mode.wire,
      'pur': purpose.wire,
      'shop': merchantName,
    };
    if (merchantId != null && merchantId.isNotEmpty) q['mid'] = merchantId;
    if (customerId != null && customerId.isNotEmpty) q['cid'] = customerId;
    if (customerName != null && customerName.isNotEmpty) q['cn'] = customerName;
    if (mode == AmountMode.fixed && amount != null && amount > 0) {
      q['amt'] = amount.toStringAsFixed(2);
    }
    if (vpa != null && vpa.isNotEmpty) q['vpa'] = vpa;
    if (note != null && note.isNotEmpty) q['note'] = note;

    final qs = q.entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    return '$khataScheme://$khataHost?$qs';
  }

  // ───────────────────────── parse ─────────────────────────

  static ScannedQr parse(String raw) {
    final text = raw.trim();
    Uri? uri;
    try {
      uri = Uri.parse(text);
    } catch (_) {
      return ScannedQr(kind: QrKind.unknown, raw: text);
    }

    final scheme = uri.scheme.toLowerCase();

    if (scheme == khataScheme) {
      final q = uri.queryParameters;
      return ScannedQr(
        kind: QrKind.khata,
        raw: text,
        mode: q['mode'] == 'fixed' ? AmountMode.fixed : AmountMode.open,
        purpose:
            q['pur'] == 'credit' ? KhataPurpose.credit : KhataPurpose.repay,
        amount: _num(q['amt']),
        customerId: _str(q['cid']),
        customerName: _str(q['cn']),
        merchantName: _str(q['shop']),
        vpa: _str(q['vpa']),
        ref: _str(q['ref']),
        note: _str(q['note']),
      );
    }

    if (scheme == 'upi') {
      final q = uri.queryParameters;
      final amt = _num(q['am']);
      return ScannedQr(
        kind: QrKind.upiPayment,
        raw: text,
        mode: amt != null && amt > 0 ? AmountMode.fixed : AmountMode.open,
        amount: amt,
        merchantName: _str(q['pn']),
        vpa: _str(q['pa']),
        ref: _str(q['tr']),
        note: _str(q['tn']),
      );
    }

    return ScannedQr(kind: QrKind.unknown, raw: text);
  }

  static String? _str(String? v) =>
      (v == null || v.trim().isEmpty) ? null : v.trim();

  static double? _num(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    return double.tryParse(v.trim());
  }

  /// Short, human-readable reference printed under a QR so a merchant can
  /// match a paper slip to a scan.
  static String shortRef(String ref) {
    final clean = ref.replaceAll('-', '').toUpperCase();
    return clean.length <= 8 ? clean : clean.substring(clean.length - 8);
  }
}
