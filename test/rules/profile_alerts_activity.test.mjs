// Run with firebase emulators:exec --only auth,firestore --project demo-cacao-req "node --test test/rules/profile_alerts_activity.test.mjs".
import { before, test } from 'node:test';
import assert from 'node:assert/strict';
import { randomInt } from 'node:crypto';

const project = 'demo-cacao-req';
const db = 'http://127.0.0.1:8080/v1/projects/' + project + '/databases/(default)/documents';
const auth = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:';
const root = 'projects/' + project + '/databases/(default)/documents/';
const ts = { timestampValue: '2026-12-10T06:00:00Z' };
const suffix = String(randomInt(100000, 999999));

let alice, bob, admin;

function value(v) {
  if (v === null) return { nullValue: null };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(value) } };
  if (typeof v === 'object' && v !== null && !v.timestampValue) {
    return {
      mapValue: {
        fields: Object.fromEntries(Object.entries(v).map(([k, val]) => [k, value(val)])),
      },
    };
  }
  if (typeof v === 'string') return { stringValue: v };
  if (typeof v === 'number') return { integerValue: String(v) };
  if (typeof v === 'boolean') return { booleanValue: v };
  return v;
}

function write(path, fields, mask) {
  const update = {
    name: root + path,
    fields: Object.fromEntries(Object.entries(fields).map(([k, v]) => [k, value(v)])),
  };
  return mask ? { update, updateMask: { fieldPaths: Object.keys(fields) } } : { update };
}

function commit(token, ...writes) {
  return fetch(db + ':commit', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: 'Bearer ' + token } : {}),
    },
    body: JSON.stringify({ writes }),
  });
}

async function check(response, status = 200) {
  const result = await response;
  const message = await result.text();
  assert.equal(result.status, status, message);
}

async function account(name, role) {
  const email = `${name}-${suffix}@example.test`;
  const res = await fetch(auth + 'signUp?key=demo', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password: 'emulator-only-123', returnSecureToken: true }),
  });
  assert.equal(res.status, 200);
  const { idToken, localId } = await res.json();
  await check(
    commit('owner', write('users/' + localId, { name, username: name, email, role, createdAt: ts })),
  );
  return { token: idToken, uid: localId };
}

before(async () => {
  alice = await account('alice', 'procurement_officer');
  bob = await account('bob', 'procurement_officer');
  admin = await account('admin', 'admin');
});

test('users can read and update only their own editable profile fields without role escalation', async () => {
  // Own read allowed; reading another non-admin user denied; listing denied for non-admin
  await check(fetch(db + '/users/' + alice.uid, { headers: { Authorization: 'Bearer ' + alice.token } }));
  await check(fetch(db + '/users/' + bob.uid, { headers: { Authorization: 'Bearer ' + alice.token } }), 403);
  await check(fetch(db + '/users?pageSize=10', { headers: { Authorization: 'Bearer ' + alice.token } }), 403);
  await check(fetch(db + '/users?pageSize=10', { headers: { Authorization: 'Bearer ' + admin.token } }));

  // Self-update allowed for name, co-op name, phone, avatarBase64, notificationPreferences
  await check(
    commit(
      alice.token,
      write(
        'users/' + alice.uid,
        {
          name: 'Alice Updated',
          coOpName: 'Alice Cacao',
          phone: '+639170001111',
          avatarBase64: 'AQID',
          notificationPreferences: {
            requisitions: true,
            lowStock: false,
            fermentation: true,
            quality: true,
          },
        },
        true,
      ),
    ),
  );

  // Role escalation, email change, or updating Bob's profile denied
  await check(commit(alice.token, write('users/' + alice.uid, { role: 'admin' }, true)), 403);
  await check(commit(alice.token, write('users/' + alice.uid, { email: 'hacked@example.test' }, true)), 403);
  await check(commit(alice.token, write('users/' + bob.uid, { name: 'Hacked' }, true)), 403);
  await check(commit(alice.token, write('users/' + alice.uid, { name: '' }, true)), 403);
  await check(commit(alice.token, write('users/' + alice.uid, { coOpName: '' }, true)), 403);
  await check(commit(alice.token, write('users/' + bob.uid, { coOpName: 'Hacked' }, true)), 403);
});

