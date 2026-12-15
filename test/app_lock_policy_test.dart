import 'package:amitar_gallery_player/security/app_lock_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppLockService credential policy', () {
    test('PIN requires 6 to 12 digits', () {
      expect(AppLockService.validateSecret(AppLockMethod.pin, '12345'), isNotNull);
      expect(AppLockService.validateSecret(AppLockMethod.pin, '123456'), isNull);
      expect(AppLockService.validateSecret(AppLockMethod.pin, '1234567890123'), isNotNull);
      expect(AppLockService.validateSecret(AppLockMethod.pin, '12ab56'), isNotNull);
    });

    test('password requires 8 to 128 characters', () {
      expect(AppLockService.validateSecret(AppLockMethod.password, 'short7'), isNotNull);
      expect(AppLockService.validateSecret(AppLockMethod.password, 'long-enough-password'), isNull);
      expect(AppLockService.validateSecret(AppLockMethod.password, List<String>.filled(129, 'x').join()), isNotNull);
    });

    test('pattern requires 5 to 9 unique grid points', () {
      expect(AppLockService.validateSecret(AppLockMethod.pattern, '1-2-3-4'), isNotNull);
      expect(AppLockService.validateSecret(AppLockMethod.pattern, '1-2-3-4-5'), isNull);
      expect(AppLockService.validateSecret(AppLockMethod.pattern, '1-2-3-4-1'), isNotNull);
      expect(AppLockService.validateSecret(AppLockMethod.pattern, '1-2-3-4-5-6-7-8-9-1'), isNotNull);
    });
  });
}
