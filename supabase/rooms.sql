-- Arked Warga: online rooms, for any turn-based game (Catur first). Run after arked.sql, in the
-- Supabase SQL Editor; safe to run again (the functions are dropped and made again).
--
-- The server knows the seats, whose turn it is, the clocks, offers (a draw, a rematch) and the
-- result, never a game's rules: each game checks its own moves (Catur replays them with chess.js)
-- and keeps its position in `state` (text it chooses, e.g. a FEN) and its moves in `moves`.
--
-- As in arked.sql, the tables are closed to the public key; everything goes through the
-- functions below (security definer). After each change a room nudges its players over Supabase
-- Realtime: a public broadcast 'ubah' on topic 'room:<code>' ({ ply, status }). A nudge is only a
-- hint (anyone with the key can broadcast on a public topic): clients then ask arked_room_state.
-- Realtime's "Allow public access to channels" must stay on (the default).
--
-- Who moves first is the game's choice, in options.start (create and quick):
--   seat0 (or none)  seat 0                       random  a seat at random, when the game begins
--   osom             each seat picks batu, gunting or kain, hidden until both have; a tie: again
--   coin             seat 1 calls kepala or bunga; the server tosses; a right call starts
-- Until it is decided (start.done) no one moves and no clock runs; a seat that hasn't picked by
-- the time a move would have (per_s, else 30 s) is given a pick at random, so it always ends.
--
-- Clocks run on the server's time. A timer is null (none), { kind: 'clock', base_s, inc_s } (each
-- seat has base_s seconds in all, inc_s more after each of its moves), or { kind: 'move', per_s }
-- (per_s seconds for each move). Running out loses: a move sent after the time ran out (with
-- GRACE_MS for the trip to the server) is refused and the room finishes; any read of the room
-- after the time ran out finishes it too, so no one has to be there to claim it. A move may give
-- the next turn a grace (p_grace_ms, up to 60 s) before its time starts: the time the move takes
-- to play out on screen (Congkak's sowing).
--
-- Error codes (the message is in Malay, for the player):
--   22023  bad input, profile or timer      42501  banned player
--   P0002  no such room                      55000  not now: not your turn, not seated, game over
--   40001  stale: the room moved on (ask for the state again)
--   54000  too many rooms made in an hour

-- ---------------------------------------------------------------- tables

create table if not exists public.arked_rooms (
  code            text        primary key check (code ~ '^[A-HJ-NP-Z2-9]{6}$'),
  game            text        not null references public.arked_games (id) on delete cascade,
  status          text        not null default 'waiting' check (status in ('waiting', 'playing', 'finished', 'cancelled')),
  seats           smallint    not null default 2 check (seats between 2 and 8),
  turn            smallint    not null default 0,
  ply             int         not null default 0,
  state           text        not null default '' check (char_length(state) <= 4000),
  moves           jsonb       not null default '[]'::jsonb,
  options         jsonb       not null default '{}'::jsonb,
  timer           jsonb,
  turn_started_at timestamptz,
  quick           boolean     not null default false,
  quick_key       text,
  offer           jsonb,
  result          jsonb,
  next_code       text,
  created_by      uuid        not null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

create table if not exists public.arked_room_seats (
  code       text        not null references public.arked_rooms (code) on delete cascade,
  seat       smallint    not null,
  player_id  uuid        not null,
  nickname   text        not null,
  user_type  text        not null,
  campus     text        not null,
  clock_ms   int,
  rematch    boolean     not null default false,
  joined_at  timestamptz not null default now(),
  primary key (code, seat),
  unique (code, player_id)
);

alter table public.arked_rooms add column if not exists start jsonb;
alter table public.arked_room_seats add column if not exists pick text;

create index if not exists arked_rooms_quick on public.arked_rooms (game, quick_key, updated_at) where quick and status = 'waiting';
create index if not exists arked_rooms_by_creator on public.arked_rooms (created_by, created_at);
create index if not exists arked_rooms_updated on public.arked_rooms (updated_at);
create index if not exists arked_room_seats_player on public.arked_room_seats (player_id);
create index if not exists arked_rooms_playing on public.arked_rooms (game, updated_at) where status = 'playing';

alter table public.arked_rooms enable row level security;
alter table public.arked_room_seats enable row level security;
revoke all on table public.arked_rooms from anon, authenticated;
revoke all on table public.arked_room_seats from anon, authenticated;

-- ---------------------------------------------------------------- helpers (not for clients)

drop function if exists public.arked_room_create(text, uuid, text, text, text, jsonb, jsonb, int, int);
drop function if exists public.arked_room_join(text, uuid, text, text, text);
drop function if exists public.arked_room_quick(text, jsonb, uuid, text, text, text);
drop function if exists public.arked_room_quick(text, jsonb, uuid, text, text, text, jsonb);
drop function if exists public.arked_room_leave(text, uuid);
drop function if exists public.arked_room_state(text, uuid);
drop function if exists public.arked_room_move(text, uuid, int, text, text, int, jsonb);
drop function if exists public.arked_room_move(text, uuid, int, text, text, int, jsonb, int);
drop function if exists public.arked_room_act(text, uuid, text);
drop function if exists public.arked_room_stats(text, uuid);
drop function if exists public.arked_room_json(text, uuid);
drop function if exists public.arked_room_check_player(uuid, text, text, text);
drop function if exists public.arked_room_timer(jsonb);
drop function if exists public.arked_room_new_code();
drop function if exists public.arked_room_nudge(text);
drop function if exists public.arked_room_left_ms(public.arked_rooms, smallint);
drop function if exists public.arked_room_timeout(text);
drop function if exists public.arked_room_finish(text, int, text);
drop function if exists public.arked_room_seat_player(text, uuid, text, text, text);
drop function if exists public.arked_room_start(text);
drop function if exists public.arked_room_start(text, uuid, text);
drop function if exists public.arked_room_begin(text);
drop function if exists public.arked_room_decide(text);
drop function if exists public.arked_room_start_kind(jsonb);
drop function if exists public.arked_room_open(text, uuid, text, text, text, jsonb, jsonb, int, int, boolean);

-- The player may play: an id, not banned, a valid profile (as arked_record checks it).
create function public.arked_room_check_player(p_player_id uuid, p_nickname text, p_user_type text, p_campus text)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if p_player_id is null then
    raise exception 'Data permainan tidak sah' using errcode = '22023';
  end if;
  if exists (select 1 from public.arked_banned_ids b where b.player_id = p_player_id) then
    raise exception 'Akaun disekat' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_nickname, ''))) not between 1 and 20
     or p_user_type is null or p_user_type not in ('pelajar', 'staf', 'alumni', 'awam')
     or char_length(btrim(coalesce(p_campus, ''))) not between 1 and 60 then
    raise exception 'Profil tidak sah' using errcode = '22023';
  end if;
