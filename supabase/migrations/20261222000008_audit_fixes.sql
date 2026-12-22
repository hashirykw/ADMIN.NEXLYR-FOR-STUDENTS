-- 008: fixes from the December audit.
-- 1. Without an AI key the checker used to hand out length-based sample marks. It now says it isn't ready and stores nothing.
create or replace function public.reserve_check(p_student uuid, p_subject integer, p_paper text, p_label text, p_question text, p_question_paths text[], p_max_marks integer, p_mark_scheme text, p_answer text, p_answer_paths text[], p_demo boolean)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare e record; used int; s public.settings; spent numeric; new_id uuid;
begin
  if p_demo then return jsonb_build_object('ok', false, 'reason', 'not_ready'); end if;
  perform pg_advisory_xact_lock(hashtext('check:' || p_student));
  select * into s from public.settings where id = 1;
  if exists (select 1 from public.profiles where id = p_student and status <> 'active') then return jsonb_build_object('ok', false, 'reason', 'suspended'); end if;
  if s.ai_paused then return jsonb_build_object('ok', false, 'reason', 'paused', 'message', s.pause_message); end if;
  select coalesce(sum(cost_pkr), 0) into spent from public.checks where created_at >= date_trunc('month', now());
  if spent >= s.monthly_budget_pkr then return jsonb_build_object('ok', false, 'reason', 'paused', 'message', s.pause_message); end if;
  select * into e from public.entitlement(p_student);
  used := public.checks_used(p_student);
  if used >= e.checks_limit then return jsonb_build_object('ok', false, 'reason', 'quota', 'used', used, 'limit', e.checks_limit, 'plan', e.plan_name); end if;
  if e.max_marks is not null and p_max_marks > e.max_marks then return jsonb_build_object('ok', false, 'reason', 'too_long', 'max', e.max_marks, 'plan', e.plan_name); end if;
  if coalesce(array_length(p_answer_paths, 1), 0) + coalesce(array_length(p_question_paths, 1), 0) > 0 and not e.photo_answers then return jsonb_build_object('ok', false, 'reason', 'photos', 'plan', e.plan_name); end if;
  insert into public.checks (student_id, subject_id, paper, question_label, question, question_paths, max_marks, mark_scheme, answer_text, answer_paths, source, teacher_id, is_demo)
  values (p_student, p_subject, left(p_paper, 120), left(p_label, 40), left(p_question, 8000), coalesce(p_question_paths, '{}'), p_max_marks, left(p_mark_scheme, 8000), left(p_answer, 20000), coalesce(p_answer_paths, '{}'), e.source, e.teacher_id, false)
  returning id into new_id;
  return jsonb_build_object('ok', true, 'id', new_id, 'used', used + 1, 'limit', e.checks_limit, 'source', e.source, 'teacher_id', e.teacher_id);
end $function$;
-- 2. Current models and their real prices.
update public.settings set model_main = 'claude-sonnet-5-6', main_in_usd_mtok = 2, main_out_usd_mtok = 10, light_in_usd_mtok = 0.1, light_out_usd_mtok = 0.5 where id = 1 and model_main = 'claude-sonnet-5-5';
-- 3. Signed-out visitors can no longer even call functions meant for signed-in people. Each one already checks who is asking; this is a second lock.
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prosecdef and p.proname in ('admin_overview','admin_students','admin_teachers','join_class','leave_class','my_account','notify','remove_student','review_check','review_payment','set_my_teacher_photo','teacher_overview','teacher_students','update_my_profile','update_my_teacher_page')
  loop execute format('revoke execute on function %s from public, anon', f.sig); execute format('grant execute on function %s to authenticated, service_role', f.sig); end loop;
end $$;
