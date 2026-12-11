// What the game list shows for a search and a filter chip. Pure functions (tests/catalog.test.mjs).
//
// A filter is 'semua' (all) or a category id (games.js CATEGORIES); 'harian' (games with a
// Cabaran Harian: the 'Harian' label) still works, though no chip offers it now that nearly every
// game has one. A search matches every word typed, in any order, against a
// game's name, description, labels and category, ignoring case and accents ("congak" finds Congak
// Matematik; "lawan ai" finds the games against the AI).

export const DAILY_TAG = 'Harian';

/** Lower case, accents and punctuation removed, words single-spaced. */
export function normalise(text) {
  return String(text ?? '')
    .toLowerCase()
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .replace(/[^a-z0-9]+/g, ' ')
    .trim();
}

const categoryName = (categories, id) => categories.find((c) => c.id === id)?.name ?? '';

/** Whether `game` matches every word of `query` (an empty query matches everything). */
export function matches(game, query, categories = []) {
  const words = normalise(query).split(' ').filter(Boolean);
  if (!words.length) return true;
  const hay = ` ${normalise([game.name, game.desc, ...(game.tags ?? []), categoryName(categories, game.category)].join(' '))}`;
  // Each word must start a word of the game's text ("kata" finds Teka Kata, not "berkata").
  return words.every((w) => hay.includes(` ${w}`));
}

/** Whether `game` is in filter `filter`. */
export function inFilter(game, filter) {
  if (!filter || filter === 'semua') return true;
  if (filter === 'harian') return (game.tags ?? []).includes(DAILY_TAG);
  return game.category === filter;
}

/**
 * The list to show: { sections: [{ id, title, games }], count }.
 * - 'semua' and no search: one section per category (playable games, in catalogue order), then
 *   Akan Datang for the rest;
 * - a filter or a search: one flat section of what matches, playable games first.
 */
export function listView(games, categories, { query = '', filter = 'semua' } = {}) {
  const hits = games.filter((g) => inFilter(g, filter) && matches(g, query, categories));
  const live = hits.filter((g) => g.status === 'live');
  const soon = hits.filter((g) => g.status !== 'live');
  let sections;
  if (filter === 'semua' && !normalise(query)) {
    sections = categories
      .map((c) => ({ id: c.id, title: c.name, games: live.filter((g) => g.category === c.id) }))
      .filter((s) => s.games.length);
    if (soon.length) sections.push({ id: 'soon', title: 'Akan Datang', games: soon });
  } else {
    sections = hits.length ? [{ id: 'results', title: null, games: [...live, ...soon] }] : [];
  }
  return { sections, count: hits.length };
}

/** The filter chips: Semua, then each category with its playable games. */
export function chips(games, categories) {
  const live = games.filter((g) => g.status === 'live');
  return [
    { id: 'semua', name: 'Semua', count: live.length },
    ...categories.map((c) => ({ id: c.id, name: c.name, count: live.filter((g) => g.category === c.id).length })),
  ].filter((c) => c.id === 'semua' || c.count > 0);
}

/** The labels of the most played games' badges: a rank for the top three, then Popular. */
export const POPULAR_LABELS = ['#1', '#2', '#3', ...Array(5).fill('Popular')];

/**
 * The badges for the most played games (`ids`, most first, from arked_popular): a Map of game id
 * to { rank, label }. Only playable games in `games`, each once, at most POPULAR_LABELS.length.
 */
export function popularBadges(ids, games) {
  const live = new Set(games.filter((g) => g.status === 'live').map((g) => g.id));
  const top = [...new Set(Array.isArray(ids) ? ids : [])].filter((id) => live.has(id)).slice(0, POPULAR_LABELS.length);
  return new Map(top.map((id, i) => [id, { rank: i + 1, label: POPULAR_LABELS[i] }]));
}

/** How many of the newest games are tagged Baharu. */
export const NEW_COUNT = 2;

/**
 * The newest playable games (by `added`; on a tie, the one further down the catalogue first): a
 * Set of `count` ids, tagged Baharu on their rows.
 */
export function newGames(games, count = NEW_COUNT) {
  const live = games.map((g, i) => ({ g, i })).filter(({ g }) => g.status === 'live' && g.added);
  live.sort((a, b) => b.g.added.localeCompare(a.g.added) || b.i - a.i);
  return new Set(live.slice(0, count).map(({ g }) => g.id));
}
