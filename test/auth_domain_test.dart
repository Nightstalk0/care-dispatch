import 'package:flutter_test/flutter_test.dart';
import 'package:samplea/features/auth/domain/app_user.dart';
import 'package:samplea/features/auth/presentation/auth_pages.dart';

void main() {
  test('unknown or missing user roles default to pending approval', () {
    expect(UserRole.parse('unknown'), UserRole.pending);
    expect(UserRole.parse(null), UserRole.pending);
    expect(UserRole.parse('admin'), UserRole.admin);
  });

  test(
    'only approved operational roles are staff and pending is restricted',
    () {
      expect(UserRole.admin.isStaff, isTrue);
      expect(UserRole.dispatcher.isStaff, isTrue);
      expect(UserRole.driver.isStaff, isFalse);
      expect(UserRole.pending.isStaff, isFalse);
    },
  );

  test('validates email and registration password requirements', () {
    expect(Validators.email('dispatch@example.com'), isNull);
    expect(Validators.email('not-an-email'), isNotNull);
    expect(Validators.newPassword('StrongPass123'), isNull);
    expect(Validators.newPassword('weakpass'), isNotNull);
  });
}
