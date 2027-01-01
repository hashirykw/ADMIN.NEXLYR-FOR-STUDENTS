-- The free checker: anyone can send 3 papers without an account. Name, phone and email are asked with the first paper.
-- Visitors never touch these tables. Everything goes through the "free" edge function (service role). Safe to run twice.

create table if not exists public.guests (
  id          uuid primary key default gen_random_uuid(),
  token_hash  text not null unique,                       -- the browser keeps the token, we keep only its hash
  name        text not null check (char_length(name) between 2 and 80),
  phone       text not null check (char_length(phone) <= 24),
  email       text not null check (char_length(email) <= 200),
  email_key   text not null, phone_key text not null, device_key text,
  lat         numeric(5,2), lng numeric(5,2),             -- two decimals, about 1 km: an area, never an address
  area        text check (char_length(area) <= 80),
  located_at  timestamptz,
  lead_id     bigint references public.leads (id) on delete set null,
  created_at  timestamptz not null default now(),
  last_at     timestamptz not null default now()
);
create index if not exists guests_email on public.guests (email_key);
create index if not exists guests_phone on public.guests (phone_key);
create index if not exists guests_device on public.guests (device_key);
alter table public.guests enable row level security;
drop policy if exists guests_admin on public.guests;
create policy guests_admin on public.guests for select to authenticated using (public.is_admin());
revoke all on public.guests from anon, authenticated;
grant select on public.guests to authenticated;
grant all on public.guests to service_role;

-- a paper belongs to a student or to a guest, never both
alter table public.checks alter column student_id drop not null;
alter table public.checks add column if not exists guest_id uuid references public.guests (id) on delete cascade;
alter table public.checks drop constraint if exists checks_one_owner;
alter table public.checks add constraint checks_one_owner check ((student_id is null) <> (guest_id is null));
alter table public.checks drop constraint if exists checks_source_check;
alter table public.checks add constraint checks_source_check check (source in ('free', 'plan', 'class', 'guest'));
create index if not exists checks_guest on public.checks (guest_id, created_at desc) where guest_id is not null;

alter table public.settings
  add column if not exists guest_checks int not null default 3,          -- free papers for each person, once
  add column if not exists guest_daily_max int not null default 150;     -- all visitors together, in 24 hours: keeps the cost safe

-- papers already used by this person: the same email, number or browser counts as the same person
create or replace function public.guest_used(p_email_key text, p_phone_key text, p_device text) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.checks c join public.guests g on g.id = c.guest_id
  where c.status <> 'failed' and (g.email_key = p_email_key or g.phone_key = p_phone_key or g.device_key = p_device)
$$;

