-- Exam season pass, early renewal, bring a friend, mock exam weekend. Safe to run twice.

-- ───────── season pass ─────────
-- One payment until the student's last exam. Its papers are one total for the whole time, not a monthly number.
alter table public.plans add column if not exists whole_period boolean not null default false;
alter table public.payments add column if not exists exam_date date;
insert into public.plans (id, name, tagline, audience, price_pkr, price_note, period_days, checks_per_month, lectures, photo_answers, members_notes, features, sort, active, deep_per_month, cap_pkr, whole_period)
values ('season', 'Exam season pass', 'One payment until your last exam.', 'student', 9900, 'until your last exam', 30, 500, true, true, true,
  array['500 papers, use them any time', '160 of them at Balanced or Deep', 'About 6 pages a paper', 'Handwriting, photos and PDFs', 'Mock exam weekend included', 'Mistake book and progress'], 4, true, 160, 4000, true)
on conflict (id) do nothing;
update public.plans set sort = 5 where id = 'academy';
update public.plans set features = array_append(features, 'Mock exam weekend included') where id = 'pro' and not 'Mock exam weekend included' = any (features);

-- ───────── bring a friend ─────────
alter table public.profiles add column if not exists invited_by uuid references public.profiles (id) on delete set null;
create index if not exists profiles_invited_by on public.profiles (invited_by) where invited_by is not null;

-- true when this student joined from a friend's link, or a friend joined from theirs. The friend's email must be confirmed.
create or replace function public.has_friend_bonus(p_student uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = p_student and invited_by is not null and email_ok)
      or exists (select 1 from public.profiles where invited_by = p_student and email_ok)
$$;
revoke all on function public.has_friend_bonus(uuid) from public, anon, authenticated;
grant execute on function public.has_friend_bonus(uuid) to service_role;

-- called by the sign-up function only
create or replace function public.set_inviter(p_student uuid, p_code text) returns boolean
language plpgsql security definer set search_path = public as $$
declare f uuid;
begin
  select id into f from public.profiles where code = upper(btrim(p_code)) and role = 'student' and status = 'active' and id <> p_student;
  if f is null then return false; end if;
  update public.profiles set invited_by = f where id = p_student and invited_by is null and created_at > now() - interval '1 day';
  if not found then return false; end if;
  insert into public.notifications (recipient_id, kind, title, body, link)
  values (f, 'class', 'Your friend joined', 'You both get 5% more papers once they confirm their email.', '/portal#billing');
  return true;
end $$;
revoke all on function public.set_inviter(uuid, text) from public, anon, authenticated;
grant execute on function public.set_inviter(uuid, text) to service_role;

-- ───────── what a student can do right now ─────────
-- A season pass whose papers are used up steps aside, so a monthly plan bought after it works at once.
-- 5% more papers for a friend, rounded up to a whole paper.
create or replace function public.entitlement(p_student uuid)
returns table (plan_id text, plan_name text, source text, teacher_id uuid, checks_limit int,
               max_marks int, lectures boolean, photo_answers boolean, members_notes boolean, ends_at timestamptz)
language sql stable security definer set search_path = public as $$
  with subs as (
    select p.*, s.starts_at, (select max(x.ends_at) from public.subscriptions x where x.student_id = p_student and x.plan_id = p.id and x.status = 'active') last_day,
      (p.whole_period and (select coalesce(sum(units), 0) from public.checks c where c.student_id = p_student and c.status <> 'failed' and not c.is_demo and c.created_at >= s.starts_at)
        >= ceil(p.checks_per_month * case when public.has_friend_bonus(p_student) then 1.05 else 1 end)) empty
    from public.subscriptions s join public.plans p on p.id = s.plan_id
    where s.student_id = p_student and s.status = 'active' and now() between s.starts_at and s.ends_at
  ), paid as (
    select id, name, 'plan'::text src, null::uuid tid, checks_per_month lim, max_marks_per_check mm, subs.lectures lec, subs.photo_answers ph, subs.members_notes mn, last_day e
    from subs order by empty, checks_per_month desc, last_day desc limit 1
  ), cls as (
    select 'academy'::text, coalesce(pl.name, 'Academy'), 'class'::text, t.id, t.checks_per_student,
           null::int, true, true, true, null::timestamptz
    from public.class_members cm join public.teachers t on t.id = cm.teacher_id
    left join public.plans pl on pl.id = 'academy'
    where cm.student_id = p_student and cm.status = 'active' and t.billing_status = 'active'
    order by t.checks_per_student desc limit 1
  ), fr as (
    select id, name, 'free'::text, null::uuid, checks_per_month, max_marks_per_check,
           plans.lectures, plans.photo_answers, plans.members_notes, null::timestamptz
    from public.plans where id = 'free'
  ), best as (
    select * from (select * from paid union all select * from cls union all select * from fr) x order by x.lim desc nulls last limit 1
  )
  select id, name, src, tid, ceil(lim * case when public.has_friend_bonus(p_student) then 1.05 else 1 end)::int, mm, lec, ph, mn, e from best
