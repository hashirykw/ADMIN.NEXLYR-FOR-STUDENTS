-- Nexlyr for Students · planner, assignments, live classes, register, test marks, parents, teacher themes, setup fees.
-- Same rule as 002: people read their own rows; anything that affects somebody else goes through a function that checks the caller.

-- ───────────────────────── owner logins ─────────────────────────
-- An email listed here becomes an admin only if the login is created already confirmed (Supabase dashboard).
-- Public sign-up can never do that, and the register function refuses these addresses.
create table public.admin_invites (email text primary key, created_at timestamptz not null default now());
alter table public.admin_invites enable row level security;
insert into public.admin_invites (email) values ('nexlyr.solutions@gmail.com'), ('muhammadhashir1062009@gmail.com');

alter table public.profiles drop constraint profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('student', 'teacher', 'admin', 'parent'));
create sequence public.parent_code_seq start 1001;

create or replace function public.set_role(p_user uuid, p_role text) returns text
language plpgsql security definer set search_path = public as $$
declare c text;
begin
  if p_role not in ('student', 'teacher', 'admin', 'parent') then raise exception 'bad role'; end if;
  c := case p_role when 'teacher' then 'NXT-' || nextval('public.teacher_code_seq')
                   when 'admin'   then 'NXA-' || nextval('public.admin_code_seq')
                   when 'parent'  then 'NXP-' || nextval('public.parent_code_seq')
                   else 'NX-' || nextval('public.student_code_seq') end;
  update public.profiles set role = p_role, code = c where id = p_user;
  return c;
end $$;

create or replace function public.promote_invited() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.email_confirmed_at is not null and exists (select 1 from public.admin_invites where email = lower(new.email)) then
    perform public.set_role(new.id, 'admin');
  end if;
  return new;
end $$;
create trigger zz_promote_invited after insert on auth.users for each row execute function public.promote_invited();

-- ───────────────────────── tables ─────────────────────────
create table public.planner_tasks (
  id         bigserial primary key,
  student_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  day        date not null,
  title      text not null check (char_length(title) between 1 and 120),
  subject    text check (char_length(subject) <= 60),
  minutes    int not null default 45 check (minutes between 0 and 600),
  done_at    timestamptz,
  created_at timestamptz not null default now()
);
create index on public.planner_tasks (student_id, day);

create table public.assignments (
  id         bigserial primary key,
  teacher_id uuid not null default auth.uid() references public.teachers (id) on delete cascade,
  subject_id int references public.subjects (id),
  title      text not null check (char_length(title) between 1 and 140),
  body       text check (char_length(body) <= 6000),
  max_marks  int not null default 10 check (max_marks between 1 and 200),
  due_at     timestamptz not null,
  created_at timestamptz not null default now()
);
create index on public.assignments (teacher_id, due_at desc);
create index on public.assignments (subject_id);

create table public.submissions (
  assignment_id bigint not null references public.assignments (id) on delete cascade,
  student_id    uuid not null references public.profiles (id) on delete cascade,
  answer        text,
  paths         text[] not null default '{}',
  submitted_at  timestamptz not null default now(),
  marks         numeric(5,1),
  feedback      text,
  marked_at     timestamptz,
  primary key (assignment_id, student_id)
);
create index on public.submissions (student_id);

create table public.live_classes (
  id           bigserial primary key,
  teacher_id   uuid not null default auth.uid() references public.teachers (id) on delete cascade,
  title        text not null check (char_length(title) between 1 and 140),
  starts_at    timestamptz not null,
  duration_min int not null default 60 check (duration_min between 10 and 300),
  link         text not null check (link ~* '^https://[^\s<>"]+$' and char_length(link) between 12 and 400),   -- Meet, Zoom, Teams, YouTube Live…
  created_at   timestamptz not null default now()
);
create index on public.live_classes (teacher_id, starts_at);

