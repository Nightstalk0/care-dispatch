import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/firebase/firebase_config.dart';
import '../../../core/theme/brand_wave.dart';
import '../data/auth_repository.dart' show AuthFailure;
import 'auth_controller.dart';

/// Chooses the right screen for the current session state and feeds user
/// activity to the idle timer.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.signedIn});

  /// Built only when the user is verified, approved and active.
  final WidgetBuilder signedIn;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final Widget page = switch (auth.status) {
      AuthStatus.loading => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      AuthStatus.signedOut => const AuthPage(),
      AuthStatus.needsVerification => const VerifyEmailPage(),
      AuthStatus.pendingApproval => const PendingApprovalPage(),
      AuthStatus.ready => Builder(builder: signedIn),
    };
    return Focus(
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent) auth.userActivity();
        return KeyEventResult.ignored;
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => auth.userActivity(),
        onPointerSignal: (_) => auth.userActivity(),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: KeyedSubtree(key: ValueKey(auth.status), child: page),
        ),
      ),
    );
  }
}

class Validators {
  const Validators._();

  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  static String? email(String? v) {
    final s = (v ?? '').trim();
    if (s.isEmpty) return 'Enter your email';
    if (s.length > 254 || !_email.hasMatch(s)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  static String? name(String? v) {
    final s = (v ?? '').trim();
    if (s.length < 2) return 'Enter your full name';
    if (s.length > 80) return 'Use 80 characters or fewer';
    return null;
  }

  /// Also set a matching password policy in Firebase Authentication settings
  /// so the server enforces it, not just this form.
  static String? newPassword(String? v) {
    final s = v ?? '';
    if (s.length < 10) return 'Use at least 10 characters';
    if (!s.contains(RegExp(r'[a-z]'))) return 'Add a lowercase letter';
    if (!s.contains(RegExp(r'[A-Z]'))) return 'Add an uppercase letter';
    if (!s.contains(RegExp(r'[0-9]'))) return 'Add a number';
    return null;
  }
}

enum _Mode { signIn, register, reset }

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  _Mode _mode = _Mode.signIn;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    final notice = context.read<AuthController>().takeNotice();
    if (notice != null) {
      if (notice.isError) {
        _error = notice.text;
      } else {
        _info = notice.text;
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _switchTo(_Mode mode) {
    setState(() {
      _mode = mode;
      _error = null;
      _info = null;
      _password.clear();
      _confirm.clear();
    });
    _formKey.currentState?.reset();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final auth = context.read<AuthController>();
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      switch (_mode) {
        case _Mode.signIn:
          await auth.signIn(_email.text, _password.text);
        case _Mode.register:
          await auth.register(_email.text, _password.text, _name.text);
        case _Mode.reset:
          await auth.sendPasswordReset(_email.text);
          if (mounted) {
            setState(() {
              _mode = _Mode.signIn;
              _info = 'If an account exists for that email, a reset link is on its way.';
            });
          }
      }
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = 'Unable to complete request. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 900;
          if (wide) {
            return Row(
              children: [
                const Expanded(child: _BrandPanel()),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(32),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: _formSurface(context),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 150,
                      child: BrandWavePanel(
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.local_pharmacy_outlined,
                                color: Colors.white,
                                size: 30,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'Care Dispatch',
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _formSurface(context),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _formSurface(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: _buildForm(context),
    ),
  );

  Widget _buildForm(BuildContext context) {
    final theme = Theme.of(context);
    final (title, subtitle, action) = switch (_mode) {
      _Mode.signIn => ('Sign in', 'Use your Care Dispatch account.', 'Sign in'),
      _Mode.register => (
        'Create an account',
        'New accounts need administrator approval before they can see dispatch data.',
        'Create account',
      ),
      _Mode.reset => (
        'Reset your password',
        'Enter your email and we will send you a reset link.',
        'Send reset link',
      ),
    };

    return AutofillGroup(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 6),
            Text(subtitle, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 24),
            if (_info != null) _Banner(text: _info!, error: false),
            if (_error != null) _Banner(text: _error!, error: true),
            if (_mode == _Mode.register) ...[
              TextFormField(
                controller: _name,
                enabled: !_busy,
                autofillHints: const [AutofillHints.name],
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Full name'),
                validator: Validators.name,
              ),
              const SizedBox(height: 14),
            ],
            TextFormField(
              controller: _email,
              enabled: !_busy,
              autofillHints: const [AutofillHints.email],
              keyboardType: TextInputType.emailAddress,
              textInputAction: _mode == _Mode.reset
                  ? TextInputAction.done
                  : TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Email'),
              validator: Validators.email,
              onFieldSubmitted: _mode == _Mode.reset ? (_) => _submit() : null,
            ),
            if (_mode != _Mode.reset) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _password,
                enabled: !_busy,
                obscureText: !_showPassword,
                textInputAction: _mode == _Mode.register
                    ? TextInputAction.next
                    : TextInputAction.done,
                autofillHints: [
                  _mode == _Mode.register
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                decoration: InputDecoration(
                  labelText: 'Password',
                  helperText: _mode == _Mode.register
                      ? 'At least 10 characters with upper, lower case and a number'
                      : null,
                  suffixIcon: IconButton(
                    tooltip: _showPassword ? 'Hide password' : 'Show password',
                    icon: Icon(
                      _showPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _showPassword = !_showPassword),
                  ),
                ),
                validator: _mode == _Mode.register
                    ? Validators.newPassword
                    : (v) => (v == null || v.isEmpty)
                          ? 'Enter your password'
                          : null,
                onFieldSubmitted: (_) => _submit(),
              ),
            ],
            if (_mode == _Mode.register) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _confirm,
                enabled: !_busy,
                obscureText: !_showPassword,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Confirm password',
                ),
                validator: (v) =>
                    v == _password.text ? null : 'Passwords do not match',
                onFieldSubmitted: (_) => _submit(),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(action),
            ),
            const SizedBox(height: 12),
            if (_mode == _Mode.signIn) ...[
              TextButton(
                onPressed: _busy ? null : () => _switchTo(_Mode.reset),
                child: const Text('Forgot your password?'),
              ),
              TextButton(
                onPressed: _busy ? null : () => _switchTo(_Mode.register),
                child: const Text('Create an account'),
              ),
            ] else
              TextButton(
                onPressed: _busy ? null : () => _switchTo(_Mode.signIn),
                child: const Text('Back to sign in'),
              ),
          ],
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.error});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: error ? scheme.errorContainer : scheme.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            error ? Icons.error_outline : Icons.info_outline,
            size: 18,
            color: error ? scheme.onErrorContainer : scheme.onPrimaryContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: error
                    ? scheme.onErrorContainer
                    : scheme.onPrimaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(32),
      child: BrandWavePanel(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.local_pharmacy_outlined,
              size: 42,
              color: scheme.onPrimary,
            ),
            const SizedBox(height: 20),
            Text(
              'Care Dispatch',
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                color: scheme.onPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                'Coordinate medication and supply deliveries from pharmacy to door, '
                'with every status change recorded.',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: scheme.onPrimary.withValues(alpha: 0.92),
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VerifyEmailPage extends StatefulWidget {
  const VerifyEmailPage({super.key});

  @override
  State<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends State<VerifyEmailPage> {
  Timer? _poll;
  Timer? _cooldownTimer;
  int _cooldown = 0;
  bool _checking = false;
  bool _manualChecking = false;
  bool _resending = false;
  String? _message;
  bool _messageIsError = false;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _check(silent: true),
    );
  }

  @override
  void dispose() {
    _poll?.cancel();
    _cooldownTimer?.cancel();
    super.dispose();
  }

  Future<void> _check({bool silent = false}) async {
    if (_checking || _resending) return;
    _checking = true;
    if (!silent && mounted) setState(() => _manualChecking = true);
    final auth = context.read<AuthController>();
    try {
      final verified = await auth.refreshVerification();
      if (!verified && !silent && mounted) {
        setState(() {
          _message =
              'Not verified yet. Open the verification link, then check again.';
          _messageIsError = false;
        });
      }
    } on AuthFailure catch (e) {
      if (!silent && mounted) {
        setState(() {
          _message = e.message;
          _messageIsError = true;
        });
      }
    } finally {
      _checking = false;
      if (!silent && mounted) setState(() => _manualChecking = false);
    }
  }

  Future<void> _resend() async {
    if (_resending || _cooldown > 0) return;
    setState(() {
      _resending = true;
      _message = null;
    });
    final auth = context.read<AuthController>();
    try {
      await auth.resendVerification();
      if (!mounted) return;
      setState(() {
        _message = 'Firebase accepted the verification email request. Check your inbox and spam folder; delivery may take a few minutes.';
        _messageIsError = false;
        _cooldown = 60;
      });
      _cooldownTimer?.cancel();
      _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted || _cooldown <= 1) {
          t.cancel();
          if (mounted) setState(() => _cooldown = 0);
        } else {
          setState(() => _cooldown--);
        }
      });
    } on AuthFailure catch (e) {
      if (mounted) {
        setState(() {
          _message = e.message;
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final email = auth.currentUserEmail;
    final message = _resending ? null : (_message ?? auth.verificationMessage);
    final messageIsError = _resending
        ? false
        : (_message != null
              ? _messageIsError
              : auth.verificationMessageIsError);
    final bodyText = StringBuffer(
      email == null || email.isEmpty
          ? 'A verified email is required to continue. Request a verification link, open it, then return here.'
          : 'A verification link is required for $email. Open the link, then return here.',
    );
    if (FirebaseConfig.useEmulators) {
      bodyText.write(
        '\n\nEmulator mode is active: check the Firebase Auth Emulator UI or terminal logs for the verification link.',
      );
    }
    return _CenteredCard(
      icon: Icons.mark_email_unread_outlined,
      title: 'Verify your email',
      body: bodyText.toString(),
      message: message,
      messageError: messageIsError,
      actions: [
        if (auth.verificationRequestInProgress) const LinearProgressIndicator(),
        FilledButton(
          onPressed: _checking || _resending ? null : () => _check(),
          child: _manualChecking
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('I have verified my email'),
        ),
        OutlinedButton(
          onPressed: _resending || _cooldown > 0 ? null : _resend,
          child: _resending
              ? const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 8),
                    Text('Requesting email…'),
                  ],
                )
              : Text(
                  _cooldown > 0
                      ? 'Resend email in ${_cooldown}s'
                      : 'Resend email',
                ),
        ),
        TextButton(
          onPressed: () => context.read<AuthController>().signOut(),
          child: const Text('Sign out'),
        ),
      ],
    );
  }
}

class PendingApprovalPage extends StatelessWidget {
  const PendingApprovalPage({super.key});

  @override
  Widget build(BuildContext context) {
    return _CenteredCard(
      icon: Icons.hourglass_top_outlined,
      title: 'Waiting for approval',
      body:
          'Your email is verified. An administrator needs to assign your role '
          'before you can use Care Dispatch. This page updates as soon as that happens.',
      actions: [
        TextButton(
          onPressed: () => context.read<AuthController>().signOut(),
          child: const Text('Sign out'),
        ),
      ],
    );
  }
}

class _CenteredCard extends StatelessWidget {
  const _CenteredCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.actions,
    this.message,
    this.messageError = false,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? message;
  final bool messageError;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      height: 96,
                      child: BrandWavePanel(
                        child: Row(
                          children: [
                            Icon(icon, size: 34, color: Colors.white),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                title,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  body,
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                if (message != null) ...[
                  const SizedBox(height: 16),
                  _Banner(text: message!, error: messageError),
                ],
                const SizedBox(height: 20),
                for (final a in actions) ...[a, const SizedBox(height: 8)],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
