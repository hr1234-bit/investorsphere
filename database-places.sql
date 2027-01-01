-- InvestorSphere: a file can be shown on the investor tab it belongs to, as well as in the document vault. Who can see it does not change.
begin;
alter table public.documents add column place text not null default 'vault' check (place in ('vault','portfolio','performance','fund','group','reports'));
grant insert (place), update (place) on public.documents to authenticated;
commit;
select count(*) as documents, count(*) filter (where place = 'vault') as in_vault from public.documents;
