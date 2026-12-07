import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../constants/app_config.dart';
import 'api_client.dart';
import 'local_cache_service.dart';
import 'pin_lock_service.dart';

enum SessionStatus {
  restoring,
  unauthenticated,
  passwordRecovery,
  pinLocked,
  authenticated,
}

class AuthUserInfo {
  const AuthUserInfo({required this.id, required this.email});
  final String id;
  final String email;
}

/// Restores, validates and locks the parent session.
///
/// The API client is created in the constructor body (not as a field
/// initialiser) because its token/unauthorised callbacks are instance members
/// and therefore cannot be referenced before `this` exists.
class SessionService extends ChangeNotifier {
  SessionService({
    FlutterSecureStorage? storage,
    ApiClient? apiClient,
    bool skipSupabaseInit = false,
    bool skipBootstrap = false,
    PinLockService? pinLock,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _skipSupabaseInit = skipSupabaseInit,
       _skipBootstrap = skipBootstrap,
       _pinLock = pinLock ?? PinLockService.instance {
    _api =
        apiClient ??
        ApiClient(
          tokenProvider: readAccessToken,
          onUnauthorized: handleUnauthorized,
        );
  }

  /// Injected session from [SessionGate]. Tests use this instead of the
  /// singleton so a single session can be shared by the whole widget tree.
  final bool _skipBootstrap;

  bool get skipBootstrap => _skipBootstrap;

  static final SessionService instance = SessionService();

  static const String _tokenKey = 'nurturesteps_access_token';
  static const String _refreshTokenKey = 'nurturesteps_refresh_token';
  static const String _userIdKey = 'nurturesteps_user_id';
  static const String _userEmailKey = 'nurturesteps_user_email';

  /// Cache namespace shared by all accounts. A single log-out wipes the whole
  /// cache, so two accounts on one device can never see each other's data.
  static const List<String> dataCacheKeys = <String>[
    'child_profiles_v1',
    'selected_child_id_v1',
    'assessments_v1',
    'assessment_drafts_v1',
    'observations_v1',
    'screen_time_v1',
    'activity_progress_v1',
    'reports_v1',
    'chat_history_v1',
  ];

  final FlutterSecureStorage _storage;
  final bool _skipSupabaseInit;
  final PinLockService _pinLock;

  late final ApiClient _api;

  SessionStatus _status = SessionStatus.restoring;
  AuthUserInfo? _user;
  String? _inMemoryToken;
  String? _sessionMessage;
  bool _supabaseReady = false;
  bool _recoverySession = false;
  StreamSubscription<AuthState>? _authSub;

  DateTime? _emailCooldownUntil;
  Timer? _cooldownTimer;

  SessionStatus get status => _status;
  AuthUserInfo? get user => _user;

  ApiClient get api => _api;
  bool get isAuthenticated => _status == SessionStatus.authenticated;
  bool get hasRecoverySession =>
      _recoverySession &&
      _supabaseReady &&
      Supabase.instance.client.auth.currentSession != null;
  String? get sessionMessage => _sessionMessage;

  void clearSessionMessage() {
    _sessionMessage = null;
  }

  int get emailCooldownSeconds {
    final until = _emailCooldownUntil;
    if (until == null) return 0;
    final diff = until.difference(DateTime.now()).inSeconds;
    return diff > 0 ? diff : 0;
  }

  void _startEmailCooldown([int seconds = 60]) {
    _emailCooldownUntil = DateTime.now().add(Duration(seconds: seconds));
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (emailCooldownSeconds <= 0) {
        _emailCooldownUntil = null;
        timer.cancel();
      }
      notifyListeners();
    });
    notifyListeners();
  }

