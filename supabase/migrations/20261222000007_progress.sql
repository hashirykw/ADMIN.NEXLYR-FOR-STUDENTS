-- Progress: what each student has watched, and the numbers behind every graph.
-- Safe to run once on top of 001-006. Nothing existing is changed.

create table public.lecture_progress (
  student_id uuid not null references public.profiles (id) on delete cascade,
  lecture_id bigint not null references public.lectures (id) on delete cascade,
  position_s int not null default 0 check (position_s >= 0),      -- where to pick up again
  watched_s  int not null default 0 check (watched_s >= 0),       -- real playing time
  length_s   int not null default 0 check (length_s >= 0),
  done_at    timestamptz,
  updated_at timestamptz not null default now(),
  primary key (student_id, lecture_id)
);
create index on public.lecture_progress (lecture_id);

create table public.study_days (
  student_id uuid not null references public.profiles (id) on delete cascade,
  day        date not null,
  seconds    int not null default 0 check (seconds between 0 and 86400),
  primary key (student_id, day)
);

alter table public.lecture_progress enable row level security;
alter table public.study_days enable row level security;
revoke all on public.lecture_progress, public.study_days from anon, authenticated;
grant select on public.lecture_progress, public.study_days to authenticated;
grant all on public.lecture_progress, public.study_days to service_role;
create policy "own progress" on public.lecture_progress for select to authenticated using (student_id = auth.uid());
create policy "own study days" on public.study_days for select to authenticated using (student_id = auth.uid());

-- Called by the player every half minute. Only counts time that has really passed.
create or replace function public.save_watch(p_lecture bigint, p_position int, p_length int, p_add int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); was public.lecture_progress; ad int; len int; pos int; fin timestamptz;
begin
  if me is null or public.my_role() <> 'student' then return jsonb_build_object('ok', false); end if;
  if public.get_lecture(p_lecture) is null then return jsonb_build_object('ok', false); end if;
  len := least(greatest(coalesce(p_length, 0), 0), 43200); pos := least(greatest(coalesce(p_position, 0), 0), greatest(len, 0));
  select * into was from public.lecture_progress where student_id = me and lecture_id = p_lecture for update;
  ad := least(greatest(coalesce(p_add, 0), 0), 90);
  if was.student_id is not null then ad := least(ad, ceil(extract(epoch from now() - was.updated_at))::int * 2); end if;   -- 2x speed is allowed
  fin := case when was.done_at is not null then was.done_at
              when len > 0 and pos >= len * 0.9 and coalesce(was.watched_s, 0) + ad >= len * 0.4 then now() end;
  insert into public.lecture_progress (student_id, lecture_id, position_s, watched_s, length_s, done_at)
  values (me, p_lecture, pos, ad, len, fin)
  on conflict (student_id, lecture_id) do update set position_s = excluded.position_s, watched_s = least(lecture_progress.watched_s + ad, 200000),
    length_s = greatest(excluded.length_s, lecture_progress.length_s), done_at = fin, updated_at = now();
  if ad > 0 then
    insert into public.study_days (student_id, day, seconds) values (me, (now() at time zone 'Asia/Karachi')::date, ad)
    on conflict (student_id, day) do update set seconds = least(study_days.seconds + ad, 86400);
  end if;
  return jsonb_build_object('ok', true, 'done', fin is not null);
end $$;

