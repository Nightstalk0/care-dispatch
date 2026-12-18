import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../domain/app_user.dart';

/// An error whose message is safe to show to the user.
class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The Firebase account and profile were created, but the initial verification
/// email request failed. The user can remain signed in and retry from the
/// verification screen.
class VerificationEmailFailure extends AuthFailure {
  const VerificationEmailFailure(super.message);
}

/// Authentication account creation succeeded, but profile setup did not.
/// Keep the Auth account; sign out and tell the user how to get help.
class PartialRegistrationFailure extends AuthFailure {
  const PartialRegistrationFailure(super.message);
}

class AuthRepository {
  AuthRepository({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _auth = auth ?? FirebaseAuth.instance,
      _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  /// Fires on sign-in, sign-out, token refresh and user reloads.
  Stream<User?> userChanges() => _auth.userChanges();

  String? get currentUserEmail => _auth.currentUser?.email;

  Stream<AppUser?> profile(String uid) =>
      _db.collection('users').doc(uid).snapshots().map((snap) {
        final data = snap.data();
        return data == null ? null : AppUser.fromMap(uid, data);
      });

  Future<void> signIn({required String email, required String password}) async {
    try {
      await _useSessionPersistence();
      await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      if (kDebugMode) {
        debugPrint(
          'Care Dispatch sign-in failed: '
          'code=${e.code}, message=${e.message ?? '(no message)'}',
        );
      }
      throw AuthFailure(signInErrorMessage(e.code));
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        debugPrint(
          'Care Dispatch sign-in Firebase error: '
          'service=${e.plugin}, code=${e.code}, '
          'message=${e.message ?? '(no message)'}',
        );
      }
      throw AuthFailure(signInErrorMessage(e.code));
    }
  }

  Future<void> register({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final cleanEmail = email.trim();
    final cleanName = displayName.trim();
    final User user;
    try {
      await _useSessionPersistence();
      final cred = await _auth.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      user = cred.user!;
    } on FirebaseAuthException catch (e) {
      if (kDebugMode) {
        debugPrint(
          'Care Dispatch registration auth failed: '
          'code=${e.code}, message=${e.message ?? '(no message)'}',
        );
      }
      throw AuthFailure(registerErrorMessage(e.code));
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        debugPrint(
          'Care Dispatch registration Firebase error: '
          'service=${e.plugin}, code=${e.code}, '
          'message=${e.message ?? '(no message)'}',
        );
      }
      throw AuthFailure(registerErrorMessage(e.code));
    }

    try {
      await user.updateDisplayName(cleanName);
      await _createPendingProfile(user, displayName: cleanName);
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        debugPrint(
          'Care Dispatch registration profile setup failed: '
          'service=${e.plugin}, code=${e.code}, '
          'message=${e.message ?? '(no message)'}',
        );
      }
      throw const PartialRegistrationFailure(
        'Your account was created, but we could not finish setting up your '
        'profile. Sign in again after verifying your email to finish setup, '
        'or contact your administrator before registering again.',
      );
    }

    await requestVerificationEmail(user.sendEmailVerification);
  }

  /// Creates a `pending` Firestore profile for the currently signed-in user
  /// if their document is missing (e.g., recovering from a partial signup).
  /// Returns true if a missing profile was created.
  Future<bool> ensurePendingProfileIfMissing() async {
    final user = _auth.currentUser;
    if (user == null) return false;
    final doc = _db.collection('users').doc(user.uid);
    final snap = await doc.get();
    if (snap.exists) return false;

    final rawName = (user.displayName ?? '').trim();
    final fallbackName = (user.email ?? 'New User').split('@').first;
    final displayName = rawName.isNotEmpty
        ? rawName
        : (fallbackName.isNotEmpty ? fallbackName : 'New User');
    await _createPendingProfile(
      user,
      displayName: displayName.length > 80
          ? displayName.substring(0, 80)
          : displayName,
    );
    return true;
  }

  Future<void> _createPendingProfile(User user, {required String displayName}) {
    // Self-registered users are always 'pending'; an admin grants a real role.
    return _db.collection('users').doc(user.uid).set({
      'email': user.email,
      'displayName': displayName,
      'role': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> sendVerificationEmail() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthFailure(
        'Your sign-in session has ended. Sign in again before requesting a verification email.',
      );
    }
    await requestVerificationEmail(user.sendEmailVerification);
  }

  /// Shared by initial signup and resend so both requests await Firebase and
  /// report the same actionable errors to the presentation layer.
  @visibleForTesting
  static Future<void> requestVerificationEmail(
    Future<void> Function() send,
  ) async {
    try {
      await send();
    } on FirebaseAuthException catch (e) {
      if (kDebugMode) {
        debugPrint(
          'Care Dispatch verification email request failed: '
          'code=${e.code}, message=${e.message ?? '(no message)'}',
        );
      }
      throw VerificationEmailFailure(verificationErrorMessage(e.code));
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        debugPrint(
          'Care Dispatch verification email request failed: '
          'service=${e.plugin}, code=${e.code}, '
          'message=${e.message ?? '(no message)'}',
        );
      }
      throw VerificationEmailFailure(verificationErrorMessage(e.code));
    }
  }

