import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../features/auth/data/auth_repository.dart';
import '../features/auth/presentation/auth_controller.dart';
import '../features/auth/presentation/auth_pages.dart';
import '../features/dispatch/data/dispatch_service.dart';
import '../features/shell/app_shell.dart';
import 'firebase/firebase_config.dart';
import 'theme/app_theme.dart';

class CareDispatchApp extends StatefulWidget {
  const CareDispatchApp({super.key});

  @override
  State<CareDispatchApp> createState() => _CareDispatchAppState();
}

class _CareDispatchAppState extends State<CareDispatchApp> {
  late Future<FirebaseApp> _firebaseInitialization;
  bool _emulatorsConfigured = false;

  @override
  void initState() {
    super.initState();
    _firebaseInitialization = _initializeFirebase();
  }

  Future<FirebaseApp> _initializeFirebase() async {
    final app = Firebase.apps.isNotEmpty
        ? Firebase.app()
        : await Firebase.initializeApp(options: FirebaseConfig.options);

    if (FirebaseConfig.useEmulators && !_emulatorsConfigured) {
      FirebaseAuth.instanceFor(app: app).useAuthEmulator('127.0.0.1', 9099);
      FirebaseFirestore.instanceFor(
        app: app,
      ).useFirestoreEmulator('127.0.0.1', 8080);
      _emulatorsConfigured = true;
    }

    return app;
  }

  void _retryFirebase() {
    setState(() {
      _firebaseInitialization = _initializeFirebase();
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Care Dispatch',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      home: FutureBuilder<FirebaseApp>(
        future: _firebaseInitialization,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _FirebaseStartupError(
              error: snapshot.error!,
              onRetry: _retryFirebase,
            );
          }
          if (!snapshot.hasData) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          return MultiProvider(
            providers: [
              Provider<AuthRepository>(create: (_) => AuthRepository()),
              ChangeNotifierProvider<AuthController>(
                create: (context) =>
                    AuthController(context.read<AuthRepository>()),
              ),
              Provider<DispatchService>(
                create: (_) =>
                    DispatchService(firestore: FirebaseFirestore.instance),
              ),
            ],
            child: AuthGate(signedIn: (_) => const SignedInRoot()),
          );
        },
      ),
    );
  }
}

class _FirebaseStartupError extends StatelessWidget {
  const _FirebaseStartupError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.cloud_off_outlined,
                  size: 44,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text(
                  'Could not connect to Firebase',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                SelectableText(error.toString(), textAlign: TextAlign.center),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