-- One student's numbers for a period and the period before it. Internal: only the three wrappers below may call it.
create or replace function public.student_stats(p_student uuid, p_days int) returns jsonb
language sql stable security definer set search_path = public as $$
  with k as (select case when p_days in (7, 30, 90) then p_days else 30 end n, (now() at time zone 'Asia/Karachi')::date t),
  days as (select g::date d, g::date > k.t - k.n cur from k, generate_series(k.t - (k.n * 2 - 1), k.t, interval '1 day') g),
  ch as (select (created_at at time zone 'Asia/Karachi')::date d, marks_awarded m, max_marks x, subject_id from public.checks, k
         where student_id = p_student and status = 'done' and not is_demo and marks_awarded is not null and created_at > now() - make_interval(days => greatest(k.n * 2, 84) + 1)),
  pl as (select (done_at at time zone 'Asia/Karachi')::date d, minutes from public.planner_tasks, k where student_id = p_student and done_at > now() - make_interval(days => greatest(k.n * 2, 84) + 1)),
  st as (select day d, seconds from public.study_days, k where student_id = p_student and day > k.t - greatest(k.n * 2, 84) - 1),
  s as (select days.d, days.cur, (select round(avg(m * 100.0 / x)) from ch where ch.d = days.d) a, (select count(*) from ch where ch.d = days.d) c,
          (coalesce((select sum(seconds) from st where st.d = days.d), 0) / 60 + coalesce((select sum(minutes) from pl where pl.d = days.d), 0))::int mi,
          (select count(*) from pl where pl.d = days.d) ta from days),
  tot as (select k.n, k.t,
          (select round(avg(m * 100.0 / x)) from ch where d > k.t - k.n) a1, (select round(avg(m * 100.0 / x)) from ch where d > k.t - k.n * 2 and d <= k.t - k.n) a0 from k),
  heat as (select g::date d, least(99, (select count(*) from ch where ch.d = g::date) + (select count(*) from pl where pl.d = g::date) + (select count(*) from st where st.d = g::date and seconds >= 60)) n
           from k, generate_series(k.t - 83, k.t, interval '1 day') g)
  select jsonb_build_object('days', tot.n, 'today', tot.t,
    'now', (select jsonb_build_object('avg', tot.a1, 'checks', sum(c), 'minutes', sum(mi), 'tasks', sum(ta)) from s where cur),
    'prev', (select jsonb_build_object('avg', tot.a0, 'checks', sum(c), 'minutes', sum(mi), 'tasks', sum(ta)) from s where not cur),
    'series', (select jsonb_agg(jsonb_build_object('d', d, 'avg', a, 'checks', c, 'minutes', mi, 'tasks', ta) order by d) from s where cur),
    'before', (select jsonb_agg(jsonb_build_object('d', d, 'avg', a, 'checks', c, 'minutes', mi, 'tasks', ta) order by d) from s where not cur),
    'subjects', (select coalesce(jsonb_agg(x order by x.pct), '[]') from (select sb.name, sb.code, sb.level, count(*) filter (where ch.d > tot.t - tot.n) n,
         round(avg(ch.m * 100.0 / ch.x) filter (where ch.d > tot.t - tot.n)) pct, round(avg(ch.m * 100.0 / ch.x) filter (where ch.d <= tot.t - tot.n and ch.d > tot.t - tot.n * 2)) was
         from ch join public.subjects sb on sb.id = ch.subject_id group by 1, 2, 3 having count(*) filter (where ch.d > tot.t - tot.n) > 0) x),
    'heat', (select jsonb_agg(n order by d) from heat))
  from tot
$$;

create or replace function public.my_stats(p_days int default 30) returns jsonb
language sql stable security definer set search_path = public as $$ select case when auth.uid() is not null then public.student_stats(auth.uid(), p_days) end $$;

create or replace function public.child_stats(p_student uuid, p_days int default 30) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from public.parent_links where parent_id = auth.uid() and student_id = p_student) then raise exception 'not allowed'; end if;
  return public.student_stats(p_student, p_days);
end $$;

