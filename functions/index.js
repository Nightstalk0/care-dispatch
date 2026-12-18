const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { initializeApp } = require('firebase-admin/app');
const { FieldValue, getFirestore } = require('firebase-admin/firestore');

initializeApp();
const db = getFirestore();

const MAX_ACTIVE_PER_DRIVER = 5;
const ACTIVE_STATUSES = new Set(['pending_pickup', 'out_for_delivery']);
const STAFF_ROLES = new Set(['admin', 'dispatcher']);
const TRANSITIONS = {
  draft: new Set(['pending_pickup', 'cancelled']),
  pending_pickup: new Set(['out_for_delivery', 'cancelled']),
  out_for_delivery: new Set(['completed', 'failed']),
  failed: new Set(['pending_pickup', 'cancelled']),
  completed: new Set(),
  cancelled: new Set(),
};

function fail(code, message) {
  throw new HttpsError(code, message);
}

function consumesCapacity(dispatch, status = dispatch.status, driverId = dispatch.assignedDriverId) {
  return Boolean(driverId) && ACTIVE_STATUSES.has(status);
}

function profileRef(uid) {
  return db.collection('users').doc(uid);
}

function capacityRef(uid) {
  return profileRef(uid).collection('driver_capacity').doc('current');
}

function reservationRef(uid, dispatchId) {
  return profileRef(uid).collection('driver_capacity_reservations').doc(dispatchId);
}

async function requireActor(tx, request, staffOnly = false) {
  if (!request.auth || request.auth.token.email_verified !== true) {
    fail('unauthenticated', 'A verified sign-in session is required.');
  }
  const ref = profileRef(request.auth.uid);
  const snap = await tx.get(ref);
  if (!snap.exists) fail('permission-denied', 'Your account profile was not found.');
  const actor = snap.data();
  if (actor.active === false || !actor.role || actor.role === 'pending') {
    fail('permission-denied', 'This account is not active.');
  }
  if (staffOnly && !STAFF_ROLES.has(actor.role)) {
    fail('permission-denied', 'Only admins and dispatchers can assign drivers.');
  }
  return { ref, actor };
}

async function getCapacityState(tx, uid, alreadyRead) {
  if (alreadyRead?.exists) return alreadyRead.data();
  const active = await tx.get(db.collection('dispatches')
    .where('assignedDriverId', '==', uid)
    .where('status', 'in', [...ACTIVE_STATUSES]));
  return { activeCount: active.size };
}

function applyCounter(tx, uid, stateRef, state, delta) {
  const next = (Number(state.activeCount) || 0) + delta;
  if (next < 0) fail('data-loss', 'Driver capacity data is inconsistent. Contact an administrator.');
  tx.set(stateRef, {
    activeCount: next,
    updatedAt: FieldValue.serverTimestamp(),
  });
}

function auditData({ type, version, from, to, note, request, actor }) {
  return {
    type,
    version,
    from: from ?? null,
    to: to ?? null,
    note: note ?? null,
    actorId: request.auth.uid,
    actorName: actor.displayName || 'Staff',
    actorRole: actor.role,
    createdAt: FieldValue.serverTimestamp(),
  };
}

