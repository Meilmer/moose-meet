-- Moose Meet database. Paste all of this into Supabase > SQL Editor and press Run. Safe to run again.
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.polls (
  id text primary key,
  body jsonb not null,
  edit_hash text not null,
  created_at timestamptz not null default now()
);
create table if not exists public.responses (
  poll_id text not null references public.polls(id) on delete cascade,
  name_key text not null,
  name text not null,
  pass_hash text,
  token text not null,
  runs jsonb not null default '[]',
  updated_at timestamptz not null default now(),
  primary key (poll_id, name_key)
);

-- Nobody can read or write the tables directly. The page only uses the functions below.
alter table public.polls enable row level security;
alter table public.responses enable row level security;
revoke all on public.polls, public.responses from anon, authenticated;

create or replace function public.mm_random(n int) returns text language sql volatile set search_path = '' as $$
  select translate(encode(extensions.gen_random_bytes(n), 'base64'), '+/=', '-_') $$;

create or replace function public.mm_check_poll(b jsonb) returns jsonb language plpgsql immutable set search_path = '' as $$
begin
  if b is null or jsonb_typeof(b) <> 'object' or length(b::text) > 4000
    or coalesce(length(trim(b->>'title')), 0) not between 1 and 80
    or coalesce(b->>'mode', '') not in ('week', 'dates')
    or coalesce(jsonb_typeof(b->'days'), '') <> 'array' or jsonb_array_length(b->'days') not between 1 and 14
    or coalesce((b->>'step')::int, 0) not in (15, 30, 60)
    or coalesce((b->>'from')::int, -1) not between 0 and 1425
    or coalesce((b->>'to')::int, 0) not between (b->>'from')::int + 15 and 1440
    or coalesce(length(b->>'tz'), 0) not between 1 and 60
  then raise exception 'bad poll'; end if;
  return jsonb_build_object('title', trim(b->>'title'), 'mode', b->'mode', 'days', b->'days', 'from', b->'from', 'to', b->'to', 'step', b->'step', 'tz', b->'tz');
end $$;

create or replace function public.create_poll(b jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_id text := public.mm_random(9); v_key text := public.mm_random(18);
begin
  insert into public.polls(id, body, edit_hash) values (v_id, public.mm_check_poll(b), encode(extensions.digest(v_key, 'sha256'), 'hex'));
  return jsonb_build_object('id', v_id, 'key', v_key);
end $$;

create or replace function public.get_poll(pid text) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('poll', p.body, 'people', coalesce((
    select jsonb_agg(jsonb_build_object('id', r.name_key, 'name', r.name, 'runs', r.runs) order by r.name_key)
    from public.responses r where r.poll_id = p.id and r.runs <> '[]'::jsonb), '[]'::jsonb))
  from public.polls p where p.id = pid $$;

create or replace function public.update_poll(pid text, k text, b jsonb) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  update public.polls set body = public.mm_check_poll(b) where id = pid and edit_hash = encode(extensions.digest(k, 'sha256'), 'hex');
  return found;
end $$;

create or replace function public.remove_person(pid text, k text, person text) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.polls where id = pid and edit_hash = encode(extensions.digest(k, 'sha256'), 'hex')) then return false; end if;
  delete from public.responses where poll_id = pid and name_key = person;
  return found;
end $$;

-- A new name starts an empty answer. A known name returns that answer, if the password matches.
create or replace function public.sign_in(pid text, person text, pass text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_name text := trim(person); r public.responses;
begin
  if coalesce(length(v_name), 0) not between 1 and 40 or coalesce(length(pass), 0) > 72 then raise exception 'bad name'; end if;
  perform 1 from public.polls where id = pid for update;
  if not found then raise exception 'no poll'; end if;
  select * into r from public.responses where poll_id = pid and name_key = lower(v_name);
  if not found then
    if (select count(*) from public.responses where poll_id = pid) >= 300 then raise exception 'poll full'; end if;
    insert into public.responses(poll_id, name_key, name, pass_hash, token)
      values (pid, lower(v_name), v_name, case when coalesce(pass, '') <> '' then extensions.crypt(pass, extensions.gen_salt('bf', 8)) end, public.mm_random(18))
      returning * into r;
  elsif r.pass_hash is not null and r.pass_hash <> extensions.crypt(coalesce(pass, ''), r.pass_hash) then
    return jsonb_build_object('ok', false);
  end if;
  return jsonb_build_object('ok', true, 'name', r.name, 'token', r.token, 'runs', r.runs);
end $$;

create or replace function public.resume(pid text, tok text) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('name', name, 'runs', runs) from public.responses where poll_id = pid and token = tok $$;

create or replace function public.save_times(pid text, tok text, times jsonb) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if times is null or jsonb_typeof(times) <> 'array' or length(times::text) > 60000 then raise exception 'bad times'; end if;
  update public.responses set runs = times, updated_at = now() where poll_id = pid and token = tok;
  return found;
end $$;

revoke execute on function public.mm_random(int), public.mm_check_poll(jsonb), public.create_poll(jsonb), public.get_poll(text), public.update_poll(text,text,jsonb),
  public.remove_person(text,text,text), public.sign_in(text,text,text), public.resume(text,text), public.save_times(text,text,jsonb) from public, anon, authenticated;
grant execute on function public.create_poll(jsonb), public.get_poll(text), public.update_poll(text,text,jsonb),
  public.remove_person(text,text,text), public.sign_in(text,text,text), public.resume(text,text), public.save_times(text,text,jsonb) to anon, authenticated;