-- A teacher's whole class: only their own members, and only answers checked through their class.
create or replace function public.teacher_stats(p_days int default 30) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid(); n int := case when p_days in (7, 30, 90) then p_days else 30 end; t date := (now() at time zone 'Asia/Karachi')::date; r jsonb;
begin
  if not public.is_teacher() then raise exception 'teachers only'; end if;
  with mem as (select cm.student_id id, p.full_name nm, p.code, cm.joined_at from public.class_members cm join public.profiles p on p.id = cm.student_id where cm.teacher_id = me and cm.status = 'active'),
  days as (select g::date d, g::date > t - n cur from generate_series(t - (n * 2 - 1), t, interval '1 day') g),
  ch as (select (c.created_at at time zone 'Asia/Karachi')::date d, c.created_at, c.marks_awarded m, c.max_marks x, c.subject_id, c.student_id from public.checks c join mem on mem.id = c.student_id
         where c.teacher_id = me and c.status = 'done' and not c.is_demo and c.marks_awarded is not null and c.created_at > now() - make_interval(days => n * 2 + 1)),
  att as (select a.on_date d, a.status, a.student_id from public.attendance a join mem on mem.id = a.student_id where a.teacher_id = me and a.on_date > t - n * 2),
  s as (select days.d, days.cur, (select round(avg(m * 100.0 / x)) from ch where ch.d = days.d) a, (select count(*) from ch where ch.d = days.d) c,
          (select count(distinct student_id) from ch where ch.d = days.d) ac, (select round(count(*) filter (where status <> 'absent') * 100.0 / nullif(count(*), 0)) from att where att.d = days.d) pr from days),
  wk as (select a.id, a.due_at, mem.id st, sub.submitted_at from public.assignments a cross join mem left join public.submissions sub on sub.assignment_id = a.id and sub.student_id = mem.id
         where a.teacher_id = me and a.due_at between now() - make_interval(days => n) and now() and a.due_at > mem.joined_at)
  select jsonb_build_object('days', n, 'today', t,
    'now', jsonb_build_object('avg', (select round(avg(m * 100.0 / x)) from ch where d > t - n), 'checks', (select count(*) from ch where d > t - n), 'active', (select count(distinct student_id) from ch where d > t - n),
           'attendance', (select round(count(*) filter (where status <> 'absent') * 100.0 / nullif(count(*), 0)) from att where d > t - n)),
    'prev', jsonb_build_object('avg', (select round(avg(m * 100.0 / x)) from ch where d <= t - n), 'checks', (select count(*) from ch where d <= t - n and d > t - n * 2), 'active', (select count(distinct student_id) from ch where d <= t - n and d > t - n * 2),
           'attendance', (select round(count(*) filter (where status <> 'absent') * 100.0 / nullif(count(*), 0)) from att where d <= t - n)),
    'series', (select jsonb_agg(jsonb_build_object('d', d, 'avg', a, 'checks', c, 'active', ac, 'attendance', pr) order by d) from s where cur),
    'before', (select jsonb_agg(jsonb_build_object('d', d, 'avg', a, 'checks', c, 'active', ac, 'attendance', pr) order by d) from s where not cur),
    'handed', (select jsonb_build_object('due', count(*), 'in', count(submitted_at), 'late', count(*) filter (where submitted_at > due_at)) from wk),
    'bands', (select jsonb_build_array(count(*) filter (where p < 40), count(*) filter (where p >= 40 and p < 50), count(*) filter (where p >= 50 and p < 60), count(*) filter (where p >= 60 and p < 70), count(*) filter (where p >= 70 and p < 80), count(*) filter (where p >= 80))
              from (select m * 100.0 / x p from ch where d > t - n) q),
    'subjects', (select coalesce(jsonb_agg(q order by q.pct), '[]') from (select sb.name, sb.code, sb.level, count(*) n, round(avg(ch.m * 100.0 / ch.x)) pct from ch join public.subjects sb on sb.id = ch.subject_id where ch.d > t - n group by 1, 2, 3) q),
    'students', (select coalesce(jsonb_agg(q order by q.pct nulls first, q.name), '[]') from (select mem.id, mem.nm "name", mem.code,
          (select round(avg(m * 100.0 / x)) from ch where ch.student_id = mem.id and d > t - n) pct, (select round(avg(m * 100.0 / x)) from ch where ch.student_id = mem.id and d <= t - n) was,
          (select count(*) from ch where ch.student_id = mem.id and d > t - n) checks, (select max(created_at) from ch where ch.student_id = mem.id) last,
          (select round(count(*) filter (where status <> 'absent') * 100.0 / nullif(count(*), 0)) from att where att.student_id = mem.id and d > t - n) attendance,
          (select count(*) from wk where wk.st = mem.id and submitted_at is null) missing from mem) q),
    'lectures', (select coalesce(jsonb_agg(q), '[]') from (select l.id, l.title, count(lp.student_id) seen, count(lp.done_at) done, (select count(*) from mem) of from public.lectures l
          left join public.lecture_progress lp on lp.lecture_id = l.id and lp.student_id in (select id from mem) where l.teacher_id = me and l.published group by l.id, l.title order by max(l.created_at) desc limit 8) q)) into r;
  return r;
end $$;

revoke execute on function public.student_stats(uuid, int) from public, anon, authenticated;
revoke execute on function public.save_watch(bigint, int, int, int), public.my_stats(int), public.child_stats(uuid, int), public.teacher_stats(int) from public, anon;
grant execute on function public.save_watch(bigint, int, int, int), public.my_stats(int), public.child_stats(uuid, int), public.teacher_stats(int) to authenticated;