create table public.attendance (
  teacher_id uuid not null references public.teachers (id) on delete cascade,
  student_id uuid not null references public.profiles (id) on delete cascade,
  on_date    date not null,
  status     text not null check (status in ('present', 'late', 'absent')),
  source     text not null default 'teacher' check (source in ('teacher', 'live')),
  primary key (teacher_id, on_date, student_id)
);
create index on public.attendance (student_id, on_date desc);

create table public.test_marks (
  id         bigserial primary key,
  teacher_id uuid not null references public.teachers (id) on delete cascade,
  student_id uuid not null references public.profiles (id) on delete cascade,
  title      text not null check (char_length(title) between 1 and 120),
  on_date    date not null default current_date,
  marks      numeric(5,1) not null,
  max_marks  int not null check (max_marks between 1 and 300),
  comment    text check (char_length(comment) <= 400),
  check (marks >= 0 and marks <= max_marks),
  unique (teacher_id, student_id, title, on_date)
);
create index on public.test_marks (student_id, on_date desc);

create table public.parent_codes (
  student_id uuid primary key references public.profiles (id) on delete cascade,
  code       text not null unique,
  created_at timestamptz not null default now()
);
create table public.parent_links (
  parent_id  uuid not null references public.profiles (id) on delete cascade,
  student_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (parent_id, student_id)
);
create index on public.parent_links (student_id);

alter table public.teachers add column theme jsonb not null default '{}';
alter table public.teachers add column setup_fee int not null default 0 check (setup_fee >= 0);
alter table public.invoices add column kind text not null default 'monthly' check (kind in ('monthly', 'setup'));
alter table public.invoices drop constraint invoices_teacher_id_month_key;
alter table public.invoices add constraint invoices_once unique (teacher_id, month, kind);

-- ───────────────────────── row security ─────────────────────────
alter table public.planner_tasks enable row level security;
alter table public.assignments   enable row level security;
alter table public.submissions   enable row level security;
alter table public.live_classes  enable row level security;
alter table public.attendance    enable row level security;
alter table public.test_marks    enable row level security;
alter table public.parent_codes  enable row level security;
alter table public.parent_links  enable row level security;

create policy plan_own on public.planner_tasks for all to authenticated
  using (student_id = (select auth.uid())) with check (student_id = (select auth.uid()));
create policy asg_read on public.assignments for select to authenticated
  using (teacher_id = (select auth.uid()) or public.teaches_me(teacher_id) or public.is_admin());
create policy asg_add on public.assignments for insert to authenticated with check (teacher_id = (select auth.uid()) and public.is_teacher());
create policy asg_edit on public.assignments for update to authenticated using (teacher_id = (select auth.uid())) with check (teacher_id = (select auth.uid()));
create policy asg_del on public.assignments for delete to authenticated using (teacher_id = (select auth.uid()));
create policy sub_read on public.submissions for select to authenticated using (
  student_id = (select auth.uid()) or public.is_admin()
  or exists (select 1 from public.assignments a where a.id = assignment_id and a.teacher_id = (select auth.uid())));
create policy live_own on public.live_classes for all to authenticated
  using (teacher_id = (select auth.uid()) or public.is_admin()) with check (teacher_id = (select auth.uid()) and public.is_teacher());
create policy att_read on public.attendance for select to authenticated
  using (student_id = (select auth.uid()) or teacher_id = (select auth.uid()) or public.is_admin());
create policy tst_read on public.test_marks for select to authenticated
  using (student_id = (select auth.uid()) or teacher_id = (select auth.uid()) or public.is_admin());
create policy tst_del on public.test_marks for delete to authenticated using (teacher_id = (select auth.uid()));
create policy pl_read on public.parent_links for select to authenticated
  using (parent_id = (select auth.uid()) or student_id = (select auth.uid()) or public.is_admin());
create policy pl_del on public.parent_links for delete to authenticated
  using (parent_id = (select auth.uid()) or student_id = (select auth.uid()));

