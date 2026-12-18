\set ON_ERROR_STOP 1
-- Scenario tests for rooms.sql: seats, turns, stale moves, draw offers, rematch, both kinds of
-- timer, quick match (only the newer of two waiting players moves), who starts (osom, coin,
-- random), the replay grace, stats, bans and access.
-- Run against a database that has arked.sql and rooms.sql, e.g. a throwaway local Postgres:
--   docker run -d --rm --name arked-pg -e POSTGRES_PASSWORD=pg -p 55432:5432 postgres:16-alpine
--   psql -h localhost -p 55432 -U postgres -c "create role anon; create role authenticated;"
--   psql ... -f supabase/arked.sql -f supabase/rooms.sql -f supabase/rooms.test.sql
-- Everything runs in one transaction that is rolled back, so it leaves nothing behind.
-- Passing prints "ALL ROOM TESTS PASSED" and "ACCESS OK"; a failure stops with FAILED or an error.
begin;
set client_min_messages = warning;
create or replace function pg_temp.expect_error(p_sql text, p_code text) returns void language plpgsql as $$
begin
  execute p_sql;
  raise exception 'expected % from: %', p_code, p_sql;
exception when others then
  if sqlstate <> p_code then raise exception 'expected % got % (%) from: %', p_code, sqlstate, sqlerrm, p_sql; end if;
end $$;
create or replace function pg_temp.ok(p boolean, what text) returns void language plpgsql as $$
begin if not coalesce(p, false) then raise exception 'FAILED: %', what; end if; end $$;

do $$
#variable_conflict use_variable
declare
  a uuid := '11111111-1111-1111-1111-111111111111';
  b uuid := '22222222-2222-2222-2222-222222222222';
  c uuid := '33333333-3333-3333-3333-333333333333';
  d uuid := '44444444-4444-4444-4444-444444444444';
  s jsonb; code text; code2 text; t jsonb := '{"kind":"clock","base_s":180,"inc_s":2}';
