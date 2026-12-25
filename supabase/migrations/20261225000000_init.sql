-- Halfstub. What a venue would lose money or trust over is decided here, not in the app:
--   1. One ticket gets in once                       tears, primary key (ticket)
--   2. The same tear sent twice counts once          tears and clashes, unique (night, id), under the lock of the night
--   3. A second entry is kept and shown              clashes
--   4. Names are only for the doors of that night    doors, checked by every function
-- No table can be read or written from outside. Every way in is a function below.
-- An expected "no" is an answer, {"no": "..."}, and not an error, so that what was counted stays counted.

create schema if not exists private;
revoke all on schema private from public;

create domain private.key as text check (value ~ '^[0-9a-f]{32}$');

create table public.nights (
  id private.key primary key,
  title text not null check (char_length(title) between 1 and 60),
  venue text not null check (char_length(venue) between 1 and 60),
  starts_at timestamptz not null check (starts_at between '2020-01-01Z' and '2100-01-01Z'),
  roll text not null check (roll in ('red', 'green', 'yellow', 'violet')),
  owner uuid references auth.users (id) on delete set null,
  code bytea not null unique, -- only the SHA-256 of the door code is kept
  made_at timestamptz not null default now()
);
create index nights_of_owner on public.nights (owner);

create table public.tickets (
  id private.key primary key,
  night private.key not null references public.nights (id) on delete cascade,
  code text not null check (code ~ '^[2-9A-Z]{4,16}$'),
  guest text not null check (char_length(guest) between 1 and 80),
  seat text not null check (char_length(seat) <= 12),
  place integer not null,
  unique (night, code),
  unique (night, id)
);

create table public.doors (
  night private.key not null references public.nights (id) on delete cascade,
  member uuid not null references auth.users (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 20),
  primary key (night, member)
);
create index doors_of_member on public.doors (member);

create table public.tears (
  ticket private.key primary key, -- one ticket, one entry
  night private.key not null,
  id private.key not null,
  door text not null check (char_length(door) between 1 and 20),
  at timestamptz not null,
  alone boolean not null,
  came bigint generated always as identity,
  unique (night, id),
  foreign key (night, ticket) references public.tickets (night, id) on delete cascade
);
create index tears_of_ticket on public.tears (night, ticket);

create table public.clashes (
  night private.key not null,
  id private.key not null,
  ticket private.key not null references public.tears (ticket) on delete cascade,
  door text not null check (char_length(door) between 1 and 20),
  at timestamptz not null,
  alone boolean not null,
  came bigint generated always as identity,
  primary key (night, id)
);
create index clashes_of_ticket on public.clashes (ticket);

create table private.wrong_codes (
  member uuid not null references auth.users (id) on delete cascade,
  at timestamptz not null default now()
);
create index wrong_codes_of on private.wrong_codes (member, at);

-- A torn ticket stays as it is, whoever asks. Only removing the whole night takes it along.
create function private.never() returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception 'a tear is never changed';
end $$;
create trigger never_changed before update on public.tears for each row execute function private.never();
create trigger never_changed before update on public.clashes for each row execute function private.never();

-- Helpers ---------------------------------------------------------------------------------------