exports.assignDispatchDriver = onCall(async (request) => {
  const { dispatchId, driverId, expectedVersion } = request.data || {};
  if (typeof dispatchId !== 'string' || !dispatchId.trim() ||
      typeof driverId !== 'string' || !driverId.trim() || !Number.isInteger(expectedVersion)) {
    fail('invalid-argument', 'A dispatch, driver, and current dispatch version are required.');
  }

  const dispatchRef = db.collection('dispatches').doc(dispatchId);
  const targetRef = profileRef(driverId);
  return db.runTransaction(async (tx) => {
    const { actor } = await requireActor(tx, request, true);
    const [driverSnap, dispatchSnap] = await Promise.all([tx.get(targetRef), tx.get(dispatchRef)]);
    if (!driverSnap.exists) fail('not-found', 'Driver profile not found.');
    const driver = driverSnap.data();
    if (driver.role !== 'driver' || driver.active === false || driver.onShift !== true) {
      fail('failed-precondition', 'Selected driver must be active and on shift.');
    }
    if (!dispatchSnap.exists) fail('not-found', 'Dispatch not found.');
    const dispatch = dispatchSnap.data();
    if (!TRANSITIONS[dispatch.status] || !['routine', 'urgent', 'emergency'].includes(dispatch.priority) ||
        !Number.isInteger(dispatch.version) || dispatch.version < 1 ||
        ((dispatch.assignedDriverId == null) !== (dispatch.assignedDriverName == null))) {
      fail('failed-precondition', 'Dispatch data is incomplete or invalid. Refresh and contact an administrator if this continues.');
    }
    if (dispatch.status === 'completed' || dispatch.status === 'cancelled') {
      fail('failed-precondition', 'A completed or cancelled dispatch cannot be assigned.');
    }

    // A timed-out retry of the same successful assignment is idempotent.
    if (dispatch.assignedDriverId === driverId && Number.isInteger(dispatch.version) &&
        typeof expectedVersion === 'number' && dispatch.version >= expectedVersion) {
      const stateRef = capacityRef(driverId);
      const reservation = reservationRef(driverId, dispatchId);
      const [stateSnap, reservationSnap] = await Promise.all([tx.get(stateRef), tx.get(reservation)]);
      if (!stateSnap.exists) {
        const state = await getCapacityState(tx, driverId, stateSnap);
        tx.set(stateRef, { activeCount: state.activeCount, updatedAt: FieldValue.serverTimestamp() });
      }
      if (ACTIVE_STATUSES.has(dispatch.status)) {
        tx.set(reservation, { dispatchId, consumesCapacity: true, updatedAt: FieldValue.serverTimestamp() });
      } else if (reservationSnap.exists && reservationSnap.get('consumesCapacity') === true) {
        if (stateSnap.exists) {
          applyCounter(tx, driverId, stateRef, stateSnap.data(), -1);
        }
        tx.delete(reservation);
      }
      return { dispatchId, assignedDriverId: driverId, assignedDriverName: driver.displayName, version: dispatch.version, alreadyApplied: true };
    }
    if (typeof expectedVersion === 'number' && dispatch.version !== expectedVersion) {
      fail('aborted', 'This dispatch was updated elsewhere. Refresh and retry.');
    }
    if (typeof driver.displayName !== 'string' || !driver.displayName.trim()) {
      fail('failed-precondition', 'The selected driver profile is incomplete.');
    }
    if (driver.displayName.trim().length > 80) {
      fail('failed-precondition', 'The selected driver profile is invalid. Contact an administrator.');
    }

    const oldId = dispatch.assignedDriverId || null;
    const oldConsumes = consumesCapacity(dispatch);
    const newConsumes = consumesCapacity(dispatch, dispatch.status, driverId);
    const affected = [...new Set([oldId, driverId].filter(Boolean))];
    const refs = new Map(affected.map((uid) => [uid, capacityRef(uid)]));
    const reservations = new Map(affected.map((uid) => [uid, reservationRef(uid, dispatchId)]));
    const reads = await Promise.all(affected.flatMap((uid) => [tx.get(refs.get(uid)), tx.get(reservations.get(uid))]));
    const states = new Map();
    for (let i = 0; i < affected.length; i++) {
      states.set(affected[i], await getCapacityState(tx, affected[i], reads[i * 2]));
    }
    const targetState = states.get(driverId);
    const targetCount = Number(targetState.activeCount) || 0;
    const delta = (newConsumes ? 1 : 0) - (oldConsumes ? 1 : 0);
    if (newConsumes && oldId !== driverId && dispatch.priority !== 'emergency' && targetCount >= MAX_ACTIVE_PER_DRIVER) {
      fail('resource-exhausted', `${driver.displayName} is at the limit of ${MAX_ACTIVE_PER_DRIVER} active deliveries.`);
    }

    const version = (Number(dispatch.version) || 1) + 1;
    const auditRef = dispatchRef.collection('audit').doc();
    for (const uid of affected) {
      const stateRef = refs.get(uid);
      if (uid === oldId) {
        applyCounter(tx, uid, stateRef, states.get(uid), -Number(oldConsumes));
      }
      if (uid === driverId && oldId !== driverId) {
        // Emergency assignment bypasses the limit, but still occupies a slot
        // for subsequent routine and urgent assignment decisions.
        applyCounter(tx, uid, stateRef, states.get(uid), Number(newConsumes));
      }
      if (uid === driverId && ACTIVE_STATUSES.has(dispatch.status)) {
        tx.set(reservations.get(uid), { dispatchId, consumesCapacity: newConsumes, updatedAt: FieldValue.serverTimestamp() });
      } else if (uid === oldId) {
        tx.delete(reservations.get(uid));
      }
    }

    tx.update(dispatchRef, {
      assignedDriverId: driverId,
      assignedDriverName: driver.displayName,
      version,
      updatedAt: FieldValue.serverTimestamp(),
      updatedBy: request.auth.uid,
      lastAuditId: auditRef.id,
    });
    tx.set(auditRef, auditData({ type: 'assigned', version, from: dispatch.assignedDriverName, to: driver.displayName, request, actor }));
    return { dispatchId, assignedDriverId: driverId, assignedDriverName: driver.displayName, version };
  });
});

