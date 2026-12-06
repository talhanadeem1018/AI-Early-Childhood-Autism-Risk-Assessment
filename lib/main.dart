import 'package:flutter/material.dart';

import 'core/localization/app_strings.dart';
import 'core/services/session_service.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/session_gate.dart';
import 'providers/app_state_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NurtureLanguage.initialize();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, this.session, this.state});

  /// Optional injection points used by tests; production uses singletons.
  final SessionService? session;
  final AppStateProvider? state;

  AppStateProvider get _provider => state ?? AppStateProvider.instance;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        NurtureLanguage.localeNotifier,
        _provider,
      ]),
      builder: (context, _) {
        return MaterialApp(
          title: 'NurtureSteps',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: _provider.themeMode,
          builder: (context, child) {
            return Directionality(
              textDirection:
                  NurtureLanguage.current == 'ur'
                      ? TextDirection.rtl
                      : TextDirection.ltr,
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: SessionGate(session: session, state: state),
        );
      },
    );
  }
}
