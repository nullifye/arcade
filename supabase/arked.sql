-- Arked Warga: every game's rounds in one table, for combined points and per-game boards
-- (Hari Ini, Keseluruhan, Kampus). Every game records rounds with arked_record and reads
-- boards with arked_top / arked_campus_rank.
--
-- Run in the Supabase SQL editor. Safe to re-run; it also upgrades a database that ran an
-- earlier version of this file.
--
-- Security model:
--   * RLS is on and there are NO table policies, so anon/authenticated can't read or write
--     the tables directly (player_id stays private).
--   * The browser can only call these SECURITY DEFINER functions:
--       arked_record          a game reports one finished round
--       arked_player_summary  one player's points, play time and rounds, per game (the hub)
--       arked_top             players by points: one game or all, one day or all time
--       arked_campus_rank     campuses by points: one game or all
--       arked_popular         the most played games: how many players, the last days (the hub)
--       arked_link            inside AppsWarga: binds the signed-in email to a player id and
--                             profile, or gives a reinstalled phone its old ones back
--       arked_save_profile    inside AppsWarga: keeps the account's profile up to date
--   * Those two take AppsWarga's token (getUserSession: a JWT, HS256, 15 minutes) and check
--     its signature, issuer, audience and expiry here, with the mini-app secret in
--     arked_config, so nobody can claim another person's email. The email stays in
--     arked_accounts, which the browser can't read; it is only ever returned to its owner.
--   * arked_merge_player is for the admin (SQL editor only): it joins a player's older id
--     (from before a reinstall) into their account.
--   * Games are client-trusted (points and time come from the browser), so the checks bound
--     abuse; they can't fully prevent it.

-- ---------------------------------------------------------------- tables

-- pgcrypto's hmac() checks AppsWarga's token signature (Supabase keeps extensions in their own
-- schema).
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

