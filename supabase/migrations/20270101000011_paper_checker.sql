-- Paper checker: students send papers one after another, each at a marking depth. Papers land in the admin panel.
-- With settings.marking_on = false a person marks them there. With it on, the api function marks them.
-- Safe to run twice.

-- ───────── papers ─────────
alter table public.checks drop constraint if exists checks_status_check;
alter table public.checks add constraint checks_status_check check (status in ('queued', 'received', 'marking', 'checking', 'done', 'failed'));
alter table public.checks
  add column if not exists depth int not null default 40,
  add column if not exists units int not null default 1,        -- a long paper counts as more than one
  add column if not exists task text,
  add column if not exists batch_id text,
  add column if not exists tries int not null default 0,
  add column if not exists lease_until timestamptz,             -- one worker at a time
  add column if not exists started_at timestamptz,              -- first try by the checking model
  add column if not exists done_at timestamptz;
alter table public.checks drop constraint if exists checks_depth_check;
alter table public.checks add constraint checks_depth_check check (depth between 1 and 100 and units between 1 and 20);
create index if not exists checks_waiting on public.checks (created_at) where status in ('received', 'marking', 'checking');

-- ───────── plans ─────────
alter table public.plans
  add column if not exists deep_per_month int not null default 0,   -- papers at Balanced or Deep, inside checks_per_month
  add column if not exists cap_pkr int;                              -- most we spend on one student in a month (never shown)
update public.plans set deep_per_month = 0, tagline = 'Try it on a few answers.',
  features = array['3 papers checked a month', 'Quick marking', 'Typed answers', 'One-page notes for every subject', 'Examiner-style report'] where id = 'free';
update public.plans set price_pkr = 2500, checks_per_month = 80, deep_per_month = 25, cap_pkr = 600, tagline = 'For steady weekly practice.',
  features = array['Up to 80 papers checked a month', 'About 6 pages a paper', '25 of them at Balanced or Deep', 'Handwriting, photos and PDFs', 'Mistake book and progress', 'Recorded lectures and members-only notes, as they are added'] where id = 'student';
update public.plans set price_pkr = 5000, checks_per_month = 180, deep_per_month = 60, cap_pkr = 1400, tagline = 'For exam season and full papers.',
  features = array['Up to 180 papers checked a month', '125% more papers than Student', '60 of them at Balanced or Deep', 'Handwriting, photos and PDFs', 'Mistake book and progress', 'Recorded lectures and members-only notes, as they are added'] where id = 'pro';
update public.plans set deep_per_month = 10, cap_pkr = 300,
  features = array['Papers checked for your whole class', 'Notes, lectures and set work', 'Review and correct any mark', 'Class dashboard and progress'] where id = 'academy';

-- ───────── settings ─────────
alter table public.settings
  add column if not exists marking_on boolean not null default false,
  add column if not exists batch_wait_min int not null default 12;   -- after this, a slow batch is stopped and the paper is marked directly
alter table public.settings alter column main_in_usd_mtok set default 2, alter column main_out_usd_mtok set default 10,
  alter column light_in_usd_mtok set default 0.1, alter column light_out_usd_mtok set default 0.5;
update public.settings set main_in_usd_mtok = 2, main_out_usd_mtok = 10, light_in_usd_mtok = 0.1, light_out_usd_mtok = 0.5
  where id = 1 and main_in_usd_mtok = 3 and main_out_usd_mtok = 15;
update public.settings set pause_message = 'Paper checking is paused for a short while. Your papers are safe. Try again soon.' where id = 1 and pause_message like 'The AI checker%';

-- ───────── limits ─────────
create or replace function public.checks_used(p_student uuid) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(units), 0)::int from public.checks
  where student_id = p_student and status <> 'failed' and not is_demo and created_at >= date_trunc('month', now())
$$;
revoke all on function public.checks_used(uuid) from public, anon;
grant execute on function public.checks_used(uuid) to authenticated, service_role;

create or replace function public.my_marking() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid(); e record; s public.settings; lim int; cap int; used int; spent numeric;
begin
  select * into s from public.settings where id = 1;
  if me is null then return jsonb_build_object('on', s.marking_on); end if;
  select * into e from public.entitlement(me);
  select deep_per_month, cap_pkr into lim, cap from public.plans where id = e.plan_id;
  select coalesce(sum(units) filter (where depth > 40 and status <> 'failed'), 0), coalesce(sum(cost_pkr), 0) into used, spent
    from public.checks where student_id = me and not is_demo and created_at >= date_trunc('month', now());
  return jsonb_build_object('on', s.marking_on, 'deep_limit', coalesce(lim, 0), 'deep_used', used, 'deep_open', used < coalesce(lim, 0) and (cap is null or spent < cap));
end $$;
revoke all on function public.my_marking() from public;
grant execute on function public.my_marking() to anon, authenticated, service_role;

