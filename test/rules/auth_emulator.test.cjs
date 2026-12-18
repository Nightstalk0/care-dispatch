const assert = require('node:assert/strict');
const { after, before, test } = require('node:test');

const { initializeApp, deleteApp } = require('firebase/app');
const {
  connectAuthEmulator,
  createUserWithEmailAndPassword,
  getAuth,
  sendEmailVerification,
  sendPasswordResetEmail,
  signInWithEmailAndPassword,
  signOut,
} = require('firebase/auth');
const {
  connectFirestoreEmulator,
  doc,
  getDoc,
  getFirestore,
  serverTimestamp,
  setDoc,
  writeBatch,
} = require('firebase/firestore');

const PROJECT_ID = 'care-dispatch-app';
const AUTH_EMULATOR_URL = 'http://127.0.0.1:9099';
const FIRESTORE_HOST = '127.0.0.1';
const FIRESTORE_PORT = 8080;

let app;
let auth;
let db;
const suffix = `${Date.now()}-${Math.floor(Math.random() * 10000)}`;
const testEmail = `emulator.user.${suffix}@example.com`;
const testPassword = 'CareDispatch#2026!';
let createdUid;

async function markEmailVerifiedInEmulator(uid) {
  const res = await fetch(
    `${AUTH_EMULATOR_URL}/identitytoolkit.googleapis.com/v1/projects/${PROJECT_ID}/accounts:update`,
    {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: 'Bearer owner',
      },
      body: JSON.stringify({
        localId: uid,
        emailVerified: true,
      }),
    },
  );
  assert.equal(res.status, 200, 'Emulator admin update should succeed');
}

before(async () => {
  app = initializeApp({
    apiKey: 'emulator-api-key',
    authDomain: `${PROJECT_ID}.firebaseapp.com`,
    projectId: PROJECT_ID,
  });
  auth = getAuth(app);
  connectAuthEmulator(auth, AUTH_EMULATOR_URL, { disableWarnings: true });
  db = getFirestore(app);
  connectFirestoreEmulator(db, FIRESTORE_HOST, FIRESTORE_PORT);
});

after(async () => {
  if (auth.currentUser) {
    await signOut(auth);
  }
  if (app) {
    await deleteApp(app);
  }
});

test('1. New account registration creates Auth user + pending Firestore profile + requests verification', async () => {
  const cred = await createUserWithEmailAndPassword(auth, testEmail, testPassword);
  createdUid = cred.user.uid;
  assert.ok(createdUid);
  assert.equal(cred.user.emailVerified, false);

  await setDoc(doc(db, 'users', createdUid), {
    email: cred.user.email,
    displayName: 'Emulator Test User',
    role: 'pending',
    createdAt: serverTimestamp(),
  });

  await sendEmailVerification(cred.user);
});

test('2. Duplicate email registration fails with auth/email-already-in-use', async () => {
  await assert.rejects(
    () => createUserWithEmailAndPassword(auth, testEmail, testPassword),
    (err) => err.code === 'auth/email-already-in-use',
  );
});

test('3. Unverified user cannot read own profile or dispatches under Firestore rules', async () => {
  await signOut(auth);
  const cred = await signInWithEmailAndPassword(auth, testEmail, testPassword);
  assert.equal(cred.user.emailVerified, false);

  await assert.rejects(
    () => getDoc(doc(db, 'users', createdUid)),
    (err) => err.code === 'permission-denied',
  );
  await assert.rejects(
    () => getDoc(doc(db, 'dispatches', 'any-dispatch')),
    (err) => err.code === 'permission-denied',
  );
});

test('4. Invalid password login fails with auth/wrong-password or auth/invalid-credential', async () => {
  await signOut(auth);
  await assert.rejects(
    () => signInWithEmailAndPassword(auth, testEmail, 'WrongPassword123!'),
    (err) =>
      err.code === 'auth/wrong-password' ||
      err.code === 'auth/invalid-credential',
  );
});

test('5. Verified pending user can read own profile, cannot self-promote, cannot read dispatches', async () => {
  await markEmailVerifiedInEmulator(createdUid);
  const cred = await signInWithEmailAndPassword(auth, testEmail, testPassword);
  await cred.user.reload();
  await cred.user.getIdToken(true);
  assert.equal(cred.user.emailVerified, true);

  const profileSnap = await getDoc(doc(db, 'users', createdUid));
  assert.equal(profileSnap.exists(), true);
  assert.equal(profileSnap.data().role, 'pending');

  // Cannot self-promote to admin
  await assert.rejects(
    () => setDoc(doc(db, 'users', createdUid), { role: 'admin' }, { merge: true }),
    (err) => err.code === 'permission-denied',
  );

  // Pending user cannot read dispatches
  await assert.rejects(
    () => getDoc(doc(db, 'dispatches', 'any-dispatch')),
    (err) => err.code === 'permission-denied',
  );
});

test('6. Password reset request succeeds in Auth Emulator', async () => {
  await sendPasswordResetEmail(auth, testEmail);
});

test('7. Logout clears currentUser', async () => {
  await signOut(auth);
  assert.equal(auth.currentUser, null);
});