-- Games that may report rounds. Add a row when a new game goes live (same id as the hub's
-- js/games.js). A round may score at most max_points, and at most max_points_per_sec for
-- each second it lasted.
create table if not exists public.arked_games (
  id                  text primary key check (id ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  name                text not null check (char_length(name) between 1 and 40),
  max_points          int  not null default 100000 check (max_points between 1 and 1000000),
  max_points_per_sec  int  not null default 1000   check (max_points_per_sec >= 1)
);

-- Upgrade from the first version of this file, whose arked_games had only id and name.
alter table public.arked_games
  add column if not exists max_points int not null default 100000 check (max_points between 1 and 1000000),
  add column if not exists max_points_per_sec int not null default 1000 check (max_points_per_sec >= 1);

-- A round's cap was once at most 100,000; 2048 and Susun Blok now allow more (up to 300,000),
-- so the check is replaced on a table made by an older version of this file.
alter table public.arked_games drop constraint if exists arked_games_max_points_check;
alter table public.arked_games add constraint arked_games_max_points_check check (max_points between 1 and 1000000);

insert into public.arked_games (id, name, max_points, max_points_per_sec) values
  -- Teka Kata: a round is worth at most 130 points per hidden letter (50, plus up to 80 for
  -- speed), so the longest phrase (36 hidden) tops out at 4,670, even solved in 1 second.
  -- Fast players solve a known phrase in under half a second a letter, so time isn't capped
  -- separately: the per-second limit just allows that best round in 1 second.
  ('teka-kata', 'Teka Kata', 6000, 6000),
  -- Ular: 15 points a food with walls on, a 20×20 board holds at most 397 foods.
  ('ular',      'Ular',           6000,   75),
  -- Duga Kata: a win scores 1,000 (one guess) down to 200 (six), plus up to 360 for speed; the
  -- best round is a one-guess win in 1 second, 1,358 points, so both limits are 1,400.
  ('duga-kata', 'Duga Kata',      1400, 1400),
  -- 2048: points come only from merges. Strong play averages under 30 points a move (a greedy
  -- player stays under 15), so even 10 moves a second stays under 500 a second. The 8192 tile
  -- comes at about 97,000 points (2048 at ~20,000, 4096 at ~44,000), and a game ends at 10,000
  -- moves, about 250,000 at most, so 300,000 never turns a real round away.
  ('2048',      '2048',         300000,  500),
  -- Susun Blok: 1 a cell, 10 a line, +10 per extra line at once and up to +50 for a streak of
  -- clears. Big clears need many placements to set up: a greedy player averages about 7 points
  -- a placement (tested under 20), so three placements a second stays well under 200. The pieces
  -- are small, so a careful player lasts thousands of placements (a simulated one up to 8,500);
  -- a game ends at 10,000, under 200,000 at 20 a placement, so 250,000 never turns one away.
  ('blok',      'Susun Blok',   250000,  200),
  -- Memori: 100 a pair, −15 a miss, +5 a second left when a level is cleared; the time per level
  -- shrinks to 20 s and the game ends after level 40, so every level perfect with all its time
  -- left is 54,460 at most. A perfect level 1 is 560 (4 pairs and 32 s left); a lucky clear in
  -- under 1.5 s rounds to 1 second, so allow 600 a second.
  ('memori',    'Memori',        55000,  600),
  -- Kejar Lapan: a point a metre (60 m/s at most, boosting) plus items and checkpoints; a
  -- perfect boosted run stays under 240 a second. A long run is a few thousand points.
  ('kejar-lapan', 'Kejar Lapan',  100000, 300),
  -- Congkak: only a win scores, 55–100% of the AI level's maximum (Pakar: 1,500 for all 98
  -- marbles). Every marble is sown one by one on screen (about 0.1 s each at the fast speed)
  -- and a round moves hundreds of them, after the osom; even a quick win takes well over 25 s,
  -- so 60 a second leaves room.
  ('congkak',   'Congkak',        1500,   60),
  -- 9-Ball: only rounds against the AI are recorded: 100 a ball the player pots (9 at most) plus
  -- a win bonus of up to 900 (Susah), so 1,800 at most. Even a golden break (1,000) takes a few
  -- seconds to aim, pull and let the balls roll to a stop; 400 a second leaves room.
  ('9balls',    '9-Ball',         2000,  400),
  -- Pemadam: only a win scores: the AI level's maximum (Pakar: 1,500) less a tenth for each
  -- point the AI got. A win needs 5 flicks that land on top, each played out and judged
  -- (a point holds for 0.25 s) and then reset, after the osom; even a perfect 5–0 takes about
  -- 14 s, so 150 a second leaves room.
  ('pemadam',   'Pemadam',        1500,  150),
  -- Karom: only rounds against the AI are recorded: 100 a White man in at the end (9 at most),
  -- 150 for covering the Queen, and a win bonus of up to 900 (Susah): 1,950 at most. A shot is
  -- aimed, then plays out until every piece stops (a few seconds); even a break that sinks
  -- several men is 500 or so in about 4 s, and a whole win takes dozens of shots, so 200 a
  -- second leaves room. A round left part-way with men in is recorded too (as a loss).
  ('karom',     'Karom',          2000,  200),
  -- Congak Matematik: a right answer is the level's 5, 10 or 30, +50% within its 2, 3 or 7.5 s
  -- (less after), times a combo of up to ×4 (Susah: 180 at most). Each sum shows for at least 0.9 s (written
  -- out, then the feedback), so a 60 s round has at most 66 sums (a Nyawa round stops at 60):
  -- 11,880 at most, and 180 / 0.9 s = 200 a second.
  ('congak',    'Congak Matematik', 12000, 220),
  -- Letup-Letup: 5 a bird × a chain of at most ×5, +15 / +30 a special made, +50 to +100 a
  -- special combo, +3 a bird freed, × a move combo of at most ×3, +3 a second saved calling a row
  -- down early (only after a pop since the last row). A move that pops takes at least 0.45 s and
  -- seconds are rounded up, so the best opening bursts (worst tested ~218 in the first second)
  -- stay under 300 a second; whole games peak around 19 a second. The score is capped at 50,000.
  ('letup-letup', 'Letup-Letup',  50000, 300),
  -- Jalan Pulang: one round per run of 10 levels. A level is worth 25 a tile of its length, less 8%
  -- of that a death and 6 a second, at least a quarter of it. Level n is 13 + at most (15 + 5 of breather) × 2n tiles,
  -- so 10 levels are at most 2,330 tiles: under 58,250 points. The runner covers at most 7.5
  -- tiles a second, so a level earns at most 25 × 7.5 − 6 ≈ 182 a second; 200 leaves room.
  ('jalan',     'Jalan Pulang',  60000,  200),
  -- Lif Fakulti: one round per Cabaran Harian (07:30 to 08:00, 3 minutes) or Main Bebas (until
  -- five people take the stairs). A delivery is worth at most 2 × 25 = 50 (a Pensyarah, quickly),
  -- plus 30 for a Nyawa power-up at full lives. Main Bebas grows busier without end, but the lift
  -- carries at most 8 a trip, so what counts is how fast it can deliver: a sweeping bot over 30
  -- seeds scored at most 12.6 a second over a round (34 in its best 10 s) and 3,273 in all;
  -- 100 a second and 50,000 leave room for a far better player.
  ('lif',       'Lif Fakulti',   50000,  100),
  -- Uji Minda: one round per test of 20 questions. 10 a correct answer, less 10 / (choices − 1)
  -- a wrong one, nothing below a net of 50, plus 1 for every 30 s left (at most 20) once 14 are
  -- right: at most 220. An answer only counts 0.6 s after its
  -- question shows, so 14 right take at least 8.4 s: (140 + 20) / 8.4 ≈ 19 a second; 30 leaves room.
  ('uji-minda', 'Uji Minda',       220,   30),
  -- Raja Ping Pong: only a win scores: the bot's maximum (100 … 1,000; × 2 for a best of
  -- three), less up to half for the points the bot took, so at most 2,000. A point takes at
  -- least ~2 s (a 1.3 s pause, the toss, the flight) and a win needs 11 points (22 in a best of
  -- three): under 46 a second (a simulation of 3,000 instant serves found at most ~31 at × 1.5,
  -- so ~41 at × 2); 50.
  ('raja-ping-pong', 'Raja Ping Pong', 2000, 50),
  -- Bina Kata: one round per Cabaran Harian (90 s) or Main Bebas (60, 90 or 120 s). A word is
  -- worth 10 (3 letters) to 200 (8), and 60 more for each letter after; a strong player finds
  -- about 40 words, some 3,000 points, in 2 minutes, and the game caps a round at 6,000. A word
  -- takes a moment to trace, and the game never sends more than 150 a second of play.
  ('bina-kata', 'Bina Kata',      6000,  150),
  -- Sudoku: one round per Cabaran Harian (one puzzle a day, its level by weekday) or Main Bebas.
  -- The level's base (200 / 400 / 900 / 1,500) plus a time bonus of base × par / (par + seconds),
  -- × 1 / 0.8 / 0.6 for mistakes, × 0.85 a hint, × 1.1 with neither, then × 0.5 in Main Bebas or
  -- up to × 1.25 for a Cabaran Harian streak: at most 4,125 (an instant perfect Pakar on a full
  -- streak). Each open cell takes two taps (the cell, then the number); at 0.25 s a tap the
  -- fastest Pakar solve (54 open cells) takes about 27 s: 4,095, about 152 a second. Reaching 160
  -- needs every answer known and a tap every 0.237 s; a real 2-minute Pakar solve is about 33.
  ('sudoku',    'Sudoku',          4125,  160),
  -- Teka Negara: one round per game (10 countries; Cabaran Harian at Biasa) or Survival run.
  -- A country named is worth 400 + up to 600 for time left, × 1 / 0.6 / 0.3 by try,
  -- × 0.35 / 1 / 1.5 by level, × up to 1.5 for a run (hints and the borders shown only lower
  -- it): at most 2,250 (Sukar), 20,250 a game;
  -- Survival over all 168 countries it asks, every one at once, 250,500: 300,000. Hints only
  -- take points off. An answer counts only 1 s after its country shows (on the 25 s clock the
  -- time bonus is then 576), and going on takes a tap, so even instant Sukar answers in a full
  -- run stay under ~2,200 a second: 2,500.
  ('teka-negara', 'Teka Negara', 300000, 2500),
  -- Gerai Siswa: one round per game (10 levels of 30 s; Cabaran Harian is one of levels 4-8).
  -- 10 points an item, up to × 2 served at once, plus 5 a second left when a level is done
  -- early: every paying customer (scammers, from level 4, pay nothing) served at once with
  -- the biggest order, every level, 19,560: 21,000.
  -- A bot serving everyone the moment they arrive stays under 200 a second at every moment.
  ('gerai',     'Gerai Siswa',     21000,  200),
  -- Hikayat Warga (folder simulasi-hidup): one round per life, sent once when it ends. A life
  -- scores by capped parts (life.js, SCORE): age 1,200, education 900, career 2,000, estate
  -- 3,000, family 1,100, a good name 1,000, happiness 500 and takdir (a future reached) 300, at
  -- most 10,000; each generation that carries the family on multiplies it, up to × 3 from
  -- Generasi 9: 30,000.
  -- Its seconds are the time spent playing that life (taps on the game, a gap over a minute
  -- left out). A year is a tap and a life of 80 years at its best takes many more (questions,
  -- choices): a whole life tapped through in 30 s is the fastest believable, 1,000 a second.
  -- Each life is sent with its family as p_chain_id, so an heir who dies at the first tap is
  -- checked against the family's play time, not that one second; and with p_round_id, so a
  -- life is recorded once however often it is sent.
  ('simulasi-hidup', 'Hikayat Warga', 30000, 1000),
  -- Huffaz Cilik: one round per written test of 10 questions (the oral test is not on the
  -- board). 20 a question × the level (Mahir 3) × up to 1.3 for time left × up to 2 for a
  -- streak × 1.25 for a whole-Juz or Ulang Kaji round: 195 a question; the streak builds from
  -- the first answer, so 1,609 a round: 1,650. The game holds no answer back; a person needs at
  -- least 1 s a question (read, tap, Seterusnya), so 195 in 1 s is 195 a second: 200 (rules.js
  -- MAX_POINTS, MAX_PER_SEC, FASTEST_S, BOARD_LIMITS).
  ('huffaz-cilik', 'Huffaz Cilik', 1650, 200),
  -- Guru Vokal: one round per run of a level (or the day's Cabaran Harian), sent when it ends or
  -- is left with points. 5 a gate, 10 a note, at the finish 3 a second of the course and 50 a
  -- heart kept, all x the level's worth (x1 at level 1 up to x1.5 at level 15; a corridor's
  -- later gates pay nothing): at most 1,524 (level 15): 1,600. The course moves at its own pace,
  -- so points can't come faster than it allows: at most about 27 a second at any moment
  -- (rules.js MAX_POINTS, tested): 30.
  ('guru-vokal', 'Guru Vokal', 1600, 30),
  -- Cantum: one round per run of 9 levels, sent when it ends or is left with points. A level is
  -- 400 for reaching the door, up to 300 for speed and 300 for few moves, x the level's worth
  -- (x1 at level 1 up to x3 at level 9), x 0.85 for each hint; a level done by Tunjuk jalan is
  -- 0: at most 18,000 a run: 20,000. The fastest each level can be walked (a search over the
  -- real physics) keeps a run under about 440 a second, its time rounded up (puzzle.js
  -- BOARD_LIMITS, tested): 500.
  ('cantum', 'Cantum', 20000, 500),
  -- Syif NOC: one round per shift of 15 network tickets (or the day's Cabaran Harian, which is
  -- opened with arked_open_daily as it starts), sent when it ends or is left with points. A right
  -- ticket is the level's base (40 at Susah) plus up to half again for speed, x the streak (x2
  -- from 3 right, x3 from 6): at most 2,280 a shift (rules.js MAX_POINTS, tested): 2,400. A
  -- ticket shows for at least 1.2 s, so at most 180 / 1.2 = 150 a second.
  ('syif-noc', 'Syif NOC', 2400, 150),
  -- Catur: only games against the AI score (2 Pemain and online games are not recorded). A win is
  -- the level's 300 / 600 / 1,000 plus up to 500 for a quick one (by move 20, nothing by move
  -- 60), a draw a third of the level's, a loss 0: at most 1,500 (rules.js MAX_POINTS, tested).
  -- The quickest win is a mate on the player's 2nd move (the AI, as White on Mudah, walking into
  -- the fool's mate): 800 points, with the AI taking at least 0.6 s a move and the player two
  -- taps a move, about 3 s at the very least: 800 / 3 = 267, so 300 a second.
  ('catur', 'Catur', 1500, 300)