test('alerts are readable, updatable (isRead only), and deletable only by owner', async () => {
  const absent = 'alerts/batch_due_box2_' + alice.uid;
  await check(fetch(db + '/' + absent, { headers: { Authorization: 'Bearer ' + alice.token } }), 404);
  await check(fetch(db + '/' + absent, { headers: { Authorization: 'Bearer ' + bob.token } }), 403);
  const missingDrying = 'alerts/drying_due_rack1_' + alice.uid;
  await check(fetch(db + '/' + missingDrying, { headers: { Authorization: 'Bearer ' + alice.token } }), 404);
  await check(fetch(db + '/' + missingDrying, { headers: { Authorization: 'Bearer ' + bob.token } }), 403);
  const alertPath = 'alerts/alert-' + suffix;
  await check(
    commit(
      alice.token,
      write(alertPath, {
        userId: alice.uid,
        type: 'low_stock',
        title: 'Low stock',
        message: 'Beans running low',
        targetType: 'inventoryItem',
        targetId: 'beans',
        isRead: false,
        createdAt: ts,
      }),
    ),
  );

  // Bob cannot read, mark read, or delete Alice's alert
  await check(fetch(db + '/' + alertPath, { headers: { Authorization: 'Bearer ' + bob.token } }), 403);
  await check(commit(bob.token, write(alertPath, { isRead: true }, true)), 403);
  await check(commit(bob.token, { delete: root + alertPath }), 403);

  // Alice cannot tamper with title/userId, only isRead
  await check(commit(alice.token, write(alertPath, { title: 'Tampered' }, true)), 403);
  await check(commit(alice.token, write(alertPath, { isRead: true }, true)));
  await check(commit(alice.token, { delete: root + alertPath }));
});

test('activityLogs are owner-scoped for read and append-only for create', async () => {
  const logPath = 'activityLogs/log-' + suffix;
  // Cannot forge another user's activity log
  await check(
    commit(
      alice.token,
      write(logPath, {
        userId: bob.uid,
        action: 'update',
        entityType: 'user',
        entityId: bob.uid,
        description: 'Forged entry',
        createdAt: ts,
      }),
    ),
    403,
  );

  // Alice can create her own activity log
  await check(
    commit(
      alice.token,
      write(logPath, {
        userId: alice.uid,
        action: 'update',
        entityType: 'user',
        entityId: alice.uid,
        description: 'Updated profile details.',
        createdAt: ts,
      }),
    ),
  );

  // Alice can read hers; Bob cannot read Alice's; neither can update or delete
  await check(fetch(db + '/' + logPath, { headers: { Authorization: 'Bearer ' + alice.token } }));
  await check(fetch(db + '/' + logPath, { headers: { Authorization: 'Bearer ' + bob.token } }), 403);
  await check(commit(alice.token, write(logPath, { description: 'Edited' }, true)), 403);
  await check(commit(alice.token, { delete: root + logPath }), 403);
});

test('admin manages all staff roles and deactivation takes effect on an existing session', async () => {
  const headers = { Authorization: 'Bearer ' + bob.token };
  const profile = 'users/' + bob.uid;
  const update = (fields, token = admin.token) => commit(token, write(profile, fields, true));
  const username = 'officer_' + suffix;
  const reservation = 'usernames/' + username;
  const email = 'bob-' + suffix + '@example.test';
  await check(commit(admin.token, write(profile, { username }, true),
    write(reservation, { uid: bob.uid, email })));
  await check(update({ role: 'manager' }));
  await check(commit(bob.token, write('users/' + alice.uid, { isActive: false }, true)), 403);
  await check(update({ role: 'admin' }));
  await check(fetch(db + '/users?pageSize=10', {headers}));
  await check(update({ isActive: false }));
  await check(fetch(db + '/users?pageSize=10', {headers}), 403);
  await check(fetch(db + '/inventoryItems?pageSize=1', {headers}), 403);
  await check(commit(bob.token, write(profile, { isActive: true }, true)), 403);
  await check(update({ isActive: true }));
  await check(fetch(db + '/users?pageSize=10', {headers}));
  await check(update({ role: 'procurement_officer' }));
  await check(fetch(db + '/users?pageSize=10', {headers}), 403);
  await check(update({ email: 'changed@example.test' }), 403);
  await check(commit(admin.token, { delete: root + profile }), 403);
  await check(commit(admin.token, { delete: root + reservation }), 403);
  await check(commit(admin.token, write('users/' + alice.uid, { username }, true)), 403);
  const renamed = 'renamed_' + suffix;
  await check(commit(admin.token, write(profile, { username: renamed }, true),
    write('usernames/' + renamed, { uid: bob.uid, email })), 403);
  await check(commit(admin.token, write(profile, { username: renamed }, true),
    write('usernames/' + renamed, { uid: bob.uid, email }), { delete: root + reservation }));
  for (const fields of [{ isActive: false }, { role: 'manager' }]) {
    await check(commit(admin.token, write('users/' + admin.uid, fields, true)), 403);
  }
});

