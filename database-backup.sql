-- InvestorSphere: remembers when the administrator last downloaded a full backup, so the portal can remind him.
begin;
alter table public.app_settings add column last_backup_at timestamptz;
grant update (last_backup_at) on public.app_settings to authenticated;
commit;
select last_backup_at, (select count(*) from public.profiles) as accounts, (select count(*) from public.investor_access where active) as access_given,
 (select count(*) from public.products where lifecycle is not null) as stages_set, (select count(distinct product) from public.product_terms where published) as products_with_information,
 (select count(*) from public.enterprises where published) as enterprises, (select count(*) from public.group_companies where published) as cic_companies, (select count(*) from public.holdings where published) as valuations,
 (select count(*) from public.reports where status = 'Published') as reports, (select count(*) from public.documents where published) as documents, (select count(*) from public.articles where published) as articles,
 (select count(*) from public.nav_records where published) as nav, (select count(*) from public.metrics where published) as figures, (select count(*) from public.products where rules_approved) as rules_approved from public.app_settings;