grant select, insert, update, delete on public.planner_tasks to authenticated;
grant select, insert, update, delete on public.assignments, public.live_classes to authenticated;
grant select on public.submissions, public.attendance to authenticated;
grant select, delete on public.test_marks, public.parent_links to authenticated;
grant usage on sequence public.planner_tasks_id_seq, public.assignments_id_seq, public.live_classes_id_seq to authenticated;
grant all on public.planner_tasks, public.assignments, public.submissions, public.live_classes, public.attendance,
             public.test_marks, public.parent_codes, public.parent_links, public.admin_invites to service_role;
grant usage, select on all sequences in schema public to service_role;

-- ───────────────────────── planner ─────────────────────────
-- Moves unfinished past work onto the lightest of the next seven days, one task at a time.
create or replace function public.planner_catch_up(p_today date) returns int
language plpgsql security definer set search_path = public as $$
declare t record; d date; n int := 0; me uuid := auth.uid();
begin
  if me is null or abs(p_today - current_date) > 1 then return 0; end if;
  for t in select id, minutes from public.planner_tasks where student_id = me and day < p_today and done_at is null order by day, id limit 60 loop
    select g::date into d from generate_series(p_today, p_today + 6, interval '1 day') g
      left join public.planner_tasks x on x.student_id = me and x.day = g::date and x.done_at is null
      group by g order by coalesce(sum(x.minutes), 0), g limit 1;
    update public.planner_tasks set day = d where id = t.id; n := n + 1;
  end loop;
  return n;
end $$;

-- ───────────────────────── assignments ─────────────────────────
create or replace function public.submit_work(p_assignment bigint, p_answer text, p_paths text[]) returns void
language plpgsql security definer set search_path = public as $$
declare a public.assignments; p text; me uuid := auth.uid();
begin
  select * into a from public.assignments where id = p_assignment;
  if a.id is null or not public.teaches_me(a.teacher_id) then raise exception 'not allowed'; end if;
  if coalesce(trim(p_answer), '') = '' and coalesce(array_length(p_paths, 1), 0) = 0 then raise exception 'empty'; end if;
  if coalesce(array_length(p_paths, 1), 0) > 6 then raise exception 'too many files'; end if;
  foreach p in array coalesce(p_paths, '{}') loop
    if split_part(p, '/', 1) <> me::text then raise exception 'not your file'; end if;
  end loop;
  if exists (select 1 from public.submissions where assignment_id = a.id and student_id = me and marked_at is not null) then raise exception 'already marked'; end if;
  insert into public.submissions (assignment_id, student_id, answer, paths) values (a.id, me, left(p_answer, 20000), coalesce(p_paths, '{}'))
  on conflict (assignment_id, student_id) do update set answer = excluded.answer, paths = excluded.paths, submitted_at = now();
end $$;

create or replace function public.mark_work(p_assignment bigint, p_student uuid, p_marks numeric, p_feedback text) returns void
language plpgsql security definer set search_path = public as $$
declare a public.assignments;
begin
  select * into a from public.assignments where id = p_assignment and teacher_id = auth.uid();
  if a.id is null then raise exception 'not allowed'; end if;
  if p_marks is null or p_marks < 0 or p_marks > a.max_marks then raise exception 'marks out of range'; end if;
  update public.submissions set marks = p_marks, feedback = left(p_feedback, 2000), marked_at = now() where assignment_id = a.id and student_id = p_student;
  if not found then raise exception 'no submission'; end if;
  insert into public.notifications (recipient_id, kind, title, body, link)
  values (p_student, 'review', a.title || ' is marked', p_marks || ' / ' || a.max_marks, '/portal#work');
end $$;

create or replace function public.assignment_board(p_assignment bigint) returns table (
  student_id uuid, name text, code text, answer text, paths text[], submitted_at timestamptz, marks numeric, feedback text, late boolean)
language sql stable security definer set search_path = public as $$
  select p.id, p.full_name, p.code, s.answer, s.paths, s.submitted_at, s.marks, s.feedback, s.submitted_at > a.due_at
  from public.assignments a join public.class_members cm on cm.teacher_id = a.teacher_id and cm.status = 'active'
  join public.profiles p on p.id = cm.student_id
  left join public.submissions s on s.assignment_id = a.id and s.student_id = p.id
  where a.id = p_assignment and a.teacher_id = auth.uid() order by (s.submitted_at is null), s.marked_at nulls first, p.full_name
