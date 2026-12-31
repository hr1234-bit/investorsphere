-- KYC upload for investors, while two-step sign-in for the team is optional.
-- Rule: anyone may upload after accepting the published notice. A staff member can open a KYC file only with a two-step code, and every opening is recorded.
begin;
alter table public.app_settings drop constraint kyc_needs_safeguards, add constraint kyc_needs_safeguards check (not kyc_uploads_open or (privacy_version is not null and privacy_version <> 'preview' and privacy_text is not null));
create or replace function private.kyc_open() returns boolean language sql stable security definer set search_path = '' as $$
  select s.kyc_uploads_open and exists (select 1 from public.profiles p where p.id = auth.uid() and p.privacy_version = s.privacy_version)
    and (select count(*) from storage.objects o where o.bucket_id = 'kyc' and (storage.foldername(o.name))[1] = auth.uid()::text) < 20 from public.app_settings s $$;
create table public.kyc_opens (id bigint generated always as identity primary key, file_id bigint not null references public.kyc_files(id) on delete cascade, user_id uuid not null default auth.uid(), at timestamptz not null default now());
create index kyc_opens_file_idx on public.kyc_opens (file_id, user_id, at);
alter table public.kyc_opens enable row level security; revoke all on public.kyc_opens from public, anon, authenticated; grant select, insert (file_id) on public.kyc_opens to authenticated;
create function private.coded() returns boolean language sql stable security definer set search_path = '' as $$ select coalesce(auth.jwt() ->> 'aal', '') = 'aal2' $$;
create policy "KYC team and auditors see openings" on public.kyc_opens for select to authenticated using ((select private.can('kyc')) or (select private.can('audit')));
create policy "KYC team records an opening" on public.kyc_opens for insert to authenticated with check (user_id = (select auth.uid()) and (select private.can('kyc')) and (select private.coded()));
create policy "Two-step sign-in completed where set up" on public.kyc_opens as restrictive for all to authenticated using ((select private.session_ok())) with check ((select private.session_ok()));
create function private.log_kyc_open() returns trigger language plpgsql security definer set search_path = '' as $$ begin
  insert into public.audit_log (actor, action, record, detail) select auth.uid(), 'opened', 'kyc_files ' || f.id, 'KYC file: ' || f.kind from public.kyc_files f where f.id = new.file_id; return null; end $$;
create trigger kyc_opens_audit after insert on public.kyc_opens for each row execute function private.log_kyc_open();
create function private.kyc_ready(p text) returns boolean language sql stable security definer set search_path = '' as $$
  select private.coded() and private.can('kyc') and exists (select 1 from public.kyc_files f join public.kyc_opens o on o.file_id = f.id where f.path = p and o.user_id = auth.uid() and o.at > now() - interval '2 minutes') $$;
revoke all on function private.log_kyc_open(), private.coded(), private.kyc_ready(text) from public, anon; grant execute on function private.coded(), private.kyc_ready(text) to authenticated;
drop policy "Read own KYC files, or as KYC team" on storage.objects;
create policy "Read own KYC files, or as KYC team with a code" on storage.objects for select to authenticated using (bucket_id = 'kyc' and private.session_ok() and ((storage.foldername(name))[1] = (select auth.uid())::text or private.kyc_ready(name)));
create policy "Investors remove own KYC before review" on storage.objects for delete to authenticated using (bucket_id = 'kyc' and private.session_ok() and (storage.foldername(name))[1] = (select auth.uid())::text
  and not exists (select 1 from public.kyc_cases c where c.user_id = (select auth.uid()) and c.status in ('Submitted','Under Review','Verified')));
commit;
select (select kyc_uploads_open from public.app_settings) as upload_open, (select count(*) from pg_policies where schemaname = 'storage' and policyname ilike '%KYC%') as file_rules;
