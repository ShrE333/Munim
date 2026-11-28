import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:http/http.dart' as http;

import '../config/app_config.dart';

/// Result of a gateway call. [simulated] is surfaced in the UI so a demo can
/// never silently imply a live transaction happened when it did not.
class GatewayResult {
  final bool ok;
  final String message;
  final Map<String, dynamic> data;
  final bool simulated;

  const GatewayResult({
    required this.ok,
    required this.message,
    this.data = const {},
    required this.simulated,
  });

  String? get txnToken => data['txnToken'] as String?;
  String? get orderId => data['orderId'] as String?;
  String? get txnId => data['txnId'] as String?;
  String? get status => data['resultStatus'] as String?;
}

/// Paytm Payment Gateway client.
///
/// Signs requests with Paytm's documented checksum scheme and talks to the
/// staging host. When no MID/key is configured it runs a local sandbox that
/// mimics the same response shapes, so every screen behaves identically.
///
/// ⚠️  The merchant key is used on-device here because this prototype has no
/// backend. Paytm requires checksum generation to happen server-side in
/// production — shipping the key in an APK would let anyone sign requests as
/// this merchant. For the hackathon demo this is the pragmatic choice; the
/// call sites are isolated in this one file so moving them behind a server is
/// a contained change.
class PaytmGateway {
  PaytmGateway._();
  static final PaytmGateway instance = PaytmGateway._();

  final _cfg = AppConfig.instance;
  final _rand = Random();

  /// Fixed IV mandated by Paytm's checksum spec.
  static const _iv = '@@@@&&&&####\$\$\$\$';

  // ───────────────────────── checksum ─────────────────────────

  String _randomSalt(int len) {
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    return List.generate(len, (_) => chars[_rand.nextInt(chars.length)]).join();
  }

  /// Paytm signature: AES-128-CBC( sha256(payload|salt) + salt ), base64.
  String generateSignature(String payload, String merchantKey) {
    final salt = _randomSalt(4);
    final hash = sha256.convert(utf8.encode('$payload|$salt')).toString();
    final hashWithSalt = '$hash$salt';

    final key = enc.Key.fromUtf8(_normaliseKey(merchantKey));
    final encrypter = enc.Encrypter(
      enc.AES(key, mode: enc.AESMode.cbc, padding: 'PKCS7'),
    );
    return encrypter.encrypt(hashWithSalt, iv: enc.IV.fromUtf8(_iv)).base64;
  }

  /// AES needs exactly 16/24/32 bytes. Paytm keys are 16; pad or trim
  /// defensively so a mistyped key gives a clean API error instead of a crash.
  String _normaliseKey(String k) {
    if (k.length >= 32) return k.substring(0, 32);
    if (k.length >= 24) return k.substring(0, 24);
    if (k.length >= 16) return k.substring(0, 16);
    return k.padRight(16, '0');
  }

  bool verifySignature(String payload, String merchantKey, String signature) {
    try {
      final key = enc.Key.fromUtf8(_normaliseKey(merchantKey));
      final encrypter = enc.Encrypter(
        enc.AES(key, mode: enc.AESMode.cbc, padding: 'PKCS7'),
      );
      final decrypted = encrypter.decrypt64(signature, iv: enc.IV.fromUtf8(_iv));
      if (decrypted.length < 5) return false;
      final salt = decrypted.substring(decrypted.length - 4);
      final expected =
          sha256.convert(utf8.encode('$payload|$salt')).toString() + salt;
      return expected == decrypted;
    } catch (_) {
      return false;
    }
  }

  // ───────────────────────── orders ─────────────────────────

  String newOrderId() =>
      'MUNIM${DateTime.now().millisecondsSinceEpoch.toString().substring(4)}';

