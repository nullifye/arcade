import { test } from 'node:test';
import assert from 'node:assert/strict';
import { normalise, matches, inFilter, listView, chips, popularBadges, newGames, NEW_COUNT } from '../js/catalog.js';
import { GAMES, CATEGORIES } from '../js/games.js';

const names = (games) => games.map((g) => g.name);
const find = (id) => GAMES.find((g) => g.id === id);

test('normalise: lower case, no accents or punctuation', () => {
  assert.equal(normalise('  Letup-Letup!  '), 'letup letup');
  assert.equal(normalise('Café  Ais'), 'cafe ais');
  assert.equal(normalise(null), '');
});

test('search matches name, description, labels and category, by the start of words', () => {
  assert.ok(matches(find('congak'), 'congak', CATEGORIES));
  assert.ok(matches(find('congak'), 'MATEMATIK', CATEGORIES));
  assert.ok(matches(find('teka-kata'), 'kata', CATEGORIES)); // a word of the name
  assert.ok(matches(find('9balls'), 'lawan ai', CATEGORIES)); // a label
  assert.ok(matches(find('pemadam'), 'tradisional', CATEGORIES)); // the category
  assert.ok(matches(find('letup-letup'), 'burung', CATEGORIES)); // the description
  assert.ok(matches(find('letup-letup'), 'padan 3', CATEGORIES)); // a label of two words
  assert.ok(matches(find('2048'), 'teka teki', CATEGORIES)); // the category, hyphen or not
  assert.ok(matches(find('ular'), 'refleks ular', CATEGORIES)); // words in any order
  assert.ok(!matches(find('ular'), 'kata', CATEGORIES));
  assert.ok(!matches(find('congkak'), 'ngkak', CATEGORIES)); // not from the middle of a word
  assert.ok(matches(find('ular'), '', CATEGORIES));
});

test('filters: all, a category, or the games with a Cabaran Harian', () => {
  assert.ok(inFilter(find('ular'), 'semua'));
  assert.ok(inFilter(find('ular'), 'arked'));
  assert.ok(!inFilter(find('ular'), 'kata'));
  assert.deepEqual(names(GAMES.filter((g) => g.status === 'live' && inFilter(g, 'harian'))).sort(),
    ['Bina Kata', 'Congak Matematik', 'Duga Kata', 'Gerai Siswa', 'Guru Vokal', 'Huffaz Cilik', 'Jalan Pulang', 'Kejar Lapan', 'Letup-Letup', 'Lif Fakulti', 'Raja Ping Pong', 'Sudoku', 'Syif NOC', 'Teka Kata', 'Teka Negara', 'Uji Minda']);
});

test('all games, no search: a section per category in order, then Akan Datang', () => {
  const { sections, count } = listView(GAMES, CATEGORIES);
  assert.deepEqual(sections.map((s) => s.title), ['Asah Minda', 'Arked', 'Kata', 'Tradisional', 'Teka-teki', 'Sukan', 'Simulasi', 'Akan Datang']);
  assert.equal(count, GAMES.length);
  // Every game exactly once; Akan Datang holds the ones not yet playable.
  assert.equal(sections.flatMap((s) => s.games).length, GAMES.length);
  assert.ok(sections.at(-1).games.every((g) => g.status === 'soon'));
  assert.ok(sections.slice(0, -1).every((s) => s.games.every((g) => g.status === 'live' && g.category === s.id)));
});

test('a filter or a search: one list, playable games first; nothing found is empty', () => {
  const puzzles = listView(GAMES, CATEGORIES, { filter: 'teka-teki' });
  assert.deepEqual(names(puzzles.sections[0].games), ['2048', 'Susun Blok', 'Letup-Letup', 'Sudoku', 'Cantum']);
  const relaxed = listView(GAMES, CATEGORIES, { query: 'santai' });
  assert.deepEqual(names(relaxed.sections[0].games), ['2048', 'Susun Blok', 'Hikayat Warga']);
  const kata = listView(GAMES, CATEGORIES, { filter: 'kata' });
  assert.equal(kata.sections.length, 1);
  assert.deepEqual(names(kata.sections[0].games), ['Teka Kata', 'Duga Kata', 'Bina Kata', 'Silang Kata']);
  const ai = listView(GAMES, CATEGORIES, { query: 'lawan ai' });
  assert.deepEqual(names(ai.sections[0].games), ['Congkak', '9-Ball', 'Raja Ping Pong', 'Pemadam', 'Karom', 'Catur']);
  const both = listView(GAMES, CATEGORIES, { filter: 'tradisional', query: 'lawan' });
  assert.deepEqual(names(both.sections[0].games), ['Congkak', 'Pemadam', 'Karom']);
  assert.deepEqual(listView(GAMES, CATEGORIES, { query: 'zzz' }), { sections: [], count: 0 });
});

test('chips: Semua, then the categories with playable games (and how many); no Cabaran Harian chip', () => {
  const list = chips(GAMES, CATEGORIES);
  assert.deepEqual(list.map((c) => c.id), ['semua', 'minda', 'arked', 'kata', 'tradisional', 'teka-teki', 'sukan', 'simulasi']);
  assert.equal(list[0].count, GAMES.filter((g) => g.status === 'live').length);
  // A category with no playable game yet has no chip.
  assert.ok(!chips([{ ...find('silang-kata') }], CATEGORIES).some((c) => c.id === 'kata'));
});

test('every game has a known category', () => {
  for (const g of GAMES) assert.ok(CATEGORIES.some((c) => c.id === g.category), g.id);
});

test('popularBadges: #1, #2, #3, then Popular five times; only playable games, each once, eight at most', () => {
  const live = GAMES.filter((g) => g.status === 'live').map((g) => g.id);
  const soon = GAMES.find((g) => g.status !== 'live')?.id ?? 'tiada';
  const ids = [live[0], 'bukan-permainan', soon, live[1], live[0], ...live.slice(2, 10)];
  const badges = popularBadges(ids, GAMES);
  assert.deepEqual([...badges.keys()], live.slice(0, 8));
  assert.deepEqual([...badges.values()].map((b) => b.label), ['#1', '#2', '#3', 'Popular', 'Popular', 'Popular', 'Popular', 'Popular']);
  assert.deepEqual([...badges.values()].map((b) => b.rank), [1, 2, 3, 4, 5, 6, 7, 8]);
  assert.equal(popularBadges(null, GAMES).size, 0);
  assert.equal(popularBadges([live[1]], GAMES).get(live[1]).label, '#1');
});

test('newGames: the newest playable games by the date they joined; a tie goes to the later entry', () => {
  const g = (id, added, status = 'live') => ({ id, added, status });
  const list = [g('a', '2026-11-01'), g('b', '2026-12-09'), g('c', '2026-12-09'), g('d', '2026-12-20', 'soon'), g('e', '2026-12-08')];
  assert.deepEqual([...newGames(list)], ['c', 'b']);
  assert.deepEqual([...newGames(list, 3)], ['c', 'b', 'e']);
  assert.equal(newGames([]).size, 0);
  // The catalogue: every game has its date, and NEW_COUNT of them are new.
  const newest = newGames(GAMES);
  assert.equal(newest.size, NEW_COUNT);
  const live = GAMES.filter((x) => x.status === 'live');
  const cut = Math.min(...[...newest].map((id) => Date.parse(GAMES.find((x) => x.id === id).added)));
  for (const x of live) if (!newest.has(x.id)) assert.ok(Date.parse(x.added) <= cut, x.id);
});