create function private.at(t timestamptz) returns text language sql stable set search_path = '' as
  $$ select to_char(t at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') $$;

-- Null when it is not a moment with a zone. "infinity" and years BC are valid in Postgres and useless here.
create function private.read_time(s jsonb) returns timestamptz language plpgsql stable set search_path = '' as $$
declare t timestamptz;
begin
  if jsonb_typeof(s) is distinct from 'string' or s #>> '{}' !~ '^\d{4}-\d\d-\d\d[T ]\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d(:?\d\d)?)$' then
    return null;
  end if;
  t := (s #>> '{}')::timestamptz;
  return case when t between '2020-01-01Z' and '2100-01-01Z' then t end;
exception when others then
  return null;
end $$;

-- A text of the right size, tidy at its ends, or null.
create function private.words(j jsonb, least_size int, most int) returns text language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(j) = 'string' and char_length(btrim(j #>> '{}')) between least_size and most
              then btrim(j #>> '{}') end $$;

create function private.is_key(j jsonb) returns boolean language sql immutable set search_path = '' as
  $$ select coalesce(jsonb_typeof(j) = 'string' and j #>> '{}' ~ '^[0-9a-f]{32}$', false) $$;

create function private.tidy_code(s text) returns text language sql immutable set search_path = '' as
  $$ select upper(regexp_replace(s, '[\s-]', '', 'g')) $$;

create function private.new_code() returns text language sql volatile set search_path = '' as $$
  select string_agg(substr('23456789ABCDEFGHJKMNPQRSTVWXYZ', 1 + get_byte(b, i) % 30, 1), '')
  from (select sha256(convert_to(gen_random_uuid()::text || gen_random_uuid()::text, 'UTF8')) as b) x, generate_series(0, 11) i $$;

create function private.is_door(n text) returns boolean language sql stable security definer set search_path = '' as
  $$ select exists (select 1 from public.doors d where d.night = n and d.member = auth.uid()) $$;

create function private.night(n text) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('id', x.id, 'title', x.title, 'venue', x.venue, 'startsAt', private.at(x.starts_at),
    'roll', x.roll, 'tickets', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'code', t.code, 'guest', t.guest, 'seat', t.seat) order by t.place)
      from public.tickets t where t.night = x.id), '[]'))
  from public.nights x where x.id = n $$;

create function private.tear(ticket text, id text, door text, at timestamptz, alone boolean) returns jsonb
  language sql stable set search_path = '' as
  $$ select jsonb_build_object('id', id, 'ticket', ticket, 'door', door, 'at', private.at(at), 'alone', alone) $$;

-- What the app may ask --------------------------------------------------------------------------

-- The nights this phone may open, the next ones first. Without tickets, only their number.
create function public.my_nights() returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'title', n.title, 'venue', n.venue,
      'startsAt', private.at(n.starts_at), 'roll', n.roll, 'mine', n.owner is not distinct from auth.uid(),
      'tickets', (select count(*) from public.tickets t where t.night = n.id),
      'in', (select count(*) from public.tears t where t.night = n.id)) order by n.starts_at desc), '[]')
  from public.nights n join public.doors d on d.night = n.id and d.member = auth.uid() $$;

-- One night with everything a door needs.
create function public.open_night(night_id text) returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_door(night_id) then return '{"no": "not_yours"}'; end if;
  return jsonb_build_object('night', private.night(night_id),
    'tears', coalesce((select jsonb_agg(private.tear(t.ticket, t.id, t.door, t.at, t.alone) order by t.came)
      from public.tears t where t.night = night_id), '[]'),
    'clashes', coalesce((select jsonb_agg(jsonb_build_object(
        'kept', private.tear(t.ticket, t.id, t.door, t.at, t.alone),
        'extra', private.tear(c.ticket, c.id, c.door, c.at, c.alone)) order by c.came)
      from public.clashes c join public.tears t on t.ticket = c.ticket where c.night = night_id), '[]'));
end $$;

