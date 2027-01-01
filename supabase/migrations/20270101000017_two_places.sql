-- A student can be signed in on 2 devices at a time. Signing out on one frees it for another.
-- Counted by device, not by raw IP address: mobile and home internet change their IP often, and a strict IP lock would shut real students out.
-- The IP address of each device is kept, and the admin panel shows it.
create table public.sign_ins (
  user_id    uuid not null references public.profiles (id) on delete cascade,
  device     text not null check (char_length(device) <= 60),   -- the random id the browser keeps
  session_id uuid not null,
  label      text, ip text,
  first_at   timestamptz not null default now(), seen_at timestamptz not null default now(),
  primary key (user_id, device)
);
alter table public.sign_ins enable row level security;
revoke all on public.sign_ins from anon, authenticated;
grant select on public.sign_ins to service_role;

-- A place counts while its session exists and was used in the last 7 days, so a lost or wiped phone frees itself.
create or replace function public.places_in_use(p_user uuid) returns setof public.sign_ins
language sql stable security definer set search_path = public as $$
  select s.* from public.sign_ins s where s.user_id = p_user and s.seen_at > now() - interval '7 days'
     and exists (select 1 from auth.sessions x where x.id = s.session_id and x.user_id = p_user)
$$;

-- Called after every sign-in and now and then while the site is open. Over the limit: this session is ended and the two devices are named.
create or replace function public.claim_place(p_device text, p_label text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); sid uuid := nullif(auth.jwt() ->> 'session_id', '')::uuid; dev text; h jsonb; addr text; old uuid;
begin
  if me is null or sid is null then return jsonb_build_object('ok', false, 'reason', 'signin'); end if;
  if not exists (select 1 from public.profiles where id = me and role = 'student') then return jsonb_build_object('ok', true); end if;
  dev := case when p_device ~ '^[A-Za-z0-9-]{16,60}$' then p_device else sid::text end;
  perform pg_advisory_xact_lock(hashtext('place:' || me));
  if not exists (select 1 from auth.sessions where id = sid and user_id = me) then return jsonb_build_object('ok', false, 'reason', 'signin'); end if;
  if not exists (select 1 from public.places_in_use(me) where device = dev) and (select count(*) from public.places_in_use(me)) >= 2 then
    delete from auth.sessions where id = sid and user_id = me;
    return jsonb_build_object('ok', false, 'reason', 'places', 'places', (select jsonb_agg(coalesce(label, 'Another device') order by seen_at desc) from public.places_in_use(me)));
  end if;
  h := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::jsonb;
  addr := left(coalesce(h ->> 'cf-connecting-ip', trim(split_part(h ->> 'x-forwarded-for', ',', 1)), (select host(ip) from auth.sessions where id = sid)), 60);
  select session_id into old from public.sign_ins where user_id = me and device = dev;
  if old is distinct from sid then delete from auth.sessions where id = old and user_id = me; end if;   -- the same browser signed in again
  insert into public.sign_ins (user_id, device, session_id, label, ip) values (me, dev, sid, left(p_label, 60), addr)
  on conflict (user_id, device) do update set session_id = excluded.session_id, label = excluded.label, ip = excluded.ip, seen_at = now();
  delete from public.sign_ins s where s.user_id = me and not exists (select 1 from public.places_in_use(me) p where p.device = s.device);
  return jsonb_build_object('ok', true);
end $$;

-- A student's own work goes through my_role(). A third device that never asked for a place gets nothing.
create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as $$
  select p.role from public.profiles p where p.id = auth.uid() and p.status = 'active'
     and (p.role <> 'student' or coalesce(auth.jwt() ->> 'session_id', '') in (select session_id::text from public.places_in_use(p.id))
          or (select count(*) from public.places_in_use(p.id)) < 2)
$$;

-- Admin: where a student is signed in, and signing one device out.
create or replace function public.admin_places(p_student uuid) returns table (device text, label text, ip text, first_at timestamptz, seen_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin if not public.is_admin() then raise exception 'admins only'; end if;
  return query select p.device, p.label, p.ip, p.first_at, p.seen_at from public.places_in_use(p_student) p order by p.seen_at desc; end $$;
create or replace function public.admin_sign_out(p_student uuid, p_device text) returns void
language plpgsql security definer set search_path = public as $$
declare sid uuid;
begin if not public.is_admin() then raise exception 'admins only'; end if;
  delete from public.sign_ins where user_id = p_student and device = p_device returning session_id into sid;
  delete from auth.sessions where id = sid and user_id = p_student; end $$;

revoke all on function public.places_in_use(uuid), public.claim_place(text, text), public.admin_places(uuid), public.admin_sign_out(uuid, text) from public, anon, authenticated;
grant execute on function public.claim_place(text, text), public.admin_places(uuid), public.admin_sign_out(uuid, text) to authenticated;
