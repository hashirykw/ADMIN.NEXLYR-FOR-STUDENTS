-- The admin panel without teachers: HASHIR sets the work students see in Assignments, sees parents, and the mock exam page reads its date and fee from Settings.
-- The old teacher tables stay where they are, empty. Nothing is deleted here.

-- ───────── work set by the admin ─────────
alter table public.assignments alter column teacher_id drop not null;
alter table public.assignments alter column teacher_id drop default;
alter table public.assignments add column if not exists level text check (level in ('O', 'A'));                         -- empty = both levels
alter table public.assignments add column if not exists student_id uuid references public.profiles (id) on delete cascade;   -- set = only this student
create index if not exists assignments_student on public.assignments (student_id);
create index if not exists assignments_due on public.assignments (due_at desc);

-- Is this piece of work for this student? Work that was already due when they joined never shows as missed.
create or replace function public.work_is_for(p_level text, p_one uuid, p_due timestamptz, p_student uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p where p.id = p_student and p.role = 'student' and p.status = 'active'
    and case when p_one is not null then p_one = p.id else (p_level is null or p.level in (p_level, 'Both')) and p_due > p.created_at end)
$$;
create or replace function public.work_for_me(p_level text, p_one uuid, p_due timestamptz) returns boolean
language sql stable security definer set search_path = public as $$ select public.work_is_for(p_level, p_one, p_due, auth.uid()) $$;
revoke all on function public.work_is_for(text, uuid, timestamptz, uuid) from public, anon, authenticated;
revoke all on function public.work_for_me(text, uuid, timestamptz) from public, anon;
grant execute on function public.work_for_me(text, uuid, timestamptz) to authenticated;

drop policy if exists asg_read on public.assignments; drop policy if exists asg_add on public.assignments; drop policy if exists asg_edit on public.assignments; drop policy if exists asg_del on public.assignments;
create policy asg_read on public.assignments for select to authenticated using ((select public.is_admin()) or public.work_for_me(level, student_id, due_at));
create policy asg_add  on public.assignments for insert to authenticated with check ((select public.is_admin()));
create policy asg_edit on public.assignments for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy asg_del  on public.assignments for delete to authenticated using ((select public.is_admin()));
drop policy if exists sub_read on public.submissions;
create policy sub_read on public.submissions for select to authenticated using (student_id = (select auth.uid()) or (select public.is_admin()));

create or replace function public.submit_work(p_assignment bigint, p_answer text, p_paths text[]) returns void
language plpgsql security definer set search_path = public as $$
declare a public.assignments; p text; me uuid := auth.uid(); again boolean;
begin
  select * into a from public.assignments where id = p_assignment;
  if a.id is null or not public.work_is_for(a.level, a.student_id, a.due_at, me) then raise exception 'not allowed'; end if;
  if coalesce(trim(p_answer), '') = '' and coalesce(array_length(p_paths, 1), 0) = 0 then raise exception 'empty'; end if;
  if coalesce(array_length(p_paths, 1), 0) > 6 then raise exception 'too many files'; end if;
  foreach p in array coalesce(p_paths, '{}') loop
    if split_part(p, '/', 1) <> me::text then raise exception 'not your file'; end if;
  end loop;
  if exists (select 1 from public.submissions where assignment_id = a.id and student_id = me and marked_at is not null) then raise exception 'already marked'; end if;
  again := exists (select 1 from public.submissions where assignment_id = a.id and student_id = me);
  insert into public.submissions (assignment_id, student_id, answer, paths) values (a.id, me, left(p_answer, 300000), coalesce(p_paths, '{}'))
  on conflict (assignment_id, student_id) do update set answer = excluded.answer, paths = excluded.paths, submitted_at = now();
  if not again then
    insert into public.notifications (recipient_id, kind, title, body, link)
    select d.id, 'report', 'Work handed in', s.full_name || ' (' || s.code || ') · ' || a.title, '/#assignments'
    from public.profiles d, public.profiles s where d.role = 'admin' and d.status = 'active' and s.id = me;
  end if;
end $$;

