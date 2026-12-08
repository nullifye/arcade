# Arked Warga game contract

**Version 1** · What a game must do to live in Arked Warga, wherever it is hosted.

Arked Warga (this repo, `nullifye/arcade`) is the hub: one AppsWarga tile that lists the games,
holds one player profile for all of them, and adds up their points. A game is any web page the
hub opens: in the `warga-games` repo on GitHub Pages, or on another host (Vercel, …). Games
never rely on sharing a site with the hub. Everything between the two goes through what is
listed here.

The [shared kit](https://github.com/nullifye/warga-games/tree/main/shared) (`warga-games/shared/`)
implements this contract. A game in `warga-games` imports it; a game elsewhere copies the
folder. Using the kit is optional, but following this contract is not.

"Must" means the hub or other games break without it; "should" is a convention every game
follows so they feel like one app.

---

## 1. Registering a game

| What | Where | Rule |
|---|---|---|
| Game id | everywhere below | lowercase letters, digits and single hyphens (`^[a-z0-9]+(-[a-z0-9]+)*$`), never changed once live |
| Catalogue entry | `js/games.js` (`GAMES`) | `id`, `name`, `desc`, `url` (https), `icon` (`icons/<id>.svg`), `category`, 2–3 shown `tags`, plus `Harian` first when it has a daily challenge (not shown), `status` |
| Score limits | `supabase/arked.sql` (`arked_games`) | `name`, `max_points` (1–100000) and `max_points_per_sec`, each derived from the rules in a comment; run the SQL **before** the game goes live |
| Host | AppsWarga's Mini Apps manager | a game on a new host must be added to Arked Warga's allowed hosts |

`npm test` checks the catalogue entry.

## 2. Opening and leaving

- The hub opens a game at its `url` with **`?dari=arked`** added (other query values are kept).
- With `?dari=arked`, the game **must** offer a way back to the hub (‹ at the top left, instead
  of ✕). Without it, the game is on its own (opened from a link or bookmark).
- Going back **should** walk the browser history to the hub's page (so the hub comes back as it
  was) when the game was opened straight from the hub, and otherwise open the hub's address:
  **`https://nullifye.github.io/arcade/`**. The return address is never taken from the link.
- A game **should not** leave entries of its own screens under its home screen in the history,
  so going back is one step and never flashes a game screen.

The kit: `arked-link.js` (`initFromArked()`, `backToArked()`, `hubUrl()`).

## 3. Inside AppsWarga

