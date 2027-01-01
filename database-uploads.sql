-- InvestorSphere: website photos that the administrator can replace. Everything else in the Upload centre uses the existing tables and rules.
begin;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('site', 'site', true, 3145728, array['image/jpeg','image/png','image/webp']);
alter table public.app_settings add column site_photos jsonb not null default '{}' check (site_photos::text ~ '^\{("(tower|gate|sign|room|sea|work|bank|city)": "[a-f0-9-]{36}\.jpg"(, )?)*\}$');
grant update (site_photos) on public.app_settings to authenticated;
create policy "Administrator sees website photos" on storage.objects for select to authenticated using (bucket_id = 'site' and private.is_admin() and private.session_ok());
create policy "Administrator adds website photos" on storage.objects for insert to authenticated with check (bucket_id = 'site' and private.is_admin() and private.session_ok());
create policy "Administrator removes website photos" on storage.objects for delete to authenticated using (bucket_id = 'site' and private.is_admin() and private.session_ok());
commit;
select (select public from storage.buckets where id = 'site') as photos_public, (select public from storage.buckets where id = 'kyc') as kyc_public, (select public from storage.buckets where id = 'documents') as documents_public, (select site_photos from public.app_settings) as photos;