end $$;

-- A timer as stored: only the known keys, within bounds; null for none.
create function public.arked_room_timer(p_timer jsonb)
returns jsonb language plpgsql immutable security definer set search_path = '' as $$
declare
  v_base int; v_inc int; v_per int;
begin
  if p_timer is null or p_timer = 'null'::jsonb then return null; end if;
  if jsonb_typeof(p_timer) <> 'object' then
    raise exception 'Had masa tidak sah' using errcode = '22023';
  end if;
  if p_timer->>'kind' = 'clock' then
    v_base := (p_timer->>'base_s')::int;
    v_inc := coalesce((p_timer->>'inc_s')::int, 0);
    if v_base between 30 and 7200 and v_inc between 0 and 60 then
      return jsonb_build_object('kind', 'clock', 'base_s', v_base, 'inc_s', v_inc);
    end if;
  elsif p_timer->>'kind' = 'move' then
    v_per := (p_timer->>'per_s')::int;
    if v_per between 5 and 600 then
      return jsonb_build_object('kind', 'move', 'per_s', v_per);
    end if;
  end if;
  raise exception 'Had masa tidak sah' using errcode = '22023';
exception when invalid_text_representation or numeric_value_out_of_range then
  raise exception 'Had masa tidak sah' using errcode = '22023';
end $$;

-- How a room decides who moves first (options.start), checked: seat0 when none is given.
create function public.arked_room_start_kind(p_options jsonb)
returns text language plpgsql immutable security definer set search_path = '' as $$
declare
  v_kind text := coalesce(p_options->>'start', 'seat0');
begin
  if v_kind not in ('seat0', 'random', 'osom', 'coin') then
    raise exception 'Cara memilih giliran pertama tidak dikenali' using errcode = '22023';
  end if;
  return v_kind;
end $$;

-- A new room code: six letters and digits that can't be mistaken (no 0, O, 1, I).
create function public.arked_room_new_code()
returns text language plpgsql volatile security definer set search_path = '' as $$
declare
  v_chars constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_code text;
begin
  loop
    v_code := '';
    for i in 1..6 loop
      v_code := v_code || substr(v_chars, 1 + floor(random() * length(v_chars))::int, 1);
    end loop;
    exit when not exists (select 1 from public.arked_rooms r where r.code = v_code);
  end loop;
  return v_code;
end $$;

