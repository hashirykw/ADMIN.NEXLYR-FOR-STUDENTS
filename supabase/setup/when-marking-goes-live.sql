-- Run this once, AFTER the api function is deployed and ANTHROPIC_API_KEY is saved in Edge Functions, Secrets.
-- It checks waiting papers every minute, so a paper is finished even when the student has closed the page.
create extension if not exists pg_cron;
create extension if not exists pg_net;
select cron.schedule('mark-waiting-papers', '* * * * *', $$
  select net.http_post(url := 'https://pklonzjnwvtkddksfjza.supabase.co/functions/v1/api/ai-check',
    headers := '{"content-type":"application/json"}'::jsonb, body := '{"sweep":true}'::jsonb, timeout_milliseconds := 5000)
  where exists (select 1 from public.checks where status in ('received', 'marking', 'checking'))
$$);
-- the switch: papers are now marked by the checking model, not by hand
update public.settings set marking_on = true where id = 1;
-- to go back to marking by hand:  update public.settings set marking_on = false where id = 1;