-- ───────── sending a paper ─────────
create or replace function public.send_paper(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid(); e record; s public.settings; m jsonb; used int; new_id uuid; who text;
  d int := least(100, greatest(1, coalesce((p->>'depth')::int, 40)));
  mx int := coalesce((p->>'max_marks')::int, 0);
  ans text := left(coalesce(p->>'answer', ''), 300000); que text := left(coalesce(p->>'question', ''), 300000);
  ap text[]; qp text[]; n int; pages int := least(200, greatest(0, coalesce((p->>'pages')::int, 0)));
begin
  if me is null then return jsonb_build_object('ok', false, 'reason', 'signin'); end if;
  if mx not between 1 and 300 then return jsonb_build_object('ok', false, 'reason', 'max_marks'); end if;
  select coalesce(array_agg(x), '{}') into ap from (select x from jsonb_array_elements_text(coalesce(p->'answer_paths', '[]')) x where x like me::text || '/%' limit 20) a;
  select coalesce(array_agg(x), '{}') into qp from (select x from jsonb_array_elements_text(coalesce(p->'question_paths', '[]')) x where x like me::text || '/%' limit 20) a;
  if btrim(ans) = '' and cardinality(ap) = 0 then return jsonb_build_object('ok', false, 'reason', 'answer'); end if;
  if btrim(que) = '' and cardinality(qp) = 0 then return jsonb_build_object('ok', false, 'reason', 'question'); end if;

  perform pg_advisory_xact_lock(hashtext('check:' || me));
  select full_name into who from public.profiles where id = me and status = 'active';
  if not found then return jsonb_build_object('ok', false, 'reason', 'suspended'); end if;
  if exists (select 1 from public.profiles where id = me and role = 'student' and not email_ok) then return jsonb_build_object('ok', false, 'reason', 'confirm_email'); end if;
  if (select count(*) from public.checks where student_id = me and created_at > now() - interval '1 minute') >= 6 then return jsonb_build_object('ok', false, 'reason', 'slow_down'); end if;
  select * into s from public.settings where id = 1;
  if s.ai_paused or (s.marking_on and (select coalesce(sum(cost_pkr), 0) from public.checks where created_at >= date_trunc('month', now())) >= s.monthly_budget_pkr)
    then return jsonb_build_object('ok', false, 'reason', 'paused', 'message', s.pause_message); end if;

  select * into e from public.entitlement(me);
  n := least(20, greatest(1, ceil(greatest(pages, cardinality(ap)) / 6.0)::int, ceil(char_length(ans) / 15000.0)::int));
  used := public.checks_used(me);
  if used + n > e.checks_limit then return jsonb_build_object('ok', false, 'reason', 'quota', 'used', used, 'limit', e.checks_limit, 'needs', n, 'plan', e.plan_name); end if;
  if cardinality(ap) > 0 and not e.photo_answers then return jsonb_build_object('ok', false, 'reason', 'photos', 'plan', e.plan_name); end if;
  if d > 40 then
    m := public.my_marking();
    if not (m->>'deep_open')::boolean or (m->>'deep_used')::int + n > (m->>'deep_limit')::int then
      return jsonb_build_object('ok', false, 'reason', 'deep', 'limit', m->'deep_limit', 'plan', e.plan_name); end if;
  end if;

  insert into public.checks (student_id, subject_id, paper, question_label, question, question_paths, max_marks, mark_scheme, answer_text, answer_paths, source, teacher_id, status, depth, units, task)
  values (me, (select id from public.subjects where id = (p->>'subject_id')::int), left(p->>'paper', 120), left(p->>'question_label', 40), que, qp, mx, left(coalesce(p->>'mark_scheme', ''), 300000), ans, ap, e.source, e.teacher_id, 'received', d, n, left(p->>'task', 20))
  returning id into new_id;
  if not s.marking_on then
    insert into public.notifications (recipient_id, kind, title, body, link)
    select id, 'report', 'A paper to mark', coalesce(who, 'A student') || ', out of ' || mx, '/#checks' from public.profiles where role = 'admin';
  end if;
  return jsonb_build_object('ok', true, 'id', new_id, 'on', s.marking_on, 'used', used + n, 'limit', e.checks_limit, 'units', n);
end $$;
revoke all on function public.send_paper(jsonb) from public, anon;
grant execute on function public.send_paper(jsonb) to authenticated;

-- ───────── marking by hand, from the admin panel ─────────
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
  insert into public.notifications (recipient_id, kind, title, body, link) values (c.student_id, 'report', 'Your paper is marked', p_marks || ' / ' || c.max_marks, '/report?id=' || c.id);
end $$;
revoke all on function public.mark_paper(uuid, numeric, text, text[], text[]) from public, anon;
grant execute on function public.mark_paper(uuid, numeric, text, text[], text[]) to authenticated;

create or replace function public.return_paper(p_check uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.checks;
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  update public.checks set status = 'failed', error = left(p_reason, 500), done_at = now(), lease_until = null where id = p_check and status not in ('done', 'failed') returning * into c;
  if c.id is null then raise exception 'this paper is already closed'; end if;
  insert into public.notifications (recipient_id, kind, title, body, link) values (c.student_id, 'report', 'Your paper came back unmarked', coalesce(left(p_reason, 200), '') || ' It was not counted.', '/check');
end $$;
revoke all on function public.return_paper(uuid, text) from public, anon;
grant execute on function public.return_paper(uuid, text) to authenticated;

-- ───────── one worker takes a paper at a time (api function only) ─────────
create or replace function public.claim_paper(p_id uuid) returns setof public.checks
language sql security definer set search_path = public as $$
  update public.checks set lease_until = now() + interval '4 minutes'
  where id = p_id and status in ('received', 'marking', 'checking') and (lease_until is null or lease_until < now()) returning *
$$;
revoke all on function public.claim_paper(uuid) from public, anon, authenticated;
grant execute on function public.claim_paper(uuid) to service_role;
