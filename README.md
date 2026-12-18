# Care Dispatch

A Flutter dispatch board with Firebase Authentication, role-based access, live
Cloud Firestore updates, and audited dispatch status changes.

## Architecture

- `lib/core/theme` defines the shared light/dark `AppTheme` and app color theme
  extension.
- `lib/features/auth` contains user/role models, the Firebase Auth repository,
  session controller, sign-in, registration, verification, and password reset
  screens.
- `lib/features/dispatch/domain` contains dispatch models, filters, status
  transitions, and assignment logic.
- `lib/features/dispatch/data` contains paged Firestore dispatch reads,
  draft correction, and callable-backed assignment/status writes with audit events.
- `lib/features/dispatch/presentation` contains the live board, detail view,
  metrics, and loading/error/retry states.
- `lib/features/shell` provides responsive, role-based navigation and the
  administrator team directory.
- Provider supplies app and board state; Firebase repositories are injected.

## Firebase setup

1. Create a Firebase project and register the target Flutter app. Enable
   Email/Password sign-in and Cloud Firestore.
2. Provide Firebase options using an untracked `firebase.env.json` in the
   project root:

   ```json
   {
     "FIREBASE_API_KEY": "your-api-key",
     "FIREBASE_APP_ID": "your-app-id",
     "FIREBASE_MESSAGING_SENDER_ID": "your-sender-id",
     "FIREBASE_PROJECT_ID": "your-project-id",
     "FIREBASE_AUTH_DOMAIN": "your-project-id.firebaseapp.com",
     "FIREBASE_STORAGE_BUCKET": "your-project-id.firebasestorage.app",
     "FIREBASE_MEASUREMENT_ID": "your-measurement-id"
   }
   ```

   The auth domain, storage bucket, and measurement ID are optional. Do not
   commit the local Firebase configuration file.
3. From this directory, fetch packages and run the app:

   ```powershell
   flutter pub get
   flutter run --dart-define-from-file=firebase.env.json
   ```

4. Deploy `firestore.rules` and the `functions/` package to the same Firebase
   project only after reviewing and approving a release. Rules require verified
   email accounts and role-based reads, allow clients to correct drafts, and
   deny client-side assignment/status changes. Trusted callable functions write
   assignment, status, and audit changes atomically.
5. Register the initial account, verify its email, then promote that account
   by setting `users/{uid}.role` to `admin` in the Firebase console. New
   self-registered accounts receive the `pending` role until an admin promotes
   them. After this initial bootstrap, admins can review and manage team roles,
   activation, and driver shift availability in the Team screen. These profile
   changes require an atomic admin audit event under `users/{uid}/admin_audit`.

## Local Firebase emulators

The Auth, Firestore, and Functions emulators can be used to test registration,
assignment, status changes, and security rules without creating accounts or
dispatches in the live project. Install the
Firebase CLI first, then start the emulators with:

```powershell
firebase emulators:start --only auth,firestore,functions --project care-dispatch-app
```

The Functions package targets Node.js 22; use that runtime locally and in the
deployment environment.

In a second terminal, run the web app with the emulator switch enabled:

```powershell
flutter run -d chrome --dart-define-from-file=firebase.env.json --dart-define=USE_FIREBASE_EMULATORS=true
```

The emulator uses the local `firestore.rules`. Emulator accounts and data are
separate from the live Firebase project. Omit `USE_FIREBASE_EMULATORS` for a
normal run against Firebase.

### Run local Firestore Rules and Functions tests

The Rules tests use disposable emulator data and never connect to production:

```powershell
firebase emulators:exec --only firestore --project care-dispatch-app "npm run test:rules"
firebase emulators:exec --only auth,firestore,functions --project care-dispatch-app "npm --prefix functions test"
```

### Mobile Firebase registration

The Firebase project currently has a Web app registration only. Before running
the Android or iOS builds against Firebase, register each native app in the
Firebase Console using the final platform application ID/bundle ID and provide
its platform-specific Firebase options. Do not reuse the Web app ID as the
native app registration. This repository does not contain native Firebase
registration files yet.

Staff and driver dispatch lists load the latest 100 records, then fetch older
pages on demand. Counts on the dashboard describe the records currently
loaded. Draft details can be edited; submitted dispatches keep their original
details and changes to a draft are written with an audit event.

Driver assignments require an active driver who is on shift. The driver screen
separates active work from delivery history. An administrator deactivating a
driver should first reassign that driver's active deliveries.

## Notes

- Firestore updates stream to the dashboard. Loading, error, and retry states
  are provided.
- Dispatch writes and their append-only audit events are committed together.
- Flutter calls `assignDispatchDriver` and `transitionDispatch` in the Functions
  package. A shared `users/{driverUid}/driver_capacity/current` counter serializes
  changes for each driver; per-dispatch reservation records are maintained in
  the same Firestore transaction. Active statuses are `pending_pickup` and
  `out_for_delivery`. Emergency assignment bypasses the five-delivery rejection
  but remains included in active workload counts, matching existing selection
  behavior. Completion, cancellation, failure, reassignment, and retry update
  the reservations atomically. Clients cannot write those records directly.
- Automatic driver selection remains a client-side suggestion based on currently
  loaded records. The callable revalidates authorization and capacity and is the
  final authority for every assignment.
- Client idle and maximum-session guards improve user experience but are not a
  substitute for Firebase authentication and Firestore rules.
- Unit tests cover dispatch lifecycle/ordering and auth-domain validation:

  ```powershell
  flutter analyze
  flutter test
  ```
