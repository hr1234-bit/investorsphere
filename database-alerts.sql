-- InvestorSphere email alerts. An email says only what kind of update is waiting, never its title, figures or names.
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron with schema pg_catalog;
begin;
alter table public.app_settings add column email_alerts_on boolean not null default false;
grant update (email_alerts_on) on public.app_settings to authenticated;
-- The website never offered this choice before, so the stored "false" was nobody's decision.
alter table public.notification_prefs alter column email_alerts set default true;
update public.notification_prefs set email_alerts = true;

create table private.alert_key (one boolean primary key default true check (one), key text not null default replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''));
insert into private.alert_key default values;
create table private.alert_queue (id bigint generated always as identity primary key, notification_id bigint unique references public.notifications(id) on delete cascade, user_id uuid not null references auth.users(id) on delete cascade,
  category int not null, created_at timestamptz not null default now(), batch uuid, claimed_at timestamptz, tries int not null default 0, done_at timestamptz, sent boolean not null default false, error text);
create index alert_queue_open_idx on private.alert_queue (created_at) where done_at is null;
create index alert_queue_user_idx on private.alert_queue (user_id, done_at);
alter table private.alert_key enable row level security; alter table private.alert_queue enable row level security;
revoke all on private.alert_key, private.alert_queue from public, anon, authenticated;

create function private.queue_alert() returns trigger language plpgsql security definer set search_path = '' as $$ begin
  if (select email_alerts_on from public.app_settings) and not exists (select 1 from public.notification_prefs p where p.user_id = new.user_id and not p.email_alerts) then
    insert into private.alert_queue (notification_id, user_id, category) values (new.id, new.user_id, new.category); end if;
  return null; end $$;
create trigger notifications_alert after insert on public.notifications for each row execute function private.queue_alert();

-- Rows that may be emailed now: category 0 is a test. At most one email per person in 15 minutes; later updates join the next one.
create function private.alerts_due() returns setof bigint language sql stable security definer set search_path = '' as $$
  select q.id from private.alert_queue q join auth.users u on u.id = q.user_id left join public.notifications n on n.id = q.notification_id
  where q.done_at is null and q.tries < 3 and (q.claimed_at is null or q.claimed_at < now() - interval '10 minutes') and u.email_confirmed_at is not null
    and (q.category = 0 or ((select email_alerts_on from public.app_settings) and n.read_at is null and not exists (select 1 from public.notification_prefs p where p.user_id = q.user_id and not p.email_alerts)
      and not exists (select 1 from private.alert_queue s where s.user_id = q.user_id and s.sent and s.category > 0 and s.done_at > now() - interval '15 minutes'))) $$;

create function public.claim_alerts(k text) returns table (batch uuid, email text, categories int[]) language plpgsql security definer set search_path = '' as $$ begin
  if not exists (select 1 from private.alert_key a where a.key = k) then raise exception 'Not allowed' using errcode = '42501'; end if;
  return query with people as (select q.user_id, gen_random_uuid() b from private.alert_queue q where q.id in (select private.alerts_due()) group by q.user_id order by min(q.created_at) limit 20),
    mine as (select q.id, p.b from private.alert_queue q join people p on p.user_id = q.user_id where q.id in (select private.alerts_due()) for update of q skip locked),
    taken as (update private.alert_queue q set batch = m.b, claimed_at = now(), tries = q.tries + 1 from mine m where q.id = m.id returning q.batch, q.user_id, q.category)
  select t.batch, u.email::text, array_agg(distinct t.category) from taken t join auth.users u on u.id = t.user_id group by t.batch, u.email; end $$;
create function public.finish_alerts(k text, b uuid, ok boolean, why text default null) returns void language plpgsql security definer set search_path = '' as $$ begin
  if not exists (select 1 from private.alert_key a where a.key = k) then raise exception 'Not allowed' using errcode = '42501'; end if;
  update private.alert_queue set sent = ok, error = left(why, 300), done_at = case when ok or tries >= 3 then now() end where batch = b and done_at is null; end $$;
revoke all on function public.claim_alerts(text), public.finish_alerts(text, uuid, boolean, text) from public, anon, authenticated;
grant execute on function public.claim_alerts(text), public.finish_alerts(text, uuid, boolean, text) to service_role;

create function private.send_alerts() returns void language plpgsql security definer set search_path = '' as $$ begin
  update private.alert_queue set done_at = now(), error = coalesce(error, 'No answer from the email service') where done_at is null and tries >= 3 and claimed_at < now() - interval '10 minutes';
  if exists (select 1 from private.alerts_due()) then
    perform net.http_post(url := 'https://bsoaloauygopafbqjxrw.supabase.co/functions/v1/send-alerts', body := '{}'::jsonb,
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-alert-key', (select key from private.alert_key)), timeout_milliseconds := 60000); end if; end $$;

create function public.alert_status() returns table (waiting int, sent int, failed int, last_sent timestamptz, last_error text) language plpgsql stable security definer set search_path = '' as $$ begin
  if not private.is_admin() then raise exception 'Not allowed' using errcode = '42501'; end if;
  return query select count(*) filter (where q.done_at is null)::int, count(distinct q.batch) filter (where q.sent)::int, count(distinct q.batch) filter (where q.done_at is not null and not q.sent)::int,
    max(q.done_at) filter (where q.sent), (select e.error from private.alert_queue e where e.error is not null order by e.id desc limit 1) from private.alert_queue q where q.created_at > now() - interval '30 days'; end $$;
create function public.test_alert() returns void language plpgsql security definer set search_path = '' as $$ begin
  if not private.is_admin() then raise exception 'Not allowed' using errcode = '42501'; end if;
  if (select count(*) from private.alert_queue where user_id = auth.uid() and category = 0 and created_at > now() - interval '1 hour') >= 5 then raise exception 'Please wait before sending another test' using errcode = '22023'; end if;
  insert into private.alert_queue (user_id, category) values (auth.uid(), 0); perform private.send_alerts(); end $$;
revoke all on function public.alert_status(), public.test_alert() from public, anon; grant execute on function public.alert_status(), public.test_alert() to authenticated;
revoke all on function private.queue_alert(), private.alerts_due(), private.send_alerts() from public, anon, authenticated;
select cron.schedule('send-email-alerts', '*/5 * * * *', 'select private.send_alerts()');
commit;
select (select count(*) from cron.job where jobname = 'send-email-alerts') as jobs, (select email_alerts_on from public.app_settings) as alerts_on;
