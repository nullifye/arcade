// Arked Warga accounts: inside AppsWarga, the player's id and profile are kept in Supabase
// against their AppsWarga sign-in email (hub repo: supabase/arked.sql, arked_link), so a player
// who reinstalls AppsWarga, or signs in on another phone, comes back as themselves.
// Keep this file identical in Arked Warga and in every game (copy it across).
//
// AppsWarga's storage (shared-store.js) is on the phone only, so on its own a reinstall loses
// the profile and its player id. Here the hub or game sends AppsWarga's signed token
// (getUserSession) with the phone's profile; the server checks the token and either binds the
// email to that profile or hands back the one the email already has. Outside AppsWarga, or
// without Supabase settings, nothing here does anything.
//
// Shared values (JSON), beside arked.profile:
//   arked.account   { login, playerId, pending? }   pending: a profile edit not yet saved to it
//   arked.ban       { playerId, banned }            the server's last answer for that player id
//
// Bans (any player, inside AppsWarga or not): an admin lists a player id in arked_banned_ids
// (a vulgar nickname, say). refreshBan asks arked_status on load; isBanned / showBanned stop a
// game from starting; the server refuses the id's rounds anyway (arked_record answers 42501).

import { SUPABASE_URL, SUPABASE_KEY } from './config.js';
import { appsWargaSession, inAppsWarga } from './appswarga.js';
import { PROFILE_KEY, readShared, writeShared } from './shared-store.js';
import { uuid } from './uuid.js';

export const ACCOUNT_KEY = 'arked.account';
export const BAN_KEY = 'arked.ban';

const configured = () => Boolean(SUPABASE_URL && SUPABASE_KEY);

