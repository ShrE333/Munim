import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where credentials come from, in priority order:
///
///   1. Runtime values the merchant typed into Profile -> Developer settings
///      (stored in SharedPreferences, survive restarts, no rebuild needed).
///   2. Compile-time values passed as --dart-define at build time.
///   3. Nothing -> the app runs in Simulated mode and every feature still works.
///
/// The app is designed so that *no feature ever disappears* when a key is
/// missing. Paytm calls fall back to a local sandbox simulator and Grok falls
/// back to the deterministic MunimBrain. The UI always says which mode it is
/// in, so a demo can never silently pretend to be live when it is not.
class AppConfig extends ChangeNotifier {
  AppConfig._();
  static final AppConfig instance = AppConfig._();

  // ── compile-time defaults (flutter run --dart-define=PAYTM_MID=...) ──
  static const _dMid = String.fromEnvironment('PAYTM_MID');
  static const _dKey = String.fromEnvironment('PAYTM_KEY');
  static const _dHost = String.fromEnvironment('PAYTM_HOST');
  static const _dGrok = String.fromEnvironment('GROK_KEY');
  static const _dGrokModel = String.fromEnvironment('GROK_MODEL');

  /// Baked in so a freshly installed APK syncs with no setup. Overridable at
  /// build time with --dart-define=NEON_URL=..., or at runtime in Developer
  /// settings, so pointing a build at a different branch needs no code change.
  static const _dNeonConn = String.fromEnvironment(
    'NEON_CONN',
    defaultValue: defaultNeonConnUri,
  );
  static const _dMerchantId = String.fromEnvironment(
    'MERCHANT_ID',
    defaultValue: 'demo-merchant',
  );

  static const _kMid = 'cfg.paytm.mid';
  static const _kKey = 'cfg.paytm.key';
  static const _kHost = 'cfg.paytm.host';
  static const _kGrok = 'cfg.grok.key';
  static const _kGrokModel = 'cfg.grok.model';
  static const _kUpi = 'cfg.upi.vpa';
  static const _kNeonConn = 'cfg.neon.conn';
  static const _kMerchantId = 'cfg.merchant.id';
  static const _kCloudOn = 'cfg.neon.enabled';

  SharedPreferences? _prefs;

  String _paytmMid = _dMid;
  String _paytmKey = _dKey;
  String _paytmHost = _dHost.isEmpty ? stagingHost : _dHost;
  String _grokKey = _dGrok;
  String _grokModel = _dGrokModel;
  String _upiVpa = '';
  String _neonConn = _dNeonConn;
  String _merchantId = _dMerchantId;
  bool _cloudOn = true;

  /// Older MIDs live on paytm.in; newer ones are provisioned on
  /// paytmpayments.com. They are not interchangeable — use whichever host
  /// your Paytm dashboard shows for your MID.
  static const stagingHost = 'securegw-stage.paytm.in';
  static const stagingHostAlt = 'securegw-stage.paytmpayments.com';
  static const productionHost = 'securegw.paytm.in';

  static const knownHosts = [stagingHost, stagingHostAlt, productionHost];