exports.transitionDispatch = onCall(async (request) => {
  const { dispatchId, to, expectedVersion, reason } = request.data || {};
  if (typeof dispatchId !== 'string' || !dispatchId.trim() || typeof to !== 'string' || !TRANSITIONS[to] || !Number.isInteger(expectedVersion)) {
    fail('invalid-argument', 'A valid dispatch, target status, and current version are required.');
  }
  const dispatchRef = db.collection('dispatches').doc(dispatchId);
  return db.runTransaction(async (tx) => {
    const { actor } = await requireActor(tx, request);
    const dispatchSnap = await tx.get(dispatchRef);
    if (!dispatchSnap.exists) fail('not-found', 'Dispatch not found.');
    const dispatch = dispatchSnap.data();
    if (!TRANSITIONS[dispatch.status] || !['routine', 'urgent', 'emergency'].includes(dispatch.priority) ||
        !Number.isInteger(dispatch.version) || dispatch.version < 1) {
      fail('failed-precondition', 'Dispatch data is incomplete or invalid. Refresh and contact an administrator if this continues.');
    }
    const isDriver = actor.role === 'driver';
    if (!STAFF_ROLES.has(actor.role) && !isDriver) fail('permission-denied', 'This account cannot update dispatches.');
    if (isDriver && dispatch.assignedDriverId !== request.auth.uid) fail('permission-denied', 'Drivers can update only their assigned deliveries.');

    // Retry after a lost response succeeds without writing a second audit entry.
    if (dispatch.status === to && typeof expectedVersion === 'number' && dispatch.version > expectedVersion) {
      return { dispatchId, status: to, version: dispatch.version, alreadyApplied: true };
    }
    if (typeof expectedVersion === 'number' && dispatch.version !== expectedVersion) fail('aborted', 'This dispatch was updated elsewhere. Refresh and retry.');
    const driverAllowed = dispatch.status === 'pending_pickup' && to === 'out_for_delivery' ||
      dispatch.status === 'out_for_delivery' && (to === 'completed' || to === 'failed');
    if (!(TRANSITIONS[dispatch.status] || new Set()).has(to) && !(isDriver && driverAllowed)) {
      fail('failed-precondition', `A dispatch cannot move from ${dispatch.status} to ${to}.`);
    }
    let cleanReason = null;
    if (to === 'failed') {
      cleanReason = typeof reason === 'string' ? reason.trim() : '';
      if (!cleanReason || cleanReason.length > 300) fail('invalid-argument', 'Enter a failure reason of 1 to 300 characters.');
    }

    const driverId = dispatch.assignedDriverId || null;
    const wasConsuming = consumesCapacity(dispatch);
    const willConsume = consumesCapacity(dispatch, to, driverId);
    let state;
    let stateRef;
    let reservation;
    if (driverId && wasConsuming !== willConsume) {
      stateRef = capacityRef(driverId);
      reservation = reservationRef(driverId, dispatchId);
      const [capacitySnap] = await Promise.all([tx.get(stateRef), tx.get(reservation)]);
      state = await getCapacityState(tx, driverId, capacitySnap);
      const nextCount = (Number(state.activeCount) || 0) + (willConsume ? 1 : -1);
      if (nextCount < 0) fail('data-loss', 'Driver capacity data is inconsistent. Contact an administrator.');
      if (willConsume && dispatch.priority !== 'emergency' && nextCount > MAX_ACTIVE_PER_DRIVER) fail('resource-exhausted', `This driver is at the limit of ${MAX_ACTIVE_PER_DRIVER} active deliveries.`);
    }

    const version = (Number(dispatch.version) || 1) + 1;
    const auditRef = dispatchRef.collection('audit').doc();
    if (driverId && wasConsuming !== willConsume) {
      applyCounter(tx, driverId, stateRef, state, willConsume ? 1 : -1);
      if (willConsume) tx.set(reservation, { dispatchId, consumesCapacity: true, updatedAt: FieldValue.serverTimestamp() });
      else tx.delete(reservation);
    }
    tx.update(dispatchRef, {
      status: to,
      failureReason: cleanReason,
      version,
      updatedAt: FieldValue.serverTimestamp(),
      updatedBy: request.auth.uid,
      lastAuditId: auditRef.id,
    });
    tx.set(auditRef, auditData({ type: 'status_changed', version, from: dispatch.status, to, note: cleanReason, request, actor }));
    return { dispatchId, status: to, version };
  });
});
