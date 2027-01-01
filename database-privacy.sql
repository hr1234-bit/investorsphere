-- InvestorSphere privacy: team members read investor records only where their role needs them, and identity documents can only ever go to one person.
begin;
create function private.reads(what text) returns boolean language sql stable security definer set search_path = '' as $$
  select case what when 'money' then private.can('records') or private.can('approve') or private.can('investors')
    when 'people' then private.can('investors') or private.can('services') or private.can('kyc') or private.can('access') or private.can('records') or private.can('documents') or private.can('approve') or private.can('audit') else false end $$;
revoke all on function private.reads(text) from public, anon; grant execute on function private.reads(text) to authenticated;
do $$ declare r record; n int := 0; begin
  for r in select tablename t, policyname p, qual from pg_policies where schemaname = 'public' and cmd = 'SELECT' and permissive = 'PERMISSIVE' and qual like '%private.is_staff()%'
    and tablename in ('holdings','cash_flows','profiles','investor_access','kyc_cases','consents','org_members','organisations') loop
    execute format('alter policy %I on public.%I using (%s)', r.p, r.t, replace(r.qual, 'private.is_staff()', format('private.reads(%L)', case when r.t in ('holdings','cash_flows') then 'money' else 'people' end))); n := n + 1; end loop;
  if n <> 8 then raise exception 'Expected 8 rules, found %', n; end if; end $$;
alter table public.documents add constraint documents_identity_one_person check (category <> 1 or audience = 'person') not valid;
commit;
select (select count(*) from pg_policies where schemaname = 'public' and qual like '%private.reads(%') as tightened,
  (select count(*) from public.documents where category = 1 and audience <> 'person') as old_identity_documents_shared,
  (select count(*) from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public') as live_feeds;
