import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nurture_steps/core/services/api_client.dart';
import 'package:nurture_steps/core/services/session_service.dart';
import 'package:nurture_steps/core/utils/validators.dart';
import 'package:nurture_steps/features/authentication/login_screen.dart';
import 'package:nurture_steps/features/authentication/password_reset_screen.dart';
import 'package:nurture_steps/features/consent/consent_screen.dart';
import 'package:nurture_steps/providers/app_state_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'LoginScreen shows email, password, forgot password and register',
    (tester) async {
      final session = SessionService(skipSupabaseInit: true);
      await tester.pumpWidget(MaterialApp(home: LoginScreen(session: session)));
      await tester.pump();

      expect(find.byKey(const Key('login-email')), findsOneWidget);
      expect(find.byKey(const Key('login-password')), findsOneWidget);
      expect(find.byKey(const Key('forgot-password-link')), findsOneWidget);
      expect(find.byKey(const Key('register-link')), findsOneWidget);

      final submit = find.byKey(const Key('login-submit'));
      final email = find.byKey(const Key('login-email'));
      final password = find.byKey(const Key('login-password'));

      // Empty form must keep Sign In disabled.
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);

      // Invalid email must show validation error.
      await tester.enterText(email, 'invalid-email');
      await tester.pump();
      expect(find.text('Please enter a valid email address.'), findsOneWidget);
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);

      // Valid email without password must remain disabled.
      await tester.enterText(email, 'parent@example.com');
      await tester.pump();
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);

      // Valid email and password must enable Sign In.
      await tester.enterText(password, 'TestPassword123!');
      await tester.pump();
      expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
    },
  );

  testWidgets(
    'ConsentScreen requires all 4 acknowledgements before enabling accept',
    (tester) async {
      final session = SessionService(skipSupabaseInit: true);
      final provider = AppStateProvider(session: session);
      await tester.pumpWidget(
        MaterialApp(
          home: ConsentScreen(state: provider, session: session),
        ),
      );
      await tester.pump();

      final acceptBtn = tester.widget<FilledButton>(
        find.byKey(const Key('consent-accept')),
      );
      expect(acceptBtn.onPressed, isNull);

      // Check all 4 checkboxes
      final checkboxes = find.byType(CheckboxListTile);
      expect(checkboxes, findsNWidgets(4));
      for (var i = 0; i < 4; i++) {
        await tester.ensureVisible(checkboxes.at(i));
        await tester.tap(checkboxes.at(i));
        await tester.pump();
      }

      final enabledBtn = tester.widget<FilledButton>(
        find.byKey(const Key('consent-accept')),
      );
      expect(enabledBtn.onPressed, isNotNull);
    },
  );

  test(
    'SessionService.mapAuthException converts 429 email rate limit into plain language',
    () {
      const raw = AuthApiException(
        'email rate limit exceed',
        statusCode: '429',
        code: 'over_email_send_rate_limit',
      );
      final mapped = SessionService.mapAuthException(raw);
      expect(mapped.statusCode, 429);
      expect(mapped.message, isNot(contains('AuthApiException')));
      expect(mapped.message.toLowerCase(), contains('confirm email'));
    },
  );

  test(
    'SessionService.mapAuthException handles duplicate email registration error',
    () {
      const raw = AuthApiException(
        'User already registered',
        statusCode: '400',
        code: 'user_already_exists',
      );
      final mapped = SessionService.mapAuthException(raw);
      expect(mapped.statusCode, 400);
      expect(
        mapped.message,
        'This email is already registered. Please choose another one.',
      );
    },
  );

  test('Validators.contactNumber11Digits enforces strictly 11 digits', () {
    expect(Validators.contactNumber11Digits('03001234567'), isNull);
    expect(Validators.contactNumber11Digits('03123456789'), isNull);
    expect(
      Validators.contactNumber11Digits('0300-1234567'),
      isNull,
    ); // dashes stripped
    // Invalid
    expect(
      Validators.contactNumber11Digits('0300123456'),
      isNotNull,
    ); // 10 digits
    expect(
      Validators.contactNumber11Digits('030012345678'),
      isNotNull,
    ); // 12 digits
    expect(
      Validators.contactNumber11Digits('0300123abcd'),
      isNotNull,
    ); // non-digits
    expect(Validators.contactNumber11Digits('', required: true), isNotNull);
  });

  testWidgets(
    'PasswordResetScreen guards update when no recovery session exists',
    (tester) async {
      final session = SessionService(skipSupabaseInit: true);
      await tester.pumpWidget(
        MaterialApp(home: PasswordResetScreen(session: session)),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('recovery-session-warning')), findsOneWidget);
      final btn = tester.widget<FilledButton>(
        find.byKey(const Key('update-password-submit')),
      );
      expect(btn.onPressed, isNull);

      await expectLater(
        session.updatePassword('newpassword123'),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
    },
  );
}