$$;
revoke all on function public.entitlement(uuid) from public, anon;
grant execute on function public.entitlement(uuid) to authenticated, service_role;

-- When the count of papers last started again. Season pass: the day it began. Monthly plan: every 30 days from the day it began.
-- Free and class accounts: the first of the month.
create or replace function public.papers_from(p_student uuid) returns timestamptz
language plpgsql stable security definer set search_path = public as $$
declare e record; st timestamptz; w boolean; d int;
begin
  select * into e from public.entitlement(p_student);
  if e.source is distinct from 'plan' then return date_trunc('month', now()); end if;
  select s.starts_at, p.whole_period, greatest(1, p.period_days) into st, w, d from public.subscriptions s join public.plans p on p.id = s.plan_id
    where s.student_id = p_student and s.plan_id = e.plan_id and s.status = 'active' and now() between s.starts_at and s.ends_at order by s.starts_at desc limit 1;
  if st is null then return date_trunc('month', now()); end if;
  return case when w then st else st + make_interval(days => d * floor(extract(epoch from now() - st) / 86400 / d)::int) end;
end $$;
revoke all on function public.papers_from(uuid) from public, anon, authenticated;
grant execute on function public.papers_from(uuid) to service_role;

create or replace function public.checks_used(p_student uuid) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(units), 0)::int from public.checks
  where student_id = p_student and status <> 'failed' and not is_demo and created_at >= public.papers_from(p_student)
$$;
revoke all on function public.checks_used(uuid) from public, anon;
grant execute on function public.checks_used(uuid) to authenticated, service_role;

create or replace function public.my_marking() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid(); e record; s public.settings; lim int; cap numeric; used int; spent numeric; x numeric;
begin
  select * into s from public.settings where id = 1;
  if me is null then return jsonb_build_object('on', s.marking_on); end if;
  select * into e from public.entitlement(me);
  x := case when public.has_friend_bonus(me) then 1.05 else 1 end;
  select ceil(deep_per_month * x), cap_pkr * x into lim, cap from public.plans where id = e.plan_id;
  select coalesce(sum(units) filter (where depth > 40 and status <> 'failed'), 0), coalesce(sum(cost_pkr), 0) into used, spent
    from public.checks where student_id = me and not is_demo and created_at >= public.papers_from(me);
  return jsonb_build_object('on', s.marking_on, 'deep_limit', coalesce(lim, 0), 'deep_used', used, 'deep_open', used < coalesce(lim, 0) and (cap is null or spent < cap));
end $$;
revoke all on function public.my_marking() from public;
grant execute on function public.my_marking() to anon, authenticated, service_role;

create or replace function public.my_account() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.profiles; e record; cls jsonb; w boolean;
begin
  select * into p from public.profiles where id = auth.uid();
  if p.id is null then return null; end if;
  select * into e from public.entitlement(p.id);
  select whole_period into w from public.plans where id = e.plan_id;
  select jsonb_agg(jsonb_build_object('teacher', t.display_name, 'slug', t.slug, 'joined', cm.joined_at))
    into cls from public.class_members cm join public.teachers t on t.id = cm.teacher_id
   where cm.student_id = p.id and cm.status = 'active';
  return jsonb_build_object(
    'id', p.id, 'code', p.code, 'role', p.role, 'name', p.full_name, 'email', p.email, 'phone', p.phone,
    'country', p.country, 'level', p.level, 'school', p.school, 'avatar', p.avatar_path,
    'plan', jsonb_build_object('id', e.plan_id, 'name', e.plan_name, 'source', e.source, 'ends_at', e.ends_at,
                               'checks_limit', e.checks_limit, 'max_marks', e.max_marks, 'lectures', e.lectures,
                               'photo_answers', e.photo_answers, 'whole_period', coalesce(w, false)),
    'checks_used', public.checks_used(p.id),
    'friends', (select count(*) from public.profiles f where f.invited_by = p.id and f.email_ok),
    'friend_bonus', public.has_friend_bonus(p.id),
    'classes', coalesce(cls, '[]'::jsonb),
    'pending_payments', (select count(*) from public.payments where student_id = p.id and status = 'pending'));
