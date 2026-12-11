import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { GAMES, gameProblems, launchUrl } from '../js/games.js';

const root = new URL('..', import.meta.url);

test('every catalogue entry is valid', () => {
  for (const g of GAMES) assert.deepEqual(gameProblems(g), [], g.id);
});

test('ids are unique and icons exist', () => {
  assert.equal(new Set(GAMES.map((g) => g.id)).size, GAMES.length);
  for (const g of GAMES) assert.ok(existsSync(new URL(g.icon, root)), g.icon);
});

test('at least one game is live', () => {
  assert.ok(GAMES.some((g) => g.status === 'live'));
});

test('gameProblems catches bad entries', () => {
  const ok = { id: 'x', name: 'X', desc: 'd', icon: 'icons/x.svg', category: 'arked', tags: [], status: 'live', added: '2026-12-09', url: 'https://a.vercel.app/' };
  assert.deepEqual(gameProblems(ok), []);
  assert.ok(gameProblems({ ...ok, added: undefined }).length);
  assert.ok(gameProblems({ ...ok, added: '9/12/2026' }).length);
  assert.ok(gameProblems({ ...ok, id: 'Bad Id' }).length);
  assert.ok(gameProblems({ ...ok, url: 'http://a.vercel.app/' }).length);
  assert.ok(gameProblems({ ...ok, url: null }).length);
  assert.deepEqual(gameProblems({ ...ok, status: 'soon', url: null }), []);
  assert.ok(gameProblems({ ...ok, status: 'beta' }).length);
  assert.ok(gameProblems({ ...ok, category: 'lain' }).length);
  assert.ok(gameProblems({ ...ok, category: undefined }).length);
});

test('launchUrl adds ?dari=arked and keeps other hosts as they are', () => {
  const prod = { hostname: 'nullifye.github.io', origin: 'https://nullifye.github.io' };
  assert.equal(launchUrl({ url: 'https://nullifye.github.io/teka-kata/' }, prod), 'https://nullifye.github.io/teka-kata/?dari=arked');
  assert.equal(launchUrl({ url: 'https://game.vercel.app/play?x=1' }, prod), 'https://game.vercel.app/play?x=1&dari=arked');
});

test('on the dev server, games on nullifye.github.io open locally', () => {
  const dev = { hostname: 'localhost', origin: 'http://localhost:8080' };
  assert.equal(launchUrl({ url: 'https://nullifye.github.io/teka-kata/' }, dev), 'http://localhost:8080/teka-kata/?dari=arked');
  assert.equal(launchUrl({ url: 'https://game.vercel.app/' }, dev), 'https://game.vercel.app/?dari=arked');
});

test('every game has 2–3 shown labels, plus Harian first when it has a Cabaran Harian', () => {
  for (const g of GAMES) {
    const shown = g.tags.filter((t) => t !== 'Harian');
    assert.ok(shown.length >= 2 && shown.length <= 3, `${g.id}: ${shown.length} shown labels`);
    assert.equal(new Set(g.tags).size, g.tags.length, `${g.id}: a label twice`);
    if (g.tags.includes('Harian')) assert.equal(g.tags[0], 'Harian', `${g.id}: Harian not first`);
    for (const t of shown) assert.ok(t.length <= 12, `${g.id}: "${t}" is too long for its row`);
  }
});