on conflict (id) do update
  set name = excluded.name,
      max_points = excluded.max_points,
      max_points_per_sec = excluded.max_points_per_sec;

create table if not exists public.arked_plays (
  id          bigint generated always as identity primary key,
  created_at  timestamptz not null default now(),
  play_date   date        not null default (now() at time zone 'Asia/Kuala_Lumpur')::date,
  player_id   uuid        not null,
  nickname    text        not null check (char_length(nickname) between 1 and 20),
  user_type   text        not null check (user_type in ('pelajar', 'staf', 'alumni', 'awam')),
  campus      text        not null check (char_length(campus) between 1 and 60),
  game        text        not null references public.arked_games (id),
  points      int         not null check (points between 0 and 1000000),
  seconds     int         not null check (seconds between 0 and 86400),
  -- A game's daily challenge round: one per player, game and day.
  daily       boolean     not null default false,
  -- The game's own id for the round: a round sent again (the page closed mid-send) is
  -- recognised and not recorded twice.
  round_id    uuid,
  -- Rounds that belong together (Hikayat Warga: one family, a life a round): the points check
  -- counts their play time together (arked_record).
  chain_id    uuid
);

-- Upgrade from earlier versions of this file (no date, profile or daily flag on rounds).
alter table public.arked_plays
  add column if not exists play_date date,
  add column if not exists nickname  text check (char_length(nickname) between 1 and 20),
  add column if not exists user_type text check (user_type in ('pelajar', 'staf', 'alumni', 'awam')),
  add column if not exists campus    text check (char_length(campus) between 1 and 60),
  add column if not exists daily     boolean not null default false,
  add column if not exists round_id  uuid,
  add column if not exists chain_id  uuid;

