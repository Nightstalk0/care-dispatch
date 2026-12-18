import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../data/auth_repository.dart';
import '../domain/app_user.dart';

enum AuthStatus {
  loading,
  signedOut,
  needsVerification,
  pendingApproval,
  ready,
}

/// Owns the session: auth state, profile/role, idle timeout, absolute session
/// limit and revoked-token handling.
///
/// Note on "token expiry": Firebase ID tokens expire hourly but refresh
/// automatically, and refresh tokens only die when the account is disabled,
/// deleted or its credentials change. So this controller (1) signs out when
/// refreshing fails, (2) enforces a maximum session age from the last real
/// sign-in, and (3) signs out after inactivity. These are UX guards. The
/// Firestore rules are what actually protect the data.
class AuthController extends ChangeNotifier {
  AuthController(
    this._repo, {
    this.idleTimeout = const Duration(minutes: 20),
    this.maxSessionAge = const Duration(hours: 8),
  }) {
    _userSub = _repo.userChanges().listen(
      _onUser,
      onError: (Object _) => _forceSignOut(
        'We could not verify your session. Please sign in again.',
        isError: true,
      ),
    );
  }

  final AuthRepository _repo;
  final Duration idleTimeout;
  final Duration maxSessionAge;

  AuthStatus _status = AuthStatus.loading;
  AppUser? _profile;
  String? _notice;
  bool _noticeIsError = false;
  String? _verificationMessage;
  bool _verificationMessageIsError = false;
  bool _verificationRequestInProgress = false;
  String? _lastUid;
  bool _lastVerified = false;
  bool _attemptedProfileRecovery = false;

  int _failedAttempts = 0;
  DateTime? _lockedUntil;
  DateTime _lastActivity = DateTime.now();

  StreamSubscription<User?>? _userSub;
  StreamSubscription<AppUser?>? _profileSub;
  Timer? _idleTimer;
  Timer? _sessionTimer;

  AuthStatus get status => _status;
  AppUser? get profile => _profile;
  String? get currentUserEmail => _repo.currentUserEmail;
  String? get verificationMessage => _verificationMessage;
  bool get verificationMessageIsError => _verificationMessageIsError;
  bool get verificationRequestInProgress => _verificationRequestInProgress;

  /// One-time message for the login screen (for example "signed out after inactivity").
  ({String text, bool isError})? takeNotice() {
    final n = _notice;
    if (n == null) return null;
    final err = _noticeIsError;
    _notice = null;
    _noticeIsError = false;
    return (text: n, isError: err);
  }

  // ---- Session lifecycle ----------------------------------------------------

