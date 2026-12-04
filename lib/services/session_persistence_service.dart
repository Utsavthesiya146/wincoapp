import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';

/// Persists authenticated member session state and encrypted credentials
/// across app restarts and multi-day gaps when CodeIgniter's 2-hour server
/// `ci_session` cookie expires.
class SessionPersistenceService {
  SessionPersistenceService._();

  static final SessionPersistenceService instance = SessionPersistenceService._();

  static const String _keyIsLoggedIn = 'winco_is_logged_in';
  static const String _keyLastMemberUrl = 'winco_last_member_url';
  static const String _keyEmail = 'winco_member_email';
  static const String _keyPassword = 'winco_member_password';

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  SharedPreferences? _prefs;

  bool _isLoggedIn = false;
  String? _savedEmail;
  String? _savedPassword;
  String _lastMemberUrl = AppConfig.memberDashboardUrl;

  bool get isLoggedIn => _isLoggedIn;
  bool get hasCredentials =>
      (_savedEmail?.isNotEmpty ?? false) &&
      (_savedPassword?.isNotEmpty ?? false);
  String? get savedEmail => _savedEmail;
  String? get savedPassword => _savedPassword;
  String get lastMemberUrl => _lastMemberUrl;

  /// Loads persisted login state and encrypted credentials at app startup.
  Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _isLoggedIn = _prefs?.getBool(_keyIsLoggedIn) ?? false;
      final storedUrl = _prefs?.getString(_keyLastMemberUrl);
      if (storedUrl != null && AppConfig.isAuthenticatedMemberPage(storedUrl)) {
        _lastMemberUrl = storedUrl;
      }

      if (_isLoggedIn) {
        _savedEmail = await _secureStorage.read(key: _keyEmail);
        _savedPassword = await _secureStorage.read(key: _keyPassword);
      }
    } catch (_) {
      _isLoggedIn = false;
    }
  }

  /// Persists confirmed member credentials after a verified login redirect.
  Future<void> saveConfirmedSession({
    String? email,
    String? password,
    String? memberUrl,
  }) async {
    _isLoggedIn = true;
    await _prefs?.setBool(_keyIsLoggedIn, true);

    if (memberUrl != null && AppConfig.isAuthenticatedMemberPage(memberUrl)) {
      _lastMemberUrl = memberUrl;
      await _prefs?.setString(_keyLastMemberUrl, memberUrl);
    }

    if (email != null &&
        email.trim().isNotEmpty &&
        password != null &&
        password.isNotEmpty) {
      _savedEmail = email.trim();
      _savedPassword = password;
      await _secureStorage.write(key: _keyEmail, value: _savedEmail);
      await _secureStorage.write(key: _keyPassword, value: _savedPassword);
    }
  }

  /// Updates the last visited `/member/...` page so tab switching or relaunch
  /// resumes directly on the member portal.
  Future<void> updateLastMemberUrl(String memberUrl) async {
    if (!AppConfig.isAuthenticatedMemberPage(memberUrl)) return;
    _lastMemberUrl = memberUrl;
    await _prefs?.setString(_keyLastMemberUrl, memberUrl);
  }

  /// Clears saved credentials and active session state on explicit logout.
  Future<void> clearSession() async {
    _isLoggedIn = false;
    _savedEmail = null;
    _savedPassword = null;
    _lastMemberUrl = AppConfig.memberDashboardUrl;

    await _prefs?.remove(_keyIsLoggedIn);
    await _prefs?.remove(_keyLastMemberUrl);
    await _secureStorage.delete(key: _keyEmail);
    await _secureStorage.delete(key: _keyPassword);
  }
}

