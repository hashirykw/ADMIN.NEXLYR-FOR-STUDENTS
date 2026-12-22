-- 009: confirmed emails, one free account per student, visitor counts, no public teacher price.

-- ───────── one student, one account ─────────
alter table public.profiles add column if not exists email_ok boolean not null default false;
update public.profiles set email_ok = true where role <> 'student';
create table public.signup_keys (
  user_id    uuid primary key references public.profiles (id) on delete cascade,
  email_key  text not null unique,             -- lower case, Gmail dots and +tags removed
  phone_key  text not null unique,             -- last 10 digits
  device_key text,                             -- random id this browser keeps. A website can't read an IMEI.
  created_at timestamptz not null default now()
);
create unique index signup_one_device on public.signup_keys (device_key) where device_key is not null;
create table public.email_codes (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  hash text not null, tries int not null default 0, expires_at timestamptz not null, sent_at timestamptz not null default now()
);
alter table public.signup_keys enable row level security; alter table public.email_codes enable row level security;
revoke all on public.signup_keys, public.email_codes from anon, authenticated;
grant all on public.signup_keys, public.email_codes to service_role;

create or replace function public.email_key(e text) returns text language sql immutable set search_path = '' as $$
  select case when split_part(lower(trim(e)), '@', 2) in ('gmail.com', 'googlemail.com')
    then replace(split_part(split_part(lower(trim(e)), '@', 1), '+', 1), '.', '') || '@gmail.com'
    else split_part(split_part(lower(trim(e)), '@', 1), '+', 1) || '@' || split_part(lower(trim(e)), '@', 2) end $$;
create or replace function public.phone_key(p text) returns text language sql immutable set search_path = '' as $$ select right(regexp_replace(coalesce(p, ''), '\D', '', 'g'), 10) $$;

-- which of the three is already taken, or null
create or replace function public.signup_taken(p_email text, p_phone text, p_device text) returns text
language sql stable security definer set search_path = public as $$
  select case when exists (select 1 from public.signup_keys where email_key = public.email_key(p_email)) then 'email_taken'
              when exists (select 1 from public.signup_keys where phone_key = public.phone_key(p_phone)) then 'phone_taken'
              when p_device is not null and exists (select 1 from public.signup_keys where device_key = p_device) then 'device_taken' end $$;
revoke all on function public.signup_taken(text, text, text) from public, anon, authenticated;
grant execute on function public.signup_taken(text, text, text) to service_role;

create or replace function public.signup_keys_for(p_email text, p_phone text) returns jsonb language sql stable set search_path = '' as $$ select jsonb_build_object('email', public.email_key(p_email), 'phone', public.phone_key(p_phone)) $$;
revoke all on function public.signup_keys_for(text, text) from public, anon, authenticated; grant execute on function public.signup_keys_for(text, text) to service_role;

-- the admin can confirm an email by hand, or free a device (a brother or sister on the same phone)
create or replace function public.admin_confirm_email(p_student uuid) returns void language plpgsql security definer set search_path = public as $$
begin if not public.is_admin() then raise exception 'admins only'; end if; update public.profiles set email_ok = true where id = p_student; end $$;
create or replace function public.admin_free_device(p_student uuid) returns void language plpgsql security definer set search_path = public as $$
begin if not public.is_admin() then raise exception 'admins only'; end if; update public.signup_keys set device_key = null where user_id = p_student; end $$;
create or replace function public.admin_unconfirmed() returns table (id uuid, has_device boolean) language plpgsql stable security definer set search_path = public as $$
begin if not public.is_admin() then raise exception 'admins only'; end if;
  return query select p.id, k.device_key is not null from public.profiles p left join public.signup_keys k on k.user_id = p.id where p.role = 'student' and not p.email_ok; end $$;
create or replace function public.email_ok() returns boolean language sql stable security definer set search_path = public as $$ select coalesce((select p.email_ok from public.profiles p where p.id = auth.uid()), false) $$;
revoke all on function public.admin_confirm_email(uuid), public.admin_free_device(uuid), public.admin_unconfirmed(), public.email_ok() from public, anon;
grant execute on function public.admin_confirm_email(uuid), public.admin_free_device(uuid), public.admin_unconfirmed(), public.email_ok() to authenticated, service_role;

