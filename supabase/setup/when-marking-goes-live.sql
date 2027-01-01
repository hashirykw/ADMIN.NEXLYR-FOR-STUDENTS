-- The every-minute job. Already running on the live database since 1 January 2027; it does nothing while marking is off.
-- To start marking: 1. save ANTHROPIC_API_KEY under Edge Functions, Secrets. 2. Admin panel, Marking settings, switch on "Mark papers automatically".
-- It checks waiting papers every minute, so a paper is finished even when the student has closed the page.
create extension if not exists pg_cron;
create extension if not exists pg_net;
select cron.schedule('mark-waiting-papers', '* * * * *', $$
  select net.http_post(url := 'https://iwqponrkelgqhhtzykpy.supabase.co/functions/v1/api/ai-check',
    headers := '{"content-type":"application/json"}'::jsonb, body := '{"sweep":true}'::jsonb, timeout_milliseconds := 5000)
  where exists (select 1 from public.settings where id = 1 and marking_on and not ai_paused)
    and exists (select 1 from public.checks where status in ('received', 'marking', 'checking'))
$$);