create or replace function public.mark_work(p_assignment bigint, p_student uuid, p_marks numeric, p_feedback text) returns void
language plpgsql security definer set search_path = public as $$
declare a public.assignments;
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  select * into a from public.assignments where id = p_assignment;
  if a.id is null then raise exception 'not found'; end if;
  if p_marks is null or p_marks < 0 or p_marks > a.max_marks then raise exception 'marks out of range'; end if;
  update public.submissions set marks = p_marks, feedback = nullif(left(btrim(p_feedback), 2000), ''), marked_at = now() where assignment_id = a.id and student_id = p_student;
  if not found then raise exception 'no submission'; end if;
  insert into public.notifications (recipient_id, kind, title, body, link)
  values (p_student, 'review', a.title || ' is marked', trim_scale(p_marks) || ' / ' || a.max_marks, '/portal#work');
end $$;

create or replace function public.assignment_board(p_assignment bigint) returns table (
  student_id uuid, name text, code text, answer text, paths text[], submitted_at timestamptz, marks numeric, feedback text, late boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return query
  select p.id, p.full_name, p.code, s.answer, s.paths, s.submitted_at, s.marks, s.feedback, s.submitted_at > a.due_at
  from public.assignments a cross join public.profiles p
  left join public.submissions s on s.assignment_id = a.id and s.student_id = p.id
  where a.id = p_assignment and p.role = 'student' and (s.student_id is not null or public.work_is_for(a.level, a.student_id, a.due_at, p.id))
  order by (s.submitted_at is null), s.marked_at nulls first, p.full_name limit 1000;
end $$;

-- every piece of work with how many it is for, how many are in and how many wait to be marked
create or replace function public.admin_work() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return (select coalesce(jsonb_agg(x order by x.due_at desc), '[]') from (
    select a.id, a.title, a.body, a.max_marks, a.due_at, a.created_at, a.level, a.student_id, a.subject_id, sb.name subject, sb.code subject_code, sb.level subject_level,
      (select full_name from public.profiles where id = a.student_id) student,
      (select count(*) from public.profiles p where p.role = 'student' and public.work_is_for(a.level, a.student_id, a.due_at, p.id)) for_n,
      (select count(*) from public.submissions s where s.assignment_id = a.id) in_n,
      (select count(*) from public.submissions s where s.assignment_id = a.id and s.marked_at is null) wait_n
    from public.assignments a left join public.subjects sb on sb.id = a.subject_id order by a.due_at desc limit 200) x);
end $$;
revoke all on function public.admin_work() from public, anon;
grant execute on function public.admin_work() to authenticated;

create or replace function public.tell_class() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'assignments' then
    insert into public.notifications (recipient_id, kind, title, body, link)
    select p.id, 'class', 'New assignment: ' || new.title, 'Due ' || to_char(new.due_at at time zone 'Asia/Karachi', 'DD Mon, HH12:MI am') || ' (Karachi)', '/portal#work'
    from public.profiles p where p.role = 'student' and public.work_is_for(new.level, new.student_id, new.due_at, p.id);
  end if;
  return new;
end $$;
revoke all on function public.tell_class() from public, anon, authenticated;

-- the parent's page reads the same work
do $$
declare d text := pg_get_functiondef('public.child_report_base(uuid)'::regprocedure); n text;
begin
  n := regexp_replace(d, '''work'', \(select.*?\) x\),', '''work'', (select coalesce(jsonb_agg(x order by x.due desc), ''[]'') from (select a.title, a.due_at due, ''YourExaminer'' teacher, a.max_marks "max", s.marks, s.feedback, s.submitted_at
        from public.assignments a left join public.submissions s on s.assignment_id = a.id and s.student_id = p_student
        where a.due_at > now() - interval ''60 days'' and (s.submitted_at is not null or public.work_is_for(a.level, a.student_id, a.due_at, p_student)) order by a.due_at desc limit 12) x),', 's');
  if n !~ 'work_is_for' then raise exception 'child_report_base: work block not found'; end if;
  execute n;
end $$;

-- ───────── parents ─────────
create or replace function public.admin_parents() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select p.id, p.full_name "name", p.email, p.phone, p.status, p.created_at,
      (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.full_name, 'code', c.code, 'level', c.level) order by l.created_at), '[]')
         from public.parent_links l join public.profiles c on c.id = l.student_id where l.parent_id = p.id) children
    from public.profiles p where p.role = 'parent' order by p.created_at desc limit 1000) x);