create or replace function public.reserve_check(p_student uuid, p_subject integer, p_paper text, p_label text, p_question text, p_question_paths text[], p_max_marks integer, p_mark_scheme text, p_answer text, p_answer_paths text[], p_demo boolean)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare e record; used int; s public.settings; spent numeric; new_id uuid;
begin
  if p_demo then return jsonb_build_object('ok', false, 'reason', 'not_ready'); end if;
  perform pg_advisory_xact_lock(hashtext('check:' || p_student));
  if exists (select 1 from public.profiles where id = p_student and role = 'student' and not email_ok) then return jsonb_build_object('ok', false, 'reason', 'confirm_email'); end if;
  select * into s from public.settings where id = 1;
  if exists (select 1 from public.profiles where id = p_student and status <> 'active') then return jsonb_build_object('ok', false, 'reason', 'suspended'); end if;
  if s.ai_paused then return jsonb_build_object('ok', false, 'reason', 'paused', 'message', s.pause_message); end if;
  select coalesce(sum(cost_pkr), 0) into spent from public.checks where created_at >= date_trunc('month', now());
  if spent >= s.monthly_budget_pkr then return jsonb_build_object('ok', false, 'reason', 'paused', 'message', s.pause_message); end if;
  select * into e from public.entitlement(p_student);
  used := public.checks_used(p_student);
  if used >= e.checks_limit then return jsonb_build_object('ok', false, 'reason', 'quota', 'used', used, 'limit', e.checks_limit, 'plan', e.plan_name); end if;
  if e.max_marks is not null and p_max_marks > e.max_marks then return jsonb_build_object('ok', false, 'reason', 'too_long', 'max', e.max_marks, 'plan', e.plan_name); end if;
  if coalesce(array_length(p_answer_paths, 1), 0) + coalesce(array_length(p_question_paths, 1), 0) > 0 and not e.photo_answers then return jsonb_build_object('ok', false, 'reason', 'photos', 'plan', e.plan_name); end if;
  insert into public.checks (student_id, subject_id, paper, question_label, question, question_paths, max_marks, mark_scheme, answer_text, answer_paths, source, teacher_id, is_demo)
  values (p_student, p_subject, left(p_paper, 120), left(p_label, 40), left(p_question, 8000), coalesce(p_question_paths, '{}'), p_max_marks, left(p_mark_scheme, 8000), left(p_answer, 20000), coalesce(p_answer_paths, '{}'), e.source, e.teacher_id, false)
  returning id into new_id;
  return jsonb_build_object('ok', true, 'id', new_id, 'used', used + 1, 'limit', e.checks_limit, 'source', e.source, 'teacher_id', e.teacher_id);
end $function$;

-- ───────── visitors ─────────
create table public.visits (
  id bigserial primary key, at timestamptz not null default now(),
  sid text not null check (char_length(sid) <= 40),        -- one sitting
  vid text check (char_length(vid) <= 40),                 -- the same browser over time, only after "Accept"
  ev text not null default 'view' check (ev in ('view', 'start', 'signup', 'demo', 'whatsapp', 'check', 'plan')),
  path text not null check (char_length(path) <= 160), source text check (char_length(source) <= 60),
  device text check (device in ('phone', 'tablet', 'laptop')), country text check (char_length(country) <= 2), city text check (char_length(city) <= 60),
  secs int check (secs between 0 and 7200)
);
create index on public.visits (at desc); create index on public.visits (sid, at desc);
alter table public.visits enable row level security;
revoke all on public.visits from anon, authenticated; grant all on public.visits to service_role;
grant usage on sequence public.visits_id_seq to service_role;