begin
  -- create and join
  s := public.arked_room_create('catur', a, 'Ali', 'pelajar', 'Shah Alam', '{"colour":"w"}', t, 0);
  code := s->>'code';
  perform pg_temp.ok(s->>'status' = 'waiting' and (s->>'me')::int = 0 and code ~ '^[A-HJ-NP-Z2-9]{6}$', 'created waiting, me 0');
  perform pg_temp.ok(not (s::text like '%1111-1111%'), 'player ids never sent');
  s := public.arked_room_join(code, b, 'Bala', 'staf', 'Arau');
  perform pg_temp.ok(s->>'status' = 'playing' and (s->>'me')::int = 1 and (s->>'turn')::int = 0, 'joined, playing');
  perform pg_temp.ok((s->'players'->0->>'left_ms')::int between 179000 and 180000, 'full clock');
  s := public.arked_room_join(code, c, 'Chong', 'awam', 'Bukan warga UiTM');
  perform pg_temp.ok(s->'me' = 'null'::jsonb, 'third is a spectator');
  s := public.arked_room_join(lower(code), a, 'Ali', 'pelajar', 'Shah Alam');
  perform pg_temp.ok((s->>'me')::int = 0, 'rejoin keeps seat');

  -- moves: turn, stale ply, clock increment
  perform pg_temp.expect_error(format('select public.arked_room_move(%L, %L, 1, %L, %L, 0)', code, b, 'e7e5', 'x'), '55000');
  perform pg_temp.expect_error(format('select public.arked_room_move(%L, %L, 1, %L, %L, 1)', code, c, 'e2e4', 'x'), '55000');
  s := public.arked_room_move(code, a, 1, 'e2e4', 'fen1', 1);
  perform pg_temp.ok((s->>'ply')::int = 1 and (s->>'turn')::int = 1 and s->'moves' = '["e2e4"]', 'move 1');
  perform pg_temp.ok((s->'players'->0->>'left_ms')::int between 181000 and 182000, 'increment added');
  perform pg_temp.expect_error(format('select public.arked_room_move(%L, %L, 1, %L, %L, 0)', code, b, 'e7e5', 'x'), '40001');
  perform pg_temp.expect_error(format('select public.arked_room_move(%L, %L, 2, %L, %L, 5)', code, b, 'e7e5', 'x'), '22023');

  -- draw offer, declined by a move, offered again, accepted
  s := public.arked_room_act(code, a, 'offer_draw');
  perform pg_temp.ok(s->'offer'->>'kind' = 'draw' and (s->'offer'->>'by')::int = 0, 'offer');
  perform pg_temp.expect_error(format('select public.arked_room_act(%L, %L, %L)', code, a, 'accept'), '55000');
  s := public.arked_room_move(code, b, 2, 'e7e5', 'fen2', 0);
  perform pg_temp.ok(s->'offer' = 'null'::jsonb, 'move declines offer');
  s := public.arked_room_act(code, b, 'offer_draw');
  s := public.arked_room_act(code, a, 'accept');
  perform pg_temp.ok(s->>'status' = 'finished' and s->'result' = '{"winner":null,"reason":"setuju"}', 'draw agreed');
  perform pg_temp.expect_error(format('select public.arked_room_move(%L, %L, 3, %L, %L, 1)', code, a, 'g1f3', 'x'), '55000');

  -- rematch: both ask, a new room with seats swapped, already playing
  s := public.arked_room_act(code, a, 'rematch');
  perform pg_temp.ok(s->'next_code' = 'null'::jsonb and (s->'players'->0->>'rematch')::boolean, 'one asked');
  s := public.arked_room_act(code, b, 'rematch');
  code2 := s->>'next_code';
  perform pg_temp.ok(code2 is not null, 'rematch made');
  s := public.arked_room_state(code2, a);
  perform pg_temp.ok(s->>'status' = 'playing' and (s->>'me')::int = 1, 'colours swapped, playing');

  -- timeouts: B (seat 0 now) has to move; their clock ran out 200 s ago
  update public.arked_rooms set turn_started_at = now() - interval '200 seconds' where arked_rooms.code = code2;
  s := public.arked_room_move(code2, b, 1, 'e2e4', 'x', 1);
  perform pg_temp.ok(s->>'refused' = 'masa' and s->>'status' = 'finished' and s->'result' = '{"winner":1,"reason":"masa"}', 'late move refused, loss on time');
  perform pg_temp.ok((s->'players'->0->>'left_ms')::int = 0, 'clock shows 0');

  -- any read finishes a room whose clock ran out
  s := public.arked_room_create('catur', a, 'Ali', 'pelajar', 'Shah Alam', '{}', '{"kind":"move","per_s":30}', 0);
  code := s->>'code';
  perform public.arked_room_join(code, b, 'Bala', 'staf', 'Arau');
  update public.arked_rooms set turn_started_at = now() - interval '29 seconds' where arked_rooms.code = code;
  s := public.arked_room_state(code, c);
  perform pg_temp.ok(s->>'status' = 'playing' and (s->'players'->0->>'left_ms')::int between 0 and 1000, 'per-move: 1 s left');
  s := public.arked_room_move(code, a, 1, 'e2e4', 'x', 1);
  perform pg_temp.ok((s->'players'->1->>'left_ms')::int = 30000 and (s->'players'->0->>'left_ms')::int = 30000, 'per-move timer resets');
  update public.arked_rooms set turn_started_at = now() - interval '40 seconds' where arked_rooms.code = code;
  s := public.arked_room_state(code, c);
  perform pg_temp.ok(s->'result' = '{"winner":0,"reason":"masa"}', 'read finishes on time');

  -- resign, leave
  s := public.arked_room_create('catur', a, 'Ali', 'pelajar', 'Shah Alam', '{}', t, null);
  code := s->>'code';
  perform pg_temp.ok((s->>'me')::int in (0, 1), 'random seat');
  s := public.arked_room_leave(code, a);
  perform pg_temp.ok(s->>'status' = 'cancelled', 'leaving a waiting room cancels it');
  s := public.arked_room_create('catur', a, 'Ali', 'pelajar', 'Shah Alam', '{}', t, 1);
  code := s->>'code';
  perform public.arked_room_join(code, b, 'Bala', 'staf', 'Arau');
  s := public.arked_room_act(code, a, 'resign');
  perform pg_temp.ok(s->'result' = '{"winner":0,"reason":"serah"}', 'resign: the other seat wins');

  -- quick match: same timer pairs, another timer doesn't, the newer joins the older
  s := public.arked_room_quick('catur', t, a, 'Ali', 'pelajar', 'Shah Alam');
  code := s->>'code';
  perform pg_temp.ok(s->>'status' = 'waiting' and (s->>'quick')::boolean, 'quick waits');
  s := public.arked_room_quick('catur', t, a, 'Ali', 'pelajar', 'Shah Alam');
  perform pg_temp.ok(s->>'code' = code, 'heartbeat keeps the same room');
  s := public.arked_room_quick('catur', '{"kind":"move","per_s":60}', b, 'Bala', 'staf', 'Arau');
  perform pg_temp.ok(s->>'code' <> code and s->>'status' = 'waiting', 'other timer: its own room');
  s := public.arked_room_quick('catur', t, c, 'Chong', 'awam', 'Bukan warga UiTM');
  perform pg_temp.ok(s->>'code' = code and s->>'status' = 'playing', 'same timer: paired');
  s := public.arked_room_quick('catur', t, a, 'Ali', 'pelajar', 'Shah Alam');
  perform pg_temp.ok(s->>'code' = code and s->>'status' = 'playing', 'the waiting one sees it started');
  -- two waiting at once: only the newer moves
  s := public.arked_room_quick('catur', '{"kind":"clock","base_s":300,"inc_s":3}', a, 'Ali', 'pelajar', 'Shah Alam');
  code := s->>'code';
  update public.arked_rooms set created_at = now() - interval '5 seconds' where arked_rooms.code = code;
  -- d opens its own (as if at the same moment, before seeing a's)
  insert into public.arked_rooms (code, game, timer, quick, quick_key, created_by)
  values ('DDDDDD', 'catur', '{"kind":"clock","base_s":300,"inc_s":3}', true, 'catur:{"kind": "clock", "inc_s": 3, "base_s": 300}', d);
  insert into public.arked_room_seats values ('DDDDDD', 0, d, 'Dina', 'alumni', 'Arau', null, false, now());
  perform pg_temp.ok((select quick_key from public.arked_rooms where arked_rooms.code = code) = (select quick_key from public.arked_rooms where arked_rooms.code = 'DDDDDD'), 'keys match');
  s := public.arked_room_quick('catur', '{"kind":"clock","base_s":300,"inc_s":3}', a, 'Ali', 'pelajar', 'Shah Alam');
  perform pg_temp.ok(s->>'code' = code and s->>'status' = 'waiting', 'older one stays');
  s := public.arked_room_quick('catur', '{"kind":"clock","base_s":300,"inc_s":3}', d, 'Dina', 'alumni', 'Arau');
  perform pg_temp.ok(s->>'code' = code and s->>'status' = 'playing', 'newer one joins the older');
  perform pg_temp.ok((select status from public.arked_rooms where arked_rooms.code = 'DDDDDD') = 'cancelled', 'and gives its own up');

  -- bad input and bans
  perform pg_temp.expect_error($q$select public.arked_room_create('catur', '11111111-1111-1111-1111-111111111111', 'Ali', 'pelajar', 'X', '{}', '{"kind":"clock","base_s":5}')$q$, '22023');
  perform pg_temp.expect_error($q$select public.arked_room_create('catur', '11111111-1111-1111-1111-111111111111', 'Ali', 'pelajar', 'X', '{}', '{"kind":"clock","base_s":"abc"}')$q$, '22023');
  perform pg_temp.expect_error($q$select public.arked_room_create('tiada', '11111111-1111-1111-1111-111111111111', 'Ali', 'pelajar', 'X')$q$, '22023');
  perform pg_temp.expect_error($q$select public.arked_room_create('catur', '11111111-1111-1111-1111-111111111111', '', 'pelajar', 'X')$q$, '22023');
  perform pg_temp.expect_error($q$select public.arked_room_state('ZZZZZZ', null)$q$, 'P0002');
  insert into public.arked_banned_ids (player_id) values (d);
  perform pg_temp.expect_error(format('select public.arked_room_quick(%L, null, %L, %L, %L, %L)', 'catur', d, 'Dina', 'alumni', 'Arau'), '42501');
  -- Stats: count players in live games and players searching, the caller's own search left out.
  delete from public.arked_room_seats; delete from public.arked_rooms;
  s := public.arked_room_quick('catur', t, a, 'Ali', 'pelajar', 'Shah Alam'); -- Ali searches
  perform pg_temp.ok((public.arked_room_stats('catur', b)->>'searching')::int = 1, 'stats: one searching, seen by another');
  perform pg_temp.ok((public.arked_room_stats('catur', a)->>'searching')::int = 0, 'stats: not counting oneself');
  perform pg_temp.ok((public.arked_room_stats('catur')->>'playing')::int = 0, 'stats: nobody playing yet');
  s := public.arked_room_quick('catur', t, b, 'Bala', 'pelajar', 'Arau'); -- Bala is paired with Ali
  perform pg_temp.ok((public.arked_room_stats('catur', c)->>'playing')::int = 2, 'stats: two playing');
  perform pg_temp.ok((public.arked_room_stats('catur', c)->>'searching')::int = 0, 'stats: nobody left searching');
  perform pg_temp.ok((public.arked_room_stats('tiada')->>'playing')::int = 0, 'stats: another game is apart');

  -- Who starts: osom. Hidden until both pick, a tie goes again, the winner moves first.
  delete from public.arked_room_seats; delete from public.arked_rooms;
  s := public.arked_room_create('congkak', a, 'Ali', 'pelajar', 'Shah Alam', '{"start":"osom"}', '{"kind":"move","per_s":30}', 0);
  code := s->>'code';
  s := public.arked_room_join(code, b, 'Bala', 'staf', 'Arau');
  perform pg_temp.ok(s->>'status' = 'playing' and s->'start'->>'kind' = 'osom' and not (s->'start'->>'done')::boolean, 'osom: open');
  perform pg_temp.ok(s->'start'->'picked' = '[false, false]', 'osom: nobody picked');
  perform pg_temp.expect_error(format('select public.arked_room_move(%L, %L, 1, %L, %L, 1)', code, a, '3', 'x'), '55000');
  perform pg_temp.expect_error(format('select public.arked_room_start(%L, %L, %L)', code, a, 'kepala'), '22023');
  perform pg_temp.expect_error(format('select public.arked_room_start(%L, %L, %L)', code, c, 'batu'), '55000');
  s := public.arked_room_start(code, a, 'batu');
  perform pg_temp.ok(s->'start'->'picked' = '[true, false]' and not (s::text like '%batu%'), 'osom: a pick stays hidden');
  perform pg_temp.ok((s->'players'->0->>'left_ms')::int = 30000, 'osom: no clock runs before it is decided');
  perform pg_temp.expect_error(format('select public.arked_room_start(%L, %L, %L)', code, a, 'kain'), '55000');
  s := public.arked_room_start(code, b, 'batu');
  perform pg_temp.ok(s->'start'->'rounds' = '[["batu", "batu"]]' and s->'start'->'picked' = '[false, false]'
                     and not (s->'start'->>'done')::boolean, 'osom: a tie, pick again');
  s := public.arked_room_start(code, b, 'kain');
  s := public.arked_room_start(code, a, 'gunting');
  perform pg_temp.ok((s->'start'->>'done')::boolean and s->'start'->'result'->'picks' = '["gunting", "kain"]'
                     and (s->'start'->'result'->>'seat')::int = 0 and (s->>'turn')::int = 0, 'osom: gunting beats kain, seat 0 starts');
  perform pg_temp.expect_error(format('select public.arked_room_move(%L, %L, 1, %L, %L, 0)', code, b, '9', 'x'), '55000');
  -- Replay grace: the next turn's time waits, capped at 60 s.
  s := public.arked_room_move(code, a, 1, '3', 'x', 1, null, 5000);
  perform pg_temp.ok((s->>'turn_started_at')::bigint - (s->>'server_now')::bigint = 5000, 'grace: the turn starts 5 s later');
  perform pg_temp.ok((s->'players'->1->>'left_ms')::int = 30000, 'grace: no time used during it');
  s := public.arked_room_move(code, b, 2, '9', 'x', 1, null, 999999);
  perform pg_temp.ok((s->>'turn_started_at')::bigint - (s->>'server_now')::bigint = 60000, 'grace: capped at 60 s');
  s := public.arked_room_move(code, b, 3, '10', 'x', 0); -- an extra turn kept seat 1's turn
  perform pg_temp.ok((s->>'turn')::int = 0 and (s->>'turn_started_at')::bigint = (s->>'server_now')::bigint, 'no grace: starts now');
  -- A seat that doesn't pick in time is given one; the room still starts.
  s := public.arked_room_create('congkak', a, 'Ali', 'pelajar', 'Shah Alam', '{"start":"osom"}', '{"kind":"move","per_s":30}', 0);
  code2 := s->>'code';
  s := public.arked_room_join(code2, b, 'Bala', 'staf', 'Arau');
  s := public.arked_room_start(code2, a, 'kain');
  update public.arked_rooms set turn_started_at = now() - interval '40 seconds' where arked_rooms.code = code2;
  update public.arked_room_seats set pick = 'kain' where arked_room_seats.code = code2 and seat = 0; -- keep a's pick (a tie can't be forced either way)
  s := public.arked_room_state(code2, a);
  perform pg_temp.ok(jsonb_array_length(s->'start'->'rounds') = 1 or (s->'start'->>'done')::boolean, 'osom: a late seat gets a pick at random');
  -- Who starts: coin. Only seat 1 calls; the toss decides.
  s := public.arked_room_create('congkak', a, 'Ali', 'pelajar', 'Shah Alam', '{"start":"coin"}', null, 0);
  code2 := s->>'code';
  s := public.arked_room_join(code2, b, 'Bala', 'staf', 'Arau');
  perform pg_temp.expect_error(format('select public.arked_room_start(%L, %L, %L)', code2, a, 'kepala'), '55000');
  perform pg_temp.expect_error(format('select public.arked_room_start(%L, %L, %L)', code2, b, 'batu'), '22023');
  s := public.arked_room_start(code2, b, 'kepala');
  perform pg_temp.ok((s->'start'->>'done')::boolean and s->'start'->'result'->>'call' = 'kepala'
                     and (s->>'turn')::int = case when s->'start'->'result'->>'toss' = 'kepala' then 1 else 0 end, 'coin: a right call starts');
  -- Who starts: random, decided as the game begins; an unknown kind is refused.
  for i in 1..20 loop
    s := public.arked_room_create('congkak', c, 'Chong', 'awam', 'Bukan warga UiTM', '{"start":"random"}', null, 0);
    s := public.arked_room_join(s->>'code', b, 'Bala', 'staf', 'Arau');
    perform pg_temp.ok((s->'start'->>'done')::boolean and (s->>'turn')::int = (s->'start'->'result'->>'seat')::int, 'random: decided at once');
  end loop;
  perform pg_temp.ok((select count(distinct turn) from public.arked_rooms where game = 'congkak' and start->>'kind' = 'random') = 2, 'random: either seat');
  perform pg_temp.expect_error($q$select public.arked_room_create('congkak', '11111111-1111-1111-1111-111111111111', 'Ali', 'pelajar', 'X', '{"start":"dadu"}')$q$, '22023');
  -- Quick match carries the start; a rematch decides it again.
  s := public.arked_room_quick('congkak', '{"kind":"move","per_s":30}', a, 'Ali', 'pelajar', 'Shah Alam', '{"start":"osom","x":1}');
  perform pg_temp.ok((select options from public.arked_rooms where arked_rooms.code = s->>'code') = '{"start":"osom"}', 'quick: only the start is kept');
  s := public.arked_room_quick('congkak', '{"kind":"move","per_s":30}', b, 'Bala', 'staf', 'Arau', '{"start":"osom"}');
  code2 := s->>'code';
  perform pg_temp.ok(s->>'status' = 'playing' and s->'start'->>'kind' = 'osom', 'quick: osom room');
  s := public.arked_room_act(code2, a, 'resign');
  s := public.arked_room_act(code2, a, 'rematch');
  s := public.arked_room_act(code2, b, 'rematch');
  s := public.arked_room_state(s->>'next_code', a);
  perform pg_temp.ok(s->>'status' = 'playing' and not (s->'start'->>'done')::boolean, 'rematch: a new osom');
  -- Catur's rooms (no start) are as before.
  s := public.arked_room_create('catur', a, 'Ali', 'pelajar', 'Shah Alam', '{}', null, 0);
  s := public.arked_room_join(s->>'code', b, 'Bala', 'staf', 'Arau');
  perform pg_temp.ok(s->'start' = 'null'::jsonb and (s->>'turn')::int = 0, 'seat0: as before');
  raise warning 'ALL ROOM TESTS PASSED';
end $$;

-- the public key can call the room functions, but not read the tables or the helpers
set local role anon;
select 'anon can call' as check, (public.arked_room_create('catur', gen_random_uuid(), 'Anon', 'awam', 'Bukan warga UiTM')->>'status') as status;
reset role;
do $$ begin
  set local role anon;
  begin perform * from public.arked_rooms; raise exception 'anon read the table'; exception when insufficient_privilege then null; end;
  begin perform public.arked_room_finish('AAAAAA', 0, 'x'); raise exception 'anon called a helper'; exception when insufficient_privilege then null; end;
  raise warning 'ACCESS OK';
end $$;
rollback;
