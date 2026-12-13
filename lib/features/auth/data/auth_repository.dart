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
      throw AuthFailure(_signInMessage(e.code));
    }
  }

  Future<void> register({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final User user;
    try {
      await _useSessionPersistence();
      final cred = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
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
      throw AuthFailure(_registerMessage(e.code));
    }

    try {
      await user.updateDisplayName(displayName.trim());
      // Self-registered users are always 'pending'; an admin grants a real role.
      await _db.collection('users').doc(user.uid).set({
        'email': user.email,
        'displayName': displayName.trim(),
        'role': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        debugPrint(
          'Care Dispatch registration profile setup failed: '
          'service=${e.plugin}, code=${e.code}, '
          'message=${e.message ?? '(no message)'}',
        );
      }
      throw const PartialRegistrationFailure(
        'Your account was created but we could not finish setting it up. '
        'Your account has not been deleted. Contact your administrator before '
        'trying to register again.',
      );
    }

    await requestVerificationEmail(user.sendEmailVerification);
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

  /// Always completes quietly for unknown emails so the form never reveals
  /// whether an account exists.
  Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      if (e.code == 'too-many-requests') {
        throw const AuthFailure(
          'Too many requests. Wait a few minutes and try again.',
        );
      }
      if (e.code == 'network-request-failed') {
        throw const AuthFailure(
          'Network error. Check your connection and try again.',
        );
      }
    }
  }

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

  String _signInMessage(String code) => switch (code) {
    'too-many-requests' =>
      'Too many attempts. Wait a few minutes and try again.',
    'user-disabled' =>
      'This account has been disabled. Contact your administrator.',
    'network-request-failed' =>
      'Network error. Check your connection and try again.',
    // Same message for wrong password, unknown email and bad format.
    _ => 'Incorrect email or password.',
  };

  String _registerMessage(String code) => switch (code) {
    'weak-password' => 'Choose a stronger password.',
    'network-request-failed' =>
      'Network error. Check your connection and try again.',
    'too-many-requests' =>
      'Too many attempts. Wait a few minutes and try again.',
    _ =>
      'We could not create that account. If you already have one, '
          'sign in or reset your password.',
  };
}
