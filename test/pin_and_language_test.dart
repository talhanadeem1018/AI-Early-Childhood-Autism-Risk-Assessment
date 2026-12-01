import 'package:flutter_test/flutter_test.dart';
import 'package:nurture_steps/core/localization/app_strings.dart';
import 'package:nurture_steps/core/services/pin_lock_service.dart';

void main() {
  group('PinLockService Tests', () {
    late PinLockService pinService;

    setUp(() {
      pinService = PinLockService();
    });

    test('rejection of non-6-digit PIN', () async {
      expect(() => pinService.setPin('1234'), throwsArgumentError);
      expect(() => pinService.setPin('abcdef'), throwsArgumentError);
    });

    test('setting and verifying 6-digit PIN', () async {
      await pinService.setPin('654321');
      expect(await pinService.isPinEnabled(), isTrue);

      final okResult = await pinService.verifyPin('654321');
      expect(okResult.success, isTrue);

      final badResult = await pinService.verifyPin('111111');
      expect(badResult.success, isFalse);
      expect(badResult.remainingAttempts, 4);
    });

    test('pin lockout after 5 failed attempts', () async {
      await pinService.setPin('987654');

      for (int i = 0; i < 4; i++) {
        await pinService.verifyPin('000000');
      }

      final fifth = await pinService.verifyPin('000000');
      expect(fifth.success, isFalse);
      expect(fifth.locked, isTrue);
    });
  });

  group('NurtureLanguage Tests', () {
    test('defaults to English and supports switching to Urdu and back', () async {
      await NurtureLanguage.setLanguage('en');
      expect(NurtureLanguage.current, 'en');
      expect(NurtureLanguage.isUrdu, isFalse);
      expect(NurtureLanguage.t('Hello', 'سلام'), 'Hello');
      expect(NurtureLanguage.home, 'Home');
      expect(NurtureLanguage.chatbot, 'AI Assistant');

      await NurtureLanguage.setLanguage('ur');
      expect(NurtureLanguage.current, 'ur');
      expect(NurtureLanguage.isUrdu, isTrue);
      expect(NurtureLanguage.t('Hello', 'سلام'), 'سلام');
      expect(NurtureLanguage.home, 'ہوم');

      await NurtureLanguage.setLanguage('en');
    });
  });
}
