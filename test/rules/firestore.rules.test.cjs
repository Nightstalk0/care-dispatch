const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { after, before, beforeEach, test } = require('node:test');

const {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} = require('@firebase/rules-unit-testing');
const {
  Timestamp,
  collection,
  doc,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} = require('firebase/firestore');

const projectId = 'care-dispatch-app';
let testEnv;

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId,
    firestore: {
      rules: fs.readFileSync(path.join(__dirname, '../../firestore.rules'), 'utf8'),
    },
  });
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, 'users', 'admin-1'), {
      email: 'admin@example.com',
      displayName: 'Admin User',
      role: 'admin',
      active: true,
      onShift: false,
    });
    await setDoc(doc(db, 'users', 'dispatcher-1'), {
      email: 'dispatcher@example.com',
      displayName: 'Dispatch User',
      role: 'dispatcher',
      active: true,
      onShift: false,
    });
    await setDoc(doc(db, 'users', 'driver-1'), {
      email: 'driver@example.com',
      displayName: 'Driver One',
      role: 'driver',
      active: true,
      onShift: true,
    });
    await setDoc(doc(db, 'users', 'driver-offshift'), {
      email: 'offshift@example.com',
      displayName: 'Driver Off Shift',
      role: 'driver',
      active: true,
      onShift: false,
    });
    await setDoc(doc(db, 'users', 'pending-1'), {
      email: 'pending@example.com',
      displayName: 'Pending User',
      role: 'pending',
      active: true,
      onShift: false,
    });
    await setDoc(doc(db, 'dispatches', 'assigned-to-driver-1'), {
      assignedDriverId: 'driver-1',
      createdAt: Timestamp.fromDate(new Date('2026-01-02T00:00:00Z')),
    });
    await setDoc(doc(db, 'dispatches', 'assigned-to-someone-else'), {
      assignedDriverId: 'driver-2',
      createdAt: Timestamp.fromDate(new Date('2026-01-01T00:00:00Z')),
    });
    const now = Timestamp.fromDate(new Date());
    await setDoc(doc(db, 'dispatches', 'draft-edit'), {
      trackingNumber: 'CD-TEST-EDIT',
      patientName: 'Patient One',
      pharmacyLocation: 'North Pharmacy',
      destination: 'North Clinic',
      item: 'Prescription',
      priority: 'routine',
      coldChain: false,
      notes: null,
      status: 'draft',
      assignedDriverId: null,
      assignedDriverName: null,
      version: 1,
      createdAt: now,
      createdBy: 'dispatcher-1',
      updatedAt: now,
      updatedBy: 'dispatcher-1',
      lastAuditId: 'initial',
    });
    await setDoc(doc(db, 'dispatches', 'driver-delivery'), {
      trackingNumber: 'CD-TEST-DRIVER',
      patientName: 'Patient One',
      pharmacyLocation: 'North Pharmacy',
      destination: 'North Clinic',
      item: 'Prescription',
      priority: 'routine',
      coldChain: false,
      notes: null,
      status: 'pending_pickup',
      assignedDriverId: 'driver-1',
      assignedDriverName: 'Driver One',
      version: 1,
      createdAt: now,
      createdBy: 'dispatcher-1',
      updatedAt: now,
      updatedBy: 'dispatcher-1',
      lastAuditId: 'initial',
    });
  });
});

after(async () => {
  await testEnv?.cleanup();
});

function signedIn(uid, email) {
  return testEnv.authenticatedContext(uid, {
    email,
    email_verified: true,
  }).firestore();
}

test('unverified and pending users cannot read dispatches', async () => {
  const unverifiedDb = testEnv.authenticatedContext('pending-1', {
    email: 'pending@example.com',
    email_verified: false,
  }).firestore();
  await assertFails(getDoc(doc(unverifiedDb, 'dispatches', 'assigned-to-driver-1')));

  const pendingDb = signedIn('pending-1', 'pending@example.com');
  await assertFails(getDoc(doc(pendingDb, 'dispatches', 'assigned-to-driver-1')));
});

test('staff can read dispatches while drivers can read only assigned dispatches', async () => {
  const staffDb = signedIn('dispatcher-1', 'dispatcher@example.com');
  await assertSucceeds(getDoc(doc(staffDb, 'dispatches', 'assigned-to-driver-1')));

  const driverDb = signedIn('driver-1', 'driver@example.com');
  await assertSucceeds(getDoc(doc(driverDb, 'dispatches', 'assigned-to-driver-1')));
  await assertFails(getDoc(doc(driverDb, 'dispatches', 'assigned-to-someone-else')));

  const assignedPage = query(
    collection(driverDb, 'dispatches'),
    where('assignedDriverId', '==', 'driver-1'),
    orderBy('createdAt', 'desc'),
    limit(100),
  );
  const page = await assertSucceeds(getDocs(assignedPage));
  assert.equal(page.docs.length, 2);
  assert.deepEqual(
    page.docs.map((snapshot) => snapshot.id).sort(),
    ['assigned-to-driver-1', 'driver-delivery'],
  );
});

