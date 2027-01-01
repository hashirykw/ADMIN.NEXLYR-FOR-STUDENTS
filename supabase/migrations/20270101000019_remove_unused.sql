-- Removes what the website no longer provides: teachers, classes, lectures, registers, class tests, teacher invoices and the switched-off teacher plan.
-- The full structure is kept in supabase/archive/teacher_features.sql for when these come back.
-- It stops without changing anything if one of the nine tables, or a link to them, holds data.
do $$
declare t text; n bigint;
begin
  foreach t in array array['teachers', 'teacher_applications', 'class_members', 'lectures', 'lecture_progress', 'live_classes', 'attendance', 'test_marks', 'invoices'] loop
    if to_regclass('public.' || t) is not null then
      execute format('select count(*) from public.%I', t) into n;
      if n > 0 then raise exception 'table % has % rows, nothing was removed', t, n; end if;
    end if;
  end loop;
  if exists (select 1 from public.profiles where role = 'teacher') then raise exception 'there is a teacher account, nothing was removed'; end if;
  if exists (select 1 from public.leads where who = 'teacher') then raise exception 'there is a teacher lead, nothing was removed'; end if;
  if exists (select 1 from public.payments where kind <> 'plan' or plan_id = 'academy') or exists (select 1 from public.subscriptions where plan_id = 'academy')
    or exists (select 1 from public.checks where source = 'class') then raise exception 'the teacher plan was used, nothing was removed'; end if;
end $$;