  /// Creates a transaction on the Paytm gateway and returns a txnToken.
  ///
  /// This is the call that makes a "fake" (staging) transaction real: the
  /// order shows up under Test Data on the Paytm dashboard.
  Future<GatewayResult> initiateTransaction({
    required double amount,
    required String orderId,
    String customerId = 'CUST001',
    String? note,
  }) async {
    if (!_cfg.paytmLive) {
      return _simulateInitiate(amount, orderId);
    }

    final body = <String, dynamic>{
      'requestType': 'Payment',
      'mid': _cfg.paytmMid,
      'websiteName': _cfg.isProductionHost ? 'DEFAULT' : 'WEBSTAGING',
      'orderId': orderId,
      'callbackUrl':
          'https://${_cfg.paytmHost}/theia/paytmCallback?ORDER_ID=$orderId',
      'txnAmount': {
        'value': amount.toStringAsFixed(2),
        'currency': 'INR',
      },
      'userInfo': {'custId': customerId},
    };

    final payload = jsonEncode(body);
    final signature = generateSignature(payload, _cfg.paytmKey);

    final uri = Uri.https(
      _cfg.paytmHost,
      '/theia/api/v1/initiateTransaction',
      {'mid': _cfg.paytmMid, 'orderId': orderId},
    );

    try {
      final res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'body': body,
              'head': {'signature': signature},
            }),
          )
          .timeout(const Duration(seconds: 20));

      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final resBody = (json['body'] ?? {}) as Map<String, dynamic>;
      final result = (resBody['resultInfo'] ?? {}) as Map<String, dynamic>;
      final code = result['resultCode']?.toString() ?? '';
      final ok = code == '0000';

      return GatewayResult(
        ok: ok,
        message: ok
            ? 'Order $orderId created on Paytm staging'
            : (result['resultMsg']?.toString() ??
                'Paytm returned HTTP ${res.statusCode}'),
        data: {
          'txnToken': resBody['txnToken'],
          'orderId': orderId,
          'resultCode': code,
          'raw': resBody,
        },
        simulated: false,
      );
    } catch (e) {
      // A network failure must not kill a live demo — degrade to the sandbox
      // and say so plainly.
      final sim = await _simulateInitiate(amount, orderId);
      return GatewayResult(
        ok: sim.ok,
        message: 'Paytm unreachable (${_short(e)}) — used local sandbox',
        data: sim.data,
        simulated: true,
      );
    }
  }

  /// Polls the real status of an order.
  Future<GatewayResult> orderStatus(String orderId) async {
    if (!_cfg.paytmLive) {
      return GatewayResult(
        ok: true,
        message: 'Sandbox: order $orderId marked TXN_SUCCESS',
        data: {
          'orderId': orderId,
          'resultStatus': 'TXN_SUCCESS',
          'txnId': 'SIM${_rand.nextInt(999999999)}',
        },
        simulated: true,
      );
    }

    final body = {'mid': _cfg.paytmMid, 'orderId': orderId};
    final payload = jsonEncode(body);
    final signature = generateSignature(payload, _cfg.paytmKey);

    try {
      final res = await http
          .post(
            Uri.https(_cfg.paytmHost, '/v3/order/status'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'body': body,
              'head': {'signature': signature},
            }),
          )
          .timeout(const Duration(seconds: 20));

      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final resBody = (json['body'] ?? {}) as Map<String, dynamic>;
      final result = (resBody['resultInfo'] ?? {}) as Map<String, dynamic>;
      final status = result['resultStatus']?.toString() ?? 'UNKNOWN';

      return GatewayResult(
        ok: status == 'TXN_SUCCESS',
        message: result['resultMsg']?.toString() ?? status,
        data: {
          'orderId': orderId,
          'resultStatus': status,
          'txnId': resBody['txnId'],
          'bankTxnId': resBody['bankTxnId'],
          'txnAmount': resBody['txnAmount'],
          'paymentMode': resBody['paymentMode'],
          'raw': resBody,
        },
        simulated: false,
      );
    } catch (e) {
      return GatewayResult(
        ok: false,
        message: 'Status check failed: ${_short(e)}',
        simulated: false,
      );
    }
  }

  Future<GatewayResult> _simulateInitiate(double amount, String orderId) async {
    await Future<void>.delayed(const Duration(milliseconds: 650));
    return GatewayResult(
      ok: true,
      message: 'Sandbox order created (no Paytm credentials configured)',
      data: {
        'txnToken': 'SIMTOKEN${_rand.nextInt(99999999)}',
        'orderId': orderId,
        'resultCode': '0000',
      },
      simulated: true,
    );
  }

  /// Verifies the configured credentials actually work, by creating a ₹1
  /// order and reading the result code back.
  Future<GatewayResult> testCredentials() async {
    if (!_cfg.paytmLive) {
      return const GatewayResult(
        ok: false,
        message: 'No MID / merchant key saved yet',
        simulated: true,
      );
    }
    final r = await initiateTransaction(
      amount: 1.00,
      orderId: 'TEST${DateTime.now().millisecondsSinceEpoch}',
      note: 'credential check',
    );
    if (r.simulated) {
      return GatewayResult(
          ok: false, message: r.message, simulated: true, data: r.data);
    }
    return GatewayResult(
      ok: r.ok,
      message: r.ok
          ? 'Credentials valid — Paytm accepted a signed ₹1 test order'
          : 'Paytm rejected the request: ${r.message}',
      data: r.data,
      simulated: false,
    );
  }

  static String _short(Object e) {
    final s = e.toString();
    return s.length > 80 ? '${s.substring(0, 80)}…' : s;
  }
}
