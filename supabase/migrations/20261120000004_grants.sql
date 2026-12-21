-- Nexlyr for Students · Data API access.
-- New Supabase projects no longer expose public tables on their own, so every table the two sites
-- use is granted here by name. Row-level security (002) still decides which rows each person gets.

revoke all on all tables in schema public from anon, authenticated;
grant usage on schema public to anon, authenticated, service_role;

-- edge functions
grant all on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to service_role;

-- signed-out visitors: catalogue only (notes and teachers come through list_notes / public_teachers)
grant select on public.subjects, public.plans to anon;

-- signed-in people: reads, filtered by row security
grant select on public.profiles, public.teachers, public.class_members, public.subjects, public.plans,
                public.subscriptions, public.payments, public.teacher_applications, public.invoices,
                public.notes, public.lectures, public.checks, public.check_reviews, public.settings,
                public.notifications, public.audit_log to authenticated;

-- writes the panel makes directly (row security limits them to admins, or a teacher's own material)
grant update on public.teachers, public.plans, public.invoices, public.settings to authenticated;
grant insert, update on public.subjects to authenticated;
grant insert, update, delete on public.notes, public.lectures to authenticated;
grant update (read_at) on public.notifications to authenticated;
grant delete on public.notifications to authenticated;
grant usage on sequence public.subjects_id_seq, public.notes_id_seq, public.lectures_id_seq to authenticated;

-- helpers that the row-security policies call as the person asking
grant execute on function public.my_role(), public.is_admin(), public.is_teacher() to anon, authenticated;
grant execute on function public.teaches(uuid), public.teaches_me(uuid) to authenticated;

-- storage: deleting a file needs read access to its row, so owners and admins can see their own
create policy notes_owner_read on storage.objects for select to authenticated
  using (bucket_id = 'notes' and (public.is_admin() or (storage.foldername(name))[1] = auth.uid()::text));
create policy avatars_owner_read on storage.objects for select to authenticated
  using (bucket_id = 'avatars' and (public.is_admin() or (storage.foldername(name))[1] = auth.uid()::text));