-- who may read what, without teachers
drop policy if exists profiles_read on public.profiles;
create policy profiles_read on public.profiles for select to authenticated using (id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists pay_read on public.payments;
create policy pay_read on public.payments for select to authenticated using (student_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists checks_read on public.checks;
create policy checks_read on public.checks for select to authenticated using (student_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists reviews_read on public.check_reviews;
create policy reviews_read on public.check_reviews for select to authenticated using ((select public.is_admin())
  or exists (select 1 from public.checks c where c.id = check_reviews.check_id and c.student_id = (select auth.uid())));
drop policy if exists notes_members on public.notes;
drop policy if exists notes_own on public.notes;
create policy notes_own on public.notes for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
drop policy if exists answers_read on storage.objects;
create policy answers_read on storage.objects for select to authenticated using (bucket_id = 'answers' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select public.is_admin())));
drop policy if exists notes_write on storage.objects;
create policy notes_write on storage.objects for insert to authenticated with check (bucket_id = 'notes' and (select public.is_admin()));
drop policy if exists mnotes_read on storage.objects;
drop policy if exists mnotes_write on storage.objects;
create policy mnotes_write on storage.objects for insert to authenticated with check (bucket_id = 'members-notes' and (select public.is_admin()));

-- what a student may use now
drop function if exists public.entitlement(uuid);
create FUNCTION public.entitlement(p_student uuid)
 RETURNS TABLE(plan_id text, plan_name text, source text, checks_limit integer, max_marks integer, photo_answers boolean, members_notes boolean, ends_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with subs as (
    select p.*, s.starts_at, (select max(x.ends_at) from public.subscriptions x where x.student_id = p_student and x.plan_id = p.id and x.status = 'active') last_day,
      (p.whole_period and (select coalesce(sum(units), 0) from public.checks c where c.student_id = p_student and c.status <> 'failed' and not c.is_demo and c.created_at >= s.starts_at)
        >= ceil(p.checks_per_month * case when public.has_friend_bonus(p_student) then 1.05 else 1 end)) empty
    from public.subscriptions s join public.plans p on p.id = s.plan_id
    where s.student_id = p_student and s.status = 'active' and now() between s.starts_at and s.ends_at
  ), paid as (
    select id, name, 'plan'::text src, checks_per_month lim, max_marks_per_check mm, subs.photo_answers ph, subs.members_notes mn, last_day e
    from subs order by empty, checks_per_month desc, last_day desc limit 1
  ), fr as (
    select id, name, 'free'::text, checks_per_month, max_marks_per_check,
           plans.photo_answers, plans.members_notes, null::timestamptz
    from public.plans where id = 'free'
  ), best as (
    select * from (select * from paid union all select * from fr) x order by x.lim desc nulls last limit 1
  )
  select id, name, src, ceil(lim * case when public.has_friend_bonus(p_student) then 1.05 else 1 end)::int, mm, ph, mn, e from best
$function$;
revoke all on function public.entitlement(uuid) from public, anon;
grant execute on function public.entitlement(uuid) to authenticated, service_role;
create policy notes_members on public.notes for select to authenticated using (published and visibility = 'members' and (select e.members_notes from public.entitlement(auth.uid()) e));
create policy mnotes_read on storage.objects for select to authenticated using (bucket_id = 'members-notes' and ((select public.is_admin()) or (select e.members_notes from public.entitlement(auth.uid()) e)));

create or replace FUNCTION public.list_notes(p_level text DEFAULT NULL::text, p_subject integer DEFAULT NULL::integer, p_teacher text DEFAULT NULL::text, p_q text DEFAULT NULL::text, p_limit integer DEFAULT 200)
 RETURNS TABLE(id bigint, title text, topic text, summary text, pages integer, visibility text, created_at timestamp with time zone, subject_id integer, teacher text, teacher_slug text, file_path text, locked boolean, views integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with acc as (select public.is_admin() or coalesce((select e.members_notes from public.entitlement(auth.uid()) e where auth.uid() is not null), false) m)
  select n.id, n.title, n.topic, n.summary, n.pages, n.visibility, n.created_at, n.subject_id, 'Nexlyr Solutions'::text, null::text,
         case when n.visibility = 'public' or acc.m then n.file_path end, not (n.visibility = 'public' or acc.m), n.views
  from public.notes n join public.subjects s on s.id = n.subject_id, acc
  where n.published
    and (p_level is null or s.level = p_level) and (p_subject is null or n.subject_id = p_subject)
    and (p_q is null or n.title ilike '%' || p_q || '%' or n.topic ilike '%' || p_q || '%')
  order by n.created_at desc limit least(coalesce(p_limit, 200), 500)
$function$;

create or replace FUNCTION public.my_account()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p public.profiles; e record; w boolean;
begin
  select * into p from public.profiles where id = auth.uid();
  if p.id is null then return null; end if;
  select * into e from public.entitlement(p.id);
  select whole_period into w from public.plans where id = e.plan_id;
  return jsonb_build_object(
    'id', p.id, 'code', p.code, 'role', p.role, 'name', p.full_name, 'email', p.email, 'phone', p.phone,
    'country', p.country, 'level', p.level, 'school', p.school, 'avatar', p.avatar_path,
    'plan', jsonb_build_object('id', e.plan_id, 'name', e.plan_name, 'source', e.source, 'ends_at', e.ends_at,
                               'checks_limit', e.checks_limit, 'max_marks', e.max_marks,
                               'photo_answers', e.photo_answers, 'whole_period', coalesce(w, false)),
    'checks_used', public.checks_used(p.id),
    'friends', (select count(*) from public.profiles f where f.invited_by = p.id and f.email_ok),
    'friend_bonus', public.has_friend_bonus(p.id),
    'pending_payments', (select count(*) from public.payments where student_id = p.id and status = 'pending'));
end $function$;

create or replace FUNCTION public.child_report_base(p_student uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not exists (select 1 from public.parent_links where parent_id = auth.uid() and student_id = p_student) then raise exception 'not allowed'; end if;
  return jsonb_build_object(
    'name', (select full_name from public.profiles where id = p_student),
    'plan', (select e.plan_name from public.entitlement(p_student) e),
    'checks_30', (select count(*) from public.checks where student_id = p_student and status = 'done' and not is_demo and created_at > now() - interval '30 days'),
    'avg_30', (select round(avg(marks_awarded * 100.0 / max_marks)) from public.checks where student_id = p_student and status = 'done' and not is_demo and created_at > now() - interval '30 days'),
    'avg_prev', (select round(avg(marks_awarded * 100.0 / max_marks)) from public.checks where student_id = p_student and status = 'done' and not is_demo and created_at between now() - interval '60 days' and now() - interval '30 days'),
    'subjects', (select coalesce(jsonb_agg(x order by x.pct), '[]') from (select s.name, s.code, count(*) n, round(avg(c.marks_awarded * 100.0 / c.max_marks)) pct
        from public.checks c join public.subjects s on s.id = c.subject_id where c.student_id = p_student and c.status = 'done' and not c.is_demo and c.created_at > now() - interval '90 days' group by 1, 2) x),
    'work', (select coalesce(jsonb_agg(x order by x.due desc), '[]') from (select a.title, a.due_at due, 'YourExaminer' teacher, a.max_marks "max", s.marks, s.feedback, s.submitted_at
        from public.assignments a left join public.submissions s on s.assignment_id = a.id and s.student_id = p_student
        where a.due_at > now() - interval '60 days' and (s.submitted_at is not null or public.work_is_for(a.level, a.student_id, a.due_at, p_student)) order by a.due_at desc limit 12) x),
    'tests', '[]'::jsonb,
    'plan_week', (select jsonb_build_object('done', count(*) filter (where done_at is not null), 'all', count(*)) from public.planner_tasks
        where student_id = p_student and day >= date_trunc('week', now())::date and day < date_trunc('week', now())::date + 7));
end $function$;

create or replace FUNCTION public.reserve_check(p_student uuid, p_subject integer, p_paper text, p_label text, p_question text, p_question_paths text[], p_max_marks integer, p_mark_scheme text, p_answer text, p_answer_paths text[], p_demo boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  if coalesce(array_length(p_answer_paths, 1), 0) > 0 and not e.photo_answers then return jsonb_build_object('ok', false, 'reason', 'photos', 'plan', e.plan_name); end if;
  insert into public.checks (student_id, subject_id, paper, question_label, question, question_paths, max_marks, mark_scheme, answer_text, answer_paths, source, is_demo)
  values (p_student, p_subject, left(p_paper, 120), left(p_label, 40), left(p_question, 300000), coalesce(p_question_paths, '{}'), p_max_marks, left(p_mark_scheme, 300000), left(p_answer, 300000), coalesce(p_answer_paths, '{}'), e.source, false)
  returning id into new_id;
  return jsonb_build_object('ok', true, 'id', new_id, 'used', used + 1, 'limit', e.checks_limit, 'source', e.source);
end $function$;

create or replace FUNCTION public.send_paper(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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

  insert into public.checks (student_id, subject_id, paper, question_label, question, question_paths, max_marks, mark_scheme, answer_text, answer_paths, source, status, depth, units, task)
  values (me, (select id from public.subjects where id = (p->>'subject_id')::int), left(p->>'paper', 120), left(p->>'question_label', 40), que, qp, mx, left(coalesce(p->>'mark_scheme', ''), 300000), ans, ap, e.source, 'received', d, n, left(p->>'task', 20))
  returning id into new_id;
  if not s.marking_on then
    insert into public.notifications (recipient_id, kind, title, body, link)
    select id, 'report', 'A paper to mark', coalesce(who, 'A student') || ', out of ' || mx, '/#checks' from public.profiles where role = 'admin';
  end if;
  return jsonb_build_object('ok', true, 'id', new_id, 'on', s.marking_on, 'used', used + n, 'limit', e.checks_limit, 'units', n);
end $function$;

create or replace FUNCTION public.review_check(p_check uuid, p_marks numeric, p_comment text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c public.checks;
begin
  select * into c from public.checks where id = p_check;
  if c.id is null then raise exception 'not found'; end if;
  if not public.is_admin() then raise exception 'not allowed'; end if;
  if p_marks < 0 or p_marks > c.max_marks then raise exception 'marks out of range'; end if;
  insert into public.check_reviews (check_id, reviewer_id, marks_awarded, comment) values (p_check, auth.uid(), p_marks, left(p_comment, 2000));
  if c.student_id is not null then
    insert into public.notifications (recipient_id, kind, title, body, link)
    values (c.student_id, 'review', 'Your mark was checked again', 'Marked ' || p_marks || ' / ' || c.max_marks || coalesce('. ' || left(p_comment, 120), ''), '/report?id=' || c.id);
  end if;
end $function$;

create or replace FUNCTION public.review_payment(p_id bigint, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  elsif not p_approve then
    insert into public.notifications (recipient_id, kind, title, body, link)
    values (pay.student_id, 'payment', 'Payment slip not accepted',
            coalesce(p_reason, 'We could not match this slip. Please send it again or message us on WhatsApp.'), '/portal#billing');
  end if;
  insert into public.audit_log (actor_id, action, target, detail)
  values (auth.uid(), case when p_approve then 'payment.approve' else 'payment.reject' end, p_id::text, jsonb_build_object('reason', p_reason));
  return jsonb_build_object('ok', true);
end $function$;

create or replace FUNCTION public.set_role(p_user uuid, p_role text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c text;
begin
  if p_role not in ('student', 'admin', 'parent') then raise exception 'bad role'; end if;
  c := case p_role when 'admin'   then 'NXA-' || nextval('public.admin_code_seq')
                   when 'parent'  then 'NXP-' || nextval('public.parent_code_seq')
                   else 'NX-' || nextval('public.student_code_seq') end;
  update public.profiles set role = p_role, code = c where id = p_user;
  return c;
end $function$;

create or replace FUNCTION public.ask_for_demo(p_who text, p_name text, p_phone text, p_detail text DEFAULT NULL::text, p_page text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
begin
  if p_who not in ('student', 'parent') or char_length(trim(p_name)) < 2 or char_length(d) not between 7 and 15 then return false; end if;
  -- same number twice in a day: accept quietly, store nothing. A flood from bots: refuse.
  if exists (select 1 from public.leads where regexp_replace(phone, '\D', '', 'g') = d and created_at > now() - interval '1 day') then return true; end if;
  if (select count(*) from public.leads where created_at > now() - interval '10 minutes') >= 60 then return false; end if;
  insert into public.leads (who, name, phone, detail, page) values (p_who, left(trim(p_name), 80), left(trim(p_phone), 24), left(p_detail, 300), left(p_page, 120));
  insert into public.notifications (recipient_id, kind, title, body, link)
  select id, 'payment', 'New lead: ' || left(trim(p_name), 60), p_who || ', ' || left(trim(p_phone), 24), '/#leads' from public.profiles where role = 'admin' and status = 'active';
  return true;
end $function$;

-- links to teachers on tables that stay
alter table public.notes drop column if exists teacher_id;
alter table public.assignments drop column if exists teacher_id;
alter table public.checks drop column if exists teacher_id;
alter table public.payments drop column if exists teacher_id, drop column if exists invoice_id;
delete from public.plans where id = 'academy' and not active;
alter table public.plans drop column if exists lectures;

-- the nine empty tables
drop table if exists public.lecture_progress, public.lectures, public.live_classes, public.attendance, public.test_marks, public.class_members, public.teacher_applications, public.invoices, public.teachers;
drop sequence if exists public.teacher_code_seq;

-- the functions only teachers, classes and lectures used
drop function if exists public.admin_teachers();
drop function if exists public.bill_setup(uuid,integer);
drop function if exists public.generate_invoices(date);
drop function if exists public.get_lecture(bigint);
drop function if exists public.join_class(text);
drop function if exists public.join_live(bigint);
drop function if exists public.leave_class(text);
drop function if exists public.list_lectures(integer);
drop function if exists public.my_live();
drop function if exists public.public_teachers();
drop function if exists public.remove_student(uuid);
drop function if exists public.save_marks(text,date,integer,jsonb);
drop function if exists public.save_register(date,jsonb);
drop function if exists public.save_watch(bigint,integer,integer,integer);
drop function if exists public.set_my_teacher_photo(text);
drop function if exists public.set_my_theme(jsonb);
drop function if exists public.teacher_overview();
drop function if exists public.teacher_site(text);
drop function if exists public.teacher_stats(integer);
drop function if exists public.teacher_students();
drop function if exists public.teaches(uuid);
drop function if exists public.teaches_me(uuid);
drop function if exists public.update_my_teacher_page(text,text,text[],text[],text,boolean);
drop function if exists public.is_teacher();

-- the lists of allowed values
alter table public.profiles drop constraint if exists profiles_role_check, add constraint profiles_role_check check (role in ('student', 'admin', 'parent'));
alter table public.leads drop constraint if exists leads_who_check, add constraint leads_who_check check (who in ('student', 'parent'));
alter table public.payments drop constraint if exists payments_kind_check, add constraint payments_kind_check check (kind = 'plan');
alter table public.plans drop constraint if exists plans_audience_check, add constraint plans_audience_check check (audience = 'student');
alter table public.checks drop constraint if exists checks_source_check, add constraint checks_source_check check (source in ('free', 'plan', 'guest'));