end $$;
revoke all on function public.my_account() from public, anon;
grant execute on function public.my_account() to authenticated;

-- ───────── approving a slip ─────────
-- Paying early never loses a day: the next month begins when this one ends. A season pass runs until the exam date on the slip.
create or replace function public.review_payment(p_id bigint, p_approve boolean, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare pay public.payments; pl public.plans; start_at timestamptz; end_at timestamptz;
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  select * into pay from public.payments where id = p_id for update;
  if pay.id is null then raise exception 'not found'; end if;
  if pay.status <> 'pending' then return jsonb_build_object('ok', false, 'reason', 'already ' || pay.status); end if;
  update public.payments set status = case when p_approve then 'approved' else 'rejected' end,
         reject_reason = case when p_approve then null else left(p_reason, 300) end,
         reviewed_by = auth.uid(), reviewed_at = now() where id = p_id;
  if p_approve and pay.kind = 'plan' then
    select * into pl from public.plans where id = pay.plan_id;
    if pl.whole_period then
      start_at := now();
      end_at := greatest(now() + interval '1 day', (coalesce(pay.exam_date, (now() + interval '150 days')::date) + 1)::timestamp at time zone 'Asia/Karachi');
    else
      select greatest(now(), coalesce(max(ends_at), now())) into start_at from public.subscriptions
        where student_id = pay.student_id and plan_id = pay.plan_id and status = 'active';
      end_at := start_at + make_interval(days => pl.period_days * pay.months);
    end if;
    insert into public.subscriptions (student_id, plan_id, starts_at, ends_at, payment_id)
    values (pay.student_id, pay.plan_id, start_at, end_at, pay.id);
    insert into public.notifications (recipient_id, kind, title, body, link)
    values (pay.student_id, 'payment', case when start_at > now() then pl.name || ' plan renewed' else pl.name || case when pl.whole_period then '' else ' plan' end || ' is active' end,
            'Payment confirmed. Active until ' || to_char((end_at - case when pl.whole_period then interval '1 hour' else interval '0' end) at time zone 'Asia/Karachi', 'DD Mon YYYY') || '.', '/portal');
  elsif p_approve and pay.kind = 'teacher_invoice' then
    update public.invoices set status = 'paid', payment_id = pay.id where id = pay.invoice_id;
    update public.teachers set billing_status = 'active' where id = pay.teacher_id
      and not exists (select 1 from public.invoices where teacher_id = pay.teacher_id and status = 'unpaid');
    insert into public.notifications (recipient_id, kind, title, body, link)
    values (pay.teacher_id, 'payment', 'Invoice paid', 'Thank you. Your class stays active.', '/#billing');
  elsif not p_approve then
    insert into public.notifications (recipient_id, kind, title, body, link)
    values (coalesce(pay.student_id, pay.teacher_id), 'payment', 'Payment slip not accepted',
            coalesce(p_reason, 'We could not match this slip. Please send it again or message us on WhatsApp.'), '/portal#billing');
  end if;
  insert into public.audit_log (actor_id, action, target, detail)
  values (auth.uid(), case when p_approve then 'payment.approve' else 'payment.reject' end, p_id::text, jsonb_build_object('reason', p_reason));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.review_payment(bigint, boolean, text) from public, anon;
grant execute on function public.review_payment(bigint, boolean, text) to authenticated;

-- ───────── mock exam weekend ─────────
alter table public.settings
  add column if not exists mock_open boolean not null default true,
  add column if not exists mock_date date not null default '2027-04-10',     -- the Saturday
  add column if not exists mock_price_pkr int not null default 750;
create table if not exists public.mock_entries (
  id         bigserial primary key,
  student_id uuid references public.profiles (id) on delete set null,
  name       text not null check (char_length(name) between 2 and 80),
  phone      text not null check (char_length(regexp_replace(phone, '\D', '', 'g')) between 7 and 15),
  email      text not null check (char_length(email) between 5 and 200),
  level      text not null check (level in ('O', 'A', 'IGCSE')),
  subjects   text[] not null check (cardinality(subjects) between 1 and 3),
  price_pkr  int not null default 0,
  status     text not null default 'unpaid' check (status in ('unpaid', 'paid', 'free', 'cancelled')),
  created_at timestamptz not null default now()
);
create index if not exists mock_entries_new on public.mock_entries (status, created_at desc);
alter table public.mock_entries enable row level security;
drop policy if exists mock_admin on public.mock_entries;
create policy mock_admin on public.mock_entries for all to authenticated using (public.is_admin()) with check (public.is_admin());
revoke all on public.mock_entries from anon, authenticated;
grant select, update, delete on public.mock_entries to authenticated;
grant all on public.mock_entries to service_role;
grant usage, select on sequence public.mock_entries_id_seq to service_role;

-- Anyone may book a seat. Free with Pro or the season pass, when signed in; everyone else pays the fee.
create or replace function public.book_mock(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); s public.settings; e record; fee int; subj text[]; who text := left(btrim(coalesce(p->>'name', '')), 80);
  ph text := left(btrim(coalesce(p->>'phone', '')), 24); em text := lower(left(btrim(coalesce(p->>'email', '')), 200)); lv text := p->>'level'; d text; old public.mock_entries; st text; new_id bigint;
begin
  select * into s from public.settings where id = 1;
  if not s.mock_open or s.mock_date <= (now() at time zone 'Asia/Karachi')::date then return jsonb_build_object('ok', false, 'reason', 'closed'); end if;
  d := regexp_replace(ph, '\D', '', 'g');
  if char_length(who) < 2 then return jsonb_build_object('ok', false, 'reason', 'name'); end if;
  if char_length(d) not between 10 and 15 then return jsonb_build_object('ok', false, 'reason', 'phone'); end if;
  if em !~ '^[^\s@]+@[^\s@]+\.[a-z]{2,24}$' then return jsonb_build_object('ok', false, 'reason', 'email'); end if;
  if lv is null or lv not in ('O', 'A', 'IGCSE') then return jsonb_build_object('ok', false, 'reason', 'level'); end if;
  select array_agg(distinct left(x, 60)) into subj from (select x from jsonb_array_elements_text(case when jsonb_typeof(p->'subjects') = 'array' then p->'subjects' else '[]' end) x where btrim(x) <> '' limit 3) a;
  if coalesce(cardinality(subj), 0) = 0 then return jsonb_build_object('ok', false, 'reason', 'subjects'); end if;
  if (select count(*) from public.mock_entries where created_at > now() - interval '10 minutes') >= 60 then return jsonb_build_object('ok', false, 'reason', 'busy'); end if;
  fee := s.mock_price_pkr; st := 'unpaid';
  if me is not null then
    select * into e from public.entitlement(me);
    if e.plan_id in ('pro', 'season') then fee := 0; st := 'free'; end if;
  end if;
  perform pg_advisory_xact_lock(hashtext('mock:' || right(d, 10)));
  select * into old from public.mock_entries where status <> 'cancelled' and (right(regexp_replace(phone, '\D', '', 'g'), 10) = right(d, 10) or (me is not null and student_id = me)) order by id desc limit 1;
  if old.id is not null then
    -- an upgrade to a free seat counts; nothing about the old booking is told to someone who only typed a number
    if st = 'free' and old.student_id is not distinct from me and old.status = 'unpaid' then update public.mock_entries set status = 'free', price_pkr = 0, subjects = subj where id = old.id; return jsonb_build_object('ok', true, 'id', old.id, 'price', 0, 'again', true); end if;
    if me is null or old.student_id is distinct from me then return jsonb_build_object('ok', true, 'id', old.id, 'price', fee); end if;
    return jsonb_build_object('ok', true, 'id', old.id, 'price', case when old.status = 'unpaid' then old.price_pkr else 0 end, 'again', true);
  end if;
  insert into public.mock_entries (student_id, name, phone, email, level, subjects, price_pkr, status) values (me, who, ph, em, lv, subj, fee, st) returning id into new_id;
  insert into public.notifications (recipient_id, kind, title, body, link)
  select id, 'payment', 'Mock exam booking: ' || who, array_to_string(subj, ', ') || case when fee > 0 then ', to pay Rs ' || fee else ', included in the plan' end, '/#mock' from public.profiles where role = 'admin' and status = 'active';
  return jsonb_build_object('ok', true, 'id', new_id, 'price', fee);
end $$;
revoke all on function public.book_mock(jsonb) from public;
grant execute on function public.book_mock(jsonb) to anon, authenticated;
