-- InvestorSphere: short emails that tell the administrator when new work is waiting. No names, messages or files are ever included.
begin;
alter table public.app_settings add column team_alerts_on boolean not null default true;
grant update (team_alerts_on) on public.app_settings to authenticated;
-- 13 sign-up, 14 request, 15 grievance, 16 website message, 17 KYC to review. Updates of one kind that are still waiting are not repeated.
create function private.queue_team(c int) returns void language sql security definer set search_path = '' as $$
  insert into private.alert_queue (user_id, category) select s.user_id, c from public.staff s
  where s.is_admin and s.user_id is distinct from auth.uid() and (select team_alerts_on from public.app_settings)
    and not exists (select 1 from private.alert_queue q where q.user_id = s.user_id and q.category = c and q.done_at is null and q.claimed_at is null) $$;
create function private.team_work() returns trigger language plpgsql security definer set search_path = '' as $$ declare r jsonb := to_jsonb(new); begin
  if tg_table_name = 'profiles' then perform private.queue_team(13);
  elsif tg_table_name = 'requests' then perform private.queue_team(case when r ->> 'type' = 'Grievance' then 15 else 14 end);
  elsif tg_table_name = 'request_messages' then if not (r ->> 'from_team')::boolean then perform private.queue_team(case when (select type from public.requests where id = (r ->> 'request_id')::bigint) = 'Grievance' then 15 else 14 end); end if;
  elsif tg_table_name = 'web_submissions' then perform private.queue_team(16);
  elsif tg_table_name = 'kyc_cases' then if r ->> 'status' = 'Submitted' and (tg_op = 'INSERT' or to_jsonb(old) ->> 'status' <> 'Submitted') then perform private.queue_team(17); end if; end if;
  return null; end $$;
create trigger profiles_team after insert on public.profiles for each row execute function private.team_work();
create trigger requests_team after insert on public.requests for each row execute function private.team_work();
create trigger request_messages_team after insert on public.request_messages for each row execute function private.team_work();
create trigger web_submissions_team after insert on public.web_submissions for each row execute function private.team_work();
create trigger kyc_cases_team after insert or update on public.kyc_cases for each row execute function private.team_work();
-- As before, and team alerts follow their own switch and go only to people who are still administrators.
create or replace function private.alerts_due() returns setof bigint language sql stable security definer set search_path = '' as $$
  select q.id from private.alert_queue q join auth.users u on u.id = q.user_id left join public.notifications n on n.id = q.notification_id
  where q.done_at is null and q.tries < 3 and (q.claimed_at is null or q.claimed_at < now() - interval '10 minutes') and u.email_confirmed_at is not null
    and (q.category = 0 or (not exists (select 1 from private.alert_queue s where s.user_id = q.user_id and s.sent and s.category > 0 and s.done_at > now() - interval '15 minutes')
      and case when q.category >= 13 then (select team_alerts_on from public.app_settings) and exists (select 1 from public.staff a where a.user_id = q.user_id and a.is_admin)
        else (select email_alerts_on from public.app_settings) and n.read_at is null and not exists (select 1 from public.notification_prefs p where p.user_id = q.user_id and not p.email_alerts) end)) $$;
revoke all on function private.queue_team(int), private.team_work(), private.alerts_due() from public, anon, authenticated;
commit;
select (select team_alerts_on from public.app_settings) as team_alerts, (select count(*) from pg_trigger where tgname like '%\_team') as triggers;