  /// Translates raw auth exceptions into plain-language messages.
  static ApiException mapAuthException(Object error) {
    if (error is ApiException) return error;

    if (error is AuthException) {
      final code = (error.code ?? '').toLowerCase();
      final status = int.tryParse(error.statusCode ?? '') ?? 400;
      final msgLower = error.message.toLowerCase();

      if (status == 429 ||
          code == 'over_email_send_rate_limit' ||
          code == 'over_request_rate_limit' ||
          msgLower.contains('rate limit')) {
        return const ApiException(
          429,
          'Too many verification or recovery emails were requested right now. '
          'Supabase\u2019s default email service allows only a few emails per hour. '
          'Please wait before trying again, sign in with an existing account, '
          'or disable "Confirm email" in Supabase Authentication \u2192 Providers \u2192 Email.',
        );
      }
      if (code == 'invalid_credentials' ||
          msgLower.contains('invalid login credentials')) {
        return const ApiException(
          401,
          'Incorrect email or password. Please check your details and try again.',
        );
      }
      if (code == 'email_not_confirmed' ||
          msgLower.contains('email not confirmed')) {
        return const ApiException(
          401,
          'Your email is not confirmed yet. Check your inbox for the verification link, '
          'or disable "Confirm email" in Supabase Auth settings for testing.',
        );
      }
      if (code == 'user_already_exists' ||
          code == 'email_exists' ||
          msgLower.contains('already registered') ||
          msgLower.contains('user already exists') ||
          msgLower.contains('already in use') ||
          msgLower.contains('already exists')) {
        return const ApiException(
          400,
          'This email is already registered. Please choose another one.',
        );
      }
      if (code == 'weak_password') {
        return const ApiException(
          422,
          'Please choose a stronger password (at least 8 characters).',
        );
      }
      if (code == 'session_not_found' ||
          code == 'session_missing' ||
          msgLower.contains('auth session missing')) {
        return const ApiException(
          401,
          'Your password reset session is missing or has expired. Open the latest '
          'recovery link from your email on this same device and try again.',
        );
      }
      if (code == 'otp_expired' ||
          code == 'token_expired' ||
          msgLower.contains('token has expired') ||
          msgLower.contains('link is invalid or has expired')) {
        return const ApiException(
          401,
          'This recovery link has expired or was already used. Request a new '
          'password reset email and open the newest link.',
        );
      }
      if (code == 'same_password' ||
          msgLower.contains('should be different from the old password')) {
        return const ApiException(
          422,
          'Your new password must be different from your current password.',
        );
      }
      return ApiException(status, error.message);
    }

    return ApiException(0, error.toString().replaceFirst('Exception: ', ''));
  }

  Future<void> initializeSupabase() async {
    if (_skipSupabaseInit || _supabaseReady) return;
    try {
      await Supabase.initialize(
        url: AppConfig.supabaseUrl,
        // ignore: deprecated_member_use
        anonKey: AppConfig.supabasePublishableKey,
      );
      _supabaseReady = true;
      _authSub ??= Supabase.instance.client.auth.onAuthStateChange.listen((
        data,
      ) {
        if (data.event == AuthChangeEvent.passwordRecovery) {
          _recoverySession = true;
          _status = SessionStatus.passwordRecovery;
          notifyListeners();
        }
      });
      // Web PKCE fallback: if the redirect URL carries a code and the client
      // has not already established a session, exchange it manually. On mobile
      // supabase_flutter consumes the deep link automatically and fires the
      // passwordRecovery auth event handled above.
      final code = Uri.base.queryParameters['code'];
      if (code != null &&
          code.isNotEmpty &&
          Supabase.instance.client.auth.currentSession == null) {
        try {
          await Supabase.instance.client.auth.exchangeCodeForSession(code);
          _recoverySession = true;
          _status = SessionStatus.passwordRecovery;
          notifyListeners();
        } catch (err) {
          debugPrint('PKCE code exchange skipped: $err');
        }
      }
    } catch (err) {
      debugPrint('Supabase client init skipped/offline: $err');
    }
    // Cold-start deep links may establish the session before the auth
    // listener attaches; treat an existing session during bootstrap as recovery.
    if (_supabaseReady &&
        _status == SessionStatus.restoring &&
        Supabase.instance.client.auth.currentSession != null) {
      _recoverySession = true;
      _status = SessionStatus.passwordRecovery;
      notifyListeners();
    }
  }

