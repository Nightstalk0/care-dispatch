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
- `lib/features/dispatch/data` contains Firestore dispatch operations and audit
  writes.
- `lib/features/dispatch/presentation` contains the live board, detail view,
  metrics, and loading/error/retry states.
- `lib/features/shell` provides responsive, role-based navigation.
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

4. Deploy `firestore.rules` to the same Firebase project and test the rules
   with the Firebase Emulator Suite before using real dispatch or user data.
   The rules require verified email accounts and enforce role-based access,
   valid lifecycle transitions, and a matching audit entry for every dispatch
   mutation.
5. Register the initial account, verify its email, then promote that account
   by setting `users/{uid}.role` to `admin` in the Firebase console. New
   self-registered accounts receive the `pending` role until an admin promotes
   them. There is not yet an in-app team administration screen.

## Local Firebase emulators

The Auth and Firestore emulators can be used to test registration and security
rules without creating accounts or dispatches in the live project. Install the
Firebase CLI first, then start the emulators with:

```powershell
firebase emulators:start --only auth,firestore --project care-dispatch-app
```

In a second terminal, run the web app with the emulator switch enabled:

```powershell
flutter run -d chrome --dart-define-from-file=firebase.env.json --dart-define=USE_FIREBASE_EMULATORS=true
```

The emulator uses the local `firestore.rules`. Emulator accounts and data are
separate from the live Firebase project. Omit `USE_FIREBASE_EMULATORS` for a
normal run against Firebase.

## Notes

- Firestore updates stream to the dashboard. Loading, error, and retry states
  are provided.
- Dispatch writes and their append-only audit events are committed together.
- Automatic driver assignment currently runs in the client. For concurrent
  dispatchers, move assignment to a trusted server-side function to avoid
  simultaneous assignments.
- Client idle and maximum-session guards improve user experience but are not a
  substitute for Firebase authentication and Firestore rules.
- Unit tests cover dispatch lifecycle/ordering and auth-domain validation:

  ```powershell
  flutter analyze
  flutter test
  ```
