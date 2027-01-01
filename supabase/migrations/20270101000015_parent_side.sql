-- The parent side, complete: past papers practised, this week's plan, and updates as often as the parent wants. Safe to run twice.

-- ───────── past papers a student has finished ─────────
-- The student's own browser keeps the list; this is the copy their parent can see.
create table if not exists public.practised (
  student_id uuid not null references public.profiles (id) on delete cascade,
  subject text not null check (subject ~ '^[A-Z]{1,3}-[0-9A-Z]{3,6}$'),
  session text not null check (length(session) between 1 and 40),
  pct int check (pct between 0 and 100),
  done_on date not null default (now() at time zone 'Asia/Karachi')::date,
  primary key (student_id, subject, session)
);
alter table public.practised enable row level security;
revoke all on public.practised from anon, authenticated;
grant all on public.practised to service_role;

-- p = [{"s": "O-5070", "k": "2025m", "p": 74, "off": false}, …]. off = the student took the tick away.
create or replace function public.save_practised(p jsonb) returns boolean
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
  if public.my_role() is distinct from 'student' then return false; end if;
  if jsonb_typeof(p) is distinct from 'array' or jsonb_array_length(p) > 800 then return false; end if;
  delete from public.practised t using jsonb_array_elements(p) x
   where t.student_id = me and t.subject = x ->> 's' and t.session = x ->> 'k' and coalesce((x ->> 'off')::boolean, false);
  insert into public.practised (student_id, subject, session, pct)
  select distinct on (x ->> 's', x ->> 'k') me, x ->> 's', x ->> 'k',
         case when x ->> 'p' ~ '^\d{1,3}$' and (x ->> 'p')::int <= 100 then (x ->> 'p')::int end
    from jsonb_array_elements(p) x
   where x ->> 's' ~ '^[A-Z]{1,3}-[0-9A-Z]{3,6}$' and length(x ->> 'k') between 1 and 40 and not coalesce((x ->> 'off')::boolean, false)
      on conflict (student_id, subject, session) do update set pct = coalesce(excluded.pct, practised.pct);
  return true;
end $$;
revoke all on function public.save_practised(jsonb) from public, anon;
grant execute on function public.save_practised(jsonb) to authenticated;

-- ───────── what a parent sees ─────────
do $$ begin
  if to_regprocedure('public.child_report_base(uuid)') is null then
    alter function public.child_report(uuid) rename to child_report_base;
  end if;
end $$;
revoke all on function public.child_report_base(uuid) from public, anon, authenticated;

