-- Long questions: any text length a student can paste, up to 20 files a side, PDFs, and whole papers up to 300 marks.
alter table public.checks drop constraint checks_max_marks_check;
alter table public.checks add constraint checks_max_marks_check check (max_marks between 1 and 300);
do $$
declare d text;
begin
  d := pg_get_functiondef('public.reserve_check(uuid,integer,text,text,text,text[],integer,text,text,text[],boolean)'::regprocedure);
  d := replace(d, 'left(p_question, 8000)', 'left(p_question, 300000)');
  d := replace(d, 'left(p_mark_scheme, 8000)', 'left(p_mark_scheme, 300000)');
  d := replace(d, 'left(p_answer, 20000)', 'left(p_answer, 300000)');
  -- a photo or PDF of the question is open to every plan; handwritten answers stay on the paid ones
  d := replace(d, 'coalesce(array_length(p_answer_paths, 1), 0) + coalesce(array_length(p_question_paths, 1), 0) > 0', 'coalesce(array_length(p_answer_paths, 1), 0) > 0');
  execute d;
  d := pg_get_functiondef('public.submit_work(bigint,text,text[])'::regprocedure);
  execute replace(d, 'left(p_answer, 20000)', 'left(p_answer, 300000)');
end $$;
update storage.buckets set file_size_limit = 20971520, allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'] where id = 'answers';
update public.plans set max_marks_per_check = null, features = array_replace(features, 'Questions up to 10 marks', 'Questions of any length') where id = 'free';
