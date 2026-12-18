# Arked Warga

The game hub for UiTM's AppsWarga app: one tile in AppsWarga opens a list of games, one
player profile shared by every game, and combined points across all of them.

Live: https://nullifye.github.io/arcade/ (GitHub Pages, static, no build step). The games
themselves live in the [`warga-games`](https://github.com/nullifye/warga-games) repo.

## What the hub shows

Laid out like a native Android app: an app bar, a search field and a row of filter chips stay
pinned at the top while the list scrolls.

- **App bar**: the title and the profile in one line under it (nickname · category · campus;
  shown only: the avatar's menu changes it), then at the right the help button and the player's avatar. The avatar opens a
  menu: the profile, **Ubah profil**, and inside AppsWarga **Keluar** (it closes the
  webapp). A tap outside, Esc or scrolling closes it; ↑ ↓ move between its items.
- **Back inside AppsWarga**: AppsWarga's own Back (the swipe in from the left edge, Android's back
  button) leaves the webapp from the hub, as the hub adds no history of its own. With a dialog or
  the avatar's menu open, it closes that first (the bridge's `setBackHandler`, turned on again
  when coming back from a game). The hub has no swipe gestures of its own, as the bridge asks.
- **Search** ("Cari permainan"): every word typed must start a word of a game's name,
  description, labels or category, ignoring case and accents. Esc or ✕ clears it; "/" jumps to
  it on a keyboard.
- **Filter chips**: Semua, then each category with its number of playable games. The chip chosen
  is kept for the visit (back from a game). Nearly every game has a Cabaran Harian, so there's
  no chip for it.
- **The list**: with Semua and no search, a section per category (`CATEGORIES` in `js/games.js`:
  Asah Minda, Arked, Kata, Tradisional, Teka-teki, Sukan), then Akan Datang; with a chip or a search, one list
  of what matches (playable games first) with a count, or "Tiada permainan untuk …". Each game is
  a row: icon, name, two lines of description, labels (not `Harian`, which nearly every game
  has; a search for "harian" still finds them), and **Main**;
  the whole row opens the game. Filtering and search are in `js/catalog.js` (unit-tested).
- **Profile**: nickname, category (Pelajar, Staf, Alumni, Awam) and campus, shared by every
  game. Inside AppsWarga, only the categories the app allows for the signed-in user can be
  chosen; a saved profile with another category is switched to an allowed one.
- **Jumlah markah**: a card of fixed size, however many games were played: the player's total
  points, then rounds, play time and games played, and the top four games' icons (+N for the
  rest) with their names, highest first (`arked_player_summary`). Tap it (**Butiran**) for every game
  played, highest first, under the totals as four small stats, each with its rounds, play time and
  a bar against the top game. It keeps its place while loading, so nothing below moves: it opens
  with the last points loaded on the phone, or the first time as a shimmering placeholder of the
  same size. Hidden without a profile, or when the first load fails with nothing to show.
- **Sambung bermain**: the game played most recently, with how long ago.
- **Opening a game**: with `?dari=arked`, so it shows ‹ back to Arked instead of ✕. Main shows a
  spinner at once and opens the game without waiting for AppsWarga's storage. The points and
  Sambung bermain cards (and Pasang) show only on the full list, not while searching or
  filtering.
- **Prefetch:** once the hub is idle it fetches each live game's page and small files (listed in
  warga-games `preload.json`) into the cache, a few at a time, so a tapped game opens almost at
  once. Skipped with data saver on or on 2G.
- **Pasang aplikasi:** the hub is an installable web app (`manifest.webmanifest`). Installed, it
  opens from the home screen in full screen, and the games open in the same window (the manifest's
  scope is the whole site, so `/warga-games/` is included). The button (`js/install.js`) shows
  only when the browser can install it right now (Chrome, Edge, Samsung Internet), never inside
  AppsWarga or in the installed app; the help dialog tells iPhone users to use Kongsi ▸ Tambah ke
  Skrin Utama. There is no service worker, so the installed app needs a connection, like the site.
- **The version** at the bottom (`index.html`, now 1.22); tap it for a fresh reload. Bump it when
  the hub changes.

## Run locally

```sh
npm run serve        # http://localhost:8080/arcade/  (the games at /warga-games/)
npm test             # node --test tests/
```