test('users cannot change their role or write invalid profile field types', async () => {
  const driverDb = signedIn('driver-1', 'driver@example.com');
  await assertFails(updateDoc(doc(driverDb, 'users', 'driver-1'), { role: 'admin' }));
  await assertFails(updateDoc(doc(driverDb, 'users', 'driver-1'), { displayName: 42 }));
  await assertFails(updateDoc(doc(driverDb, 'users', 'driver-1'), { onShift: 'yes' }));
});

test('admins cannot write invalid managed profile fields', async () => {
  const adminDb = signedIn('admin-1', 'admin@example.com');
  await assertFails(updateDoc(doc(adminDb, 'users', 'driver-1'), { active: 'yes' }));
  await assertFails(updateDoc(doc(adminDb, 'users', 'driver-1'), { displayName: 42 }));
  await assertSucceeds(
    auditedProfileUpdate(adminDb, {
      uid: 'driver-1',
      field: 'active',
      before: true,
      after: false,
    }),
  );
});

async function auditedProfileUpdate(db, { uid, field, before, after }) {
  const profile = doc(db, 'users', uid);
  const audit = doc(db, 'users', uid, 'admin_audit', `${field}-${Date.now()}`);
  const batch = writeBatch(db);
  batch.update(profile, { [field]: after, lastAdminAuditId: audit.id });
  batch.set(audit, {
    type: 'profile_updated',
    targetUid: uid,
    actorId: 'admin-1',
    actorName: 'Admin User',
    actorRole: 'admin',
    field,
    before,
    after,
    createdAt: serverTimestamp(),
  });
  return batch.commit();
}

test('admins can approve pending accounts only with an audit and cannot escalate themselves', async () => {
  const adminDb = signedIn('admin-1', 'admin@example.com');
  const team = await assertSucceeds(
    getDocs(query(collection(adminDb, 'users'), orderBy('displayName'))),
  );
  assert.ok(team.docs.some((snapshot) => snapshot.id === 'pending-1'));
  await assertSucceeds(
    auditedProfileUpdate(adminDb, {
      uid: 'pending-1',
      field: 'role',
      before: 'pending',
      after: 'driver',
    }),
  );
  const history = await assertSucceeds(
    getDocs(
      query(
        collection(adminDb, 'users', 'pending-1', 'admin_audit'),
        orderBy('createdAt', 'desc'),
        limit(10),
      ),
    ),
  );
  assert.equal(history.docs.length, 1);
  await assertFails(updateDoc(doc(adminDb, 'users', 'admin-1'), { role: 'pending' }));
  await assertFails(updateDoc(doc(adminDb, 'users', 'dispatcher-1'), { role: 'admin' }));

  const dispatcherDb = signedIn('dispatcher-1', 'dispatcher@example.com');
  await assertFails(
    getDocs(collection(dispatcherDb, 'users', 'pending-1', 'admin_audit')),
  );
});

test('admin profile audit records cannot be edited or deleted', async () => {
  const adminDb = signedIn('admin-1', 'admin@example.com');
  const audit = doc(adminDb, 'users', 'driver-1', 'admin_audit', 'existing');
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'users', 'driver-1', 'admin_audit', 'existing'), {
      type: 'profile_updated',
      targetUid: 'driver-1',
      actorId: 'admin-1',
      actorName: 'Admin User',
      actorRole: 'admin',
      field: 'active',
      before: true,
      after: false,
      createdAt: Timestamp.fromDate(new Date()),
    });
  });
  await assertFails(updateDoc(audit, { after: true }));
  const { deleteDoc } = require('firebase/firestore');
  await assertFails(deleteDoc(audit));
});

test('dispatchers cannot manage user roles and drivers cannot edit dispatch details', async () => {
  const dispatcherDb = signedIn('dispatcher-1', 'dispatcher@example.com');
  await assertFails(updateDoc(doc(dispatcherDb, 'users', 'driver-1'), { role: 'admin' }));

  const driverDb = signedIn('driver-1', 'driver@example.com');
  await assertFails(
    updateDoc(doc(driverDb, 'dispatches', 'driver-delivery'), {
      patientName: 'Changed without authorization',
    }),
  );
});