-- Each game's own max_points bounds a round (arked_record); this only rules out the absurd. It
-- was 100,000, below 2048's and Susun Blok's caps, so it is replaced on an older table.
-- (Any older check on points goes too, whatever Postgres named it.)
do $$
declare c record;
begin
  for c in select conname from pg_constraint
           where conrelid = 'public.arked_plays'::regclass and contype = 'c'
             and pg_get_constraintdef(oid) ~ '\mpoints\M.*100000\)' loop
    execute format('alter table public.arked_plays drop constraint %I', c.conname);
  end loop;
end $$;
alter table public.arked_plays drop constraint if exists arked_plays_points_check;
alter table public.arked_plays add constraint arked_plays_points_check check (points between 0 and 1000000);

-- Teka Kata's old cg_scores table is retired, so the ids its copied rounds kept are dropped.
drop index if exists public.arked_plays_source;
alter table public.arked_plays drop column if exists source_id;

-- Anything left without a profile (not expected) gets a neutral one rather than being deleted.
update public.arked_plays
set play_date = coalesce(play_date, (created_at at time zone 'Asia/Kuala_Lumpur')::date),
    nickname  = coalesce(nickname, 'Pemain'),
    user_type = coalesce(user_type, 'awam'),
    campus    = coalesce(campus, 'Bukan warga UiTM')
where play_date is null or nickname is null or user_type is null or campus is null;

alter table public.arked_plays
  alter column play_date set default (now() at time zone 'Asia/Kuala_Lumpur')::date,
  alter column play_date set not null,
  alter column nickname  set not null,
  alter column user_type set not null,
  alter column campus    set not null;