`tools/dev-server.mjs` serves this repo at `/arcade/` and the games repo (`../warga-games`)
at `/warga-games/`, like GitHub Pages. On the dev server, games hosted on `nullifye.github.io`
open from the local copy.

The app icons are PNGs rendered from `icon.svg` (`icon-192.png`, `icon-512.png`,
`apple-touch-icon.png`, full square as iOS rounds it) and `icon-maskable.svg`
(`icon-maskable-512.png`, artwork at 80% for Android's masks). Re-render them if the icon
changes. Never change the manifest's `id`: it is the installed app's identity.

Tests cover the catalogue (`games.test.mjs`: every entry is valid, live games have an https URL,
ids are unique, icon files exist, and launch links carry `?dari=arked`), points
(`points.test.mjs`), formatting (`format.test.mjs`), shared storage (`shared-store.test.mjs`) and
the app manifest and its icons (`manifest.test.mjs`).

## How the games share data

Games can live on any host (GitHub Pages, Vercel, …), so nothing relies on one site's storage.

- **Profile and progress:** `js/shared-store.js`. Inside AppsWarga, values go in the bridge's
  `storage.get/set`. That storage belongs to the AppsWarga listing (Arked Warga) and the
  signed-in user, so every game opened from the Arked tile sees it, whatever its host.
  localStorage keeps a copy so reads stay synchronous. Outside AppsWarga, localStorage is the
  only store.
  - `arked.profile`: `{ playerId, nickname, userType, campus }`
  - `arked.game.<id>`: `{ lastPlayedAt, daily: { date, status: 'playing' | 'done', won?, score? } | null }`
  - `arked.account`: `{ login, playerId, pending? }`
- **The player's account:** `js/account.js`. AppsWarga's storage is on the phone only, so a
  reinstall used to start a new player. Inside AppsWarga, the hub and every game send
  AppsWarga's signed token (`getUserSession`) to `arked_link`, which checks it in the database
  and keeps the player id and profile against the sign-in email (`arked_accounts`). A
  reinstalled phone, or a new one, gets them back; an edited profile is saved with
  `arked_save_profile`. Offline, or before setup step 2 below, everything works as before.
- **Combined points:** `supabase/arked.sql`. Every game reports each round with `arked_record`
  (warga-games `shared/leaderboard.js`). The hub reads `arked_player_summary(p_player_id)`.
- **Back to the hub:** each game walks the browser history back to the hub's page, so the hub
  comes back as it was. The games keep no game-screen entry under their home screen, so this is
  one step and never flashes the game (see the warga-games README).

## Boards and score limits

`supabase/arked.sql` keeps every round of every game in `arked_plays` (with the player's
nickname, category and campus), so every game gets the same Hari Ini / Keseluruhan / Kampus
boards from `arked_top(p_game, …)` and `arked_campus_rank(p_game, …)`. `p_game` null covers
all games.

The hub marks the most played games on their rows: `arked_popular()` counts how many players
played each game in the last 30 days (each player once, however many rounds; banned players left
out; ties to more rounds), and the top eight get **#1**, **#2**,
**#3**, then **Popular** for the other five (`popularBadges` in `js/catalog.js`). The last list is kept on the phone
(`arked.popular`), so the badges show at once and stay offline.

The two newest playable games are tagged **Baharu**, by the date each joined the hub (`added` in
`js/games.js`; on a tie, the one further down the list first: `newGames` and `NEW_COUNT` in
`js/catalog.js`). A new game takes the tag over by itself.

- `arked_record(…, p_daily, p_play_date)`: a game's one-try Cabaran Harian (Teka Kata, Duga Kata,
  Congak Matematik, Letup-Letup, Lif Fakulti, Jalan Pulang, Uji Minda, Raja Ping Pong, Bina Kata, Sudoku, Teka Negara, Gerai Siswa) sends
  `p_daily = true` with the challenge's day; the database allows one per player, game and day.
  Kejar Lapan's Harian can be run all day, so its runs are ordinary rounds
  ([game contract](docs/game-contract.md), section 6).
- At most one round per player and game every 10 seconds.
- `p_round_id` (optional): a round sent again with the same id is recorded once.
  `p_chain_id` (optional): rounds that belong together (a Hikayat Warga family) share the
  points-per-second check, so an heir who dies at once still counts
  ([game contract](docs/game-contract.md), section 5).
