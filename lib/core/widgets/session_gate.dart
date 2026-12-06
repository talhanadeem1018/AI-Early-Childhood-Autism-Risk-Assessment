import 'dart:async';
import 'package:flutter/material.dart';

import '../../features/authentication/login_screen.dart';
import '../../features/authentication/password_reset_screen.dart';
import '../../features/authentication/pin_unlock_screen.dart';
import '../../features/authentication/splash_screen.dart';
import '../../features/consent/consent_screen.dart';
import '../../providers/app_state_provider.dart';
import '../localization/app_strings.dart';
import '../services/session_service.dart';
import '../theme/app_theme.dart';
import 'main_app_shell.dart';

class SessionGate extends StatefulWidget {
  const SessionGate({
    super.key,
    this.session,
    this.state,
  });

  final SessionService? session;
  final AppStateProvider? state;

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> with WidgetsBindingObserver {
  static const Duration _inactivityLimit = Duration(minutes: 15);

  late final SessionService _session;
  late final AppStateProvider _provider;
  Timer? _inactivityTimer;
  String? _restoredForUserId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session = widget.session ?? SessionService.instance;
    _provider = widget.state ?? AppStateProvider.instance;
    _session.addListener(_onSessionChanged);
    _bootstrap();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Recompute ages/age groups from the date of birth and refresh the
      // dashboard after the app returns from the background.
      _provider.handleAppResumed();
      _resetInactivityTimer();
    }
  }

  Future<void> _bootstrap() async {
    await _session.restore();
    await _provider.initialize();
    if (_session.isAuthenticated) {
      _restoredForUserId = _session.user?.id;
    }
    _resetInactivityTimer();
  }

  void _onSessionChanged() {
    if (_session.status == SessionStatus.unauthenticated) {
      if (_restoredForUserId != null) {
        _restoredForUserId = null;
        _provider.clearInMemoryAccountState();
      }
      return;
    }

    if (_session.status == SessionStatus.authenticated && _provider.isLoaded) {
      final uid = _session.user?.id;
      if (uid != null && uid.isNotEmpty && _restoredForUserId != uid) {
        _restoredForUserId = uid;
        Future.microtask(() async {
          await _provider.restoreAccountAfterLogin();
          _resetInactivityTimer();
        });
      }
    }
  }

  /// Re-reads the current account from the backend. Called after a fresh
  /// login and by the Settings retry action so cached data can never outlive
  /// an account switch. Returns an error message when a server record could
  /// not be read (so the parent is shown a retry state, not empty data).
  Future<String?> refreshAccount() async {
    return _provider.restoreAccountAfterLogin();
  }

  void _resetInactivityTimer() {
    _inactivityTimer?.cancel();
    if (_session.isAuthenticated) {
      _inactivityTimer = Timer(_inactivityLimit, () {
        _session.lockForInactivity();
      });
    }
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    WidgetsBinding.instance.removeObserver(this);
    _inactivityTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _resetInactivityTimer(),
      child: AnimatedBuilder(
        animation: Listenable.merge([_session, _provider]),
        builder: (context, _) {
          switch (_session.status) {
            case SessionStatus.restoring:
              return const SplashScreen();
            case SessionStatus.unauthenticated:
              return LoginScreen(session: _session);
            case SessionStatus.passwordRecovery:
              return PasswordResetScreen(session: _session);
            case SessionStatus.pinLocked:
              return PinUnlockScreen(session: _session);
            case SessionStatus.authenticated:
              if (!_provider.isLoaded ||
                  (_provider.isRestoringAccount &&
                      !_provider.hasAttemptedAccountRestore)) {
                return const SplashScreen();
              }
              if (!_provider.isRestoringAccount &&
                  _provider.restoreError != null &&
                  _provider.children.isEmpty &&
                  _provider.parentProfile == null) {
                return _RestoreErrorScreen(
                  message: _provider.restoreError!,
                  onRetry: () => _provider.restoreAccountAfterLogin(),
                  onSignOut: () => _session.logout(),
                );
              }
              if (!_provider.hasConsent) {
                return ConsentScreen(state: _provider, session: _session);
              }
              final initialTab = _provider.children.isEmpty ? 1 : 0;
              return MainAppShell(
                session: _session,
                state: _provider,
                initialTab: initialTab,
              );
          }
        },
      ),
    );
  }
}

class _RestoreErrorScreen extends StatelessWidget {
  const _RestoreErrorScreen({
    required this.message,
    required this.onRetry,
    required this.onSignOut,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(
                        Icons.cloud_off_rounded,
                        size: 46,
                        color: AppTheme.highColor,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        NurtureLanguage.t(
                          'Could not restore your account',
                          'آپ کا اکاؤنٹ بحال نہیں ہو سکا',
                        ),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(NurtureLanguage.retry),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: onSignOut,
                        child: Text(NurtureLanguage.logout),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