$$;

-- tell the class when something new is set
create or replace function public.tell_class() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'assignments' then
    insert into public.notifications (recipient_id, kind, title, body, link)
    select student_id, 'class', 'New assignment: ' || new.title, 'Due ' || to_char(new.due_at at time zone 'Asia/Karachi', 'DD Mon, HH12:MI am') || ' (Karachi)', '/portal#work'
    from public.class_members where teacher_id = new.teacher_id and status = 'active';
  else
    insert into public.notifications (recipient_id, kind, title, body, link)
    select student_id, 'class', 'Live class: ' || new.title, to_char(new.starts_at at time zone 'Asia/Karachi', 'DD Mon, HH12:MI am') || ' (Karachi)', '/portal#live'
    from public.class_members where teacher_id = new.teacher_id and status = 'active';
  end if;
  return new;
end $$;
create trigger tell_class after insert on public.assignments  for each row execute function public.tell_class();
create trigger tell_class after insert on public.live_classes for each row execute function public.tell_class();

-- ───────────────────────── live classes ─────────────────────────
create or replace function public.my_live() returns table (id bigint, title text, starts_at timestamptz, duration_min int, teacher text, open boolean)
language sql stable security definer set search_path = public as $$
  select l.id, l.title, l.starts_at, l.duration_min, t.display_name,
         now() between l.starts_at - interval '10 minutes' and l.starts_at + make_interval(mins => l.duration_min)
  from public.live_classes l join public.teachers t on t.id = l.teacher_id
  where public.teaches_me(l.teacher_id) and l.starts_at + make_interval(mins => l.duration_min) > now() - interval '1 day'
  order by l.starts_at limit 50
$$;
-- Hands over the link only while the class is open, and signs the register.
create or replace function public.join_live(p_id bigint) returns text
language plpgsql security definer set search_path = public as $$
declare l public.live_classes;
begin
  select * into l from public.live_classes where id = p_id;
  if l.id is null or not public.teaches_me(l.teacher_id) then raise exception 'not allowed'; end if;
  if now() < l.starts_at - interval '10 minutes' or now() > l.starts_at + make_interval(mins => l.duration_min) then raise exception 'not open'; end if;
  insert into public.attendance (teacher_id, student_id, on_date, status, source)
  values (l.teacher_id, auth.uid(), (l.starts_at at time zone 'Asia/Karachi')::date, case when now() > l.starts_at + interval '10 minutes' then 'late' else 'present' end, 'live')
  on conflict do nothing;
  return l.link;
end $$;

-- ───────────────────────── register and marks ─────────────────────────
create or replace function public.save_register(p_date date, p_rows jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not public.is_teacher() then raise exception 'teachers only'; end if;
  insert into public.attendance (teacher_id, student_id, on_date, status)
  select auth.uid(), (r->>'id')::uuid, p_date, r->>'s' from jsonb_array_elements(p_rows) r
  where r->>'s' in ('present', 'late', 'absent') and public.teaches((r->>'id')::uuid)
  on conflict (teacher_id, on_date, student_id) do update set status = excluded.status, source = 'teacher';
  get diagnostics n = row_count; return n;
end $$;
create or replace function public.save_marks(p_title text, p_date date, p_max int, p_rows jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not public.is_teacher() then raise exception 'teachers only'; end if;
  insert into public.test_marks (teacher_id, student_id, title, on_date, marks, max_marks, comment)
  select auth.uid(), (r->>'id')::uuid, trim(p_title), p_date, (r->>'m')::numeric, p_max, nullif(left(r->>'c', 400), '')
  from jsonb_array_elements(p_rows) r where coalesce(r->>'m', '') <> '' and public.teaches((r->>'id')::uuid)
  on conflict (teacher_id, student_id, title, on_date) do update set marks = excluded.marks, max_marks = excluded.max_marks, comment = excluded.comment;
  get diagnostics n = row_count;
  insert into public.notifications (recipient_id, kind, title, body, link)
  select (r->>'id')::uuid, 'review', trim(p_title) || ' marks are in', (r->>'m') || ' / ' || p_max, '/portal#work'
  from jsonb_array_elements(p_rows) r where coalesce(r->>'m', '') <> '' and public.teaches((r->>'id')::uuid);
  return n;
end $$;

-- ───────────────────────── parents ─────────────────────────
-- The student creates the code and shares it. Making a new one stops the old one working.
create or replace function public.my_parent_code(p_new boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c text; me uuid := auth.uid();
begin
  if public.my_role() <> 'student' then raise exception 'students only'; end if;
  select code into c from public.parent_codes where student_id = me;
  if c is null or p_new then
    c := 'P' || upper(substr(translate(encode(extensions.gen_random_bytes(12), 'hex'), '01', 'xy'), 1, 9));
    insert into public.parent_codes (student_id, code) values (me, c) on conflict (student_id) do update set code = excluded.code, created_at = now();
  end if;
  return jsonb_build_object('code', c, 'parents', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name, 'since', l.created_at)), '[]')
    from public.parent_links l join public.profiles p on p.id = l.parent_id where l.student_id = me));
