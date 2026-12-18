const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { after, before, test } = require('node:test');
const { deleteApp, getApps, initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { FieldValue, getFirestore } = require('firebase-admin/firestore');

const enabled = Boolean(process.env.FIRESTORE_EMULATOR_HOST && process.env.FIREBASE_AUTH_EMULATOR_HOST);
const projectId = process.env.GCLOUD_PROJECT || process.env.FIREBASE_PROJECT || 'demo-care-dispatch';
const region = 'us-central1';
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST || '127.0.0.1:9099';
const authBase = `http://${authHost}`;
const base = `http://127.0.0.1:${process.env.FUNCTIONS_EMULATOR_PORT || 5001}/${projectId}/${region}`;
const id = randomUUID().replaceAll('-', '');
let db;
let tokens = {};

before(async () => {
  if (!enabled) return;
  if (getApps().length === 0) initializeApp({ projectId });
  db = getFirestore();
  const auth = getAuth();
  for (const [key, role] of [['staff', 'dispatcher'], ['admin', 'admin'], ['pending', 'pending'], ['driverA', 'driver'], ['driverB', 'driver'], ['driverOff', 'driver']]) {
    const email = `${key}-${id}@example.test`;
    const password = `Emulator-${id}-Aa1!`;
    const user = await auth.createUser({ email, password, emailVerified: true, displayName: key });
    await db.doc(`users/${user.uid}`).set({
      email, displayName: key, role, active: true, approved: role !== 'pending',
      onShift: role === 'driver' && key !== 'driverOff',
    });
    const response = await fetch(`${authBase}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-api-key`, {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    });
    const result = await response.json();
    assert.equal(response.ok, true, JSON.stringify(result));
    tokens[key] = { uid: user.uid, idToken: result.idToken };
  }
});

after(async () => {
  if (enabled && getApps().length) await deleteApp(getApps()[0]);
});

async function createDispatch({ status = 'pending_pickup', priority = 'routine', driverId = null, driverName = null } = {}) {
  const ref = db.collection('dispatches').doc(`${id}-${randomUUID()}`);
  await ref.set({
    trackingNumber: ref.id, patientName: 'Test Patient', pharmacyLocation: 'Test Pharmacy',
    destination: 'Test Clinic', item: 'Test medication', priority, coldChain: false,
    notes: null, status, assignedDriverId: driverId,
    assignedDriverName: driverId ? driverName : null,
    version: 1, createdAt: FieldValue.serverTimestamp(),
    createdBy: tokens.staff.uid, updatedAt: FieldValue.serverTimestamp(),
    updatedBy: tokens.staff.uid, lastAuditId: 'seed',
  });
  return ref;
}

async function createDriver({ onShift = true } = {}) {
  const key = `driver-${randomUUID().slice(0, 8)}`;
  const email = `${key}-${id}@example.test`;
  const password = `Emulator-${id}-Aa1!`;
  const user = await getAuth().createUser({ email, password, emailVerified: true, displayName: key });
  await db.doc(`users/${user.uid}`).set({ email, displayName: key, role: 'driver', active: true, onShift });
  const response = await fetch(`${authBase}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-api-key`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const result = await response.json();
  assert.equal(response.ok, true, JSON.stringify(result));
  const driver = { uid: user.uid, idToken: result.idToken, displayName: key, key };
  tokens[key] = driver;
  return driver;
}

async function call(name, data, actor = 'staff') {
  const response = await fetch(`${base}/${name}`, {
    method: 'POST', headers: {
      'Content-Type': 'application/json', Authorization: `Bearer ${tokens[actor].idToken}`,
    }, body: JSON.stringify({ data }),
  });
  const body = await response.json();
  return { ok: response.ok, body, code: body.error?.status?.toLowerCase().replaceAll('_', '-') };
}

async function assign(dispatchRef, driver = tokens.driverA, actor = 'staff') {
  const snap = await dispatchRef.get();
  return call('assignDispatchDriver', {
    dispatchId: dispatchRef.id, driverId: driver.uid, expectedVersion: snap.get('version'),
  }, actor);
}

async function transition(dispatchRef, to, actor = 'staff', reason) {
  const snap = await dispatchRef.get();
  return call('transitionDispatch', {
    dispatchId: dispatchRef.id, to, expectedVersion: snap.get('version'), reason,
  }, actor);
}

function integration(name, fn) {
  test(name, { skip: !enabled && 'Start Firebase Auth and Firestore emulators with the Functions emulator.' }, fn);
}

integration('routine and urgent assignments enforce five while emergency bypasses its own check', async () => {
  const driver = await createDriver();
  const regular = await Promise.all(Array.from({ length: 6 }, (_, index) =>
    createDispatch({ priority: index % 2 === 0 ? 'routine' : 'urgent' })));
  const results = await Promise.all(regular.map((ref) => assign(ref, driver)));
  assert.equal(results.filter((result) => result.ok).length, 5);
  assert.equal(results.filter((result) => result.code === 'resource-exhausted').length, 1);
  const emergency = await createDispatch({ priority: 'emergency' });
  assert.equal((await assign(emergency, driver)).ok, true);
  assert.equal((await db.doc(`users/${driver.uid}/driver_capacity/current`).get()).get('activeCount'), 6);
  const afterEmergency = await createDispatch({ priority: 'urgent' });
  assert.equal((await assign(afterEmergency, driver)).code, 'resource-exhausted');
});

integration('backend validates actor, driver status, and driver role', async () => {
  const dispatch = await createDispatch();
  const pendingAttempt = await createDriver();
  const offShift = await createDriver({ onShift: false });
  assert.equal((await assign(dispatch, pendingAttempt, 'pending')).code, 'permission-denied');
  assert.equal((await assign(dispatch, offShift)).code, 'failed-precondition');
  assert.equal((await assign(dispatch, tokens.staff)).code, 'failed-precondition');
  assert.equal((await assign(dispatch, { uid: `missing-${id}` })).code, 'not-found');
  assert.equal((await db.doc(`users/${offShift.uid}/driver_capacity/current`).get()).exists, false);
  const adminDispatch = await createDispatch();
  assert.equal((await assign(adminDispatch, await createDriver(), 'admin')).ok, true);
});

integration('reassignment atomically releases old driver and reserves new driver', async () => {
  const driverA = await createDriver();
  const driverB = await createDriver();
  const dispatch = await createDispatch();
  assert.equal((await assign(dispatch, driverA)).ok, true);
  const reassignment = await assign(dispatch, driverB);
  assert.equal(reassignment.ok, true);
  assert.equal((await db.doc(`users/${driverA.uid}/driver_capacity/current`).get()).get('activeCount'), 0);
  assert.equal((await db.doc(`users/${driverB.uid}/driver_capacity/current`).get()).get('activeCount'), 1);
});

integration('completion, cancellation, failure and retry maintain capacity reservations', async () => {
  const driver = await createDriver();
  const completed = await createDispatch({ status: 'out_for_delivery' });
  await assign(completed, driver);
  assert.equal((await transition(completed, 'completed')).ok, true);
  assert.equal((await db.doc(`users/${driver.uid}/driver_capacity/current`).get()).get('activeCount'), 0);
  assert.equal((await db.doc(`users/${driver.uid}/driver_capacity_reservations/${completed.id}`).get()).exists, false);

  const cancelled = await createDispatch();
  await assign(cancelled, driver);
  assert.equal((await transition(cancelled, 'cancelled')).ok, true);
  assert.equal((await db.doc(`users/${driver.uid}/driver_capacity_reservations/${cancelled.id}`).get()).exists, false);

  const failed = await createDispatch({ status: 'out_for_delivery' });
  await assign(failed, driver);
  assert.equal((await transition(failed, 'failed', 'staff', 'Recipient unavailable')).ok, true);
  const beforeRetry = (await db.doc(`users/${driver.uid}/driver_capacity/current`).get()).get('activeCount');
  assert.equal(beforeRetry, 0);
  assert.equal((await db.doc(`users/${driver.uid}/driver_capacity_reservations/${failed.id}`).get()).exists, false);
  assert.equal((await transition(failed, 'pending_pickup')).ok, true);
  assert.equal((await db.doc(`users/${driver.uid}/driver_capacity/current`).get()).get('activeCount'), 1);
  assert.equal((await db.doc(`users/${driver.uid}/driver_capacity_reservations/${failed.id}`).get()).exists, true);
});

integration('drivers can advance only their own assigned delivery through the callable', async () => {
  const driver = await createDriver();
  const otherDriver = await createDriver();
  const dispatch = await createDispatch();
  assert.equal((await assign(dispatch, driver)).ok, true);
  assert.equal((await transition(dispatch, 'out_for_delivery', otherDriver.key)).code, 'permission-denied');
  assert.equal((await transition(dispatch, 'out_for_delivery', driver.key)).ok, true);
  assert.equal((await transition(dispatch, 'completed', driver.key)).ok, true);
  assert.equal((await db.doc(`users/${driver.uid}/driver_capacity/current`).get()).get('activeCount'), 0);
});

integration('assignment retry is idempotent and leaves one reservation and audit entry', async () => {
  const driver = await createDriver();
  const dispatch = await createDispatch();
  const first = await assign(dispatch, driver);
  const second = await call('assignDispatchDriver', {
    dispatchId: dispatch.id, driverId: driver.uid, expectedVersion: 1,
  });
  assert.equal(first.ok, true);
  assert.equal(second.ok, true);
  assert.equal(second.body.result.alreadyApplied, true);
  assert.equal((await db.doc(`users/${driver.uid}/driver_capacity/current`).get()).get('activeCount'), 1);
  assert.equal((await dispatch.collection('audit').get()).size, 1);
});

integration('idempotent assignment repairs a stale reservation on a non-active dispatch', async () => {
  const driver = await createDriver();
  const dispatch = await createDispatch({ status: 'failed', driverId: driver.uid, driverName: driver.displayName });
  await db.doc(`users/${driver.uid}/driver_capacity/current`).set({ activeCount: 1 });
  await db.doc(`users/${driver.uid}/driver_capacity_reservations/${dispatch.id}`).set({
    dispatchId: dispatch.id, consumesCapacity: true,
  });
  assert.equal((await assign(dispatch, driver)).ok, true);
  assert.equal((await db.doc(`users/${driver.uid}/driver_capacity/current`).get()).get('activeCount'), 0);
  assert.equal((await db.doc(`users/${driver.uid}/driver_capacity_reservations/${dispatch.id}`).get()).exists, false);
});

integration('simultaneous assignments to one driver never exceed capacity', async () => {
  const driver = await createDriver();
  const dispatches = await Promise.all(Array.from({ length: 12 }, () => createDispatch()));
  const results = await Promise.all(dispatches.map((ref) => assign(ref, driver)));
  assert.equal(results.filter((result) => result.ok).length, 5);
  assert.equal(results.filter((result) => result.code === 'resource-exhausted').length, 7);
  assert.equal((await db.doc(`users/${driver.uid}/driver_capacity/current`).get()).get('activeCount'), 5);
  const reservations = await db.collection(`users/${driver.uid}/driver_capacity_reservations`).get();
  assert.equal(reservations.size, 5);
});

integration('simultaneous assignments to separate drivers use independent capacity records', async () => {
  const driverA = await createDriver();
  const driverB = await createDriver();
  const jobsA = await Promise.all(Array.from({ length: 3 }, () => createDispatch()));
  const jobsB = await Promise.all(Array.from({ length: 3 }, () => createDispatch()));
  const results = await Promise.all([
    ...jobsA.map((ref) => assign(ref, driverA)),
    ...jobsB.map((ref) => assign(ref, driverB)),
  ]);
  assert.equal(results.filter((result) => result.ok).length, 6);
  assert.equal((await db.doc(`users/${driverA.uid}/driver_capacity/current`).get()).get('activeCount'), 3);
  assert.equal((await db.doc(`users/${driverB.uid}/driver_capacity/current`).get()).get('activeCount'), 3);
});