-- Tells whoever is watching the room that it changed. Never fails the change itself.
create function public.arked_room_nudge(p_code text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  r public.arked_rooms;
begin
  select * into r from public.arked_rooms where code = p_code;
  begin
    perform realtime.send(jsonb_build_object('ply', r.ply, 'status', r.status), 'ubah', 'room:' || p_code, false);
  exception when others then
    null; -- Realtime is only a hint; clients also poll when they don't hear from it
  end;
end $$;

-- How long `p_seat` has left now (ms), or null without a timer. Only the seat to move loses time.
create function public.arked_room_left_ms(r public.arked_rooms, p_seat smallint)
returns int language plpgsql stable security definer set search_path = '' as $$
declare
  v_clock int;
  v_used int := 0;
begin
  if r.timer is null then return null; end if;
  if r.status = 'playing' and r.turn = p_seat and r.turn_started_at is not null
     and coalesce((r.start->>'done')::boolean, true) then
    -- A turn given a grace starts in the future: no time used until then.
    v_used := least(2000000000, greatest(0, floor(extract(epoch from (now() - r.turn_started_at)) * 1000)))::int;
  end if;
  if r.timer->>'kind' = 'move' then
    return (r.timer->>'per_s')::int * 1000 - v_used;
  end if;
  select s.clock_ms into v_clock from public.arked_room_seats s where s.code = r.code and s.seat = p_seat;
  return coalesce(v_clock, 0) - v_used;
end $$;

-- Finishes a room: winner a seat or null (a draw, or no winner), and why.
create function public.arked_room_finish(p_code text, p_winner int, p_reason text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  r public.arked_rooms;
begin
  select * into r from public.arked_rooms where code = p_code;
  -- Each seat's clock as it stands at the end, so the result shows the time that was left.
  if r.timer is not null and r.timer->>'kind' = 'clock' then
    update public.arked_room_seats s set clock_ms = greatest(0, public.arked_room_left_ms(r, s.seat)) where s.code = p_code;
  end if;
  update public.arked_rooms
  set status = 'finished', result = jsonb_build_object('winner', p_winner, 'reason', p_reason), offer = null, updated_at = now()
  where code = p_code;
end $$;

-- Decides who moves first once every pick it needs is in; an osom tie clears the picks for
-- another round. The pick deadline (turn_started_at) starts again after a tie.
create function public.arked_room_decide(p_code text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  r public.arked_rooms;
  v_p0 text; v_p1 text;
  v_toss text;
  v_win int;
  v_result jsonb;
begin
  select * into r from public.arked_rooms where code = p_code;
  if r.start is null or (r.start->>'done')::boolean then return; end if;
  select max(s.pick) filter (where s.seat = 0), max(s.pick) filter (where s.seat = 1) into v_p0, v_p1
  from public.arked_room_seats s where s.code = p_code;
  if r.start->>'kind' = 'osom' then
    if v_p0 is null or v_p1 is null then return; end if;
    if v_p0 = v_p1 then
      update public.arked_room_seats set pick = null where code = p_code;
      update public.arked_rooms
      set start = jsonb_set(start, '{rounds}', coalesce(start->'rounds', '[]'::jsonb) || jsonb_build_array(jsonb_build_array(v_p0, v_p1))),
          turn_started_at = now(), updated_at = now()
      where code = p_code;
      return;
    end if;
    v_win := case when (v_p0, v_p1) in (('batu', 'gunting'), ('gunting', 'kain'), ('kain', 'batu')) then 0 else 1 end;
    v_result := jsonb_build_object('picks', jsonb_build_array(v_p0, v_p1), 'seat', v_win);
  elsif r.start->>'kind' = 'coin' then
    if v_p1 is null then return; end if;
    v_toss := case when random() < 0.5 then 'kepala' else 'bunga' end;
    v_win := case when v_p1 = v_toss then 1 else 0 end;
    v_result := jsonb_build_object('call', v_p1, 'toss', v_toss, 'seat', v_win);
  else
    return;
  end if;
  update public.arked_room_seats set pick = null where code = p_code;
  update public.arked_rooms
  set start = start || jsonb_build_object('done', true, 'result', v_result),
      turn = v_win, turn_started_at = now(), updated_at = now()
  where code = p_code;
end $$;

-- 1.5 s for the move's trip to the server: a move made in the last moment still counts.
-- If the seat to move has run out of time, the room finishes (a loss for that seat; with more
-- than two seats, no winner). True when it did.
create function public.arked_room_timeout(p_code text)
returns boolean language plpgsql volatile security definer set search_path = '' as $$
declare
  r public.arked_rooms;
  v_grace constant int := 1500;
begin
  select * into r from public.arked_rooms where code = p_code;
  if r.status <> 'playing' then return false; end if;
  -- Who starts is still open: a seat that hasn't picked in time is given a pick at random.
  if r.start is not null and not (r.start->>'done')::boolean then
    if now() - r.turn_started_at > make_interval(secs => coalesce((r.timer->>'per_s')::int, 30) + v_grace / 1000.0) then
      update public.arked_room_seats s
      set pick = case when r.start->>'kind' = 'osom' then (array['batu', 'gunting', 'kain'])[1 + floor(random() * 3)::int]
                      else (array['kepala', 'bunga'])[1 + floor(random() * 2)::int] end
      where s.code = p_code and s.pick is null and (r.start->>'kind' = 'osom' or s.seat = 1);
      perform public.arked_room_decide(p_code);
      -- An osom that ties again waits for new picks; the next read gives them if they don't come.
      perform public.arked_room_nudge(p_code);
    end if;
    return false;
  end if;
  if r.timer is null then return false; end if;
  if public.arked_room_left_ms(r, r.turn) + v_grace >= 0 then return false; end if;
  perform public.arked_room_finish(p_code, case when r.seats = 2 then 1 - r.turn end, 'masa');
  return true;
end $$;

-- A room as its players see it. `me` is the caller's seat (null for a spectator). Player ids
-- are never sent. `left_ms`: each seat's time left at `server_now` (null without a timer).
create function public.arked_room_json(p_code text, p_player_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  r public.arked_rooms;
  v_players jsonb;
  v_me int;
begin
  select * into r from public.arked_rooms where code = p_code;
  if not found then
    raise exception 'Bilik tidak dijumpai' using errcode = 'P0002';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'seat', s.seat, 'nickname', s.nickname, 'user_type', s.user_type, 'campus', s.campus,
           'left_ms', case when r.timer is null then null else greatest(0, public.arked_room_left_ms(r, s.seat)) end,
           'rematch', s.rematch) order by s.seat), '[]'::jsonb)
  into v_players
  from public.arked_room_seats s where s.code = p_code;
  select s.seat into v_me from public.arked_room_seats s where s.code = p_code and s.player_id = p_player_id;
  -- Who starts: the picks themselves stay hidden until it is decided, only who has picked shows.
  if r.start is not null then
    r.start := r.start || jsonb_build_object('picked', (
      select coalesce(jsonb_agg(s.pick is not null order by s.seat), '[]'::jsonb)
      from public.arked_room_seats s where s.code = p_code));
  end if;
  return jsonb_build_object(
    'code', r.code, 'game', r.game, 'status', r.status, 'seats', r.seats, 'turn', r.turn, 'ply', r.ply,
    'state', r.state, 'moves', r.moves, 'options', r.options, 'timer', r.timer, 'quick', r.quick,
    'offer', r.offer, 'result', r.result, 'next_code', r.next_code, 'players', v_players, 'me', v_me,
    'start', r.start,
    'server_now', floor(extract(epoch from now()) * 1000)::bigint,
    'turn_started_at', case when r.turn_started_at is null then null else floor(extract(epoch from r.turn_started_at) * 1000)::bigint end);
end $$;

-- Every seat taken: the game starts, each clock full. Who moves first: seat 0, a seat at
-- random, or (osom, coin) open until the players pick (turn_started_at is then the pick's start).
create function public.arked_room_begin(p_code text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  r public.arked_rooms;
  v_kind text;
  v_turn int := 0;
  v_start jsonb;
begin
  select * into r from public.arked_rooms where code = p_code;
  v_kind := public.arked_room_start_kind(r.options);
  if v_kind = 'random' then
    v_turn := floor(random() * r.seats)::int;
    v_start := jsonb_build_object('kind', 'random', 'done', true, 'result', jsonb_build_object('seat', v_turn));
  elsif v_kind in ('osom', 'coin') then
    v_start := jsonb_build_object('kind', v_kind, 'done', false, 'rounds', '[]'::jsonb, 'result', null);
  end if;
  update public.arked_room_seats s
  set clock_ms = case when r.timer->>'kind' = 'clock' then (r.timer->>'base_s')::int * 1000 end, pick = null
  where s.code = p_code;
  update public.arked_rooms
  set status = 'playing', turn = v_turn, start = v_start, turn_started_at = now(), updated_at = now()
  where code = p_code;
end $$;

-- Puts the player in the lowest free seat of a waiting room (the room locked by the caller);
-- starts the game once every seat is taken. Returns the seat, or null when it is full.
create function public.arked_room_seat_player(p_code text, p_player_id uuid, p_nickname text, p_user_type text, p_campus text)
returns int language plpgsql volatile security definer set search_path = '' as $$
declare
  r public.arked_rooms;
  v_seat int;
begin
  select * into r from public.arked_rooms where code = p_code;
  select min(g) into v_seat
  from generate_series(0, r.seats - 1) g
  where not exists (select 1 from public.arked_room_seats s where s.code = p_code and s.seat = g);
  if v_seat is null then return null; end if;
  insert into public.arked_room_seats (code, seat, player_id, nickname, user_type, campus)
  values (p_code, v_seat, p_player_id, btrim(p_nickname), p_user_type, btrim(p_campus));
  if (select count(*) from public.arked_room_seats s where s.code = p_code) = r.seats then
    perform public.arked_room_begin(p_code);
  else
    update public.arked_rooms set updated_at = now() where code = p_code;
  end if;
  return v_seat;
end $$;

-- Makes a room with its maker in `p_seat` (null: a random seat). Tidies old rooms first.
create function public.arked_room_open(
  p_game text, p_player_id uuid, p_nickname text, p_user_type text, p_campus text,
  p_options jsonb, p_timer jsonb, p_seat int, p_seats int, p_quick boolean
)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare
  v_timer jsonb := public.arked_room_timer(p_timer);
  v_seats int := coalesce(p_seats, 2);
  v_seat int := p_seat;
  v_code text;
begin
  perform public.arked_room_check_player(p_player_id, p_nickname, p_user_type, p_campus);
  if not exists (select 1 from public.arked_games g where g.id = p_game) then
    raise exception 'Permainan tidak dikenali' using errcode = '22023';
  end if;
  if v_seats not between 2 and 8 or (v_seat is not null and v_seat not between 0 and v_seats - 1)
     or (p_options is not null and (jsonb_typeof(p_options) <> 'object' or char_length(p_options::text) > 1000)) then
    raise exception 'Data permainan tidak sah' using errcode = '22023';
  end if;
  perform public.arked_room_start_kind(p_options);
  if public.arked_room_start_kind(p_options) = 'coin' and v_seats <> 2 then
    raise exception 'Data permainan tidak sah' using errcode = '22023';
  end if;
  if (select count(*) from public.arked_rooms r where r.created_by = p_player_id and r.created_at > now() - interval '1 hour') >= 30 then
    raise exception 'Terlalu banyak bilik dibuat. Cuba lagi sebentar lagi.' using errcode = '54000';
  end if;
  -- Housekeeping, without a scheduler: rooms nobody came to, games left for a week, and after 30
  -- days the rows themselves (a few at a time).
  update public.arked_rooms set status = 'cancelled', updated_at = now()
  where (status = 'waiting' and updated_at < now() - interval '1 day')
     or (status = 'waiting' and quick and updated_at < now() - interval '10 minutes')
     or (status = 'playing' and updated_at < now() - interval '7 days');
  delete from public.arked_rooms where code in (
    select r.code from public.arked_rooms r where r.updated_at < now() - interval '30 days' limit 200);

  v_seat := coalesce(v_seat, floor(random() * v_seats)::int);
  v_code := public.arked_room_new_code();
  insert into public.arked_rooms (code, game, seats, options, timer, quick, quick_key, created_by)
  values (v_code, p_game, v_seats, coalesce(p_options, '{}'::jsonb), v_timer, coalesce(p_quick, false),
          case when p_quick then p_game || ':' || coalesce(v_timer::text, 'none') end, p_player_id);
  insert into public.arked_room_seats (code, seat, player_id, nickname, user_type, campus)
  values (v_code, v_seat, p_player_id, btrim(p_nickname), p_user_type, btrim(p_campus));
  return v_code;
end $$;

-- ---------------------------------------------------------------- for clients

-- A room to share by its code. p_seat: the maker's seat (null: random). Returns the room.
create function public.arked_room_create(
  p_game text, p_player_id uuid, p_nickname text, p_user_type text, p_campus text,
  p_options jsonb default '{}'::jsonb, p_timer jsonb default null, p_seat int default null, p_seats int default 2
)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  v_code text;
begin
  v_code := public.arked_room_open(p_game, p_player_id, p_nickname, p_user_type, p_campus, p_options, p_timer, p_seat, p_seats, false);
  return public.arked_room_json(v_code, p_player_id);
end $$;

-- Takes a free seat in a waiting room, or comes back to one's own seat. A full room, or one
-- that has started or ended, is watched (me: null).
create function public.arked_room_join(p_code text, p_player_id uuid, p_nickname text, p_user_type text, p_campus text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  r public.arked_rooms;
begin
  perform public.arked_room_check_player(p_player_id, p_nickname, p_user_type, p_campus);
  select * into r from public.arked_rooms where code = upper(btrim(p_code)) for update;
  if not found then
    raise exception 'Bilik tidak dijumpai' using errcode = 'P0002';
  end if;
  if r.status = 'waiting'
     and not exists (select 1 from public.arked_room_seats s where s.code = r.code and s.player_id = p_player_id) then
    if public.arked_room_seat_player(r.code, p_player_id, p_nickname, p_user_type, p_campus) is not null then
      perform public.arked_room_nudge(r.code);
    end if;
  elsif public.arked_room_timeout(r.code) then
    perform public.arked_room_nudge(r.code);
  end if;
  return public.arked_room_json(r.code, p_player_id);
end $$;

-- Quick match: takes a seat in the oldest open quick room for the same game and timer that
-- someone else is waiting in (heard from in the last 30 s), giving up one's own; otherwise opens
-- one (or keeps one's own open). Call again every few seconds while waiting: that keeps the room
-- fresh, and two players who opened rooms at the same moment meet on the next call.
-- Only a room older than one's own is joined, and one's own room is locked first: so of two
-- players waiting, only the newer one moves, each lock waits only on an older room (no
-- deadlock), and no one ends up in two games.
create function public.arked_room_quick(
  p_game text, p_timer jsonb, p_player_id uuid, p_nickname text, p_user_type text, p_campus text,
  p_options jsonb default '{}'::jsonb
)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  v_key text := p_game || ':' || coalesce(public.arked_room_timer(p_timer)::text, 'none');
  v_code text;
  v_mine text;
  v_mine_status text;
  v_mine_at timestamptz;
begin
  perform public.arked_room_check_player(p_player_id, p_nickname, p_user_type, p_campus);
  -- One's own quick room for this timer: still waiting, or just joined by someone (a game that
  -- has only started: its first move or none yet).
  select r.code, r.status, r.created_at into v_mine, v_mine_status, v_mine_at
  from public.arked_rooms r
  where r.quick and r.created_by = p_player_id and r.quick_key = v_key
    and (r.status = 'waiting' or (r.status = 'playing' and r.ply < 2 and r.created_at > now() - interval '10 minutes'))
  order by r.created_at desc limit 1
  for update;
  if v_mine_status = 'playing' then
    return public.arked_room_json(v_mine, p_player_id);
  end if;
  select r.code into v_code
  from public.arked_rooms r
  where r.quick and r.status = 'waiting' and r.game = p_game and r.quick_key = v_key
    and r.updated_at > now() - interval '30 seconds'
    and r.created_by <> p_player_id
    and (v_mine is null or (r.created_at, r.code) < (v_mine_at, v_mine))
  order by r.created_at
  limit 1
  for update skip locked;
  if v_code is not null then
    if v_mine is not null then
      update public.arked_rooms set status = 'cancelled', updated_at = now() where code = v_mine;
    end if;
    perform public.arked_room_seat_player(v_code, p_player_id, p_nickname, p_user_type, p_campus);
    perform public.arked_room_nudge(v_code);
    return public.arked_room_json(v_code, p_player_id);
  end if;
  if v_mine is not null then
    update public.arked_rooms set updated_at = now() where code = v_mine;
    return public.arked_room_json(v_mine, p_player_id);
  end if;
  update public.arked_rooms r set status = 'cancelled', updated_at = now()
  where r.quick and r.status = 'waiting' and r.created_by = p_player_id; -- one for another timer
  -- Only the start is taken from p_options: a quick room has no other settings.
  v_code := public.arked_room_open(p_game, p_player_id, p_nickname, p_user_type, p_campus,
    case when p_options ? 'start' then jsonb_build_object('start', p_options->'start') else '{}'::jsonb end,
    p_timer, null, 2, true);
  return public.arked_room_json(v_code, p_player_id);
end $$;

-- Leaves a room: a waiting one is called off; in a game it is resigning.
create function public.arked_room_leave(p_code text, p_player_id uuid)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  r public.arked_rooms;
  v_seat int;
begin
  select * into r from public.arked_rooms where code = p_code for update;
  if not found then
    raise exception 'Bilik tidak dijumpai' using errcode = 'P0002';
  end if;
  select s.seat into v_seat from public.arked_room_seats s where s.code = p_code and s.player_id = p_player_id;
  if v_seat is not null then
    if r.status = 'waiting' then
      update public.arked_rooms set status = 'cancelled', updated_at = now() where code = p_code;
      perform public.arked_room_nudge(p_code);
    elsif r.status = 'playing' and not public.arked_room_timeout(p_code) then
      perform public.arked_room_finish(p_code, case when r.seats = 2 then 1 - v_seat end, 'serah');
      perform public.arked_room_nudge(p_code);
    end if;
  end if;
  return public.arked_room_json(p_code, p_player_id);
end $$;

-- The room now. A clock that has run out finishes the game here, whoever asks.
create function public.arked_room_state(p_code text, p_player_id uuid)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
begin
  if exists (select 1 from public.arked_rooms r where r.code = p_code and r.status = 'playing'
             and (r.timer is not null or (r.start is not null and not (r.start->>'done')::boolean))) then
    perform 1 from public.arked_rooms where code = p_code for update;
    if public.arked_room_timeout(p_code) then
      perform public.arked_room_nudge(p_code);
    end if;
  end if;
  return public.arked_room_json(p_code, p_player_id);
end $$;

-- A move by the seat to move. p_ply: the room's ply after it (one more than now, else 40001).
-- p_move and p_state are the game's own (Catur: UCI and FEN). p_next_turn: the seat to move
-- next. p_result: { winner: seat | null, reason } when the move ends the game (the game decides,
-- e.g. a mate). A move after the time ran out is refused: the room is returned finished, with
-- "refused": "masa". p_grace_ms (0–60000): the next turn's time starts that much later, while
-- the move plays out on screen. Until who starts is decided (options.start), no one moves.
create function public.arked_room_move(
  p_code text, p_player_id uuid, p_ply int, p_move text, p_state text, p_next_turn int, p_result jsonb default null,
  p_grace_ms int default 0
)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  r public.arked_rooms;
  v_seat int;
  v_left int;
  v_winner int;
begin
  select * into r from public.arked_rooms where code = p_code for update;
  if not found then
    raise exception 'Bilik tidak dijumpai' using errcode = 'P0002';
  end if;
  select s.seat into v_seat from public.arked_room_seats s where s.code = p_code and s.player_id = p_player_id;
  if v_seat is null then
    raise exception 'Anda bukan pemain dalam bilik ini' using errcode = '55000';
  end if;
  if public.arked_room_timeout(p_code) then
    perform public.arked_room_nudge(p_code);
    return public.arked_room_json(p_code, p_player_id) || jsonb_build_object('refused', 'masa');
  end if;
  if r.status <> 'playing' then
    raise exception 'Permainan tidak berjalan' using errcode = '55000';
  end if;
  if r.start is not null and not (r.start->>'done')::boolean then
    raise exception 'Siapa mula belum ditentukan' using errcode = '55000';
  end if;
  if r.turn <> v_seat then
    raise exception 'Bukan giliran anda' using errcode = '55000';
  end if;
  if p_ply is distinct from r.ply + 1 then
    raise exception 'Kedudukan sudah berubah' using errcode = '40001';
  end if;
  if char_length(coalesce(p_move, '')) not between 1 and 64 or char_length(coalesce(p_state, '')) > 4000
     or p_next_turn is null or p_next_turn not between 0 and r.seats - 1
     or jsonb_array_length(r.moves) >= 2000 then
    raise exception 'Langkah tidak sah' using errcode = '22023';
  end if;
  if r.timer->>'kind' = 'clock' then
    v_left := public.arked_room_left_ms(r, v_seat::smallint);
    update public.arked_room_seats
    set clock_ms = least(86400000, greatest(0, v_left) + (r.timer->>'inc_s')::int * 1000)
    where code = p_code and seat = v_seat;
  end if;
  update public.arked_rooms
  set moves = moves || to_jsonb(p_move), state = coalesce(p_state, ''), ply = p_ply, turn = p_next_turn,
      turn_started_at = now() + make_interval(secs => least(60000, greatest(0, coalesce(p_grace_ms, 0))) / 1000.0),
      updated_at = now(),
      offer = case when offer is not null and (offer->>'by')::int = v_seat then offer end -- a move turns down a draw offered by the other side
  where code = p_code;
  if p_result is not null then
    v_winner := case when jsonb_typeof(p_result->'winner') = 'number' then (p_result->>'winner')::int end;
    if (v_winner is not null and v_winner not between 0 and r.seats - 1) or char_length(coalesce(p_result->>'reason', '')) not between 1 and 20 then
      raise exception 'Keputusan tidak sah' using errcode = '22023';
    end if;
    perform public.arked_room_finish(p_code, v_winner, p_result->>'reason');
  end if;
  perform public.arked_room_nudge(p_code);
  return public.arked_room_json(p_code, p_player_id);
end $$;

-- A seat's pick for who moves first: osom batu, gunting or kain (each seat); coin kepala or
-- bunga (seat 1 only). A pick can't be changed. Decides once every pick it needs is in.
create function public.arked_room_start(p_code text, p_player_id uuid, p_pick text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  r public.arked_rooms;
  v_seat int;
  v_had text;
begin
  select * into r from public.arked_rooms where code = p_code for update;
  if not found then
    raise exception 'Bilik tidak dijumpai' using errcode = 'P0002';
  end if;
  select s.seat, s.pick into v_seat, v_had from public.arked_room_seats s where s.code = p_code and s.player_id = p_player_id;
  if v_seat is null then
    raise exception 'Anda bukan pemain dalam bilik ini' using errcode = '55000';
  end if;
  perform public.arked_room_timeout(p_code); -- a pick that came too late was given already
  select * into r from public.arked_rooms where code = p_code;
  if r.status <> 'playing' or r.start is null or (r.start->>'done')::boolean then
    return public.arked_room_json(p_code, p_player_id); -- decided already (or nothing to decide)
  end if;
  select s.pick into v_had from public.arked_room_seats s where s.code = p_code and s.seat = v_seat;
  if r.start->>'kind' = 'osom' and p_pick not in ('batu', 'gunting', 'kain')
     or r.start->>'kind' = 'coin' and p_pick not in ('kepala', 'bunga') or p_pick is null then
    raise exception 'Pilihan tidak sah' using errcode = '22023';
  end if;
  if r.start->>'kind' = 'coin' and v_seat <> 1 then
    raise exception 'Lawan anda yang memilih' using errcode = '55000';
  end if;
  if v_had is not null then
    if v_had = p_pick then return public.arked_room_json(p_code, p_player_id); end if;
    raise exception 'Anda sudah memilih' using errcode = '55000';
  end if;
  update public.arked_room_seats set pick = p_pick where code = p_code and seat = v_seat;
  update public.arked_rooms set updated_at = now() where code = p_code;
  perform public.arked_room_decide(p_code);
  perform public.arked_room_nudge(p_code);
  return public.arked_room_json(p_code, p_player_id);
end $$;

-- What a seated player does besides moving: resign, offer_draw, accept (the other side's draw
-- offer), decline, claim_timeout (the seat to move ran out; also done by any read) and rematch
-- (when every seat has asked, a new room starts at once with the seats turned round one, and
-- the old room's next_code points to it).
create function public.arked_room_act(p_code text, p_player_id uuid, p_action text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  r public.arked_rooms;
  v_seat int;
  v_new text;
begin
  select * into r from public.arked_rooms where code = p_code for update;
  if not found then
    raise exception 'Bilik tidak dijumpai' using errcode = 'P0002';
  end if;
  select s.seat into v_seat from public.arked_room_seats s where s.code = p_code and s.player_id = p_player_id;
  if v_seat is null then
    raise exception 'Anda bukan pemain dalam bilik ini' using errcode = '55000';
  end if;
  if public.arked_room_timeout(p_code) then
    perform public.arked_room_nudge(p_code);
    return public.arked_room_json(p_code, p_player_id);
  end if;
  if p_action = 'claim_timeout' then
    return public.arked_room_json(p_code, p_player_id); -- not out of time (yet)
  end if;
  if p_action in ('resign', 'offer_draw', 'accept', 'decline') and r.status <> 'playing' then
    raise exception 'Permainan tidak berjalan' using errcode = '55000';
  end if;
  if p_action = 'resign' then
    perform public.arked_room_finish(p_code, case when r.seats = 2 then 1 - v_seat end, 'serah');
  elsif p_action = 'offer_draw' then
    if r.offer is not null then
      raise exception 'Tawaran sudah dibuat' using errcode = '55000';
    end if;
    update public.arked_rooms set offer = jsonb_build_object('kind', 'draw', 'by', v_seat), updated_at = now() where code = p_code;
  elsif p_action = 'accept' then
    if r.offer is null or r.offer->>'kind' <> 'draw' or (r.offer->>'by')::int = v_seat then
      raise exception 'Tiada tawaran seri' using errcode = '55000';
    end if;
    perform public.arked_room_finish(p_code, null, 'setuju');
  elsif p_action = 'decline' then
    update public.arked_rooms set offer = null, updated_at = now() where code = p_code;
  elsif p_action = 'rematch' then
    if r.status <> 'finished' or r.next_code is not null then
      return public.arked_room_json(p_code, p_player_id);
    end if;
    update public.arked_room_seats set rematch = true where code = p_code and seat = v_seat;
    update public.arked_rooms set updated_at = now() where code = p_code;
    if not exists (select 1 from public.arked_room_seats s where s.code = p_code and not s.rematch) then
      v_new := public.arked_room_new_code();
      insert into public.arked_rooms (code, game, seats, options, timer, created_by)
      values (v_new, r.game, r.seats, r.options, r.timer, p_player_id);
      insert into public.arked_room_seats (code, seat, player_id, nickname, user_type, campus)
      select v_new, (s.seat + 1) % r.seats, s.player_id, s.nickname, s.user_type, s.campus
      from public.arked_room_seats s where s.code = p_code;
      perform public.arked_room_begin(v_new);
      update public.arked_rooms set next_code = v_new where code = p_code;
    end if;
  else
    raise exception 'Tindakan tidak dikenali' using errcode = '22023';
  end if;
  perform public.arked_room_nudge(p_code);
  return public.arked_room_json(p_code, p_player_id);
end $$;

-- ---------------------------------------------------------------- access

revoke all on function public.arked_room_check_player(uuid, text, text, text) from public, anon, authenticated;
revoke all on function public.arked_room_timer(jsonb) from public, anon, authenticated;
revoke all on function public.arked_room_new_code() from public, anon, authenticated;
revoke all on function public.arked_room_nudge(text) from public, anon, authenticated;
revoke all on function public.arked_room_left_ms(public.arked_rooms, smallint) from public, anon, authenticated;
revoke all on function public.arked_room_finish(text, int, text) from public, anon, authenticated;
-- How busy a game's online play is, for its lobby: players in a game that moved in the last 15
-- minutes, and players searching (a quick-match room beating in the last 30 s), the caller's own
-- search left out. Counts only: no names, no codes.
create function public.arked_room_stats(p_game text, p_player_id uuid default null)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'playing', (select count(*) from public.arked_room_seats s
                join public.arked_rooms r on r.code = s.code
                where r.game = p_game and r.status = 'playing' and r.updated_at > now() - interval '15 minutes'),
    'searching', (select count(*) from public.arked_rooms r
                  where r.game = p_game and r.quick and r.status = 'waiting'
                    and r.updated_at > now() - interval '30 seconds'
                    and r.created_by is distinct from p_player_id));
$$;

revoke all on function public.arked_room_timeout(text) from public, anon, authenticated;
revoke all on function public.arked_room_json(text, uuid) from public, anon, authenticated;
revoke all on function public.arked_room_begin(text) from public, anon, authenticated;
revoke all on function public.arked_room_decide(text) from public, anon, authenticated;
revoke all on function public.arked_room_start_kind(jsonb) from public, anon, authenticated;
revoke all on function public.arked_room_seat_player(text, uuid, text, text, text) from public, anon, authenticated;
revoke all on function public.arked_room_open(text, uuid, text, text, text, jsonb, jsonb, int, int, boolean) from public, anon, authenticated;

revoke all on function public.arked_room_create(text, uuid, text, text, text, jsonb, jsonb, int, int) from public;
revoke all on function public.arked_room_join(text, uuid, text, text, text) from public;
revoke all on function public.arked_room_quick(text, jsonb, uuid, text, text, text, jsonb) from public;
revoke all on function public.arked_room_leave(text, uuid) from public;
revoke all on function public.arked_room_state(text, uuid) from public;
revoke all on function public.arked_room_move(text, uuid, int, text, text, int, jsonb, int) from public;
revoke all on function public.arked_room_act(text, uuid, text) from public;
grant execute on function public.arked_room_create(text, uuid, text, text, text, jsonb, jsonb, int, int) to anon, authenticated;
grant execute on function public.arked_room_join(text, uuid, text, text, text) to anon, authenticated;
grant execute on function public.arked_room_quick(text, jsonb, uuid, text, text, text, jsonb) to anon, authenticated;
grant execute on function public.arked_room_leave(text, uuid) to anon, authenticated;
grant execute on function public.arked_room_state(text, uuid) to anon, authenticated;
grant execute on function public.arked_room_move(text, uuid, int, text, text, int, jsonb, int) to anon, authenticated;
grant execute on function public.arked_room_act(text, uuid, text) to anon, authenticated;
revoke all on function public.arked_room_start(text, uuid, text) from public;
grant execute on function public.arked_room_start(text, uuid, text) to anon, authenticated;
revoke all on function public.arked_room_stats(text, uuid) from public;
grant execute on function public.arked_room_stats(text, uuid) to anon, authenticated;