-- finds or makes the guest, checks the limit and files the paper, all under one lock so two quick taps can't pass it
create or replace function public.guest_send(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  s public.settings; g public.guests; used int; new_id uuid; lead bigint; sub record;
  ek text := public.email_key(p->>'email'); pk text := public.phone_key(p->>'phone'); dv text := nullif(p->>'device', '');
  d int := case when coalesce((p->>'depth')::int, 55) <= 40 then 30 else 55 end;       -- Quick or Balanced. Deep is for plans.
  mx int := coalesce((p->>'max_marks')::int, 0);
  ap text[] := array(select jsonb_array_elements_text(coalesce(p->'answer_paths', '[]'))); qp text[] := array(select jsonb_array_elements_text(coalesce(p->'question_paths', '[]')));
begin
  if mx not between 1 and 300 then return jsonb_build_object('ok', false, 'reason', 'max_marks'); end if;
  if btrim(coalesce(p->>'answer', '')) = '' and cardinality(ap) = 0 then return jsonb_build_object('ok', false, 'reason', 'answer'); end if;
  perform pg_advisory_xact_lock(hashtext('guest-send'));
  select * into s from public.settings where id = 1;
  if s.ai_paused or (s.marking_on and (select coalesce(sum(cost_pkr), 0) from public.checks where created_at >= date_trunc('month', now())) >= s.monthly_budget_pkr)
    then return jsonb_build_object('ok', false, 'reason', 'paused', 'message', s.pause_message); end if;
  used := public.guest_used(ek, pk, dv);
  if used >= s.guest_checks then return jsonb_build_object('ok', false, 'reason', 'quota', 'used', used, 'limit', s.guest_checks); end if;
  if (select count(*) from public.checks where guest_id is not null and created_at > now() - interval '24 hours') >= s.guest_daily_max then return jsonb_build_object('ok', false, 'reason', 'busy'); end if;

  select id, name, code, level into sub from public.subjects where level = p->>'level' and code = p->>'code' and active;
  if sub.id is null then return jsonb_build_object('ok', false, 'reason', 'subject'); end if;

  select * into g from public.guests where token_hash = p->>'token_hash';
  if g.id is null then
    insert into public.leads (who, name, phone, detail, page) values ('student', left(p->>'name', 80), left(p->>'phone', 24),
      left('Free checker: ' || case sub.level when 'A' then 'A Level ' else 'O Level ' end || sub.name || '. ' || (p->>'email'), 300), left(p->>'page', 120)) returning id into lead;
    insert into public.guests (id, token_hash, name, phone, email, email_key, phone_key, device_key, lead_id)
      values ((p->>'guest_id')::uuid, p->>'token_hash', left(p->>'name', 80), left(p->>'phone', 24), left(p->>'email', 200), ek, pk, dv, lead) returning * into g;
  else
    update public.guests set name = left(p->>'name', 80), phone = left(p->>'phone', 24), email = left(p->>'email', 200), email_key = ek, phone_key = pk, device_key = coalesce(dv, device_key), last_at = now() where id = g.id;
  end if;

  insert into public.checks (guest_id, subject_id, paper, question, question_paths, max_marks, mark_scheme, answer_text, answer_paths, source, status, depth, units)
  values (g.id, sub.id, 'Other / not sure', left(coalesce(p->>'question', ''), 20000), qp, mx, '', left(coalesce(p->>'answer', ''), 20000), ap, 'guest', 'received', d, 1) returning id into new_id;
  insert into public.notifications (recipient_id, kind, title, body, link)
    select id, 'report', case when s.marking_on then 'Free checker: new student' else 'A free paper to mark' end, left(p->>'name', 60) || ', ' || sub.name || ', out of ' || mx, '/#checks'
    from public.profiles where role = 'admin' and status = 'active' and (not s.marking_on or used = 0);
  return jsonb_build_object('ok', true, 'id', new_id, 'used', used + 1, 'limit', s.guest_checks, 'on', s.marking_on);
end $$;

-- the friendly box after about 20 minutes: details for someone who hasn't sent a paper, and the rough area if they share it
create or replace function public.guest_details(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare g public.guests; lead bigint; place text := nullif(left(btrim(coalesce(p->>'area', '')), 80), '');
begin
  select * into g from public.guests where token_hash = p->>'token_hash' for update;
  if g.id is null then
    if p->>'name' is null then return jsonb_build_object('ok', false, 'reason', 'guest'); end if;
    insert into public.leads (who, name, phone, detail, page) values ('student', left(p->>'name', 80), left(p->>'phone', 24), left('Asked on the site. ' || (p->>'email'), 300), left(p->>'page', 120)) returning id into lead;
    insert into public.guests (id, token_hash, name, phone, email, email_key, phone_key, device_key, lead_id)
      values ((p->>'guest_id')::uuid, p->>'token_hash', left(p->>'name', 80), left(p->>'phone', 24), left(p->>'email', 200), public.email_key(p->>'email'), public.phone_key(p->>'phone'), nullif(p->>'device', ''), lead) returning * into g;
  end if;
  if p->>'lat' is not null then
    update public.guests set lat = round((p->>'lat')::numeric, 2), lng = round((p->>'lng')::numeric, 2), area = place, located_at = now() where id = g.id;
    update public.leads set detail = left(regexp_replace(coalesce(detail, ''), ' Area: .*$', '') || ' Area: ' || coalesce(place, 'not in our list') || ' (' || round((p->>'lat')::numeric, 2) || ', ' || round((p->>'lng')::numeric, 2) || ')', 300) where id = g.lead_id;
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.guest_used(text, text, text), public.guest_send(jsonb), public.guest_details(jsonb) from public, anon, authenticated;
grant execute on function public.guest_used(text, text, text), public.guest_send(jsonb), public.guest_details(jsonb) to service_role;

-- a guest has no account, so no bell to ring: these three told the student without checking
create or replace function public.mark_paper(p_check uuid, p_marks numeric, p_comment text, p_missed text[] default '{}', p_improve text[] default '{}') returns void
language plpgsql security definer set search_path = public as $$
declare c public.checks;
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  select * into c from public.checks where id = p_check for update;
  if c.id is null then raise exception 'not found'; end if;
  if c.status in ('done', 'failed') then raise exception 'this paper is already closed'; end if;
  if p_marks is null or p_marks < 0 or p_marks > c.max_marks then raise exception 'marks out of range'; end if;
  update public.checks set status = 'done', marks_awarded = p_marks, model = null, done_at = now(), lease_until = null,
    report = jsonb_build_object('by', 'person', 'marks_awarded', p_marks, 'max_marks', max_marks, 'band', p_marks || ' of ' || max_marks || ' marks', 'general_comment', left(coalesce(p_comment, ''), 6000),
      'missed', to_jsonb(coalesce(p_missed, '{}')), 'improve', to_jsonb(coalesce(p_improve, '{}')), 'key_messages', '[]'::jsonb, 'criteria', '[]'::jsonb, 'annotations', '[]'::jsonb, 'credited', '[]'::jsonb, 'basic_errors', '[]'::jsonb, 'flags', '[]'::jsonb)
    where id = p_check;
  if c.student_id is not null then
    insert into public.notifications (recipient_id, kind, title, body, link) values (c.student_id, 'report', 'Your paper is marked', p_marks || ' / ' || c.max_marks, '/report?id=' || c.id);
  end if;
end $$;

create or replace function public.return_paper(p_check uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.checks;
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  update public.checks set status = 'failed', error = left(p_reason, 500), done_at = now(), lease_until = null where id = p_check and status not in ('done', 'failed') returning * into c;
  if c.id is null then raise exception 'this paper is already closed'; end if;
  if c.student_id is not null then
    insert into public.notifications (recipient_id, kind, title, body, link) values (c.student_id, 'report', 'Your paper came back unmarked', coalesce(left(p_reason, 200), '') || ' It was not counted.', '/check');
  end if;
end $$;

create or replace function public.review_check(p_check uuid, p_marks numeric, p_comment text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.checks;
begin
  select * into c from public.checks where id = p_check;
  if c.id is null then raise exception 'not found'; end if;
  if not (public.is_admin() or coalesce(public.teaches(c.student_id), false)) then raise exception 'not allowed'; end if;
  if p_marks < 0 or p_marks > c.max_marks then raise exception 'marks out of range'; end if;
  insert into public.check_reviews (check_id, reviewer_id, marks_awarded, comment) values (p_check, auth.uid(), p_marks, left(p_comment, 2000));
  if c.student_id is not null then
    insert into public.notifications (recipient_id, kind, title, body, link)
    values (c.student_id, 'review', 'Your teacher reviewed a check', 'Marked ' || p_marks || ' / ' || c.max_marks || coalesce(' — ' || left(p_comment, 120), ''), '/report?id=' || c.id);
  end if;
end $$;
