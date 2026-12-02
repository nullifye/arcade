// js/account.js: inside AppsWarga, the profile is kept against the sign-in email, so a
// reinstalled phone gets its player back. The bridge and Supabase are faked here; the fake
// server follows arked_link / arked_save_profile in supabase/arked.sql (the token stands for
// the email, as the real one is checked by its signature there).
import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { memoryStorage, fakeBridge } from './helpers.mjs';

const { ACCOUNT_KEY, BAN_KEY, linkAccount, saveAccountProfile, waitForAccount, isBanned, markBanned, refreshBan } = await import('../js/account.js');
const { PROFILE_KEY, readShared, writeShared } = await import('../js/shared-store.js');

const tick = () => new Promise((r) => setTimeout(r, 5));

/** AppsWarga for `email`: storage, plus getUserSession with a token that's always near expiry (so it's asked again). */
function inApp(email) {
  const bridge = fakeBridge();
  const storage = bridge.callHandler.bind(bridge);
  bridge.callHandler = async (name, opts) => {
    if (name === 'getUserSession') {
      if (!email) return { status: 'error', code: 'TOKEN_UNAVAILABLE' };
      bridge.calls.push([name]);
      return { status: 'success', data: { userLogin: email, userType: 'staff', token: email, tokenExpiresAt: Date.now() / 1000 + 30 } };
    }
    return storage(name, opts);
  };
  globalThis.window = { appswarga: bridge, addEventListener() {} };
  return bridge;
}

/** Supabase's arked_link / arked_save_profile / arked_status, in memory. */
function fakeSupabase() {
  const accounts = new Map();
  const banned = new Set(); // arked_banned_ids
  const calls = [];
  let down = false;
  const row = (a) => a && { login: a.login, player_id: a.player_id, nickname: a.nickname, user_type: a.user_type, campus: a.campus };
  const fetchImpl = async (url, opts) => {
    if (down) throw new TypeError('Failed to fetch');
    const name = url.split('/rpc/')[1];
    const b = JSON.parse(opts.body);
    calls.push([name, b]);
    const login = b.p_token;
    let out = null;
    if (name === 'arked_link') {
      const a = accounts.get(login);
      if (a) out = row(a);
      else if (!b.p_player_id) out = null;
      else if ([...accounts.values()].some((x) => x.player_id === b.p_player_id)) out = { conflict: true };
      else {
        const n = { login, player_id: b.p_player_id, nickname: b.p_nickname, user_type: b.p_user_type, campus: b.p_campus };
        accounts.set(login, n);
        out = row(n);
      }
    } else if (name === 'arked_save_profile') {
      const a = accounts.get(login);
      if (a) Object.assign(a, { nickname: b.p_nickname, user_type: b.p_user_type, campus: b.p_campus });
      out = row(a) ?? null;
    } else if (name === 'arked_status') {
      out = { banned: banned.has(b.p_player_id) };
    }
    return { ok: true, status: 200, json: async () => out };
  };
  return { accounts, banned, calls, fetchImpl, setDown: (v) => { down = v; } };
}

const ALI = { playerId: 'id-ali', nickname: 'Ali', userType: 'staf', campus: 'Shah Alam' };

beforeEach(() => {
  globalThis.localStorage = memoryStorage();
  globalThis.window = { addEventListener() {} };
});

test('outside AppsWarga nothing is asked: no wait, no server', async () => {
  const sb = fakeSupabase();
  writeShared(PROFILE_KEY, ALI);
  assert.deepEqual(await waitForAccount(null, 4000, sb.fetchImpl), ALI);
  await saveAccountProfile(null, sb.fetchImpl);
  assert.equal(sb.calls.length, 0);
});