end $$;

create or replace function public.link_child(p_code text, p_parent uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s uuid; me uuid := coalesce(auth.uid(), p_parent); r text;
begin
  select role into r from public.profiles where id = me and status = 'active';
  if r is distinct from 'parent' then raise exception 'parents only'; end if;
  if (select count(*) from public.rate_limits where bucket = 'child:' || me and created_at > now() - interval '1 hour') >= 10 then
    return jsonb_build_object('ok', false, 'reason', 'too_many'); end if;
  insert into public.rate_limits (bucket) values ('child:' || me);
  select student_id into s from public.parent_codes where code = upper(regexp_replace(p_code, '\s', '', 'g'));
  if s is null then return jsonb_build_object('ok', false, 'reason', 'code'); end if;
  insert into public.parent_links (parent_id, student_id) values (me, s) on conflict do nothing;
  insert into public.notifications (recipient_id, kind, title, body, link)
  select s, 'class', 'A parent joined your account', full_name || ' can now see your marks, attendance and deadlines.', '/portal#class' from public.profiles where id = me;
  return jsonb_build_object('ok', true, 'name', (select full_name from public.profiles where id = s));
end $$;

create or replace function public.my_children() returns table (id uuid, name text, code text, level text)
language sql stable security definer set search_path = public as $$
  select p.id, p.full_name, p.code, p.level from public.parent_links l join public.profiles p on p.id = l.student_id
  where l.parent_id = auth.uid() order by l.created_at
$$;

-- Marks, attendance, deadlines and comments. Never the answers themselves.
create or replace function public.child_report(p_student uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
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
    'attendance', (select jsonb_build_object('present', count(*) filter (where status = 'present'), 'late', count(*) filter (where status = 'late'), 'absent', count(*) filter (where status = 'absent'))
        from public.attendance where student_id = p_student and on_date > current_date - 60),
    'absences', (select coalesce(jsonb_agg(jsonb_build_object('on', a.on_date, 'status', a.status, 'teacher', t.display_name) order by a.on_date desc), '[]')
        from (select * from public.attendance where student_id = p_student and status <> 'present' order by on_date desc limit 8) a join public.teachers t on t.id = a.teacher_id),
    'work', (select coalesce(jsonb_agg(x order by x.due desc), '[]') from (select a.title, a.due_at due, t.display_name teacher, a.max_marks "max", s.marks, s.feedback, s.submitted_at
        from public.assignments a join public.class_members cm on cm.teacher_id = a.teacher_id and cm.student_id = p_student and cm.status = 'active'
        join public.teachers t on t.id = a.teacher_id left join public.submissions s on s.assignment_id = a.id and s.student_id = p_student
        where a.due_at > now() - interval '60 days' and (s.submitted_at is not null or a.due_at > cm.joined_at) order by a.due_at desc limit 12) x),
    'tests', (select coalesce(jsonb_agg(x order by x."on" desc), '[]') from (select m.title, m.on_date "on", m.marks, m.max_marks "max", m.comment, t.display_name teacher
        from public.test_marks m join public.teachers t on t.id = m.teacher_id where m.student_id = p_student order by m.on_date desc limit 12) x),
    'plan_week', (select jsonb_build_object('done', count(*) filter (where done_at is not null), 'all', count(*)) from public.planner_tasks
        where student_id = p_student and day >= date_trunc('week', now())::date and day < date_trunc('week', now())::date + 7));
end $$;

-- ───────────────────────── teacher look ─────────────────────────
create or replace function public.set_my_theme(p_theme jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_teacher() then raise exception 'teachers only'; end if;
  if coalesce(p_theme->>'bg', '') !~ '^#[0-9a-fA-F]{6}$' or coalesce(p_theme->>'ink', '') !~ '^#[0-9a-fA-F]{6}$' or coalesce(p_theme->>'accent', '') !~ '^#[0-9a-fA-F]{6}$'
     or coalesce(p_theme->>'font', '') not in ('poster', 'classic', 'clean', 'typewriter') then raise exception 'bad theme'; end if;
  update public.teachers set theme = jsonb_build_object('bg', p_theme->>'bg', 'ink', p_theme->>'ink', 'accent', p_theme->>'accent', 'font', p_theme->>'font', 'line', left(p_theme->>'line', 90))
  where id = auth.uid();
end $$;
create or replace function public.teacher_site(p_slug text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('slug', t.slug, 'name', t.display_name, 'title', t.title, 'bio', t.bio, 'subjects', t.subjects, 'levels', t.levels, 'city', t.city,
    'photo', t.photo_path, 'verified', t.verified, 'theme', t.theme,
    'subject_names', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'code', s.code, 'level', s.level) order by s.level desc, s.sort), '[]') from public.subjects s where s.code = any (t.subjects)),
    'notes', (select coalesce(jsonb_agg(x), '[]') from (select n.id, n.title, n.topic, n.pages, n.visibility, s.name subject, s.code from public.notes n join public.subjects s on s.id = n.subject_id where n.teacher_id = t.id and n.published order by n.created_at desc limit 60) x),
    'lectures', (select coalesce(jsonb_agg(x), '[]') from (select l.title, l.topic, l.duration_min, s.name subject from public.lectures l join public.subjects s on s.id = l.subject_id where l.teacher_id = t.id and l.published order by l.created_at desc limit 60) x))
  from public.teachers t join public.profiles p on p.id = t.id where t.slug = p_slug and t.is_public and p.status = 'active'
