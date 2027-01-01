// Checks firestore.rules against the writes lib/services/bridge_service.dart makes.
// Needs Java 11 or newer. Run: npm install && npm test
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection, deleteDoc, doc, getDoc, getDocs, orderBy, query, serverTimestamp, setDoc,
} from 'firebase/firestore';

let env;
let db;

const merge = { merge: true };

const sos = (id, changes = {}) => ({
  id,
  senderId: 'dev-abc',
  senderName: 'Ali',
  phone: '0300',
  category: 'waterFood',
  text: 'help',
  lat: 24.9,
  lng: 67,
  createdAt: 1790000000,
  hops: 2,
  ttl: 2,
  status: 'active',
  uploader: 'Sara',
  uploadedAt: serverTimestamp(),
  ...changes,
});

const cancel = {
  status: 'resolved',
  resolvedBy: 'Ali',
  resolvedAt: 1790000100,
  uploader: 'Sara',
};

const put = (id, data, options = merge) => setDoc(doc(db, 'sos', id), data, options);

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-aidbridge',
    firestore: {
      rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
      host: '127.0.0.1',
      port: 8080,
    },
  });
  db = env.unauthenticatedContext().firestore();
});

beforeEach(() => env.clearFirestore());
after(() => env.cleanup());

test('accepts an SOS, with or without phone and location', async () => {
  await assertSucceeds(put('a', sos('a')));
  const { phone, lat, lng, ...minimal } = sos('b', { category: null, text: '' });
  await assertSucceeds(put('b', minimal));
});

test('accepts the same SOS again from another phone', async () => {
  await put('a', sos('a'));
  await assertSucceeds(put('a', sos('a', { hops: 4, ttl: 0, uploader: 'Zain' })));
});

test('accepts a cancel after its SOS, and a late copy of the SOS', async () => {
  await put('a', sos('a'));
  await assertSucceeds(put('a', cancel));
  await assertSucceeds(put('a', sos('a')));
});

test('accepts a cancel that arrives before its SOS', async () => {
  await assertSucceeds(put('a', cancel));
  await assertSucceeds(put('a', sos('a')));
});

// The same query lib/ui/ngo_shell.dart listens to.
const feed = (from) => getDocs(query(collection(from, 'sos'), orderBy('createdAt', 'desc')));

const addResponder = (uid) => env.withSecurityRulesDisabled((admin) =>
  setDoc(doc(admin.firestore(), 'responders', uid), { name: 'Relief team' }));

test('lets a listed responder read the feed', async () => {
  await put('a', sos('a'));
  await addResponder('relief');
  const relief = env.authenticatedContext('relief').firestore();
  await assertSucceeds(feed(relief));
  await assertSucceeds(getDoc(doc(relief, 'sos', 'a')));
});

test('hides SOS entries from outsiders, signed in or not', async () => {
  await put('a', sos('a'));
  await addResponder('relief');
  const stranger = env.authenticatedContext('stranger').firestore();
  for (const from of [db, stranger]) {
    await assertFails(feed(from));
    await assertFails(getDoc(doc(from, 'sos', 'a')));
  }
});

test('nobody can read the responders list or add themselves to it', async () => {
  await addResponder('relief');
  for (const uid of ['stranger', 'relief']) {
    const from = env.authenticatedContext(uid).firestore();
    await assertFails(setDoc(doc(from, 'responders', uid), { name: 'me' }));
    await assertFails(getDoc(doc(from, 'responders', uid)));
    await assertFails(getDocs(collection(from, 'responders')));
  }
  await assertFails(setDoc(doc(db, 'responders', 'x'), { name: 'me' }));
});

test('refuses to change what the sender wrote', async () => {
  await put('a', sos('a'));
  await assertFails(put('a', { text: 'fake' }));
  await assertFails(put('a', { phone: '999' }));
  await assertFails(put('a', { lat: 0 }));
});

test('refuses malformed documents', async () => {
  await assertFails(put('a', sos('a', { extra: 1 })));
  await assertFails(put('a', sos('other')));
  await assertFails(put('a', sos('a', { text: 'x'.repeat(5000) })));
  await assertFails(put('a', sos('a', { status: 'unknown' })));
  await assertFails(put('a', { text: 'hi' }));
});

test('refuses deletes and every other collection', async () => {
  await put('a', sos('a'));
  await assertFails(deleteDoc(doc(db, 'sos', 'a')));
  await assertFails(setDoc(doc(db, 'other', 'a'), { a: 1 }));
  await assertFails(getDocs(collection(db, 'other')));
});