async function rpc(name, body, fetchImpl) {
  const h = { 'Content-Type': 'application/json', apikey: SUPABASE_KEY };
  // Legacy anon keys are JWTs and also go in Authorization; new sb_publishable_ keys don't.
  if (SUPABASE_KEY.startsWith('eyJ')) h.Authorization = `Bearer ${SUPABASE_KEY}`;
  const res = await fetchImpl(`${SUPABASE_URL.replace(/\/+$/, '')}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: h,
    body: JSON.stringify(body),
    signal: AbortSignal.timeout ? AbortSignal.timeout(10000) : undefined,
  });
  const data = await res.json().catch(() => null);
  if (!res.ok) throw Object.assign(new Error(data?.message || `HTTP ${res.status}`), { code: data?.code });
  return data;
}

/** The server's account row as a profile ({ playerId, nickname, userType, campus }). */
const asProfile = (a) => ({ playerId: a.player_id, nickname: a.nickname, userType: a.user_type, campus: a.campus });
const sameProfile = (a, b) =>
  a?.playerId === b?.playerId && a?.nickname === b?.nickname && a?.userType === b?.userType && a?.campus === b?.campus;

const linkArgs = (token, p) => ({
  p_token: token,
  p_player_id: p?.playerId ?? null,
  p_nickname: p?.nickname ?? null,
  p_user_type: p?.userType ?? null,
  p_campus: p?.campus ?? null,
});

async function link(onProfile, fetchImpl) {
  const s = await appsWargaSession();
  if (!s?.token) return readShared(PROFILE_KEY);
  let p = readShared(PROFILE_KEY);
  try {
    // A profile edit that didn't reach the account yet goes first, so the account's older copy
    // doesn't undo it.
    const acct = readShared(ACCOUNT_KEY);
    if (p && acct?.pending && acct.playerId === p.playerId) {
      const saved = await rpc('arked_save_profile', {
        p_token: s.token, p_nickname: p.nickname, p_user_type: p.userType, p_campus: p.campus,
      }, fetchImpl);
      if (saved) writeShared(ACCOUNT_KEY, { login: saved.login, playerId: saved.player_id });
    }
    let account = await rpc('arked_link', linkArgs(s.token, p), fetchImpl);
    if (account?.conflict) {
      // This player id already belongs to another email (a shared phone): same profile, new id.
      p = { ...p, playerId: uuid() };
      writeShared(PROFILE_KEY, p);
      account = await rpc('arked_link', linkArgs(s.token, p), fetchImpl);
      if (!account || account.conflict) return p;
    }
    if (!account) return p; // a new player with no profile yet: the form comes next
    const next = asProfile(account);
    writeShared(ACCOUNT_KEY, { login: account.login, playerId: account.player_id });
    if (!sameProfile(p, next)) {
      writeShared(PROFILE_KEY, next);
      onProfile?.(next);
    }
    return next;
  } catch {
    return p; // offline, not set up yet (55000), or a refused token: carry on, try next time
  }
}

let linking = null;

/**
 * Inside AppsWarga: binds the signed-in email to this phone's profile, or takes the profile the
 * email already has (calling `onProfile(profile)` when that changes what's shown). Resolves
 * with the profile to use (or null), and never rejects. Calls at the same time share one try.
 * Outside AppsWarga it never settles (there's no session to wait for).
 */
export function linkAccount(onProfile, fetchImpl = globalThis.fetch) {
  if (!configured()) return Promise.resolve(readShared(PROFILE_KEY));
  linking ??= link(onProfile, fetchImpl).finally(() => { linking = null; });
  return linking;
}

/**
 * Before asking a player with no profile for one: inside AppsWarga, gives linkAccount up to
 * `ms` to bring back the profile their email already has. Resolves at once outside AppsWarga.
 */
export function waitForAccount(onProfile, ms = 4000, fetchImpl = globalThis.fetch) {
  if (!configured() || !inAppsWarga()) return Promise.resolve(readShared(PROFILE_KEY));
  return Promise.race([
    linkAccount(onProfile, fetchImpl),
    new Promise((resolve) => setTimeout(() => resolve(readShared(PROFILE_KEY)), ms)),
  ]);
}

/**
 * After the player saves the profile form: saves it to their account (or binds a new one).
 * Marked pending until it's in, so the next linkAccount sends it first. Never rejects.
 */
export async function saveAccountProfile(onProfile, fetchImpl = globalThis.fetch) {
  if (!configured() || !inAppsWarga()) return;
  const p = readShared(PROFILE_KEY);
  const acct = readShared(ACCOUNT_KEY);
  if (!p) return;
  if (!acct || acct.playerId !== p.playerId) return void (await linkAccount(onProfile, fetchImpl));
  writeShared(ACCOUNT_KEY, { ...acct, pending: true });
  const s = await appsWargaSession();
  if (!s?.token) return;
  try {
    const saved = await rpc('arked_save_profile', {
      p_token: s.token, p_nickname: p.nickname, p_user_type: p.userType, p_campus: p.campus,
    }, fetchImpl);
    if (saved) writeShared(ACCOUNT_KEY, { login: saved.login, playerId: saved.player_id });
    else await linkAccount(onProfile, fetchImpl); // the account is gone (removed by hand): bind again
  } catch {
    /* stays pending: the next linkAccount sends it */
  }
}

// ---------- bans ----------

const currentId = () => readShared(PROFILE_KEY)?.playerId ?? null;

/** Whether the current player is banned, by the server's last answer for their player id. */
export function isBanned() {
  const ban = readShared(BAN_KEY);
  const id = currentId();
  return Boolean(id && ban?.banned && ban.playerId === id);
}

/** Records a ban the server just reported (a round refused with 42501), until the next check. */
export function markBanned() {
  const id = currentId();
  if (id) writeShared(BAN_KEY, { playerId: id, banned: true });
}

/**
 * Asks the server whether the current player is banned (arked_status) and keeps the answer.
 * Call on load, after linkAccount where there is one, so it asks about the account's player id.
 * Offline or without Supabase settings it keeps the last answer. Resolves with isBanned(); never
 * rejects.
 */
export async function refreshBan(fetchImpl = globalThis.fetch) {
  const id = currentId();
  if (!configured() || !id) return isBanned();
  try {
    const res = await rpc('arked_status', { p_player_id: id }, fetchImpl);
    // The player may have changed (a linked account) while the answer was on its way.
    if (currentId() === id) writeShared(BAN_KEY, { playerId: id, banned: res?.banned === true });
  } catch {
    /* offline, or the server isn't updated yet: keep the last answer */
  }
  return isBanned();
}

/** Tells a banned player why the game won't start. Uses the shared dialog styles; made once. */
export function showBanned() {
  let dlg = document.getElementById('dlg-banned');
  if (!dlg) {
    dlg = document.createElement('dialog');
    dlg.id = 'dlg-banned';
    dlg.className = 'dialog';
    dlg.setAttribute('aria-labelledby', 'banned-title');
    const title = document.createElement('h2');
    title.id = 'banned-title';
    title.textContent = 'Akaun Disekat';
    const text = document.createElement('p');
    text.className = 'muted';
    text.textContent = 'Nama panggilan anda melanggar peraturan Arked Warga, jadi anda tidak boleh bermain buat masa ini.';
    const actions = document.createElement('div');
    actions.className = 'dialog-actions';
    const close = document.createElement('button');
    close.type = 'button';
    close.className = 'btn btn-primary';
    close.textContent = 'Tutup';
    close.addEventListener('click', () => dlg.close());
    actions.append(close);
    dlg.append(title, text, actions);
    document.body.append(dlg);
  }
  if (!dlg.open) dlg.showModal();
}
