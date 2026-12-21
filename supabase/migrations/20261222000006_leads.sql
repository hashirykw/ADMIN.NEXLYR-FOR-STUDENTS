-- Nexlyr for Students · people who asked for a demo or a call. Anyone may add one through ask_for_demo(); only admins read them.
create table public.leads (
  id         bigserial primary key,
  who        text not null check (who in ('student', 'parent', 'teacher')),
  name       text not null check (char_length(name) between 2 and 80),
  phone      text not null check (char_length(regexp_replace(phone, '\D', '', 'g')) between 7 and 15),
  detail     text check (char_length(detail) <= 300),
  page       text check (char_length(page) <= 120),
  status     text not null default 'new' check (status in ('new', 'contacted', 'joined', 'closed')),
  created_at timestamptz not null default now()
);
create index on public.leads (status, created_at desc);
alter table public.leads enable row level security;
create policy leads_admin on public.leads for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant select, update, delete on public.leads to authenticated;
grant all on public.leads to service_role;

create or replace function public.ask_for_demo(p_who text, p_name text, p_phone text, p_detail text default null, p_page text default null) returns boolean
language plpgsql security definer set search_path = public as $$
declare d text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
begin
  if p_who not in ('student', 'parent', 'teacher') or char_length(trim(p_name)) < 2 or char_length(d) not between 7 and 15 then return false; end if;
  -- same number twice in a day: accept quietly, store nothing. A flood from bots: refuse.
  if exists (select 1 from public.leads where regexp_replace(phone, '\D', '', 'g') = d and created_at > now() - interval '1 day') then return true; end if;
  if (select count(*) from public.leads where created_at > now() - interval '10 minutes') >= 60 then return false; end if;
  insert into public.leads (who, name, phone, detail, page) values (p_who, left(trim(p_name), 80), left(trim(p_phone), 24), left(p_detail, 300), left(p_page, 120));
  insert into public.notifications (recipient_id, kind, title, body, link)
  select id, 'payment', 'New lead: ' || left(trim(p_name), 60), p_who || ', ' || left(trim(p_phone), 24), '/#leads' from public.profiles where role = 'admin' and status = 'active';
  return true;
end $$;
revoke all on function public.ask_for_demo(text, text, text, text, text) from public;
grant execute on function public.ask_for_demo(text, text, text, text, text) to anon, authenticated;