create or replace function public.child_report(p_student uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t date := (now() at time zone 'Asia/Karachi')::date;
begin
  if not exists (select 1 from public.parent_links where parent_id = auth.uid() and student_id = p_student) then raise exception 'not allowed'; end if;
  return public.child_report_base(p_student) || jsonb_build_object(
    'practised', (select coalesce(jsonb_agg(jsonb_build_object('s', subject, 'k', session, 'p', pct) order by subject, session desc), '[]') from public.practised where student_id = p_student),
    'practised_days', (select jsonb_agg((select count(*) from public.practised q where q.student_id = p_student and q.done_on = g::date) order by g) from generate_series(t - 9, t, interval '1 day') g),
    'plan_tasks', (select coalesce(jsonb_agg(jsonb_build_object('title', title, 'day', day, 'minutes', minutes, 'done', done_at is not null) order by day, id), '[]')
                     from (select * from public.planner_tasks where student_id = p_student and day >= date_trunc('week', t)::date and day < t + 7 order by day, id limit 40) x));
end $$;
revoke all on function public.child_report(uuid) from public, anon;
grant execute on function public.child_report(uuid) to authenticated;

-- ───────── updates ─────────
create table if not exists public.parent_updates (
  parent_id uuid primary key references public.profiles (id) on delete cascade,
  every int not null default 14 check (every in (0, 2, 3, 4, 7, 14, 30)),
  next_on date not null
);
create table if not exists public.parent_update_items (
  id bigint generated always as identity primary key,
  parent_id uuid not null references public.profiles (id) on delete cascade,
  student_id uuid not null references public.profiles (id) on delete cascade,
  title text not null, body text not null, on_date date not null
);
create index if not exists parent_update_items_who on public.parent_update_items (parent_id, student_id, on_date desc);
alter table public.parent_updates enable row level security;
alter table public.parent_update_items enable row level security;
revoke all on public.parent_updates, public.parent_update_items from anon, authenticated;
grant all on public.parent_updates, public.parent_update_items to service_role;

-- one plain sentence or two about the days from p_from up to, and not including, p_to
create or replace function public.update_line(p_student uuid, p_from date, p_to date) returns text
language plpgsql stable security definer set search_path = public as $$
declare a int; n int; was int; mins int; pap int; weak text; out text := ''; f timestamptz := p_from::timestamp at time zone 'Asia/Karachi'; u timestamptz := p_to::timestamp at time zone 'Asia/Karachi';
begin
  select round(avg(marks_awarded * 100.0 / max_marks)), count(*) into a, n from public.checks where student_id = p_student and status = 'done' and not is_demo and marks_awarded is not null and created_at >= f and created_at < u;
  select round(avg(marks_awarded * 100.0 / max_marks)) into was from public.checks where student_id = p_student and status = 'done' and not is_demo and marks_awarded is not null and created_at >= f - (u - f) and created_at < f;
  select coalesce((select sum(seconds) from public.study_days where student_id = p_student and day >= p_from and day < p_to), 0) / 60
       + coalesce((select sum(minutes) from public.planner_tasks where student_id = p_student and done_at >= f and done_at < u), 0) into mins;
  select count(*) into pap from public.practised where student_id = p_student and done_on >= p_from and done_on < p_to;
  select s.name into weak from public.checks c join public.subjects s on s.id = c.subject_id where c.student_id = p_student and c.status = 'done' and not c.is_demo and c.marks_awarded is not null and c.created_at >= f and c.created_at < u
   group by s.name having count(*) > 0 order by avg(c.marks_awarded * 100.0 / c.max_marks) limit 1;
  if n > 0 then
    out := 'Average ' || a || '%' || case when was is not null and a > was then ', up ' || (a - was) when was is not null and a < was then ', down ' || (was - a) else '' end || '. '
        || n || case when n = 1 then ' paper' else ' papers' end || ' checked';
  else out := 'No papers checked'; end if;
  if pap > 0 then out := out || ', ' || pap || case when pap = 1 then ' past paper' else ' past papers' end || ' practised'; end if;
  if mins > 0 then out := out || ', ' || case when mins >= 60 then mins / 60 || 'h ' || case when mins % 60 > 0 then mins % 60 || 'm ' else '' end else mins || ' minutes ' end || 'studied'; end if;
  out := out || '.';
  if weak is not null then out := out || ' ' || weak || ' needs the most time.'; end if;
  return out;
end $$;
revoke all on function public.update_line(uuid, date, date) from public, anon, authenticated;

-- p_every: 2, 3, 4, 7, 14 or 30 days, 0 = off, null = just read. Updates that came due since the last visit are written first.
create or replace function public.my_updates(p_every int default null, p_student uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); t date := (now() at time zone 'Asia/Karachi')::date; r public.parent_updates; i int := 0;
begin
  if public.my_role() is distinct from 'parent' then raise exception 'parents only'; end if;
  insert into public.parent_updates (parent_id, next_on) values (me, t + 14) on conflict do nothing;
  select * into r from public.parent_updates where parent_id = me for update;
  while r.every > 0 and r.next_on <= t and i < 6 loop
    insert into public.parent_update_items (parent_id, student_id, title, body, on_date)
    select me, l.student_id, split_part(p.full_name, ' ', 1) || '''s progress', public.update_line(l.student_id, r.next_on - r.every, r.next_on), r.next_on
      from public.parent_links l join public.profiles p on p.id = l.student_id where l.parent_id = me and l.created_at < (r.next_on::timestamp at time zone 'Asia/Karachi');
    r.next_on := r.next_on + r.every; i := i + 1;
  end loop;
  if r.every > 0 and r.next_on <= t then r.next_on := t + r.every; end if;
  if p_every is not null and p_every in (0, 2, 3, 4, 7, 14, 30) and p_every <> r.every then r.every := p_every; r.next_on := t + greatest(p_every, 1); end if;
  update public.parent_updates set every = r.every, next_on = r.next_on where parent_id = me;
  return jsonb_build_object('every', r.every, 'next', r.next_on,
    'items', (select coalesce(jsonb_agg(jsonb_build_object('title', title, 'body', body, 'at', on_date) order by on_date desc), '[]')
                from (select * from public.parent_update_items where parent_id = me and (p_student is null or student_id = p_student) order by on_date desc limit 8) x),
    'previews', case when exists (select 1 from public.parent_links where parent_id = me and student_id = p_student)
                then (select jsonb_object_agg(d::text, public.update_line(p_student, t + 1 - d, t + 1)) from unnest(array[2, 3, 4, 7, 14, 30]) d) end);
end $$;
revoke all on function public.my_updates(int, uuid) from public, anon;
grant execute on function public.my_updates(int, uuid) to authenticated;

-- ───────── the note a student gets when a parent joins says what is really shared ─────────
create or replace function public.link_child(p_code text, p_parent uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s uuid; me uuid := coalesce(auth.uid(), p_parent); r text; fresh int;
begin
  select role into r from public.profiles where id = me and status = 'active';
  if r is distinct from 'parent' then raise exception 'parents only'; end if;
  if (select count(*) from public.rate_limits where bucket = 'child:' || me and created_at > now() - interval '1 hour') >= 10 then
    return jsonb_build_object('ok', false, 'reason', 'too_many'); end if;
  insert into public.rate_limits (bucket) values ('child:' || me);
  select student_id into s from public.parent_codes where code = upper(regexp_replace(p_code, '\s', '', 'g'));
  if s is null then return jsonb_build_object('ok', false, 'reason', 'code'); end if;
  insert into public.parent_links (parent_id, student_id) values (me, s) on conflict do nothing;
  get diagnostics fresh = row_count;
  if fresh > 0 then
    insert into public.notifications (recipient_id, kind, title, body, link)
    select s, 'class', 'A parent joined your account', full_name || ' can now see your marks, past papers, study plan and deadlines. Never your written answers.', '/portal#class' from public.profiles where id = me;
  end if;
  return jsonb_build_object('ok', true, 'name', (select full_name from public.profiles where id = s));
end $$;