  Future<void> _onUser(User? user) async {
    final uid = user?.uid;
    final verified = user?.emailVerified ?? false;
    if (uid != null &&
        uid == _lastUid &&
        verified == _lastVerified &&
        _status != AuthStatus.loading) {
      return; // token refresh only
    }
    if (uid != _lastUid) {
      _verificationMessage = null;
      _verificationMessageIsError = false;
      _attemptedProfileRecovery = false;
    }
    _lastUid = uid;
    _lastVerified = verified;

    await _profileSub?.cancel();
    _profileSub = null;
    _idleTimer?.cancel();
    _sessionTimer?.cancel();

    if (user == null) {
      _profile = null;
      _setStatus(AuthStatus.signedOut);
      return;
    }
    if (!verified) {
      _profile = null;
      _setStatus(AuthStatus.needsVerification);
      return;
    }

    const expired = 'Your session expired. Please sign in again.';
    try {
      // Make sure the rules see email_verified == true before we read anything.
      await _repo.refreshToken();
      final signedInAt = await _repo.authTime();
      if (signedInAt != null) {
        final remaining = maxSessionAge - DateTime.now().difference(signedInAt);
        if (remaining <= Duration.zero) {
          await _forceSignOut(expired);
          return;
        }
        _sessionTimer = Timer(remaining, () => _forceSignOut(expired));
      }
    } on FirebaseAuthException catch (e) {
      if (kDebugMode) {
        debugPrint(
          'Care Dispatch session refresh failed: code=${e.code}, '
          'message=${e.message ?? '(no message)'}',
        );
      }
      final msg = e.code == 'network-request-failed'
          ? 'Network error while verifying your session. Check your connection and sign in again.'
          : expired;
      await _forceSignOut(msg, isError: e.code == 'network-request-failed');
      return;
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        debugPrint(
          'Care Dispatch session Firebase error: service=${e.plugin}, '
          'code=${e.code}, message=${e.message ?? '(no message)'}',
        );
      }
      await _forceSignOut(
        'Could not verify your session (${e.code}). Please sign in again.',
        isError: true,
      );
      return;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Care Dispatch unexpected session error: $e');
      }
      await _forceSignOut(
        'We could not verify your session. Please sign in again.',
        isError: true,
      );
      return;
    }

    _profileSub = _repo
        .profile(user.uid)
        .listen(
          _onProfile,
          onError: (Object e) {
            if (kDebugMode) {
              debugPrint('Care Dispatch profile stream error: $e');
            }
            _forceSignOut(
              'We could not load your account profile. Check your connection and sign in again.',
              isError: true,
            );
          },
        );
  }

  Future<void> _onProfile(AppUser? p) async {
    if (p == null) {
      if (!_attemptedProfileRecovery) {
        _attemptedProfileRecovery = true;
        try {
          final created = await _repo.ensurePendingProfileIfMissing();
          if (created) {
            // The Firestore snapshots stream will emit the newly created profile.
            return;
          }
        } on FirebaseException catch (e) {
          if (kDebugMode) {
            debugPrint(
              'Care Dispatch profile recovery failed: '
              'service=${e.plugin}, code=${e.code}',
            );
          }
          await _forceSignOut(
            'Your account profile is missing and could not be created '
            'automatically (${e.code}). Contact your administrator.',
            isError: true,
          );
          return;
        }
      }
      _profile = null;
      _idleTimer?.cancel();
      _setStatus(AuthStatus.pendingApproval);
      return;
    }

    _profile = p;
    if (p.role == UserRole.pending) {
      _idleTimer?.cancel();
      _setStatus(AuthStatus.pendingApproval);
    } else if (!p.active) {
      await _forceSignOut(
        'This account has been deactivated. Contact your administrator.',
        isError: true,
      );
    } else {
      _setStatus(AuthStatus.ready);
      _resetIdleTimer();
    }
  }

  void _setStatus(AuthStatus s) {
    _status = s;
    notifyListeners();
  }

  Future<void> _forceSignOut(String message, {bool isError = false}) async {
    _notice = message;
    _noticeIsError = isError;
    try {
      await _repo.signOut();
    } catch (_) {
      // Ensure we never remain stuck on loading if signOut fails.
      _profile = null;
      _setStatus(AuthStatus.signedOut);
    }
  }

  // ---- Inactivity -----------------------------------------------------------

  /// Call on user input (the AuthGate does this for pointer events).
  void userActivity() {
    if (_status != AuthStatus.ready) return;
    final now = DateTime.now();
    if (now.difference(_lastActivity) < const Duration(seconds: 10)) return;
    _lastActivity = now;
    _resetIdleTimer();
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = Timer(
      idleTimeout,
      () => _forceSignOut('You were signed out after a period of inactivity.'),
    );
  }

  // ---- Actions --------------------------------------------------------------

  /// Throws [AuthFailure] with a user-safe message.
  Future<void> signIn(String email, String password) async {
    final lock = _lockedUntil;
    if (lock != null && DateTime.now().isBefore(lock)) {
      final secs = lock.difference(DateTime.now()).inSeconds + 1;
      throw AuthFailure('Too many failed attempts. Try again in ${secs}s.');
    }
    try {
      await _repo.signIn(email: email, password: password);
      _failedAttempts = 0;
    } on AuthFailure {
      // Client-side cool-down is only a UX nicety. Firebase enforces the real rate limit.
      _failedAttempts++;
      if (_failedAttempts >= 5) {
        _failedAttempts = 0;
        _lockedUntil = DateTime.now().add(const Duration(minutes: 1));
      }
      rethrow;
    }
  }

  Future<void> register(String email, String password, String name) async {
    _verificationMessage = null;
    _verificationMessageIsError = false;
    _verificationRequestInProgress = true;
    notifyListeners();
    try {
      await _repo.register(email: email, password: password, displayName: name);
      _verificationMessage = 'Firebase accepted the verification email request. Check your inbox and spam folder; delivery may take a few minutes.';
    } on VerificationEmailFailure catch (e) {
      // The account and pending profile exist. Keep the user on the verify
      // screen so they can retry instead of treating signup as a total failure.
      _verificationMessage = e.message;
      _verificationMessageIsError = true;
    } on PartialRegistrationFailure catch (e) {
      // Do not delete the Auth account. Sign out and surface a recovery notice.
      await _forceSignOut(e.message, isError: true);
    } finally {
      _verificationRequestInProgress = false;
      notifyListeners();
    }
  }

  Future<void> sendPasswordReset(String email) =>
      _repo.sendPasswordReset(email);

  Future<void> resendVerification() => _repo.sendVerificationEmail();

  /// Returns true when the email is now verified (the gate then moves on by itself).
  Future<bool> refreshVerification() async {
    try {
      final verified = await _repo.reloadUser();
      if (verified) await _repo.refreshToken();
      return verified;
    } on FirebaseAuthException catch (e) {
      const dead = {'user-token-expired', 'user-disabled', 'user-not-found'};
      if (dead.contains(e.code)) {
        await _forceSignOut('Your session ended. Please sign in again.');
        return false;
      }
      throw AuthFailure(AuthRepository.verificationErrorMessage(e.code));
    } on FirebaseException catch (e) {
      throw AuthFailure(AuthRepository.verificationErrorMessage(e.code));
    }
  }

  Future<void> signOut() async {
    _notice = null;
    _noticeIsError = false;
    await _repo.signOut();
  }

  @override
  void dispose() {
    _userSub?.cancel();
    _profileSub?.cancel();
    _idleTimer?.cancel();
    _sessionTimer?.cancel();
    super.dispose();
  }
}