  /// Connection string for the Neon branch holding db/neon_schema.sql.
  ///
  /// Reached over Neon's SQL-over-HTTPS endpoint rather than a Postgres
  /// driver, which is what lets the same code run on Android and on the web
  /// build. Neon's Data API was the first choice, but it demands a JWT from a
  /// configured auth provider, and this prototype has no login to issue one.
  ///
  /// This string grants full access to the database and it ships inside the
  /// APK, so anyone who receives the file can extract it. That is a deliberate
  /// prototype trade for a hackathon demo over simulated data: there is no
  /// real money, no personal information, and nothing here that production
  /// should copy. Production puts this behind a backend the app never sees.
  static const defaultNeonConnUri =
      'postgresql://neondb_owner:npg_RA9PCByOhb3l'
      '@ep-proud-wind-biq3sv5q.c-5.ap-southeast-1.aws.neon.tech'
      '/neondb?sslmode=require';

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final p = _prefs!;
    _paytmMid = p.getString(_kMid) ?? _dMid;
    _paytmKey = p.getString(_kKey) ?? _dKey;
    _paytmHost = p.getString(_kHost) ?? (_dHost.isEmpty ? stagingHost : _dHost);
    _grokKey = p.getString(_kGrok) ?? _dGrok;
    _grokModel = p.getString(_kGrokModel) ?? _dGrokModel;
    _upiVpa = p.getString(_kUpi) ?? '';
    _neonConn = p.getString(_kNeonConn) ?? _dNeonConn;
    _merchantId = p.getString(_kMerchantId) ?? _dMerchantId;
    _cloudOn = p.getBool(_kCloudOn) ?? true;
    notifyListeners();
  }

  // ── Paytm ──────────────────────────────────────────────────────────────
  String get paytmMid => _paytmMid.trim();
  String get paytmKey => _paytmKey.trim();
  String get paytmHost => _paytmHost.trim();

  /// True once we have enough to actually sign a request.
  bool get paytmLive => paytmMid.isNotEmpty && paytmKey.isNotEmpty;

  bool get isProductionHost => paytmHost == productionHost;

  // ── Grok ───────────────────────────────────────────────────────────────
  String get grokKey => _grokKey.trim();

  /// Empty means "ask the API which models exist and pick the best one".
  /// xAI has renamed models repeatedly (grok-4, 4.3, 4.5, 4.6, 4.7), so
  /// hardcoding a name is the main way this integration breaks.
  String get grokModel => _grokModel.trim();
  bool get grokLive => grokKey.isNotEmpty;

  // ── Merchant UPI handle used inside generated QR codes ─────────────────
  String get upiVpa => _upiVpa.trim();

  // ── Neon (shared Postgres over SQL-on-HTTPS) ───────────────────────────
  String get neonConnUri => _neonConn.trim();

  /// Host extracted from the connection string, which is also where the
  /// SQL-over-HTTP endpoint lives (`https://<host>/sql`).
  String get neonHost {
    final u = neonConnUri;
    if (!u.contains('@')) return '';
    return u.split('@').last.split('/').first.split('?').first;
  }

  /// Scopes every row. All devices share 'demo-merchant' by default, so the
  /// whole team sees one book; give a device its own id to isolate it.
  String get merchantId =>
      _merchantId.trim().isEmpty ? 'demo-merchant' : _merchantId.trim();

  /// Lets the merchant pull the plug on syncing without wiping the URL —
  /// useful on bad venue wifi, where a dead network is worse than no cloud.
  bool get cloudEnabled => _cloudOn;

  bool get neonLive => _cloudOn && neonHost.isNotEmpty;

  Future<void> setPaytm({String? mid, String? key, String? host}) async {
    if (mid != null) _paytmMid = mid;
    if (key != null) _paytmKey = key;
    if (host != null) _paytmHost = host;
    await _prefs?.setString(_kMid, _paytmMid);
    await _prefs?.setString(_kKey, _paytmKey);
    await _prefs?.setString(_kHost, _paytmHost);
    notifyListeners();
  }

  Future<void> setGrok({String? key, String? model}) async {
    if (key != null) _grokKey = key;
    if (model != null) _grokModel = model;
    await _prefs?.setString(_kGrok, _grokKey);
    await _prefs?.setString(_kGrokModel, _grokModel);
    notifyListeners();
  }

  Future<void> setNeon({
    String? connUri,
    String? merchantId,
    bool? enabled,
  }) async {
    if (connUri != null) _neonConn = connUri;
    if (merchantId != null) _merchantId = merchantId;
    if (enabled != null) _cloudOn = enabled;
    await _prefs?.setString(_kNeonConn, _neonConn);
    await _prefs?.setString(_kMerchantId, _merchantId);
    await _prefs?.setBool(_kCloudOn, _cloudOn);
    notifyListeners();
  }

  Future<void> setUpiVpa(String vpa) async {
    _upiVpa = vpa;
    await _prefs?.setString(_kUpi, _upiVpa);
    notifyListeners();
  }

  Future<void> clearAll() async {
    for (final k in [
      _kMid,
      _kKey,
      _kHost,
      _kGrok,
      _kGrokModel,
      _kUpi,
      _kNeonConn,
      _kMerchantId,
      _kCloudOn,
    ]) {
      await _prefs?.remove(k);
    }
    _paytmMid = _dMid;
    _paytmKey = _dKey;
    _paytmHost = _dHost.isEmpty ? stagingHost : _dHost;
    _grokKey = _dGrok;
    _grokModel = _dGrokModel;
    _upiVpa = '';
    _neonConn = _dNeonConn;
    _merchantId = _dMerchantId;
    _cloudOn = true;
    notifyListeners();
  }

  /// Short label for the status pill shown in the UI. Never claims more than
  /// is actually configured, so a demo cannot imply a live call it did not
  /// make.
  String get modeLabel {
    final live = [
      if (paytmLive) 'Paytm',
      if (grokLive) 'Grok',
      if (neonLive) 'Cloud',
    ];
    if (live.isEmpty) return 'Simulated';
    if (live.length == 3) return 'All live';
    return '${live.join(' + ')} live';
  }
}