  Future<String?> readAccessToken() async {
    if (_inMemoryToken != null && _inMemoryToken!.isNotEmpty) {
      return _inMemoryToken;
    }
    try {
      final stored = await _storage.read(key: _tokenKey);
      if (stored != null && stored.isNotEmpty) {
        _inMemoryToken = stored;
      }
      return stored;
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistToken(
    String token,
    String userId,
    String email, {
    String? refreshToken,
  }) async {
    _inMemoryToken = token;
    try {
      await _storage.write(key: _tokenKey, value: token);
      if (refreshToken != null && refreshToken.isNotEmpty) {
        await _storage.write(key: _refreshTokenKey, value: refreshToken);
      }
      await _storage.write(key: _userIdKey, value: userId);
      await _storage.write(key: _userEmailKey, value: email);
    } catch (_) {}
  }

  Future<void> _clearStoredCredentials() async {
    _inMemoryToken = null;
    try {
      await _storage.delete(key: _tokenKey);
      await _storage.delete(key: _refreshTokenKey);
      await _storage.delete(key: _userIdKey);
      await _storage.delete(key: _userEmailKey);
    } catch (_) {}
  }

  /// App lock is optional. A parent who has not enabled a PIN goes straight to
  /// the dashboard; only an explicitly enabled PIN gates the session.
  Future<void> _enterPostAuthState() async {
    final pinEnabled = await _pinLock.isPinEnabled();
    _status = pinEnabled
        ? SessionStatus.pinLocked
        : SessionStatus.authenticated;
  }

  /// Refreshes an expired Supabase JWT using the stored refresh token.
  /// Returns the refreshed session, or null when refresh is unavailable.
  Future<Session?> _tryRefreshSession(String refreshToken) async {
    if (!_supabaseReady) return null;
    try {
      final auth = Supabase.instance.client.auth;
      final response = await auth.refreshSession(refreshToken);
      return response.session;
    } catch (err) {
      debugPrint('Token refresh failed: $err');
      return null;
    }
  }

  Future<void> handleUnauthorized() async {
    // During restore the refresh-token flow handles 401s itself; clearing here
    // would discard the refresh token before it can be used.
    if (_status == SessionStatus.restoring) return;
    if (_status == SessionStatus.unauthenticated && _user == null) return;
    await _clearStoredCredentials();
    _recoverySession = false;
    _user = null;
    _sessionMessage = 'Your session expired. Please sign in again.';
    _status = SessionStatus.unauthenticated;
    notifyListeners();
  }

  Future<void> restore() async {
    _status = SessionStatus.restoring;
    _sessionMessage = null;
    notifyListeners();

    await initializeSupabase();

    // A recovery link signed the user in through Supabase. Keep the recovery
    // screen instead of overwriting it with the normal cached-session flow.
    if (_status == SessionStatus.passwordRecovery) {
      notifyListeners();
      return;
    }

    String? token;
    String? refreshToken;
    String? cachedUid;
    String? cachedEmail;

    try {
      token = await _storage.read(key: _tokenKey);
      refreshToken = await _storage.read(key: _refreshTokenKey);
      cachedUid = await _storage.read(key: _userIdKey);
      cachedEmail = await _storage.read(key: _userEmailKey);
    } catch (_) {}

    if (token == null || token.isEmpty) {
      _user = null;
      _status = SessionStatus.unauthenticated;
      notifyListeners();
      return;
    }

    _inMemoryToken = token;
    var unauthorized = false;

    // Verify stored token against FastAPI /api/v1/auth/me
    try {
      final resp = await _api.get('${AppConfig.apiPrefix}/auth/me');
      final data = resp['data'];
      if (data is Map) {
        final uid = (data['user_id'] ?? cachedUid ?? '').toString();
        final email = (data['email'] ?? cachedEmail ?? '').toString();
        if (uid.isNotEmpty) {
          await _persistToken(token, uid, email, refreshToken: refreshToken);
          _sessionMessage = null;
          _user = AuthUserInfo(id: uid, email: email);
          _pinLock.setActiveAccount(uid);
          await _enterPostAuthState();
          notifyListeners();
          return;
        }
      }
    } on ApiException catch (err) {
      if (err.isUnauthorized) {
        unauthorized = true;
      }
      // Network error: allow cached session to proceed to PIN lock if uid exists
    }

    // Access token expired: refresh once with the stored refresh token.
    if (unauthorized && refreshToken != null && refreshToken.isNotEmpty) {
      final refreshed = await _tryRefreshSession(refreshToken);
      if (refreshed != null) {
        final newToken = refreshed.accessToken;
        final uid = refreshed.user.id;
        final email = refreshed.user.email ?? cachedEmail ?? '';
        if (uid.isNotEmpty) {
          await _persistToken(
            newToken,
            uid,
            email,
            refreshToken: refreshed.refreshToken,
          );
          _user = AuthUserInfo(id: uid, email: email);
          _pinLock.setActiveAccount(uid);
          await _enterPostAuthState();
          notifyListeners();
          return;
        }
      }
    }

    if (unauthorized) {
      await _clearStoredCredentials();
      _recoverySession = false;
      _user = null;
      _sessionMessage = 'Your session expired. Please sign in again.';
      _status = SessionStatus.unauthenticated;
      notifyListeners();
      return;
    }

    if (cachedUid == null || cachedUid.isEmpty) {
      await _clearStoredCredentials();
      _user = null;
      _status = SessionStatus.unauthenticated;
      notifyListeners();
      return;
    }

    _user = AuthUserInfo(id: cachedUid, email: cachedEmail ?? '');
    _pinLock.setActiveAccount(cachedUid);
    await _enterPostAuthState();
    notifyListeners();
  }

  Future<void> unlockWithPin() async {
    if (_user != null) {
      _status = SessionStatus.authenticated;
      notifyListeners();
    }
  }

  /// Re-locks the app after inactivity only when the parent enabled app lock.
  /// Without a PIN the session stays restorable instead of being signed out.
  void lockForInactivity() {
    if (_status != SessionStatus.authenticated) return;
    _pinLock.isPinEnabled().then((enabled) {
      if (enabled && _status == SessionStatus.authenticated) {
        _status = SessionStatus.pinLocked;
        notifyListeners();
      }
    });
  }

  Future<void> login({required String email, required String password}) async {
    _sessionMessage = null;
    _recoverySession = false;
    final resp = await _api.post(
      '${AppConfig.apiPrefix}/auth/login',
      body: {'email': email.trim(), 'password': password},
      authenticated: false,
    );
    final data = Map<String, dynamic>.from((resp['data'] as Map?) ?? {});
    final token = (data['access_token'] ?? '').toString();
    final userId = (data['user_id'] ?? '').toString();
    final userEmail = (data['email'] ?? email.trim()).toString();
    final refreshToken = data['refresh_token']?.toString();

    if (token.isEmpty || userId.isEmpty) {
      throw const ApiException(401, 'Login failed. Invalid server response.');
    }

    await _persistToken(token, userId, userEmail, refreshToken: refreshToken);
    _user = AuthUserInfo(id: userId, email: userEmail);
    _pinLock.setActiveAccount(userId);
    await _enterPostAuthState();
    notifyListeners();
  }

  /// Forgotten-PIN recovery. The PIN for the signed-in account is only removed
  /// after the account password has been verified successfully, so possession
  /// of an unlocked device is not enough to clear app lock.
  Future<void> resetPinWithPassword({
    required String email,
    required String password,
  }) async {
    await login(email: email, password: password);
    // login() binds the account and may leave the session PIN-locked because
    // the old PIN still exists; remove it now that the password was verified.
    await _pinLock.removePin();
    _status = SessionStatus.authenticated;
    notifyListeners();
  }

  Future<bool> register({
    required String email,
    required String password,
    required String fullName,
  }) async {
    if (emailCooldownSeconds > 0) {
      throw ApiException(
        429,
        'Please wait $emailCooldownSeconds seconds before submitting another registration request.',
      );
    }

    try {
      final resp = await _api.post(
        '${AppConfig.apiPrefix}/auth/register',
        body: {
          'email': email.trim(),
          'password': password,
          if (fullName.trim().isNotEmpty) 'full_name': fullName.trim(),
        },
        authenticated: false,
      );
      final data = Map<String, dynamic>.from((resp['data'] as Map?) ?? {});
      final requiresVerification = data['email_verification_required'] == true;
      if (requiresVerification) {
        _startEmailCooldown(60);
        return true;
      }

      // Auto-login if email confirmation is not required
      await login(email: email.trim(), password: password);
      return false;
    } on ApiException catch (err) {
      if (err.statusCode == 429) {
        _startEmailCooldown(60);
      }
      rethrow;
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    if (emailCooldownSeconds > 0) {
      throw ApiException(
        429,
        'Please wait $emailCooldownSeconds seconds before requesting another recovery email.',
      );
    }

    await initializeSupabase();
    if (_supabaseReady) {
      try {
        await Supabase.instance.client.auth.resetPasswordForEmail(
          email.trim(),
          redirectTo: AppConfig.passwordResetRedirectUrl,
        );
        _startEmailCooldown(60);
        return;
      } catch (err) {
        final mapped = mapAuthException(err);
        if (mapped.statusCode == 429) {
          _startEmailCooldown(60);
        }
        throw mapped;
      }
    }
    throw const ApiException(
      503,
      'Password reset via email requires Supabase client connectivity.',
    );
  }

  Future<void> updatePassword(String newPassword) async {
    await initializeSupabase();
    if (!_supabaseReady ||
        !_recoverySession ||
        Supabase.instance.client.auth.currentSession == null) {
      throw const ApiException(
        401,
        'No active password recovery session found. Please open the latest recovery link from your email in this same browser or device and try again.',
      );
    }
    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: newPassword),
      );
      // The recovery session has served its purpose. Sign it out so the user
      // signs in again with the new password and no recovery session lingers.
      try {
        await Supabase.instance.client.auth.signOut();
      } catch (_) {}
      _recoverySession = false;
      await _clearStoredCredentials();
      _user = null;
      _sessionMessage = null;
      _status = SessionStatus.unauthenticated;
      notifyListeners();
    } catch (err) {
      throw mapAuthException(err);
    }
  }