AppsWarga injects a bridge, `window.appswarga`, and fires `appswargaReady` when it is ready
(AppsWarga's own docs: `docs/webapp-bridge.md` in the AppsWarga repo). A game:

- **must** keep shared values in the bridge's storage (section 4): `storage.get`, `storage.set`;
- **should** hide AppsWarga's close button while it loads (`setCloseButton { visible: false }`),
  as it has its own way back, and call `close` from its own close button;
- **should** call `ready` once its first screen is drawn, so AppsWarga drops its loading screen;
- **should** follow the user's theme (`getTheme`), and may use `haptic` and `share`;
- **must** work without the bridge too (in a plain browser), for testing.

Back (the swipe in from the left edge, Android's back) is AppsWarga's: games don't add their
own edge swipes.

The kit: `appswarga.js`, `theme-boot.js`.

## 4. Shared values

Values every game and the hub read and write, as JSON. Inside AppsWarga they live in the
bridge's storage, which belongs to the Arked Warga listing and the signed-in user, not to a
site: so a game on any host sees the same values. A local copy in `localStorage` keeps reads
synchronous; outside AppsWarga, `localStorage` is the only store (shared only by pages on the
same site).

| Key | Value | Written by |
|---|---|---|
| `arked.profile` | `{ playerId, nickname, userType, campus }` | the hub, or a game's profile form |
| `arked.game.<id>` | `{ lastPlayedAt, daily }` | the game (the hub writes `lastPlayedAt` when it opens it) |
| `arked.account` | `{ login, playerId, pending? }` | the kit's `account.js`, inside AppsWarga |

- `playerId`: a random UUID, made once per player and never shown to anyone.
- `nickname`: 1–20 characters. `userType`: `pelajar`, `staf`, `alumni` or `awam`. `campus`:
  1–60 characters, one of the campuses in the kit's `profile-options.js`; `Bukan warga UiTM`
  for `awam`. Inside AppsWarga, only the user types AppsWarga allows for the signed-in user may
  be chosen.
- `lastPlayedAt`: milliseconds since 1970 (the hub's Sambung bermain card).
- `daily`: `{ date, status: 'playing' | 'done', won?, score? }` or `null`; `date` is
  `YYYY-MM-DD` in Malaysia time.

Rules: write the local copy and the bridge together; on load (and when the page comes back into
view) bring the local copies in line with the bridge, where the stored value wins; never delete
another game's key. A game without a profile asks for one before play (and writes it here).

`arked.theme` (the last AppsWarga palette) is a same-site convenience only, so the first paint
already has the user's colours; a game on another host simply doesn't get it.

The kit: `shared-store.js`, `profile.js`, `profile-options.js`, `account.js`.

**The AppsWarga account.** AppsWarga's storage is on the phone only, so a reinstall (or a new
phone) would lose `arked.profile` and its `playerId`. Inside AppsWarga, the kit's `account.js`
keeps the profile in Supabase against the signed-in email (`arked_link`, with AppsWarga's
signed `getUserSession` token):

- After syncing the shared values on load, call `linkAccount(onProfile)`: it binds the email
  to this phone's profile, or replaces the phone's profile with the one the email already has
  (calling `onProfile`, so the page shows it).
- Before asking a player with no profile for one, wait for `waitForAccount(onProfile)` (at most
  4 s, and at once outside AppsWarga), so a returning player isn't asked again.
- After the profile form saves, call `saveAccountProfile(onProfile)`.

`profile.js` (`initProfile`, `withProfile`) already does all three; a game with its own profile
form (Teka Kata) calls them itself. None of it ever blocks play: offline, or before the server
is set up, the phone's profile is used as before.

## 5. Scores

Scores go to Supabase over plain HTTPS (`POST <SUPABASE_URL>/rest/v1/rpc/<function>`, with the
project's publishable key), so any host can send them.

**Recording a round.** After every finished round, the game **must** call:

```
arked_record(p_player_id, p_game, p_points, p_seconds, p_nickname, p_user_type, p_campus,
             p_daily = false, p_play_date = null, p_round_id = null, p_chain_id = null)
```

The last two are optional:

- `p_round_id` (uuid): the game's own id for the round. A round sent again with the same id
  (the page closed mid-send, then a retry) is taken as already recorded: no error, no second
  row. A game that queues unsent rounds should send one.
- `p_chain_id` (uuid): rounds that belong together, such as one family in Hikayat Warga (a life
  a round). The points-per-second check then counts the chain's points and seconds so far with
  this round's, so a short round late in a long chain still passes. Send the rounds of a chain
  in order.

with the player's current profile. The database checks every round and rejects:

| Error code | When |
|---|---|
| `22023` | unknown game; bad profile; `p_play_date` more than a day from today (Malaysia); points over `max_points`, or over `p_seconds × max_points_per_sec` (with `p_chain_id`: the chain's points over its seconds × `max_points_per_sec`); `p_seconds` not 1–86400 |
| `23505` | a second daily-challenge round (`p_daily = true`) for the same player, game and day |
| `54000` | another round from the same player and game within 10 seconds |
| `42501` | the player id is banned (`arked_banned_ids`, set by an admin) |

A game **should** show the round as sent, or the error with a way to retry; a daily round
already recorded (`23505`) counts as sent. Only rounds that score (e.g. against the AI, not
2 players on one phone) are recorded.

**Reading the boards.**

| Function | Gives |
|---|---|
| `arked_top(p_game, p_player_id, p_play_date, p_limit)` | players by total points for one game (`p_game`, or null for all), one day (`p_play_date`) or all time (null); top `p_limit` (1–100) plus the caller's own row (`is_me`). Rows: `rank, nickname, user_type, campus, total_points, total_seconds, plays, is_me` |
| `arked_campus_rank(p_game, p_limit)` | campuses by total points. Rows: `rank, campus, players, total_points, total_seconds, plays` |
| `arked_player_summary(p_player_id)` | one player's totals per game (the hub's Jumlah markah card) |
| `arked_popular(p_days, p_limit)` | the most played games: how many players played each in the last `p_days` days (1–365, default 30; each player once, ties to more rounds), top `p_limit` (1–20, default 8). Rows: `game, players, plays`. The hub's #1–#3 and Popular badges |
| `arked_status(p_player_id)` | `{ banned }`: whether the player may play |

The kit: `leaderboard.js` (with `config.js` holding the Supabase address and key).

**Bans.** A banned player can't start a game: the kit's `account.js` asks `arked_status` on
load (`refreshBan`), and a game's start (the kit's `withProfile`) shows "Akaun Disekat" instead
(`isBanned`, `showBanned`). A game with its own start **must** check `isBanned()` there too. On
the boards a banned player's nickname shows masked (`BA*****`).

## 6. Conventions (should)

So every game feels like one app:

- Malay text throughout; the page's `lang="ms"`.
- **Papan Markah** with three tabs, **Hari Ini** · **Keseluruhan** · **Kampus**, always opening
  on Hari Ini (the kit: `board.js`, with the markup in its header comment).
- A one-try daily challenge (Cabaran Harian), if any: the same challenge for everyone that day
  (Malaysia time), one try per player (kept in `arked.game.<id>.daily`), labelled `Harian` in the
  catalogue. Its round **must** be sent with `p_daily = true` and `p_play_date` = the
  challenge's day, so the database refuses a second one that day even if the phone's record is
  lost; a `23505` reply then counts as sent (Teka Kata, Duga Kata, Congak Matematik,
  Letup-Letup, Lif Fakulti, Jalan Pulang, Uji Minda, Raja Ping Pong, Bina Kata, Sudoku, Teka Negara, Gerai Siswa). A daily course that may
  be replayed all day (Kejar Lapan's Harian) is not a one-try challenge: its runs are ordinary
  rounds, without the mark.
- Icons: a 64×64 SVG on the purple `#4a2380` rounded square (`rx="14"`), the same file in the
  game and in the hub's `icons/`.
- A version shown on the home screen, raised when the game changes.

## Changing the contract

Additions that old games can ignore keep the version. Anything an existing game would have to
change for (a renamed key or field, a new required call) raises it, says what changed here, and
goes into the kit in the same step.
