import 'dart:async';
import 'package:flutter/material.dart';

import '../../features/authentication/login_screen.dart';
import '../../features/authentication/password_reset_screen.dart';
import '../../features/authentication/pin_unlock_screen.dart';
import '../../features/authentication/splash_screen.dart';
import '../../features/consent/consent_screen.dart';
import '../../providers/app_state_provider.dart';
import '../services/session_service.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session = widget.session ?? SessionService.instance;
    _provider = widget.state ?? AppStateProvider.instance;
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
    _resetInactivityTimer();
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
              if (!_provider.isLoaded) {
                return const SplashScreen();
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