test('drivers cannot directly change dispatch status outside the trusted function', async () => {
  const db = signedIn('driver-1', 'driver@example.com');
  const dispatchRef = doc(db, 'dispatches', 'driver-delivery');
  const auditRef = doc(db, 'dispatches', 'driver-delivery', 'audit', 'start-1');
  const batch = writeBatch(db);
  batch.update(dispatchRef, {
    status: 'out_for_delivery',
    version: 2,
    updatedAt: serverTimestamp(),
    updatedBy: 'driver-1',
    lastAuditId: 'start-1',
    failureReason: null,
  });
  batch.set(auditRef, {
    type: 'status_changed',
    from: 'pending_pickup',
    to: 'out_for_delivery',
    note: null,
    version: 2,
    actorId: 'driver-1',
    actorName: 'Driver One',
    actorRole: 'driver',
    createdAt: serverTimestamp(),
  });
  await assertFails(batch.commit());
});

test('staff can edit draft details only with a matching audit event', async () => {
  const db = signedIn('dispatcher-1', 'dispatcher@example.com');
  const dispatchRef = doc(db, 'dispatches', 'draft-edit');
  const auditRef = doc(db, 'dispatches', 'draft-edit', 'audit', 'edit-1');
  const batch = writeBatch(db);
  batch.update(dispatchRef, {
    patientName: 'Patient Two',
    version: 2,
    updatedAt: serverTimestamp(),
    updatedBy: 'dispatcher-1',
    lastAuditId: 'edit-1',
  });
  batch.set(auditRef, {
    type: 'details_updated',
    from: 'draft',
    to: 'draft',
    note: 'Updated fields: patientName',
    version: 2,
    actorId: 'dispatcher-1',
    actorName: 'Dispatch User',
    actorRole: 'dispatcher',
    createdAt: serverTimestamp(),
  });
  await assertSucceeds(batch.commit());
});

test('clients cannot directly assign a delivery, including to an off-shift driver', async () => {
  const db = signedIn('dispatcher-1', 'dispatcher@example.com');
  const dispatchRef = doc(db, 'dispatches', 'draft-edit');
  const auditRef = doc(db, 'dispatches', 'draft-edit', 'audit', 'offshift-assign');
  const batch = writeBatch(db);
  batch.update(dispatchRef, {
    assignedDriverId: 'driver-offshift',
    assignedDriverName: 'Driver Off Shift',
    version: 2,
    updatedAt: serverTimestamp(),
    updatedBy: 'dispatcher-1',
    lastAuditId: 'offshift-assign',
  });
  batch.set(auditRef, {
    type: 'assigned',
    from: null,
    to: 'Driver Off Shift',
    note: null,
    version: 2,
    actorId: 'dispatcher-1',
    actorName: 'Dispatch User',
    actorRole: 'dispatcher',
    createdAt: serverTimestamp(),
  });
  await assertFails(batch.commit());
});

test('client dispatch creation must leave driver assignment empty', async () => {
  const db = signedIn('dispatcher-1', 'dispatcher@example.com');
  const ref = doc(db, 'dispatches', 'assigned-on-create');
  const auditRef = doc(db, 'dispatches', ref.id, 'audit', 'created');
  const batch = writeBatch(db);
  batch.set(ref, {
    trackingNumber: 'CD-ASSIGNED-CREATE', patientName: 'Patient One',
    pharmacyLocation: 'North Pharmacy', destination: 'North Clinic', item: 'Prescription',
    priority: 'routine', coldChain: false, notes: null, status: 'pending_pickup',
    assignedDriverId: 'driver-1', assignedDriverName: 'Driver One', version: 1,
    createdAt: serverTimestamp(), createdBy: 'dispatcher-1',
    updatedAt: serverTimestamp(), updatedBy: 'dispatcher-1', lastAuditId: auditRef.id,
  });
  batch.set(auditRef, {
    type: 'created', from: null, to: 'pending_pickup', note: null, version: 1,
    actorId: 'dispatcher-1', actorName: 'Dispatch User', actorRole: 'dispatcher',
    createdAt: serverTimestamp(),
  });
  await assertFails(batch.commit());
});

test('clients cannot modify backend driver capacity or reservation records', async () => {
  const db = signedIn('dispatcher-1', 'dispatcher@example.com');
  await assertFails(
    setDoc(doc(db, 'users', 'driver-1', 'driver_capacity', 'current'), {
      activeCount: 0,
    }),
  );
  await assertFails(
    setDoc(doc(db, 'users', 'driver-1', 'driver_capacity_reservations', 'new-job'), {
      dispatchId: 'new-job',
      consumesCapacity: true,
    }),
  );
});