$$;

-- ───────────────────────── admin: setup fee, invoices, growth ─────────────────────────
create or replace function public.bill_setup(p_teacher uuid, p_amount int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  if p_amount is null or p_amount < 1 or p_amount > 5000000 then raise exception 'amount'; end if;
  if exists (select 1 from public.invoices where teacher_id = p_teacher and kind = 'setup') then raise exception 'already billed'; end if;
  update public.teachers set setup_fee = p_amount where id = p_teacher;
  insert into public.invoices (teacher_id, month, students, rate, amount_pkr, kind) values (p_teacher, date_trunc('month', now())::date, 0, 0, p_amount, 'setup');
  insert into public.notifications (recipient_id, kind, title, body, link) values (p_teacher, 'payment', 'Setup invoice', 'Rs ' || p_amount || ', paid once.', '/#billing');
  insert into public.audit_log (actor_id, action, target, detail) values (auth.uid(), 'invoice.setup', p_teacher::text, jsonb_build_object('amount', p_amount));
end $$;

create or replace function public.generate_invoices(p_month date) returns int
language plpgsql security definer set search_path = public as $$
declare m date := date_trunc('month', p_month)::date; n int;
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  insert into public.invoices (teacher_id, month, students, rate, amount_pkr)
  select t.id, m, c.n, t.rate_per_student, c.n * t.rate_per_student
  from public.teachers t
  join lateral (select count(*)::int n from public.class_members cm
                where cm.teacher_id = t.id and cm.joined_at < (m + interval '1 month')
                  and (cm.removed_at is null or cm.removed_at >= m)) c on c.n > 0
  on conflict (teacher_id, month, kind) do nothing;
  get diagnostics n = row_count;
  insert into public.notifications (recipient_id, kind, title, body, link)
  select i.teacher_id, 'payment', 'Invoice for ' || to_char(m, 'Mon YYYY'), i.students || ' students × Rs ' || i.rate || ' = Rs ' || i.amount_pkr, '/#billing'
  from public.invoices i where i.month = m and i.kind = 'monthly' and i.created_at > now() - interval '1 minute';
  insert into public.audit_log (actor_id, action, target) values (auth.uid(), 'invoices.generate', m::text);
  return n;
end $$;

-- The numbers an investor asks for, all counted from real rows.
create or replace function public.admin_growth() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare mrr_s numeric; mrr_t numeric; cost numeric; paying int; studs int;
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  select coalesce(sum(pl.price_pkr), 0), count(*) into mrr_s, paying from (select distinct on (student_id) plan_id from public.subscriptions
    where status = 'active' and payment_id is not null and now() between starts_at and ends_at order by student_id, ends_at desc) s join public.plans pl on pl.id = s.plan_id;
  select coalesce(sum(t.rate_per_student), 0) into mrr_t from public.class_members cm join public.teachers t on t.id = cm.teacher_id where cm.status = 'active';
  select coalesce(sum(cost_pkr), 0) into cost from public.checks where created_at > now() - interval '30 days';
  select count(*) into studs from public.profiles where role = 'student';
  return jsonb_build_object('mrr_students', mrr_s, 'mrr_teachers', mrr_t, 'ai_cost_30', cost, 'paying', paying, 'students', studs,
    'active_7', (select count(distinct student_id) from public.checks where created_at > now() - interval '7 days'),
    'active_30', (select count(distinct student_id) from public.checks where created_at > now() - interval '30 days'),
    'parents', (select count(*) from public.profiles where role = 'parent'), 'teachers', (select count(*) from public.teachers),
    'renewals', (select jsonb_build_object('ended', count(*), 'renewed', count(*) filter (where exists (select 1 from public.subscriptions n where n.student_id = s.student_id and n.created_at > s.created_at)))
       from public.subscriptions s where s.payment_id is not null and s.ends_at between now() - interval '60 days' and now()),
    'months', (select jsonb_agg(jsonb_build_object('m', to_char(g, 'Mon'), 'new', (select count(*) from public.profiles where role = 'student' and date_trunc('month', created_at) = g),
       'checks', (select count(*) from public.checks where not is_demo and status = 'done' and date_trunc('month', created_at) = g),
       'revenue', (select coalesce(sum(amount_pkr), 0) from public.payments where status = 'approved' and date_trunc('month', reviewed_at) = g)) order by g)
       from generate_series(date_trunc('month', now()) - interval '5 months', date_trunc('month', now()), interval '1 month') g));
end $$;

-- ───────────────────────── who may call what ─────────────────────────
revoke all on function public.promote_invited(), public.tell_class(), public.handle_new_user() from public, anon, authenticated;
do $$ declare f text; begin
  foreach f in array array['planner_catch_up(date)', 'submit_work(bigint,text,text[])', 'mark_work(bigint,uuid,numeric,text)', 'assignment_board(bigint)', 'my_live()', 'join_live(bigint)',
    'save_register(date,jsonb)', 'save_marks(text,date,int,jsonb)', 'my_parent_code(boolean)', 'link_child(text,uuid)', 'my_children()', 'child_report(uuid)', 'set_my_theme(jsonb)',
    'bill_setup(uuid,int)', 'admin_growth()'] loop
    execute 'revoke all on function public.' || f || ' from public, anon'; execute 'grant execute on function public.' || f || ' to authenticated, service_role';
  end loop;
end $$;
grant execute on function public.teacher_site(text) to anon, authenticated;
