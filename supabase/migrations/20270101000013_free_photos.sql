-- Free plan: handwriting, photos and PDFs are open, up to 4 pages a paper. Safe to run twice.
alter table public.plans add column if not exists max_pages int;   -- most pages in one paper; empty means a long paper counts as two or more
update public.plans set photo_answers = true, max_pages = 4,
  features = array['3 papers checked a month', 'Up to 4 pages a paper', 'Handwriting, photos and PDFs', 'Quick marking', 'Examiner-style report', 'One-page notes for every subject'] where id = 'free';

create or replace function public.send_paper(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid(); e record; s public.settings; m jsonb; used int; new_id uuid; who text;
  d int := least(100, greatest(1, coalesce((p->>'depth')::int, 40)));
  mx int := coalesce((p->>'max_marks')::int, 0);
  ans text := left(coalesce(p->>'answer', ''), 300000); que text := left(coalesce(p->>'question', ''), 300000);
  ap text[]; qp text[]; n int; top int; pages int := least(200, greatest(0, coalesce((p->>'pages')::int, 0)));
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
  select max_pages into top from public.plans where id = e.plan_id;
  if top is not null and greatest(pages, cardinality(ap)) > top then return jsonb_build_object('ok', false, 'reason', 'pages', 'limit', top, 'plan', e.plan_name); end if;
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