test('a first link binds the email to this phone\'s profile, unchanged', async () => {
  inApp('ali@uitm.edu.my');
  const sb = fakeSupabase();
  writeShared(PROFILE_KEY, ALI);
  let changed = 0;
  const p = await linkAccount(() => changed++, sb.fetchImpl);
  assert.deepEqual(p, ALI);
  assert.equal(changed, 0);
  assert.equal(sb.accounts.get('ali@uitm.edu.my').player_id, 'id-ali');
  assert.deepEqual(readShared(ACCOUNT_KEY), { login: 'ali@uitm.edu.my', playerId: 'id-ali' });
});

test('a reinstalled phone (no profile) gets the account\'s player and profile back', async () => {
  const bridge = inApp('ali@uitm.edu.my');
  const sb = fakeSupabase();
  sb.accounts.set('ali@uitm.edu.my', { login: 'ali@uitm.edu.my', player_id: 'id-ali', nickname: 'Ali', user_type: 'staf', campus: 'Shah Alam' });
  let shown = null;
  const p = await waitForAccount((next) => { shown = next; }, 4000, sb.fetchImpl);
  assert.deepEqual(p, ALI);
  assert.deepEqual(shown, ALI);
  assert.deepEqual(readShared(PROFILE_KEY), ALI);
  await tick();
  assert.equal(bridge.store.get(PROFILE_KEY), JSON.stringify(ALI)); // AppsWarga's copy too
});

test('a reinstalled phone that already made a new profile takes the account\'s instead', async () => {
  inApp('ali@uitm.edu.my');
  const sb = fakeSupabase();
  sb.accounts.set('ali@uitm.edu.my', { login: 'ali@uitm.edu.my', player_id: 'id-ali', nickname: 'Ali', user_type: 'staf', campus: 'Shah Alam' });
  writeShared(PROFILE_KEY, { playerId: 'id-new', nickname: 'Ali2', userType: 'staf', campus: 'Arau' });
  assert.deepEqual(await linkAccount(null, sb.fetchImpl), ALI);
  assert.deepEqual(readShared(PROFILE_KEY), ALI);
});

test('a new player with no profile and no account is left to fill the form', async () => {
  inApp('baru@uitm.edu.my');
  const sb = fakeSupabase();
  assert.equal(await linkAccount(null, sb.fetchImpl), null);
  assert.equal(readShared(PROFILE_KEY), null);
  assert.equal(readShared(ACCOUNT_KEY), null);
  assert.equal(sb.accounts.size, 0);
});

test('saving the form binds a new player, then keeps later edits on the account', async () => {
  inApp('siti@uitm.edu.my');
  const sb = fakeSupabase();
  writeShared(PROFILE_KEY, { playerId: 'id-siti', nickname: 'Siti', userType: 'staf', campus: 'Arau' });
  await saveAccountProfile(null, sb.fetchImpl);
  assert.equal(sb.accounts.get('siti@uitm.edu.my').player_id, 'id-siti');
  writeShared(PROFILE_KEY, { playerId: 'id-siti', nickname: 'Cik Siti', userType: 'staf', campus: 'Arau' });
  await saveAccountProfile(null, sb.fetchImpl);
  assert.equal(sb.accounts.get('siti@uitm.edu.my').nickname, 'Cik Siti');
  assert.equal(readShared(ACCOUNT_KEY).pending, undefined);
});

test('an edit made offline stays pending and is sent before the next link', async () => {
  inApp('siti@uitm.edu.my');
  const sb = fakeSupabase();
  writeShared(PROFILE_KEY, { playerId: 'id-siti', nickname: 'Siti', userType: 'staf', campus: 'Arau' });
  await linkAccount(null, sb.fetchImpl);
  sb.setDown(true);
  writeShared(PROFILE_KEY, { playerId: 'id-siti', nickname: 'Siti Baru', userType: 'staf', campus: 'Arau' });
  await saveAccountProfile(null, sb.fetchImpl);
  assert.equal(readShared(ACCOUNT_KEY).pending, true);
  sb.setDown(false);
  const p = await linkAccount(null, sb.fetchImpl);
  assert.equal(p.nickname, 'Siti Baru'); // not undone by the account's older copy
  assert.equal(sb.accounts.get('siti@uitm.edu.my').nickname, 'Siti Baru');
  assert.equal(readShared(ACCOUNT_KEY).pending, undefined);
});

