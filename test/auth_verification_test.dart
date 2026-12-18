import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:samplea/features/auth/data/auth_repository.dart';

class _TestFirebaseAuthException extends FirebaseAuthException {
  _TestFirebaseAuthException(String code) : super(code: code);
}

void main() {
  group('verification email requests', () {
    test('waits for a successful Firebase request', () async {
      var completed = false;

      await AuthRepository.requestVerificationEmail(() async {
        await Future<void>.delayed(Duration.zero);
        completed = true;
      });

      expect(completed, isTrue);
    });

    test('turns Firebase rate limiting into an actionable failure', () async {
      await expectLater(
        AuthRepository.requestVerificationEmail(
          () async => throw _TestFirebaseAuthException('too-many-requests'),
        ),
        throwsA(
          isA<VerificationEmailFailure>().having(
            (e) => e.message,
            'message',
            contains('Wait a few minutes'),
          ),
        ),
      );
    });

    test('explains network and expired-session failures', () {
      expect(
        AuthRepository.verificationErrorMessage('network-request-failed'),
        contains('Network error'),
      );
      expect(
        AuthRepository.verificationErrorMessage('user-token-expired'),
        contains('Sign out and sign in again'),
      );
    });
  });

  group('auth error diagnostics', () {
    test(
      'provides clear duplicate-email and invalid-email registration messages',
      () {
        expect(
          AuthRepository.registerErrorMessage('email-already-in-use'),
          contains('already exists'),
        );
        expect(
          AuthRepository.registerErrorMessage('invalid-email'),
          contains('valid email'),
        );
        expect(
          AuthRepository.registerErrorMessage('operation-not-allowed'),
          contains('not enabled'),
        );
      },
    );

    test('distinguishes sign-in configuration errors from bad credentials', () {
      expect(
        AuthRepository.signInErrorMessage('invalid-credential'),
        'Incorrect email or password.',
      );
      expect(
        AuthRepository.signInErrorMessage('user-disabled'),
        contains('disabled'),
      );
      expect(
        AuthRepository.signInErrorMessage('operation-not-allowed'),
        contains('not enabled'),
      );
      expect(
        AuthRepository.signInErrorMessage('internal-error'),
        contains('error: internal-error'),
      );
    });

    test('surfaces password reset format and delivery errors', () {
      expect(
        AuthRepository.passwordResetErrorMessage('invalid-email'),
        contains('valid email'),
      );
      expect(
        AuthRepository.passwordResetErrorMessage('too-many-requests'),
        contains('Wait a few minutes'),
      );
      expect(
        AuthRepository.passwordResetErrorMessage('network-request-failed'),
        contains('Network error'),
      );
    });
  });
}