-- Makes a night with all its tickets, or nothing. The phone chooses the ids, so asking again after a lost answer is safe.
create function public.make_night(night jsonb, door_name text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  code text := private.new_code();
  door text := private.words(to_jsonb(door_name), 1, 20);
  starts timestamptz := private.read_time(night -> 'startsAt');
  list jsonb := night -> 'tickets';
  roll text := night ->> 'roll';
begin
  if me is null then return '{"no": "sign_in"}'; end if;
  if door is null or starts is null or not private.is_key(night -> 'id')
     or private.words(night -> 'title', 1, 60) is null or private.words(night -> 'venue', 1, 60) is null
     or roll is null or roll not in ('red', 'green', 'yellow', 'violet') or jsonb_typeof(list) is distinct from 'array' then
    return '{"no": "broken"}';
  end if;
  if jsonb_array_length(list) not between 1 and 2000 then return '{"no": "too_many"}'; end if;
  if exists (select 1 from jsonb_array_elements(list) t where jsonb_typeof(t) <> 'object' or not private.is_key(t -> 'id')
      or private.words(t -> 'guest', 1, 80) is null or private.words(t -> 'seat', 0, 12) is null
      or coalesce(private.tidy_code(t ->> 'code') !~ '^[2-9A-Z]{4,16}$', true)) then
    return '{"no": "broken"}';
  end if;
  -- One phone makes its nights one after another, so the count below is right.
  perform pg_advisory_xact_lock(hashtextextended(me::text, 1));
  if exists (select 1 from public.nights n where n.id = night ->> 'id') then
    return '{"no": "exists"}';
  end if;
  if (select count(*) from public.nights n where n.owner = me) >= 100 then return '{"no": "too_many"}'; end if;
  begin
    insert into public.nights (id, title, venue, starts_at, roll, owner, code)
      values (night ->> 'id', btrim(night ->> 'title'), btrim(night ->> 'venue'), starts, roll, me, sha256(convert_to(code, 'UTF8')));
    insert into public.tickets (id, night, code, guest, seat, place)
      select t ->> 'id', night ->> 'id', private.tidy_code(t ->> 'code'), btrim(t ->> 'guest'), btrim(t ->> 'seat'), i
      from jsonb_array_elements(list) with ordinality as x (t, i);
  exception when unique_violation then
    return '{"no": "double"}';
  end;
  insert into public.doors (night, member, name) values (night ->> 'id', me, door);
  return jsonb_build_object('code', code);
end $$;

-- A new code for the doors. The old code stops working, and whoever used it has to come again.
create function public.new_door_code(night_id text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare fresh text := private.new_code();
begin
  update public.nights n set code = sha256(convert_to(fresh, 'UTF8')) where n.id = night_id and n.owner = auth.uid();
  if not found then return '{"no": "not_yours"}'; end if;
  delete from public.doors d where d.night = night_id and d.member <> auth.uid();
  return jsonb_build_object('code', fresh);
end $$;

-- Ten wrong codes in an hour, and this phone has to wait.
create function public.join_night(door_code text, door_name text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  door text := private.words(to_jsonb(door_name), 1, 20);
  found_night text;
begin
  if me is null then return '{"no": "sign_in"}'; end if;
  if door is null then return '{"no": "broken"}'; end if;
  -- Counted one after another. Otherwise a hundred tries at the same moment would all see "none yet".
  perform pg_advisory_xact_lock(hashtextextended(me::text, 2));
  if (select count(*) from private.wrong_codes w where w.member = me and w.at > now() - interval '1 hour') >= 10 then
    return '{"no": "wait"}';
  end if;
  select n.id into found_night from public.nights n
    where n.code = sha256(convert_to(private.tidy_code(left(coalesce(door_code, ''), 40)), 'UTF8')) for no key update;
  if found_night is null then
    delete from private.wrong_codes w where w.member = me and w.at < now() - interval '1 day';
    insert into private.wrong_codes (member) values (me);
    return '{"no": "code"}';
  end if;
  if (select count(*) from public.doors d where d.night = found_night and d.member <> me) >= 50 then
    return '{"no": "full"}';
  end if;
  insert into public.doors (night, member, name) values (found_night, me, door)
    on conflict (night, member) do update set name = excluded.name;
  return jsonb_build_object('night', found_night);
end $$;

-- Tears from a phone, oldest first: for each one torn, again, clash, stranger or broken.
-- "sent" is what the clock of the phone shows now, so a wrong clock does no harm.
create function public.put_tears(night_id text, list jsonb, sent text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  clock timestamptz := private.read_time(to_jsonb(sent));
  answers jsonb := '[]';
  t jsonb; said text; moment timestamptz; tear_id text; torn_ticket text; name text; kept text; old text;
begin
  if clock is null or jsonb_typeof(list) is distinct from 'array' or jsonb_array_length(list) > 500 then
    return '{"no": "broken"}';
  end if;
  -- The one lock of a night. First the lock, then every question.
  perform 1 from public.nights n where n.id = night_id for no key update;
  if not private.is_door(night_id) then return '{"no": "not_yours"}'; end if;
  for t in select value from jsonb_array_elements(list) with ordinality order by ordinality loop
    moment := private.read_time(t -> 'at');
    name := private.words(t -> 'door', 1, 20);
    if jsonb_typeof(t) <> 'object' or not private.is_key(t -> 'id') or not private.is_key(t -> 'ticket')
       or moment is null or name is null or jsonb_typeof(t -> 'alone') is distinct from 'boolean' then
      answers := answers || '"broken"'::jsonb;
      continue;
    end if;
    tear_id := t ->> 'id';
    torn_ticket := t ->> 'ticket';
    moment := least(greatest(moment + (now() - clock), '2020-01-01Z'), now());
    select x.ticket into old from (
      select a.ticket from public.tears a where a.night = night_id and a.id = tear_id
      union all select c.ticket from public.clashes c where c.night = night_id and c.id = tear_id) x;
    if found then
      said := case when old = torn_ticket then 'again' else 'stranger' end;
    elsif not exists (select 1 from public.tickets k where k.night = night_id and k.id = torn_ticket) then
      said := 'stranger';
    else
      select a.id into kept from public.tears a where a.ticket = torn_ticket;
      if found then
        insert into public.clashes (night, id, ticket, door, at, alone)
          values (night_id, tear_id, torn_ticket, name, moment, (t ->> 'alone')::boolean);
        said := 'clash';
      else
        insert into public.tears (ticket, night, id, door, at, alone)
          values (torn_ticket, night_id, tear_id, name, moment, (t ->> 'alone')::boolean);
        said := 'torn';
      end if;
    end if;
    answers := answers || to_jsonb(said);
  end loop;
  return jsonb_build_object('answers', answers);
end $$;

-- What came after the last time this phone asked. All writers of a night wait for its lock, so the numbers
-- arrive in order and none can slip in behind one that was already read.
create function public.news(night_id text, tears_after bigint, clashes_after bigint) returns jsonb
  language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_door(night_id) then return '{"no": "not_yours"}'; end if;
  return jsonb_build_object(
    'tears', coalesce((select jsonb_agg(private.tear(t.ticket, t.id, t.door, t.at, t.alone) order by t.came)
      from public.tears t where t.night = night_id and t.came > tears_after), '[]'),
    'clashes', coalesce((select jsonb_agg(jsonb_build_object(
        'kept', private.tear(t.ticket, t.id, t.door, t.at, t.alone),
        'extra', private.tear(c.ticket, c.id, c.door, c.at, c.alone)) order by c.came)
      from public.clashes c join public.tears t on t.ticket = c.ticket
      where c.night = night_id and c.came > clashes_after), '[]'),
    'tearsAt', coalesce((select max(t.came) from public.tears t where t.night = night_id), 0),
    'clashesAt', coalesce((select max(c.came) from public.clashes c where c.night = night_id), 0));
end $$;

-- Guests' names should not stay for ever. The organiser removes the night, and everything goes with it.
create function public.remove_night(night_id text) returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  delete from public.nights n where n.id = night_id and n.owner = auth.uid();
  return case when found then '{}'::jsonb else '{"no": "not_yours"}'::jsonb end;
end $$;

-- Rights ----------------------------------------------------------------------------------------

do $$ declare t text; begin
  foreach t in array array['nights', 'tickets', 'doors', 'tears', 'clashes'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
  end loop;
end $$;
alter table private.wrong_codes enable row level security;

revoke all on all functions in schema public, private from public, anon, authenticated;
grant execute on function public.my_nights(), public.open_night(text), public.make_night(jsonb, text), public.new_door_code(text),
  public.join_night(text, text), public.put_tears(text, jsonb, text), public.news(text, bigint, bigint), public.remove_night(text) to authenticated;

-- Whatever comes later starts closed. The built-in right of "public" only goes without "in schema".
alter default privileges revoke execute on functions from public;
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on functions from anon, authenticated;