  /// Re-authenticates the current parent without triggering the login UI.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final currentUser = _user;
    if (currentUser == null ||
        currentUser.email.trim().isEmpty ||
        !isAuthenticated) {
      throw const ApiException(
        401,
        'Please sign in again before changing your password.',
      );
    }
    if (currentPassword.isEmpty) {
      throw const ApiException(400, 'Please enter your current password.');
    }
    if (currentPassword == newPassword) {
      throw const ApiException(
        400,
        'New password must differ from current password.',
      );
    }
    if (newPassword.length < 8) {
      throw const ApiException(
        400,
        'New password must be at least 8 characters.',
      );
    }
    await initializeSupabase();
    if (!_supabaseReady) {
      throw const ApiException(503, 'Unable to connect. Please try again.');
    }
    final auth = Supabase.instance.client.auth;
    try {
      final response = await auth.signInWithPassword(
        email: currentUser.email,
        password: currentPassword,
      );
      final session = response.session;
      if (session == null ||
          response.user?.id != currentUser.id ||
          _user?.id != currentUser.id ||
          !isAuthenticated ||
          auth.currentUser?.id != currentUser.id) {
        throw const ApiException(401, 'Unable to verify your current account.');
      }
      await _persistToken(
        session.accessToken,
        currentUser.id,
        currentUser.email,
        refreshToken: session.refreshToken,
      );
      if (_user?.id != currentUser.id ||
          !isAuthenticated ||
          auth.currentUser?.id != currentUser.id) {
        throw const ApiException(
          401,
          'Your session changed. Please sign in again.',
        );
      }
      await auth.updateUser(UserAttributes(password: newPassword));
    } on ApiException {
      rethrow;
    } catch (err) {
      throw mapAuthException(err);
    }
  }

  /// Wipes all locally cached data records of the current session. Safe to
  /// call at the end of a login too: it never deletes server records.
  Future<void> clearDataCache() async {
    await LocalCacheService.instance.clearDataRecords(
      dataCacheKeys,
      keep: const <String>['parent_consent_v1', 'app_theme_mode_v1'],
    );
  }

  Future<void> logout({bool clearLocalCache = true}) async {
    try {
      if (_supabaseReady) {
        await Supabase.instance.client.auth.signOut();
      }
    } catch (_) {}
    _recoverySession = false;
    await _clearStoredCredentials();
    if (clearLocalCache) {
      await LocalCacheService.instance.clearAll();
    }
    // The PIN belongs to the account, not the device, and is only cleared
    // after successful account authentication (forgotten-PIN recovery).
    _pinLock.setActiveAccount(null);
    _user = null;
    _sessionMessage = null;
    _status = SessionStatus.unauthenticated;
    notifyListeners();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _cooldownTimer?.cancel();
    super.dispose();
  }
}