end $$;
revoke all on function public.admin_parents() from public, anon;
grant execute on function public.admin_parents() to authenticated;

-- ───────── the same numbers, without the teacher ones ─────────
create or replace function public.admin_overview() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return jsonb_build_object(
    'students', (select count(*) from public.profiles where role = 'student'),
    'new_students_7d', (select count(*) from public.profiles where role = 'student' and created_at > now() - interval '7 days'),
    'parents', (select count(*) from public.profiles where role = 'parent'),
    'paying', (select count(distinct student_id) from public.subscriptions where status = 'active' and now() between starts_at and ends_at),
    'pending_payments', (select count(*) from public.payments where status = 'pending'),
    'work_to_mark', (select count(*) from public.submissions where marked_at is null),
    'checks_today', (select count(*) from public.checks where created_at >= date_trunc('day', now()) and not is_demo),
    'checks_month', (select count(*) from public.checks where created_at >= date_trunc('month', now()) and not is_demo),
    'ai_cost_month', (select coalesce(sum(cost_pkr), 0) from public.checks where created_at >= date_trunc('month', now())),
    'revenue_month', (select coalesce(sum(amount_pkr), 0) from public.payments where status = 'approved' and reviewed_at >= date_trunc('month', now())),
    'budget', (select monthly_budget_pkr from public.settings where id = 1),
    'paused', (select ai_paused from public.settings where id = 1),
    'by_day', (select coalesce(jsonb_agg(x order by x.d), '[]') from (
                 select date_trunc('day', created_at)::date d, count(*) n, round(sum(coalesce(cost_pkr, 0))) cost
                 from public.checks where created_at > now() - interval '30 days' and not is_demo group by 1) x));
end $$;

do $$
declare d text := pg_get_functiondef('public.admin_growth()'::regprocedure); n text;
begin
  n := regexp_replace(d, '  select coalesce\(sum\(t\.rate_per_student\).*?;\n', '');
  n := replace(n, 'mrr_t numeric; ', ''); n := replace(n, '''mrr_teachers'', mrr_t, ', '');
  n := replace(n, ', ''teachers'', (select count(*) from public.teachers)', '');
  if n ~ 'teacher|mrr_t' then raise exception 'admin_growth: a teacher part is still there'; end if;
  execute n;
end $$;

-- the teacher column gives way to the friends a student brought in
drop function if exists public.admin_students(text, int);
create function public.admin_students(p_q text default null, p_limit int default 300)
returns table (id uuid, code text, name text, email text, phone text, country text, level text, status text, created_at timestamptz,
               plan text, plan_source text, ends_at timestamptz, checks_month int, friends int, parents int)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return query
  select p.id, p.code, p.full_name, p.email, p.phone, p.country, p.level, p.status, p.created_at,
         e.plan_name, e.source, e.ends_at, public.checks_used(p.id),
         (select count(*)::int from public.profiles f where f.invited_by = p.id), (select count(*)::int from public.parent_links l where l.student_id = p.id)
  from public.profiles p cross join lateral public.entitlement(p.id) e
  where p.role = 'student'
    and (p_q is null or p.full_name ilike '%' || p_q || '%' or p.email ilike '%' || p_q || '%' or p.code ilike '%' || p_q || '%' or p.phone ilike '%' || p_q || '%')
  order by p.created_at desc limit least(coalesce(p_limit, 300), 1000);
end $$;
revoke all on function public.admin_students(text, int) from public, anon;
grant execute on function public.admin_students(text, int) to authenticated;

-- ───────── what the public pages may read from Settings ─────────
create or replace function public.public_settings() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('ai_paused', ai_paused, 'pause_message', pause_message, 'payment_accounts', payment_accounts, 'whatsapp', whatsapp, 'support_email', support_email,
    'mock_date', mock_date, 'mock_price_pkr', mock_price_pkr, 'mock_open', mock_open and mock_date > (now() at time zone 'Asia/Karachi')::date)
  from public.settings where id = 1
$$;

-- ───────── plans: no teacher plan on sale, no promise of recorded lectures (rows are kept) ─────────
update public.plans set features = array_remove(features, 'Recorded lectures and members-only notes, as they are added');
update public.plans set active = false where audience = 'teacher';