test('a player id that belongs to another email (a shared phone) gets a new id, same profile', async () => {
  inApp('abu@uitm.edu.my');
  const sb = fakeSupabase();
  sb.accounts.set('ali@uitm.edu.my', { login: 'ali@uitm.edu.my', player_id: 'id-ali', nickname: 'Ali', user_type: 'staf', campus: 'Shah Alam' });
  writeShared(PROFILE_KEY, ALI);
  const p = await linkAccount(null, sb.fetchImpl);
  assert.notEqual(p.playerId, 'id-ali');
  assert.equal(p.nickname, 'Ali');
  assert.equal(sb.accounts.get('abu@uitm.edu.my').player_id, p.playerId);
  assert.equal(sb.accounts.get('ali@uitm.edu.my').player_id, 'id-ali');
});

test('offline, a refused token or no session leaves the phone\'s profile as it is', async () => {
  inApp('ali@uitm.edu.my');
  const sb = fakeSupabase();
  writeShared(PROFILE_KEY, ALI);
  sb.setDown(true);
  assert.deepEqual(await linkAccount(null, sb.fetchImpl), ALI);
  sb.setDown(false);
  const refused = async () => ({ ok: false, status: 401, json: async () => ({ code: '28000', message: 'Token tidak sah' }) });
  assert.deepEqual(await linkAccount(null, refused), ALI);
  inApp(null); // TOKEN_UNAVAILABLE
  assert.deepEqual(await linkAccount(null, sb.fetchImpl), ALI);
  assert.deepEqual(readShared(PROFILE_KEY), ALI);
  assert.equal(sb.accounts.size, 0);
});

test('waitForAccount gives up after its limit and goes on with what the phone has', async () => {
  inApp('ali@uitm.edu.my');
  const slow = () => new Promise(() => {}); // never answers
  const t = Date.now();
  assert.equal(await waitForAccount(null, 50, slow), null);
  assert.ok(Date.now() - t < 1000);
});

// ---------- bans (arked_banned_ids, any player) ----------

test('a banned player id is found on load, inside AppsWarga or not, and kept on the phone', async () => {
  const sb = fakeSupabase();
  sb.banned.add('id-ali');
  writeShared(PROFILE_KEY, ALI);
  assert.equal(isBanned(), false);
  assert.equal(await refreshBan(sb.fetchImpl), true);
  assert.deepEqual(sb.calls.at(-1), ['arked_status', { p_player_id: 'id-ali' }]);
  assert.deepEqual(readShared(BAN_KEY), { playerId: 'id-ali', banned: true });
  assert.equal(isBanned(), true);
  // Unbanned: the next check clears it.
  sb.banned.delete('id-ali');
  assert.equal(await refreshBan(sb.fetchImpl), false);
  assert.equal(isBanned(), false);
});

test('a ban belongs to its player id: another profile on the phone is not banned', async () => {
  const sb = fakeSupabase();
  sb.banned.add('id-ali');
  writeShared(PROFILE_KEY, ALI);
  await refreshBan(sb.fetchImpl);
  writeShared(PROFILE_KEY, { ...ALI, playerId: 'id-siti', nickname: 'Siti' });
  assert.equal(isBanned(), false);
});

test('offline keeps the last answer; no profile asks nothing', async () => {
  const sb = fakeSupabase();
  assert.equal(await refreshBan(sb.fetchImpl), false);
  assert.equal(sb.calls.length, 0);
  sb.banned.add('id-ali');
  writeShared(PROFILE_KEY, ALI);
  await refreshBan(sb.fetchImpl);
  sb.setDown(true);
  assert.equal(await refreshBan(sb.fetchImpl), true);
});

test('a round refused as banned (42501) marks the current player at once', () => {
  writeShared(PROFILE_KEY, ALI);
  markBanned();
  assert.equal(isBanned(), true);
});