- The name, category and campus on a player's board row are their AppsWarga account's
  (`arked_accounts`), so a profile change shows on every board at once. A player without an
  account shows the profile from their latest round in that board. The Kampus board counts each
  round under the campus it was played from.
- Each round is capped by its game's `arked_games.max_points` and `max_points_per_sec` × seconds.
  The SQL explains each limit from the game's rules; keep it in step with any scoring change.

### Bans

A player with a vulgar nickname (or anything else against the rules) is banned by player id in
`arked_banned_ids`, in Supabase's SQL editor. This works for AppsWarga players and plain-browser
players alike. A banned player:
- **can't start a game:** the hub and every game ask `arked_status` on load, and show "Akaun
  Disekat" instead of starting one;
- **can't record a round:** `arked_record` answers `42501`;
- **shows masked on the boards:** their nickname appears as its first two letters plus
  asterisks (`BANGSAT` → `BA*****`), with the same rank and points.

```sql
-- Find the player id behind a name (login: their AppsWarga email, if any).
select p.player_id, max(p.nickname) as nickname, a.login, count(*) as rounds, max(p.created_at) as last
from arked_plays p left join arked_accounts a using (player_id)
where p.nickname ilike '%word%'
group by p.player_id, a.login order by last desc;

insert into arked_banned_ids (player_id, reason) values ('<player_id>', 'nama lucah')
on conflict do nothing;                                        -- ban
delete from arked_banned_ids where player_id = '<player_id>';  -- unban
```

- **AppsWarga players** keep their id through a reinstall, so the ban holds.
- **Plain-browser players** who clear the browser's storage start again with a new id. Ban that
  one too.

## Adding a game

Every game, wherever it is hosted, follows the **[game contract](docs/game-contract.md)**:
registering it, `?dari=arked` and going back, AppsWarga's bridge, the shared `arked.*` values,
and recording rounds with `arked_record`. Games live in the `warga-games` repo
(`https://nullifye.github.io/warga-games/<game>/`), whose `shared/` folder is the kit that
implements the contract; a game on another host (e.g. Vercel) copies that folder.

1. Add an entry to `js/games.js` (`id`, `name`, `desc`, `url`, `icon`, a `category` from
   `CATEGORIES`, 2–3 shown `tags`, plus `Harian` first if it has a Cabaran Harian (not shown),
   `status: 'soon'` for an Akan Datang card, `added`: today, YYYY-MM-DD, which tags it Baharu
   once it is live) and its icon to `icons/<id>.svg`. Icons are 64×64
   SVGs on the purple `#4a2380` rounded square (`rx="14"`); use a copy of the game's own
   `icon.svg`. `npm test` checks the entry.
2. In Supabase: add the game to `arked_games` in `supabase/arked.sql`, with its point bounds and
   a comment deriving them from the rules, and run it. Do this before the game goes live, or its
   rounds are rejected ("Permainan tidak dikenali").
3. A game on a new host: add the host to Arked Warga's allowed hosts in AppsWarga.
4. Set `status: 'live'`, and bump the hub version.

## Files kept in step with warga-games

`js/appswarga.js`, `js/select.js`, `js/profile-options.js`, `js/config.js`,
`js/shared-store.js`, `js/account.js`, `js/uuid.js`, and the shared parts of `css/style.css` (tokens, buttons, header,
dialogs, dropdown) are copies of `warga-games/shared/`. Change them in both repos.

## Setup

1. Run `supabase/arked.sql` in the Supabase SQL Editor (it is safe to run again after changes;
   `arked_games` rows are updated in place).
2. For online play (Catur, Congkak, and any game that uses the kit's `room.js`): run `supabase/rooms.sql`
   after `arked.sql` (safe to run again, and again after it changes: it upgrades in place). Realtime's "Allow public access to channels" must stay on
   (the default); `supabase/rooms.test.sql` has scenario tests for a throwaway database.
3. For player accounts: in AppsWarga admin, reveal Arked Warga's mini-app secret and note its
   webapp id, then fill in `arked_config` with the insert at the end of `arked.sql`. Run that
   insert again whenever the secret is rotated in AppsWarga.
4. In AppsWarga's Mini Apps manager, for the Arked Warga listing:
   - start URL `https://nullifye.github.io/arcade/`;
   - allowed hosts: every game host (`nullifye.github.io` for now);
   - icon `icon-512.png`;
   - Full screen on.