-- AppsWarga accounts: each sign-in email's player id and profile, so a player who reinstalls
-- AppsWarga (its storage is on the phone only) or moves to a new phone gets them back. Only
-- arked_link / arked_save_profile write here, after checking AppsWarga's signed token.
create table if not exists public.arked_accounts (
  login       text        primary key check (login = lower(btrim(login)) and char_length(login) between 3 and 320),
  player_id   uuid        not null unique,
  nickname    text        not null check (char_length(nickname) between 1 and 20),
  user_type   text        not null check (user_type in ('pelajar', 'staf', 'alumni', 'awam')),
  campus      text        not null check (char_length(campus) between 1 and 60),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- Settings only these functions read: AppsWarga's mini-app secret for Arked Warga
-- ('miniapp_secret', the 43-character string, used as-is) and its webapp id ('miniapp_id', the
-- token's aud). Not in this file; fill them in once (see the end of the file).
create table if not exists public.arked_config (
  key    text primary key,
  value  text not null
);

-- Banned players (a vulgar nickname, say), by player id: AppsWarga players and plain-browser
-- players alike. A banned id can't record a round (arked_record answers 42501), the games won't
-- start for it (arked_status), and its name shows masked on the boards (BA*****). Set by hand
-- in the SQL editor: see "Bans" at the end of this file.
create table if not exists public.arked_banned_ids (
  player_id   uuid        primary key,
  reason      text,
  created_at  timestamptz not null default now()
);

alter table public.arked_games enable row level security;
alter table public.arked_plays enable row level security;
alter table public.arked_accounts enable row level security;
alter table public.arked_config enable row level security;
alter table public.arked_banned_ids enable row level security;
revoke all on table public.arked_games from anon, authenticated;
revoke all on table public.arked_plays from anon, authenticated;
revoke all on table public.arked_accounts from anon, authenticated;
revoke all on table public.arked_config from anon, authenticated;
revoke all on table public.arked_banned_ids from anon, authenticated;

-- ---------------------------------------------------------------- indexes

-- A player's summary, and arked_record's rate limit (newest rows first).
create index if not exists arked_plays_player
  on public.arked_plays (player_id, game, created_at desc);
-- Hari Ini boards: one day's rows.
create index if not exists arked_plays_day
  on public.arked_plays (play_date, game);
-- One daily challenge round per player, game and day (also arked_record's duplicate check).
create unique index if not exists arked_plays_daily_once
  on public.arked_plays (player_id, game, play_date) where daily;
-- A round recorded once, whatever times it is sent (arked_record's p_round_id).
create unique index if not exists arked_plays_round_once
  on public.arked_plays (player_id, round_id) where round_id is not null;
-- A chain's rounds so far (arked_record's p_chain_id).
create index if not exists arked_plays_chain
  on public.arked_plays (player_id, game, chain_id) where chain_id is not null;

-- ---------------------------------------------------------------- functions

drop function if exists public.arked_record(uuid, text, int, int);
drop function if exists public.arked_record(uuid, text, int, int, text, text, text);
drop function if exists public.arked_record(uuid, text, int, int, text, text, text, boolean, date);
drop function if exists public.arked_record(uuid, text, int, int, text, text, text, boolean, date, uuid, uuid);
drop function if exists public.arked_open_daily(uuid, text, date, uuid, text, text, text);
drop function if exists public.arked_player_summary(uuid);
drop function if exists public.arked_top(text, uuid, date, int);
drop function if exists public.arked_campus_rank(text, int);
drop function if exists public.arked_popular(int, int);
drop function if exists public.arked_player_totals(text, date);
-- Teka Kata's old cg_scores table is retired; this copied its rounds in.
drop function if exists public.arked_copy_cg_score();
drop function if exists public.arked_b64url(text);
drop function if exists public.arked_verify_token(text);
drop function if exists public.arked_link(text, uuid, text, text, text);
drop function if exists public.arked_save_profile(text, text, text, text);
drop function if exists public.arked_merge_player(text, uuid);
drop function if exists public.arked_mask(text);
drop function if exists public.arked_status(uuid);

-- A game reports one finished round, with the player's current profile.
--   p_daily      true for a daily challenge round: at most one per player, game and day
--                (a second one fails with code 23505).
--   p_play_date  the round's day (YYYY-MM-DD, Malaysia); null = today. Must be within a day
--                of today, so a daily challenge started just before midnight still counts.
--   p_round_id   the game's id for this round (optional): sent again, a round already recorded
--                is taken as done (no error, no second row). A daily round opened by
--                arked_open_daily is the exception: its row takes the round's score (points and
--                seconds only ever go up).
--   p_chain_id   rounds that belong together (optional; Hikayat Warga's family): the points
--                check counts the chain's points and seconds so far with this round's, so a
--                short round late in a long chain (an heir who dies at once) still passes.
create function public.arked_record(
  p_player_id  uuid,
  p_game       text,
  p_points     int,
  p_seconds    int,
  p_nickname   text,
  p_user_type  text,
  p_campus     text,
  p_daily      boolean default false,
  p_play_date  date    default null,
  p_round_id   uuid    default null,
  p_chain_id   uuid    default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_game  public.arked_games;
  v_today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  v_date  date := coalesce(p_play_date, (now() at time zone 'Asia/Kuala_Lumpur')::date);
  v_daily boolean := coalesce(p_daily, false);
  v_chain_points bigint := 0;
  v_chain_seconds bigint := 0;
  v_opened bigint;
begin
  if p_player_id is null then
    raise exception 'Data permainan tidak sah' using errcode = '22023';
  end if;
  if exists (select 1 from public.arked_banned_ids b where b.player_id = p_player_id) then
    raise exception 'Akaun disekat' using errcode = '42501';
  end if;
  select * into v_game from public.arked_games g where g.id = p_game;
  if not found then
    raise exception 'Permainan tidak dikenali' using errcode = '22023';
  end if;
  if p_round_id is not null then
    -- A daily round opened as it started (arked_open_daily): its score is still to come.
    select p.id into v_opened from public.arked_plays p
    where p.player_id = p_player_id and p.round_id = p_round_id and p.game = p_game and p.daily and v_daily;
    -- Any other round sent again (the page closed mid-send, then a retry): already recorded, so done.
    if v_opened is null and exists (
      select 1 from public.arked_plays p where p.player_id = p_player_id and p.round_id = p_round_id
    ) then
      return;
    end if;
  end if;
  if char_length(btrim(coalesce(p_nickname, ''))) not between 1 and 20
     or p_user_type is null or p_user_type not in ('pelajar', 'staf', 'alumni', 'awam')
     or char_length(btrim(coalesce(p_campus, ''))) not between 1 and 60 then
    raise exception 'Profil tidak sah' using errcode = '22023';
  end if;
  if v_date not between v_today - 1 and v_today + 1 then
    raise exception 'Tarikh permainan tidak sah' using errcode = '22023';
  end if;
  -- A chain's rounds so far: its points and its play time count with this round's.
  if p_chain_id is not null then
    select coalesce(sum(p.points), 0), coalesce(sum(p.seconds), 0) into v_chain_points, v_chain_seconds
    from public.arked_plays p
    where p.player_id = p_player_id and p.game = p_game and p.chain_id = p_chain_id;
  end if;
  if p_points is null or p_seconds is null
     or p_points not between 0 and v_game.max_points
     or p_seconds not between 1 and 86400
     or v_chain_points + p_points > (v_chain_seconds + p_seconds) * v_game.max_points_per_sec then
    raise exception 'Markah tidak munasabah' using errcode = '22023';
  end if;
  -- The opened daily round's score: the same row, so no duplicate check and no rate limit.
  if v_opened is not null then
    update public.arked_plays p
       set points = greatest(p.points, p_points), seconds = greatest(p.seconds, p_seconds),
           nickname = btrim(p_nickname), user_type = p_user_type, campus = btrim(p_campus)
     where p.id = v_opened;
    return;
  end if;
  -- Before the rate limit, so a retried daily round gets "already recorded", not "too often".
  if v_daily and exists (
    select 1 from public.arked_plays p
    where p.player_id = p_player_id and p.game = p_game and p.daily and p.play_date = v_date
  ) then
    raise exception 'Markah Cabaran Harian sudah direkodkan' using errcode = '23505';
  end if;
  -- At most one round per player per game every 10 seconds.
  if exists (
    select 1 from public.arked_plays p
    where p.player_id = p_player_id and p.game = p_game
      and p.created_at > now() - interval '10 seconds'
  ) then
    raise exception 'Terlalu kerap. Cuba sebentar lagi.' using errcode = '54000';
  end if;
  insert into public.arked_plays
    (play_date, player_id, nickname, user_type, campus, game, points, seconds, daily, round_id, chain_id)
  values
    (v_date, p_player_id, btrim(p_nickname), p_user_type, btrim(p_campus), p_game, p_points, p_seconds, v_daily,
     p_round_id, p_chain_id)
  -- The same round sent twice at once: the second is the first.
  on conflict (player_id, round_id) where round_id is not null do nothing;
end;
$$;

-- A daily challenge round opened as it starts, before the game shows it: a row of 0 points that
-- arked_record fills in when the round ends (by its p_round_id). The day's one try is then taken
-- from the first look, so a round seen and abandoned on one phone (closed, its score not yet sent)
-- can't be played again on another for a better score. A second open for the day fails with
-- 23505, as a second daily round does in arked_record. Optional for a game: one that doesn't
-- open its daily round just sends it with arked_record as before.
create function public.arked_open_daily(
  p_player_id  uuid,
  p_game       text,
  p_play_date  date,
  p_round_id   uuid,
  p_nickname   text,
  p_user_type  text,
  p_campus     text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  v_date  date := coalesce(p_play_date, (now() at time zone 'Asia/Kuala_Lumpur')::date);
begin
  if p_player_id is null or p_round_id is null then
    raise exception 'Data permainan tidak sah' using errcode = '22023';
  end if;
  if exists (select 1 from public.arked_banned_ids b where b.player_id = p_player_id) then
    raise exception 'Akaun disekat' using errcode = '42501';
  end if;
  if not exists (select 1 from public.arked_games g where g.id = p_game) then
    raise exception 'Permainan tidak dikenali' using errcode = '22023';
  end if;
  -- Opened already (a retry): done.
  if exists (
    select 1 from public.arked_plays p
    where p.player_id = p_player_id and p.round_id = p_round_id and p.game = p_game and p.daily
  ) then
    return;
  end if;
  if char_length(btrim(coalesce(p_nickname, ''))) not between 1 and 20
     or p_user_type is null or p_user_type not in ('pelajar', 'staf', 'alumni', 'awam')
     or char_length(btrim(coalesce(p_campus, ''))) not between 1 and 60 then
    raise exception 'Profil tidak sah' using errcode = '22023';
  end if;
  if v_date not between v_today - 1 and v_today + 1 then
    raise exception 'Tarikh permainan tidak sah' using errcode = '22023';
  end if;
  if exists (
    select 1 from public.arked_plays p
    where p.player_id = p_player_id and p.game = p_game and p.daily and p.play_date = v_date
  ) then
    raise exception 'Markah Cabaran Harian sudah direkodkan' using errcode = '23505';
  end if;
  insert into public.arked_plays
    (play_date, player_id, nickname, user_type, campus, game, points, seconds, daily, round_id)
  values
    (v_date, p_player_id, btrim(p_nickname), p_user_type, btrim(p_campus), p_game, 0, 1, true, p_round_id)
  on conflict (player_id, round_id) where round_id is not null do nothing;
end;
$$;

-- One player's totals per game, most points first. Games they haven't played aren't listed.
create function public.arked_player_summary(p_player_id uuid)
returns table (game text, name text, points bigint, seconds bigint, plays bigint)
language sql
stable
security definer
set search_path = ''
as $$
  select p.game, g.name, sum(p.points)::bigint, sum(p.seconds)::bigint, count(*)::bigint
  from public.arked_plays p
  join public.arked_games g on g.id = p.game
  where p.player_id = p_player_id
  group by p.game, g.name
  order by 3 desc, 1;
$$;

-- A banned player's nickname as the boards show it: the first two letters, then a star for each
-- letter after (BANGSAT -> BA*****); a name of one or two letters keeps only its first. Internal.
create function public.arked_mask(p text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when char_length(p) <= 2 then left(p, 1) || '*'
              else left(p, 2) || repeat('*', char_length(p) - 2) end;
$$;

-- Every player's totals for one game (or all, p_game null) over one day (p_play_date) or
-- all time (null), ranked: points, then less time, then who played first. Nickname, type and
-- campus are the AppsWarga account's (arked_accounts, kept up to date by arked_save_profile), so
-- a profile change shows on every board at once; without an account, the player's latest round
-- in the range. A banned player's nickname is masked (arked_mask). Internal.
create function public.arked_player_totals(p_game text, p_play_date date)
returns table (
  rank           bigint,
  player_id      uuid,
  nickname       text,
  user_type      text,
  campus         text,
  total_points   bigint,
  total_seconds  bigint,
  plays          bigint
)
language sql
stable
set search_path = ''
as $$
  select row_number() over (
           order by sum(p.points) desc, sum(p.seconds) asc, min(p.created_at) asc
         ),
         p.player_id,
         case when b.player_id is null
              then coalesce(a.nickname, (array_agg(p.nickname order by p.created_at desc))[1])
              else public.arked_mask(coalesce(a.nickname, (array_agg(p.nickname order by p.created_at desc))[1])) end,
         coalesce(a.user_type, (array_agg(p.user_type order by p.created_at desc))[1]),
         coalesce(a.campus,    (array_agg(p.campus    order by p.created_at desc))[1]),
         sum(p.points)::bigint,
         sum(p.seconds)::bigint,
         count(*)
  from public.arked_plays p
  left join public.arked_banned_ids b on b.player_id = p.player_id
  left join public.arked_accounts a on a.player_id = p.player_id
  where (p_game is null or p.game = p_game)
    and (p_play_date is null or p.play_date = p_play_date)
  group by p.player_id, b.player_id, a.nickname, a.user_type, a.campus;
$$;

-- Hari Ini (p_play_date given) or Keseluruhan (null) board for one game (or all), top
-- p_limit (1–100), plus the caller's own row when they're further down. player_id never
-- leaves the database; is_me marks the caller's row.
create function public.arked_top(
  p_game       text default null,
  p_player_id  uuid default null,
  p_play_date  date default null,
  p_limit      int  default 50
)
returns table (
  rank           bigint,
  nickname       text,
  user_type      text,
  campus         text,
  total_points   bigint,
  total_seconds  bigint,
  plays          bigint,
  is_me          boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select t.rank, t.nickname, t.user_type, t.campus, t.total_points, t.total_seconds, t.plays,
         coalesce(t.player_id = p_player_id, false)
  from public.arked_player_totals(p_game, p_play_date) t
  where t.rank <= least(greatest(coalesce(p_limit, 50), 1), 100)
     or t.player_id = p_player_id
  order by t.rank;
$$;

-- Whether a player may play: { "banned": true | false }. The games ask on load, so a banned
-- player is told before a round rather than after it. The reason stays in the database.
create function public.arked_status(p_player_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('banned',
    exists (select 1 from public.arked_banned_ids b where b.player_id = p_player_id));
$$;

-- Kampus board for one game (or all): campuses by the points of every round played under
-- them, with play time, rounds and players. Ties go to less time. Top p_limit (1–100).
create function public.arked_campus_rank(p_game text default null, p_limit int default 50)
returns table (
  rank           bigint,
  campus         text,
  players        bigint,
  total_points   bigint,
  total_seconds  bigint,
  plays          bigint
)
language sql
stable
security definer
set search_path = ''
as $$
  select row_number() over (order by sum(p.points) desc, sum(p.seconds) asc),
         p.campus,
         count(distinct p.player_id),
         sum(p.points)::bigint,
         sum(p.seconds)::bigint,
         count(*)
  from public.arked_plays p
  where p_game is null or p.game = p_game
  group by p.campus
  order by 1
  limit least(greatest(coalesce(p_limit, 50), 1), 100);
$$;

-- The most played games: how many players played each in the last p_days days (today included,
-- Malaysia time), most first; each player counts once however many rounds they played, so a few
-- heavy players can't push a game up. Ties go to the game with more rounds. Banned players don't
-- count. Only game ids and counts: nothing about any player. The hub marks the top ones (#1, #2,
-- #3, then Popular).
create function public.arked_popular(p_days int default 30, p_limit int default 8)
returns table (game text, players bigint, plays bigint)
language sql
stable
security definer
set search_path = ''
as $$
  select p.game, count(distinct p.player_id), count(*)
  from public.arked_plays p
  join public.arked_games g on g.id = p.game
  where p.play_date > (now() at time zone 'Asia/Kuala_Lumpur')::date - least(greatest(coalesce(p_days, 30), 1), 365)
    and not exists (select 1 from public.arked_banned_ids b where b.player_id = p.player_id)
  group by p.game
  order by 2 desc, 3 desc, 1
  limit least(greatest(coalesce(p_limit, 8), 1), 20);
$$;

-- ---------------------------------------------------------------- AppsWarga accounts

-- base64url (a JWT's parts, no padding) to bytes.
create function public.arked_b64url(p text)
returns bytea
language sql
immutable
set search_path = ''
as $$
  select decode(rpad(translate(p, '-_', '+/'), (char_length(p) + 3) / 4 * 4, '='), 'base64');
$$;

-- Checks AppsWarga's token (getUserSession's `token`: a JWT signed HS256 with Arked Warga's
-- mini-app secret) and returns the signed-in email, lower case. Raises 28000 for a bad,
-- expired or foreign token, 55000 when arked_config isn't filled in.
create function public.arked_verify_token(p_token text)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_secret text;
  v_aud    text;
  v_parts  text[] := string_to_array(coalesce(p_token, ''), '.');
  v_header jsonb;
  v_claims jsonb;
  v_sig    text;
  v_login  text;
begin
  select c.value into v_secret from public.arked_config c where c.key = 'miniapp_secret';
  select c.value into v_aud    from public.arked_config c where c.key = 'miniapp_id';
  if coalesce(v_secret, '') = '' or coalesce(v_aud, '') = '' then
    raise exception 'Akaun AppsWarga belum disediakan' using errcode = '55000';
  end if;
  if coalesce(array_length(v_parts, 1), 0) <> 3 then
    raise exception 'Token tidak sah' using errcode = '28000';
  end if;
  begin
    v_header := convert_from(public.arked_b64url(v_parts[1]), 'UTF8')::jsonb;
    v_claims := convert_from(public.arked_b64url(v_parts[2]), 'UTF8')::jsonb;
  exception when others then
    raise exception 'Token tidak sah' using errcode = '28000';
  end;
  -- Only HS256: never "none", never another algorithm the header asks for.
  if v_header->>'alg' is distinct from 'HS256' then
    raise exception 'Token tidak sah' using errcode = '28000';
  end if;
  v_sig := rtrim(translate(encode(extensions.hmac(
             convert_to(v_parts[1] || '.' || v_parts[2], 'UTF8'), convert_to(v_secret, 'UTF8'), 'sha256'),
           'base64'), '+/', '-_'), '=');
  if v_sig <> v_parts[3] then
    raise exception 'Token tidak sah' using errcode = '28000';
  end if;
  if v_claims->>'iss' is distinct from 'appswarga'
     or not (v_claims->>'aud' = v_aud
             or (jsonb_typeof(v_claims->'aud') = 'array' and v_claims->'aud' ? v_aud))
     or jsonb_typeof(v_claims->'exp') is distinct from 'number'
     or (v_claims->>'exp')::numeric < extract(epoch from now()) - 60 then
    raise exception 'Token tidak sah' using errcode = '28000';
  end if;
  v_login := lower(btrim(v_claims->>'userLogin'));
  if coalesce(char_length(v_login), 0) not between 3 and 320 then
    raise exception 'Token tidak sah' using errcode = '28000';
  end if;
  return v_login;
end;
$$;

-- Inside AppsWarga, on load and when a profile is first saved: binds the signed-in email to
-- this phone's player id and profile, or hands back the ones the email already has.
--   * The email has an account: returns it ({login, player_id, nickname, user_type, campus});
--     the phone takes it, so a reinstall gets its old player back.
--   * No account, and the phone has a profile: binds them and returns the account. If that
--     player id already belongs to another email (a shared phone), returns {conflict: true}:
--     the phone makes a new id for this person and calls again.
--   * No account and no profile yet (p_player_id null): returns null.
create function public.arked_link(
  p_token      text,
  p_player_id  uuid default null,
  p_nickname   text default null,
  p_user_type  text default null,
  p_campus     text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_login text := public.arked_verify_token(p_token);
  v_acc   public.arked_accounts;
begin
  select * into v_acc from public.arked_accounts a where a.login = v_login;
  if not found then
    if p_player_id is null then
      return null;
    end if;
    if char_length(btrim(coalesce(p_nickname, ''))) not between 1 and 20
       or p_user_type is null or p_user_type not in ('pelajar', 'staf', 'alumni', 'awam')
       or char_length(btrim(coalesce(p_campus, ''))) not between 1 and 60 then
      raise exception 'Profil tidak sah' using errcode = '22023';
    end if;
    if exists (select 1 from public.arked_accounts a where a.player_id = p_player_id) then
      return jsonb_build_object('conflict', true);
    end if;
    begin
      insert into public.arked_accounts (login, player_id, nickname, user_type, campus)
      values (v_login, p_player_id, btrim(p_nickname), p_user_type, btrim(p_campus))
      returning * into v_acc;
    exception when unique_violation then
      -- Another phone of the same email linked at the same moment, or the id was just taken.
      select * into v_acc from public.arked_accounts a where a.login = v_login;
      if not found then
        return jsonb_build_object('conflict', true);
      end if;
    end;
  end if;
  return jsonb_build_object('login', v_acc.login, 'player_id', v_acc.player_id,
    'nickname', v_acc.nickname, 'user_type', v_acc.user_type, 'campus', v_acc.campus);
end;
$$;

-- Inside AppsWarga, when the player edits their profile: saves it to their account (the
-- player id never changes here). Returns the account, or null if the email has none yet.
create function public.arked_save_profile(
  p_token      text,
  p_nickname   text,
  p_user_type  text,
  p_campus     text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_login text := public.arked_verify_token(p_token);
  v_acc   public.arked_accounts;
begin
  if char_length(btrim(coalesce(p_nickname, ''))) not between 1 and 20
     or p_user_type is null or p_user_type not in ('pelajar', 'staf', 'alumni', 'awam')
     or char_length(btrim(coalesce(p_campus, ''))) not between 1 and 60 then
    raise exception 'Profil tidak sah' using errcode = '22023';
  end if;
  update public.arked_accounts a
  set nickname = btrim(p_nickname), user_type = p_user_type, campus = btrim(p_campus), updated_at = now()
  where a.login = v_login
  returning * into v_acc;
  if not found then
    return null;
  end if;
  return jsonb_build_object('login', v_acc.login, 'player_id', v_acc.player_id,
    'nickname', v_acc.nickname, 'user_type', v_acc.user_type, 'campus', v_acc.campus);
end;
$$;

-- Admin only (the SQL editor; the browser can't call it): moves an older player id's rounds
-- (e.g. from before a reinstall, made before accounts existed) into an email's account. A
-- Cabaran Harian round of the old id that clashes with the account's own for the same game and
-- day is dropped (one per player, game and day). Returns how many rounds moved and were dropped.
--   Find old ids by nickname:
--     select player_id, max(nickname) as nickname, count(*) as rounds, max(created_at) as last
--     from arked_plays where nickname ilike '%ali%' group by player_id order by last desc;
--   Then: select * from arked_merge_player('ali@uitm.edu.my', '<old player_id>');
create function public.arked_merge_player(p_login text, p_old_id uuid)
returns table (moved bigint, dropped bigint)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_new     uuid;
  v_moved   bigint;
  v_dropped bigint;
begin
  select a.player_id into v_new from public.arked_accounts a where a.login = lower(btrim(p_login));
  if not found then
    raise exception 'Tiada akaun untuk %', p_login using errcode = '22023';
  end if;
  if p_old_id is null or p_old_id = v_new then
    raise exception 'ID lama tidak sah' using errcode = '22023';
  end if;
  if exists (select 1 from public.arked_accounts a where a.player_id = p_old_id) then
    raise exception 'ID itu milik akaun lain' using errcode = '22023';
  end if;
  delete from public.arked_plays o
  where o.player_id = p_old_id and o.daily
    and exists (select 1 from public.arked_plays n
                where n.player_id = v_new and n.daily and n.game = o.game and n.play_date = o.play_date);
  get diagnostics v_dropped = row_count;
  update public.arked_plays set player_id = v_new where player_id = p_old_id;
  get diagnostics v_moved = row_count;
  return query select v_moved, v_dropped;
end;
$$;

-- ---------------------------------------------------------------- access

revoke all on function public.arked_player_totals(text, date) from public, anon, authenticated;
revoke all on function public.arked_record(uuid, text, int, int, text, text, text, boolean, date, uuid, uuid) from public;
revoke all on function public.arked_player_summary(uuid) from public;
revoke all on function public.arked_top(text, uuid, date, int) from public;
revoke all on function public.arked_campus_rank(text, int) from public;
revoke all on function public.arked_popular(int, int) from public;
revoke all on function public.arked_status(uuid) from public;
revoke all on function public.arked_mask(text) from public, anon, authenticated;
grant execute on function public.arked_record(uuid, text, int, int, text, text, text, boolean, date, uuid, uuid) to anon, authenticated;
grant execute on function public.arked_open_daily(uuid, text, date, uuid, text, text, text) to anon, authenticated;
grant execute on function public.arked_player_summary(uuid) to anon, authenticated;
grant execute on function public.arked_top(text, uuid, date, int) to anon, authenticated;
grant execute on function public.arked_campus_rank(text, int) to anon, authenticated;
grant execute on function public.arked_popular(int, int) to anon, authenticated;
grant execute on function public.arked_status(uuid) to anon, authenticated;
-- Supabase grants new functions to anon by default, so the private ones are revoked by name.
revoke all on function public.arked_b64url(text) from public, anon, authenticated;
revoke all on function public.arked_verify_token(text) from public, anon, authenticated;
revoke all on function public.arked_merge_player(text, uuid) from public, anon, authenticated;
revoke all on function public.arked_link(text, uuid, text, text, text) from public;
revoke all on function public.arked_save_profile(text, text, text, text) from public;
grant execute on function public.arked_link(text, uuid, text, text, text) to anon, authenticated;
grant execute on function public.arked_save_profile(text, text, text, text) to anon, authenticated;

-- ---------------------------------------------------------------- setup (once, by hand)
-- AppsWarga accounts need Arked Warga's mini-app secret and webapp id, from AppsWarga admin
-- (manageMiniAppSecret -> reveal). They are not kept in this file. Run, with the real values:
--
--   insert into public.arked_config (key, value) values
--     ('miniapp_secret', '<the 43-character secret>'),
--     ('miniapp_id',     '<Arked Warga''s webapp id>')
--   on conflict (key) do update set value = excluded.value;
--
-- Run it again whenever the secret is rotated in AppsWarga (the old one stops working at once).
-- Until then, arked_link and arked_save_profile answer 55000 and the games carry on as before.
--
-- ---------------------------------------------------------------- bans (by hand)
-- A player with a vulgar nickname (or anything else against the rules) is banned by player id.
-- Find the id from a name on the boards (login is their AppsWarga email, if they have one):
--
--   select p.player_id, max(p.nickname) as nickname, a.login, count(*) as rounds,
--          max(p.created_at) as last
--   from arked_plays p left join arked_accounts a using (player_id)
--   where p.nickname ilike '%word%'
--   group by p.player_id, a.login order by last desc;
--
-- Ban:     insert into arked_banned_ids (player_id, reason) values ('<player_id>', 'nama lucah')
--          on conflict do nothing;
-- Unban:   delete from arked_banned_ids where player_id = '<player_id>';
-- Banned:  select b.*, a.login from arked_banned_ids b left join arked_accounts a using (player_id);
--
-- An AppsWarga player keeps their id through a reinstall (arked_link), so their ban holds. A
-- plain-browser player who clears the browser's storage starts with a new id: ban that one too.