create or replace function public.track(p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare s text := left(p->>'s', 40); pth text := left(split_part(coalesce(p->>'p', '/'), '?', 1), 160); n int;
begin
  if coalesce(char_length(s), 0) < 8 or pth !~ '^/' then return; end if;
  if p ? 'secs' then
    update public.visits set secs = least(7200, greatest(coalesce(secs, 0), coalesce((p->>'secs')::numeric, 0)::int))
     where id = (select id from public.visits where sid = s and path = pth and ev = 'view' and at > now() - interval '3 hours' order by at desc limit 1);
    return;
  end if;
  if coalesce(p->>'e', 'view') not in ('view', 'start', 'signup', 'demo', 'whatsapp', 'check', 'plan') then return; end if;
  select count(*) into n from public.visits where sid = s and at > now() - interval '1 hour'; if n >= 120 then return; end if;
  select count(*) into n from public.visits where at > now() - interval '1 minute'; if n >= 3000 then return; end if;
  insert into public.visits (sid, vid, ev, path, source, device, country, city) values (s, left(p->>'v', 40), coalesce(p->>'e', 'view'), pth, left(p->>'r', 60),
    case when p->>'d' in ('phone', 'tablet', 'laptop') then p->>'d' end, left(p->>'c', 2), left(p->>'y', 60));
  if random() < 0.002 then delete from public.visits where at < now() - interval '13 months'; end if;
exception when others then return;
end $$;
revoke all on function public.track(jsonb) from public; grant execute on function public.track(jsonb) to anon, authenticated, service_role;

create or replace function public.visit_stats(p_days int default 30) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d int := least(greatest(coalesce(p_days, 30), 1), 365); f timestamptz := date_trunc('day', now() at time zone 'Asia/Karachi') at time zone 'Asia/Karachi' - make_interval(days => d - 1); b timestamptz := f - make_interval(days => d);
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return jsonb_build_object(
    'live', (select count(distinct sid) from public.visits where at > now() - interval '5 minutes'),
    'visitors', (select count(distinct coalesce(vid, sid)) from public.visits where at >= f), 'visitors_before', (select count(distinct coalesce(vid, sid)) from public.visits where at >= b and at < f),
    'visits', (select count(distinct sid) from public.visits where at >= f), 'views', (select count(*) from public.visits where at >= f and ev = 'view'),
    'one_page', (select count(*) from (select sid from public.visits where at >= f and ev = 'view' group by sid having count(*) = 1) x),
    'secs', (select coalesce(round(avg(t)), 0) from (select sum(secs) t from public.visits where at >= f and secs is not null group by sid) x),
    'days', (select jsonb_agg(jsonb_build_object('d', g::date, 'n', (select count(distinct sid) from public.visits v where (v.at at time zone 'Asia/Karachi')::date = g::date and v.at >= f - interval '1 day')) order by g)
             from generate_series((f at time zone 'Asia/Karachi')::date, (now() at time zone 'Asia/Karachi')::date, '1 day') g),
    'pages', (select coalesce(jsonb_agg(x), '[]') from (select path k, count(*) n, round(avg(secs)) s from public.visits where at >= f and ev = 'view' group by 1 order by 2 desc limit 12) x),
    'sources', (select coalesce(jsonb_agg(x), '[]') from (select coalesce(source, 'Direct') k, count(distinct sid) n from public.visits where at >= f and ev = 'view' group by 1 order by 2 desc limit 8) x),
    'cities', (select coalesce(jsonb_agg(x), '[]') from (select concat_ws(', ', city, country) k, count(distinct sid) n from public.visits where at >= f and country is not null group by 1 order by 2 desc limit 8) x),
    'devices', (select coalesce(jsonb_agg(x), '[]') from (select coalesce(device, 'laptop') k, count(distinct sid) n from public.visits where at >= f group by 1 order by 2 desc) x),
    'steps', (select jsonb_build_object('visit', count(distinct sid), 'demo', count(distinct sid) filter (where ev = 'demo'), 'start', count(distinct sid) filter (where ev = 'start'), 'signup', count(distinct sid) filter (where ev = 'signup'), 'check', count(distinct sid) filter (where ev = 'check'), 'whatsapp', count(distinct sid) filter (where ev = 'whatsapp')) from public.visits where at >= f));
end $$;
revoke all on function public.visit_stats(int) from public, anon; grant execute on function public.visit_stats(int) to authenticated, service_role;

-- ───────── plans: no teacher price in public, and only what a student really gets ─────────
update public.plans set price_pkr = 0, price_note = 'contact us', features = '{"AI checks for your whole class","Notes, lectures and set work","Review and correct any AI mark","Class dashboard and progress"}' where id = 'academy';
update public.plans set features = array_replace(array_replace(array_replace(features, 'Every public note from every teacher', 'One-page notes for every subject'), 'Recorded lectures', 'Recorded lectures, as they are added'), 'Members-only notes', 'Members-only notes, as they are added');

-- ───────── subjects in the order students see them ─────────
update public.subjects s set sort = x.n from unnest(array['O4024','O5054','O2210','O5070','O1123','O2059','O2058','O3248','O7115','O7100','O7707','O2281','O2251','O5090','O4037','O2147','O2217','O2010','O2069','O5129','O4040','O5014','O3180','O3015',
  'A9709','A9702','A9618','A9701','A9093','A9488','A9686','A9609','A9706','A9708','A9699','A9700','A9990','A9231','A9489','A9696','A9695','A9084','A9626','A9239','A9607','A9395']) with ordinality x(k, n) where s.level || s.code = x.k;