  static String verificationErrorMessage(String code) => switch (code) {
    'too-many-requests' =>
      'Too many verification requests. Wait a few minutes, then try again.',
    'network-request-failed' =>
      'Network error. Check your connection and try again.',
    'user-token-expired' || 'invalid-user-token' || 'requires-recent-login' => 'Your sign-in session expired. Sign out and sign in again, then request a new link.',
    'user-disabled' || 'user-not-found' =>
      'This account is no longer available. Contact your administrator.',
    'operation-not-allowed' => 'Email verification is unavailable for this Firebase project. Contact your administrator.',
    _ =>
      'Firebase could not request a verification email (error: $code). Try again or contact your administrator.',
  };

  /// Sends a password reset email. Only `user-not-found` completes quietly so
  /// the form never reveals whether an account exists; all delivery, format,
  /// and configuration errors are surfaced.
  Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') return;
      if (kDebugMode) {
        debugPrint(
          'Care Dispatch password reset failed: '
          'code=${e.code}, message=${e.message ?? '(no message)'}',
        );
      }
      throw AuthFailure(passwordResetErrorMessage(e.code));
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        debugPrint(
          'Care Dispatch password reset Firebase error: '
          'service=${e.plugin}, code=${e.code}, '
          'message=${e.message ?? '(no message)'}',
        );
      }
      throw AuthFailure(passwordResetErrorMessage(e.code));
    }
  }

  @visibleForTesting
  static String passwordResetErrorMessage(String code) => switch (code) {
    'invalid-email' || 'missing-email' => 'Enter a valid email address.',
    'too-many-requests' =>
      'Too many requests. Wait a few minutes and try again.',
    'network-request-failed' =>
      'Network error. Check your connection and try again.',
    'operation-not-allowed' => 'Password reset is unavailable for this Firebase project. Contact your administrator.',
    _ => 'Could not send password reset email (error: $code). Try again later.',
  };

  /// Reloads the user and returns whether their email is now verified.
  Future<bool> reloadUser() async {
    final user = _auth.currentUser;
    if (user == null) return false;
    await user.reload();
    return _auth.currentUser?.emailVerified ?? false;
  }

  /// Forces a new ID token so Firestore rules see the latest claims
  /// (for example email_verified after the user clicks the email link).
  Future<void> refreshToken() async {
    await _auth.currentUser?.getIdToken(true);
  }

  /// When the user last authenticated (not when the token last refreshed).
  Future<DateTime?> authTime() async {
    final result = await _auth.currentUser?.getIdTokenResult();
    return result?.authTime;
  }

  Future<void> signOut() => _auth.signOut();

  // Session-scoped persistence on the web: closing the tab signs the user out,
  // which suits shared pharmacy computers. Use Persistence.LOCAL to remember users.
  Future<void> _useSessionPersistence() async {
    if (kIsWeb) await _auth.setPersistence(Persistence.SESSION);
  }

  @visibleForTesting
  static String signInErrorMessage(String code) => switch (code) {
    'invalid-email' => 'Enter a valid email address.',
    'invalid-credential' ||
    'wrong-password' ||
    'user-not-found' ||
    'INVALID_LOGIN_CREDENTIALS' => 'Incorrect email or password.',
    'too-many-requests' =>
      'Too many sign-in attempts. Wait a few minutes and try again.',
    'user-disabled' =>
      'This account has been disabled. Contact your administrator.',
    'operation-not-allowed' => 'Email/password sign-in is not enabled in Firebase Authentication. Contact your administrator.',
    'network-request-failed' =>
      'Network error. Check your connection and try again.',
    _ =>
      'Sign-in failed (error: $code). Please try again or contact your administrator.',
  };

  @visibleForTesting
  static String registerErrorMessage(String code) => switch (code) {
    'email-already-in-use' => 'An account with this email already exists. Sign in or reset your password.',
    'invalid-email' => 'Enter a valid email address.',
    'weak-password' => 'Choose a stronger password (at least 10 characters with upper, lower case, and a number).',
    'operation-not-allowed' => 'Email/password registration is not enabled in Firebase Authentication. Contact your administrator.',
    'network-request-failed' =>
      'Network error. Check your connection and try again.',
    'too-many-requests' =>
      'Too many attempts. Wait a few minutes and try again.',
    _ =>
      'Could not create account (error: $code). Please try again or contact your administrator.',
  };
}
