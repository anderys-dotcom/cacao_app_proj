// Run with firebase emulators:exec --only auth,firestore --project demo-cacao-supplier "node --test test/rules/supplier_management.test.mjs".
import {test} from 'node:test';
import assert from 'node:assert/strict';

const project = 'demo-cacao-supplier';
const db = `http://127.0.0.1:8080/v1/projects/${project}/databases/(default)/documents`;
const auth = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:';
const root = `projects/${project}/databases/(default)/documents/`;
const suffix = Math.random().toString(36).slice(2);

function value(v) {
  if (v === null) return {nullValue: null};
  if (typeof v === 'string') return {stringValue: v};
  if (typeof v === 'boolean') return {booleanValue: v};
  if (typeof v === 'object') return v;
  return {integerValue: String(v)};
}
function write(path, fields, update = false) {
  const operation = {update: {name: root + path,
    fields: Object.fromEntries(Object.entries(fields).map(([k, v]) => [k, value(v)]))}};
  if (update) operation.updateMask = {fieldPaths: Object.keys(fields)};
  return operation;
}
async function commit(token, ...writes) {
  return fetch(db + ':commit', {method: 'POST', headers: {'Content-Type': 'application/json',
    ...(token ? {Authorization: 'Bearer ' + token} : {})}, body: JSON.stringify({writes})});
}
async function account(role) {
  const response = await fetch(auth + 'signUp?key=demo', {method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({email: `${role}-${suffix}@example.test`, password: 'emulator-only-123', returnSecureToken: true})});
  if (response.status !== 200) assert.fail(await response.text());
  const profile = await response.json();
  const create = await commit('owner', write('users/' + profile.localId,
    {name: role, username: role + suffix, email: `${role}-${suffix}@example.test`, role,
      createdAt: {timestampValue: '2026-12-09T10:00:00Z'}, isActive: true}));
  if (create.status !== 200) assert.fail(await create.text());
  return profile;
}

test('supplier management is admin-only, validates fields, and blocks deletes', async () => {
  const admin = await account('admin');
  const officer = await account('procurement_officer');
  const path = 'suppliers/s-' + suffix;
  const fields = {name: 'Amihan Farm', nameLower: 'amihan farm', supplierType: 'non_regular',
    isRegular: false, isActive: true, phone: '09123456789', contactNumber: '09123456789',
    address: 'Carmen', notes: 'Occasional seller', createdBy: admin.localId,
    isApproved: false, currentGrade: null};
  const create = () => {
    const operation = write(path, fields);
    operation.updateTransforms = ['createdAt', 'updatedAt'].map(fieldPath =>
      ({fieldPath, setToServerValue: 'REQUEST_TIME'}));
    return operation;
  };
  assert.equal((await commit(officer.idToken, create())).status, 403);
  assert.equal((await commit(admin.idToken, create())).status, 200);
  const nameKey = 'supplierNameKeys/n_amihan%20farm';
  assert.equal((await commit(officer.idToken, write(nameKey,
    {supplierId: 's-' + suffix, nameLower: 'amihan farm'}))).status, 403);
  assert.equal((await commit(admin.idToken, write(nameKey,
    {supplierId: 's-' + suffix, nameLower: 'amihan farm'}))).status, 200);
  assert.equal((await commit(admin.idToken, write(nameKey,
    {supplierId: 'another', nameLower: 'amihan farm'}, true))).status, 403);
  assert.equal((await commit(officer.idToken, write(path, {isActive: false}, true))).status, 403);
  const deactivate = write(path, {isActive: false}, true);
  deactivate.updateTransforms = [{fieldPath: 'updatedAt', setToServerValue: 'REQUEST_TIME'}];
  assert.equal((await commit(admin.idToken, deactivate)).status, 200);
  const newPhone = write(path, {contactNumber: '+639123456789', phone: '+639123456789'}, true);
  newPhone.updateTransforms = [{fieldPath: 'updatedAt', setToServerValue: 'REQUEST_TIME'}];
  assert.equal((await commit(admin.idToken, newPhone)).status, 200);
  const badType = write(path, {supplierType: 'occasional'}, true);
  badType.updateTransforms = [{fieldPath: 'updatedAt', setToServerValue: 'REQUEST_TIME'}];
  assert.equal((await commit(admin.idToken, badType)).status, 403);
  const deletion = {delete: root + path};
  assert.equal((await commit(admin.idToken, deletion)).status, 403);
});
