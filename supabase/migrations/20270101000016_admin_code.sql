-- Admin login: a login added in the dashboard becomes an admin, and every admin action needs the authenticator app code.

-- The dashboard first saves a new login, then confirms it a moment later, so the old insert-only trigger never saw it confirmed.
-- Public sign-up always sends a confirmation email (confirmation_sent_at), so it can still never make an admin.
create or replace function public.promote_invited() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.email_confirmed_at is not null and new.confirmation_sent_at is null
     and exists (select 1 from public.admin_invites where email = lower(new.email))
     and exists (select 1 from public.profiles where id = new.id and role <> 'admin') then
    perform public.set_role(new.id, 'admin');
  end if;
  return new;
end $$;
revoke all on function public.promote_invited() from public, anon, authenticated;
drop trigger if exists zz_promote_confirmed on auth.users;
create trigger zz_promote_confirmed after update of email_confirmed_at on auth.users for each row
  when (old.email_confirmed_at is null and new.email_confirmed_at is not null) execute function public.promote_invited();

-- aal2 = this session typed the password and the 6-digit code from the app. A password alone opens nothing.
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.my_role() = 'admin' and auth.jwt() ->> 'aal' = 'aal2', false)
$$;
