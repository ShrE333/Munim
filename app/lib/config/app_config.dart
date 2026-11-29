import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where credentials come from, in priority order:
///
///   1. Runtime values typed into Profile -> Developer settings
///      (stored in SharedPreferences, survive restarts, no rebuild needed).
///   2. Compile-time values passed as --dart-define at build time.
///   3. Nothing -> the app runs on its local book and every feature still
///      works, labelled as offline.
///
/// The app is designed so that *no feature ever disappears* when the backend
/// is absent: it falls back to the on-device ledger and the deterministic
/// MunimBrain, and the UI always says which mode it is in, so a demo can
/// never silently pretend to be live when it is not.
///
/// Nothing in here ships with a secret baked in, and only two values live
/// here at all. Everything else — the database password, and the credentials
/// for Paytm, Bolna, WAHA and Sarvam — belongs to the backend. The app does
/// not call those services and must never hold a key for one: a key inside a
/// shipped APK is a key anyone who receives the file can extract and spend.
class AppConfig extends ChangeNotifier {
  AppConfig._();
  static final AppConfig instance = AppConfig._();

  // ── compile-time defaults (flutter run --dart-define=API_URL=...) ──
  static const _dApiUrl = String.fromEnvironment('API_URL');
  static const _dApiKey = String.fromEnvironment('API_KEY');

  static const _kUpi = 'cfg.upi.vpa';
  static const _kApiUrl = 'cfg.api.url';
  static const _kApiKey = 'cfg.api.key';

  SharedPreferences? _prefs;

  String _upiVpa = '';
  String _apiUrl = _dApiUrl;
  String _apiKey = _dApiKey;

  /// Header the backend authenticates every request with.
  static const apiKeyHeader = 'X-API-Key';

  /// How often the app asks the backend what has changed. Three seconds is
  /// the agreed contract: fast enough that an approval or an incoming payment
  /// feels live on stage, slow enough to be kind to a free-tier host.
  static const eventPollInterval = Duration(seconds: 3);

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final p = _prefs!;
    _upiVpa = p.getString(_kUpi) ?? '';
    _apiUrl = p.getString(_kApiUrl) ?? _dApiUrl;
    _apiKey = p.getString(_kApiKey) ?? _dApiKey;
    notifyListeners();
  }

  // ── Backend ────────────────────────────────────────────────────────────

  /// Trailing slashes trimmed, so callers can join paths without doubling up.
  String get apiUrl => _apiUrl.trim().replaceAll(RegExp(r'/+$'), '');
  String get apiKey => _apiKey.trim();

  /// True once there is somewhere to send a request. The key may legitimately
  /// be blank against a backend running without auth in development.
  bool get apiLive => apiUrl.isNotEmpty;

  Future<void> setApi({String? url, String? key}) async {
    if (url != null) _apiUrl = url;
    if (key != null) _apiKey = key;
    await _prefs?.setString(_kApiUrl, _apiUrl);
    await _prefs?.setString(_kApiKey, _apiKey);
    notifyListeners();
  }

  // ── Merchant UPI handle used inside generated QR codes ─────────────────
  String get upiVpa => _upiVpa.trim();

  Future<void> setUpiVpa(String vpa) async {
    _upiVpa = vpa;
    await _prefs?.setString(_kUpi, _upiVpa);
    notifyListeners();
  }

  Future<void> clearAll() async {
    for (final k in [_kUpi, _kApiUrl, _kApiKey]) {
      await _prefs?.remove(k);
    }
    _upiVpa = '';
    _apiUrl = _dApiUrl;
    _apiKey = _dApiKey;
    notifyListeners();
  }

  /// Short label for the status pill shown in the UI. Never claims more than
  /// is actually configured, so a demo cannot imply a live call it did not
  /// make.
  String get modeLabel => apiLive ? 'Backend live' : 'Offline demo';
}