test('creating a staff profile requires an admin and its matching username reservation', async () => {
  for (const role of ['procurement_officer', 'manager', 'admin']) {
    const username = 'new_' + role + suffix;
    const uid = username;
    const email = username + '@example.test';
    const profile = write('users/' + uid, {name: role, username, email, role, createdAt: ts, isActive: true});
    const index = write('usernames/' + username, {uid, email});
    await check(commit(admin.token, profile), 403);
    await check(commit(alice.token, profile, index), 403);
    await check(commit(admin.token, profile, index));
  }
});

test('admin can rename own username and staff can save profile changes', async () => {
  const first = 'admin_first_' + suffix;
  const second = 'admin_second_' + suffix;
  const adminProfile = 'users/' + admin.uid;
  const adminEmail = 'admin-' + suffix + '@example.test';
  await check(commit(admin.token,
    write(adminProfile, {name:'Administrator', username:first, role:'admin', isActive:true}, true),
    write('usernames/' + first, {uid:admin.uid, email:adminEmail})));
  await check(commit(admin.token,
    write(adminProfile, {name:'Administrator', username:second, role:'admin', isActive:true}, true),
    write('usernames/' + second, {uid:admin.uid, email:adminEmail}),
    {delete:root + 'usernames/' + first}));

  const log = 'activityLogs/profile-' + suffix;
  await check(commit(alice.token,
    write('users/' + alice.uid, {name:'Alice Profile', coOpName:'Cacao Co-op',
      phone:'09171234567', notificationPreferences:{requisitions:true,
        lowStock:true, fermentation:true, quality:true}}, true),
    write(log, {userId:alice.uid, action:'update', entityType:'user',
      entityId:alice.uid, description:'Updated profile details.', createdAt:ts})));
});


test('delivery discrepancy collection-group query permits active staff only and preserves write validation', async () => {
  const manager = await account('discrepancy-manager', 'manager');
  const outsider = await account('discrepancy-outsider', 'supplier');
  const inactive = await account('discrepancy-inactive', 'procurement_officer');
  const missing = await account('discrepancy-missing', 'procurement_officer');
  await check(commit('owner', write('users/' + inactive.uid, {isActive:false}, true),
    {delete:root + 'users/' + missing.uid}));
  const path = `requisitions/discrepancy-${suffix}/assignments/a/receipts/r/receivings/open`;
  await check(commit('owner', write(path, {quantity:100, recordedBy:alice.uid, receivedAt:ts,
    note:'Short delivery', discrepancyStatus:'open'})));
  const query = token => fetch(db + ':runQuery', {method:'POST', headers:{'Content-Type':'application/json',
    ...(token ? {Authorization:'Bearer ' + token} : {})}, body:JSON.stringify({structuredQuery:{
      from:[{collectionId:'receivings',allDescendants:true}],
      where:{fieldFilter:{field:{fieldPath:'discrepancyStatus'},op:'EQUAL',value:{stringValue:'open'}}},
      orderBy:[{field:{fieldPath:'receivedAt'},direction:'DESCENDING'}],
    }})});
  for (const user of [alice, admin, manager]) {
    const result = await query(user.token);
    assert.equal(result.status, 200, await result.clone().text());
    assert.ok((await result.json()).some(row => row.document?.name === root + path));
  }
  for (const token of [null, outsider.token, inactive.token, missing.token]) {
    await check(query(token), 403);
    await check(commit(token, write(path, {discrepancyStatus:'resolved',resolvedBy:alice.uid,resolvedAt:ts}, true)),403);
  }
  await check(commit(alice.token, write(path, {quantity:999}, true)),403);
  await check(commit(alice.token, write(path, {discrepancyStatus:'resolved',resolvedBy:bob.uid,resolvedAt:ts}, true)),403);
  await check(commit(alice.token, {delete:root+path}),403);
  await check(commit(alice.token, write(path+'-invalid', {quantity:999})),403);
  await check(commit(alice.token, {...write(path, {discrepancyStatus:'resolved',resolvedBy:alice.uid}, true),
    updateTransforms:[{fieldPath:'resolvedAt',setToServerValue:'REQUEST_TIME'}]}));
  const resolved = await query(alice.token);
  assert.equal(resolved.status, 200);
  assert.ok(!(await resolved.json()).some(row => row.document?.name === root + path));
});
