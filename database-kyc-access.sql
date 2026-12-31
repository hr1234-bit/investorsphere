-- KYC files: the team no longer needs a two-step code to open one. Role limits and the record of every opening stay.
-- Anyone who has set up two-step sign-in must still complete it.
begin;
drop policy "KYC team records an opening" on public.kyc_opens;
create policy "KYC team records an opening" on public.kyc_opens for insert to authenticated with check (user_id = (select auth.uid()) and (select private.can('kyc')));
create or replace function private.kyc_ready(p text) returns boolean language sql stable security definer set search_path = '' as $$
  select private.can('kyc') and exists (select 1 from public.kyc_files f join public.kyc_opens o on o.file_id = f.id where f.path = p and o.user_id = auth.uid() and o.at > now() - interval '2 minutes') $$;
alter policy "Read own KYC files, or as KYC team with a code" on storage.objects rename to "Read own KYC files, or as KYC team once recorded";
update public.app_settings set privacy_version = '1.3', privacy_text = replace(privacy_text, 'Swetark staff can open a KYC document only with a two-step code. ', '') where id and privacy_version = '1.2';
commit;
select privacy_version, privacy_text like '%two-step%' as old_promise_left, kyc_uploads_open from public.app_settings;
