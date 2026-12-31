-- InvestorSphere platform extension: scoped team roles, approvals, products, performance, KYC,
-- documents, messaging, notifications, knowledge and organisations. Nothing existing is removed.
begin;
-- ---------- settings and team roles ----------
alter table public.app_settings add column second_approver boolean not null default false, add column contact_open boolean not null default true,
  add column email_checks_on boolean not null default false, add column kyc_uploads_open boolean not null default false, add column privacy_text text check (char_length(privacy_text) <= 60000),
  add constraint kyc_needs_safeguards check (not kyc_uploads_open or (require_two_step and privacy_version is not null and privacy_version <> 'preview' and privacy_text is not null));
alter table public.staff add column role text check (role in ('relationship','fund','compliance','content','approver','auditor')), add column name text check (char_length(name) <= 160);
create or replace function private.is_admin() returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_staff() and exists (select 1 from public.staff where user_id = auth.uid() and is_admin) $$;
create function private.can(area text) returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_staff() and exists (select 1 from public.staff s where s.user_id = auth.uid() and (s.is_admin or area = any (case s.role
    when 'relationship' then array['investors','services','content']
    when 'fund' then array['products','records','reports','documents','content']
    when 'compliance' then array['investors','kyc','access','grievance','audit','reports']
    when 'content' then array['content'] when 'approver' then array['approve','reports','audit'] when 'auditor' then array['audit'] else array[]::text[] end))) $$;
create function private.two_people() returns boolean language sql stable security definer set search_path = '' as $$ select second_approver from public.app_settings $$;
create function public.my_areas() returns text[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(a), '{}') from unnest(array['investors','services','content','products','records','reports','documents','kyc','access','grievance','audit','approve','admin']) a
  where case when a = 'admin' then private.is_admin() else private.can(a) end $$;
create function private.guard_settings() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and old.second_approver and not new.second_approver then raise exception 'The second approver can only be switched off in Supabase' using errcode = '42501'; end if;
  return new;
end $$;
create trigger settings_guard before update on public.app_settings for each row execute function private.guard_settings();
grant update (second_approver, contact_open, kyc_uploads_open, privacy_text, privacy_version) on public.app_settings to authenticated;

-- ---------- profiles, consent, relationship, organisations ----------
alter table public.profiles add column kind text check (kind in ('Individual','Organisation')), add column country text check (char_length(country) <= 80), add column city text check (char_length(city) <= 120),
  add column language text check (char_length(language) <= 40), add column referral text check (char_length(referral) <= 80);
grant insert (kind, country, city, language, referral), update (kind, country, city, language) on public.profiles to authenticated;
create table public.consents (id bigint generated always as identity primary key, user_id uuid not null references public.profiles(id) on delete cascade, version text not null, at timestamptz not null default now());
insert into public.consents (user_id, version, at) select id, privacy_version, consented_at from public.profiles;
create function private.first_consent() returns trigger language plpgsql security definer set search_path = '' as $$
begin insert into public.consents (user_id, version) values (new.id, new.privacy_version); return null; end $$;
create trigger profiles_consent after insert on public.profiles for each row execute function private.first_consent();
create function public.accept_privacy() returns void language plpgsql security definer set search_path = '' as $$
declare v text; begin select privacy_version into v from public.app_settings;
  update public.profiles set privacy_version = v where id = auth.uid(); if found then insert into public.consents (user_id, version) values (auth.uid(), v); end if; end $$;
create table public.crm (user_id uuid primary key references public.profiles(id) on delete cascade,
  stage text not null default 'New' check (stage in ('New','Contacted','In discussion','Onboarding','Active','Dormant')), manager_name text check (char_length(manager_name) <= 160), manager_email text check (char_length(manager_email) <= 200),
  manager_phone text check (char_length(manager_phone) <= 30), follow_up date, notes text check (char_length(notes) <= 4000), updated_at timestamptz not null default now());
create function public.my_manager() returns table (name text, email text, phone text) language sql stable security definer set search_path = '' as $$
  select manager_name, manager_email, manager_phone from public.crm where user_id = auth.uid() and manager_name is not null $$;
create table public.organisations (id bigint generated always as identity primary key, name text not null check (char_length(btrim(name)) between 1 and 160), kind text check (char_length(kind) <= 80), country text check (char_length(country) <= 80), updated_at timestamptz not null default now());
create table public.org_members (org_id bigint not null references public.organisations(id) on delete cascade, user_id uuid not null references public.profiles(id) on delete cascade,
  title text check (char_length(title) <= 120), view_holdings boolean not null default false, primary key (org_id, user_id));
create function private.my_org(o bigint, holdings boolean) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.org_members where org_id = o and user_id = auth.uid() and (view_holdings or not holdings)) $$;

-- ---------- programmes for all six products ----------
create table public.products (code text primary key check (code ~ '^[a-z]{2,8}$'), ref text not null unique, seq int not null unique, name text not null check (char_length(name) between 1 and 120),
  lifecycle text check (lifecycle in ('Concept','Under Development','Legal and Compliance Review','Approved for Introduction','Approved for Participation','Active','Closed for New Participation','Suspended','Winding Down','Archived')),
  min_capacity int check (min_capacity between 0 and 2), min_horizon int check (min_horizon between 0 and 2), categories text[], blocked_countries text[], rules_approved boolean not null default false, updated_at timestamptz not null default now());
insert into public.products (code, ref, seq, name) values ('aif','IS.IP.004',1,'Mission 50:750'),('cic','IS.IP.005',2,'Swetark CIC'),('od','IS.IP.001',3,'Outperform Domestic'),('og','IS.IP.002',4,'Outperform Global'),('pf','IS.IP.003',5,'Protect Fund'),('ef','IS.IP.006',6,'Earn Fund');
alter table public.investor_access drop constraint investor_access_programme_check, add foreign key (programme) references public.products(code),
  add column active boolean not null default true, add column requested_by uuid, add column approved_by uuid;
alter table public.holdings drop constraint holdings_programme_check, add foreign key (programme) references public.products(code), add column currency text not null default 'INR' check (currency ~ '^[A-Z]{3}$'),
  add column deployed numeric(14,2) check (deployed >= 0), add column income_accrued numeric(14,2), add column income_received numeric(14,2), add column realised numeric(14,2), add column org_id bigint references public.organisations(id);
alter table public.notices drop constraint notices_audience_check, add constraint notices_audience_check check (audience ~ '^[a-z]{2,8}$'), add column priority text not null default 'Normal' check (priority in ('Critical','High','Normal','Informational'));
create or replace function private.has_access(p text) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.investor_access where user_id = auth.uid() and programme = p and active) $$;
create function private.sees(aud text, person uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select aud = 'all' or (aud = 'person' and person = auth.uid()) or private.has_access(aud) $$;
create function private.guard_access() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then return new; end if;
  if new.user_id = auth.uid() then raise exception 'You cannot approve your own access' using errcode = '42501'; end if;
  if tg_op = 'INSERT' then
    new.requested_by := auth.uid();
    if private.can('approve') and not private.two_people() then new.active := true; new.approved_by := auth.uid(); else new.active := false; new.approved_by := null; end if;
  else
    if new.active and not old.active then
      if not private.can('approve') then raise exception 'An approver must do this' using errcode = '42501'; end if;
      if private.two_people() and old.requested_by = auth.uid() then raise exception 'Another person must approve this' using errcode = '42501'; end if;
      new.approved_by := auth.uid(); end if;
  end if;
  return new;
end $$;
create trigger access_guard before insert or update on public.investor_access for each row execute function private.guard_access();
grant update (active) on public.investor_access to authenticated;

create table public.product_terms (id bigint generated always as identity primary key, product text not null references public.products(code), field text not null check (char_length(field) between 1 and 80), value text not null check (char_length(value) between 1 and 2000),
  restricted boolean not null default true, unique (product, field));
create table public.metrics (id bigint generated always as identity primary key, product text not null references public.products(code), item text not null check (char_length(item) between 1 and 120), value text not null check (char_length(value) between 1 and 400),
  as_of date not null, source text not null check (char_length(source) between 1 and 200), unique (product, item, as_of));
create table public.nav_records (id bigint generated always as identity primary key, product text not null references public.products(code), as_of date not null, nav numeric(18,4) not null check (nav > 0), benchmark numeric(18,4) check (benchmark > 0),
  currency text not null default 'INR' check (currency ~ '^[A-Z]{3}$'), basis text not null default 'Net' check (basis in ('Net','Gross')), source text check (char_length(source) <= 200), unique (product, as_of, basis));
create table public.cash_flows (id bigint generated always as identity primary key, user_id uuid not null references public.profiles(id) on delete cascade, programme text not null references public.products(code), org_id bigint references public.organisations(id),
  kind text not null check (kind in ('Contribution','Distribution','Income','Exit proceeds')), amount numeric(14,2) not null check (amount > 0), currency text not null default 'INR' check (currency ~ '^[A-Z]{3}$'), on_date date not null, note text check (char_length(note) <= 200));
create table public.events (id bigint generated always as identity primary key, title text not null check (char_length(btrim(title)) between 1 and 160), on_date date not null,
  kind text not null check (kind in ('Report publication','Valuation date','Investor meeting','Maturity date','Distribution','Documentation deadline','Webinar')), audience text not null default 'all' check (audience ~ '^[a-z]{2,8}$'), details text check (char_length(details) <= 1000));
create table public.articles (id bigint generated always as identity primary key, category int not null check (category between 1 and 12), kind text not null default 'Article' check (kind in ('Article','Video','Presentation','Research','Textbook','FAQ','Glossary')),
  title text not null check (char_length(btrim(title)) between 1 and 200), body text not null check (char_length(btrim(body)) between 1 and 20000), url text check (url ~ '^https://' and char_length(url) <= 500), is_public boolean not null default false, version int not null default 1);
create table public.documents (id bigint generated always as identity primary key, title text not null check (char_length(btrim(title)) between 1 and 200), category int not null check (category between 1 and 12), audience text not null check (audience ~ '^[a-z]{2,8}$'),
  user_id uuid references public.profiles(id) on delete cascade, path text not null unique check (char_length(path) <= 300), version int not null default 1 check (version between 1 and 99), needs_ack boolean not null default false, check ((audience = 'person') = (user_id is not null)));
create table public.doc_events (id bigint generated always as identity primary key, document_id bigint not null references public.documents(id) on delete cascade, user_id uuid not null default auth.uid(), kind text not null check (kind in ('open','acknowledge')), at timestamptz not null default now());

-- ---------- one publishing rule for every record ----------
do $$ declare t text; begin
  foreach t in array array['product_terms','metrics','nav_records','cash_flows','events','articles','documents'] loop
    execute format('alter table public.%I add column published boolean not null default false, add column published_at timestamptz, add column updated_at timestamptz not null default now()', t); end loop;
  foreach t in array array['enterprises','holdings','group_companies','notices','product_terms','metrics','nav_records','cash_flows','events','articles','documents'] loop
    execute format('alter table public.%I add column edited_by uuid, add column approved_by uuid', t); end loop;
end $$;
create or replace function private.guard_publish() returns trigger language plpgsql security definer set search_path = '' as $$
declare skip text[] := array['published','published_at','updated_at','edited_by','approved_by']; changed boolean := tg_op = 'INSERT' or (to_jsonb(new) - skip) <> (to_jsonb(old) - skip); was boolean := tg_op = 'UPDATE' and old.published;
begin
  if auth.uid() is not null then
    if (new.published or was) and not private.can('approve') then raise exception 'Only the admin or an approver can publish or change a published record' using errcode = '42501'; end if;
    if changed then new.edited_by := auth.uid(); elsif tg_op = 'UPDATE' then new.edited_by := old.edited_by; end if;
    if private.two_people() then
      if was and changed then raise exception 'Withdraw this record before changing it' using errcode = '42501'; end if;
      if new.published and not was and new.edited_by = auth.uid() then raise exception 'Another person must approve this' using errcode = '42501'; end if;
    end if;
    if new.published and (changed or not was) then new.approved_by := auth.uid(); elsif not new.published then new.approved_by := null; end if;
  end if;
  new.updated_at := now();
  if to_jsonb(new) ? 'published_at' then new := jsonb_populate_record(new, jsonb_build_object('published_at', case when new.published then coalesce(to_jsonb(new) ->> 'published_at', now()::text) end)); end if;
  return new;
end $$;

-- ---------- twelve-step report lifecycle ----------
alter table public.reports drop constraint reports_status_check, add constraint reports_status_check check (status in ('Scheduled','Collecting data','Draft','In review','Clarification required','Under verification','Verified','Awaiting approval','Approved','Published','Revision required','Superseded')),
  add column due_on date, add column assignee text check (char_length(assignee) <= 160), add column note text check (char_length(note) <= 2000), add column prepared_by uuid, add column verified_by uuid, add column approved_by uuid;
grant insert (status, due_on, assignee), update (due_on, assignee, note) on public.reports to authenticated;
create or replace function private.guard_report() returns trigger language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); two boolean := private.two_people(); fine boolean;
begin
  if tg_op = 'INSERT' then
    if new.status not in ('Draft','Scheduled') then raise exception 'A report starts as scheduled or as a draft' using errcode = '42501'; end if;
    new.prepared_by := u;
  elsif old.status = 'Superseded' then raise exception 'A superseded report cannot change' using errcode = '42501';
  elsif old.status = 'Published' then
    if not (pg_trigger_depth() > 1 and new.status = 'Superseded' and new.data = old.data) then raise exception 'A published report cannot change. Raise a correction' using errcode = '42501'; end if;
  else
    if new.data <> old.data then
      if old.status not in ('Scheduled','Collecting data','Draft','Clarification required','Revision required') then raise exception 'Return the report to draft before changing it' using errcode = '42501'; end if;
      new.prepared_by := u; end if;
    if new.status <> old.status then
      fine := case old.status when 'Scheduled' then new.status in ('Collecting data','Draft') when 'Collecting data' then new.status in ('Draft','In review') when 'Draft' then new.status = 'In review'
        when 'In review' then new.status in ('Draft','Clarification required','Under verification','Verified') or (new.status = 'Published' and not two) when 'Clarification required' then new.status in ('Draft','In review')
        when 'Under verification' then new.status in ('Verified','Clarification required') when 'Verified' then new.status = 'Awaiting approval' when 'Awaiting approval' then new.status in ('Approved','Revision required')
        when 'Approved' then new.status in ('Published','Revision required') when 'Revision required' then new.status in ('Draft','In review') else false end;
      if not fine then raise exception 'A report cannot move from % to %', old.status, new.status using errcode = '42501'; end if;
      if new.status in ('Approved','Published') and u is not null and not private.can('approve') then raise exception 'Only the admin or an approver can publish' using errcode = '42501'; end if;
      if two and new.status in ('Verified','Approved') and new.prepared_by = u then raise exception 'Another person must approve this' using errcode = '42501'; end if;
      if new.status = 'Verified' then new.verified_by := u; end if;
      if new.status in ('Approved','Published') then new.approved_by := coalesce(new.approved_by, u); end if;
      if new.status in ('Draft','Clarification required','Revision required') then new.verified_by := null; new.approved_by := null; end if;
      if new.status = 'Published' then
        if new.data <> old.data then raise exception 'Send the report for review first' using errcode = '42501'; end if;
        new.published_at := now();
        update public.reports set status = 'Superseded' where enterprise_id = new.enterprise_id and type = new.type and period = new.period and status = 'Published' and id <> new.id;
      end if;
    end if;
  end if;
  new.updated_at := now(); return new;
end $$;

-- ---------- Know Yourself, KYI and KYC ----------
create table public.assessments (id bigint generated always as identity primary key, user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade, kind text not null check (kind in ('KY','KYI')), template int not null default 1,
  answers jsonb not null default '{}' check (jsonb_typeof(answers) = 'object' and pg_column_size(answers) < 20000), status text not null default 'Draft' check (status in ('Draft','Submitted')), updated_at timestamptz not null default now(), submitted_at timestamptz);
create unique index assessments_one_draft on public.assessments (user_id, kind) where status = 'Draft';
create function private.guard_assessment() returns trigger language plpgsql security definer set search_path = '' as $$
begin if tg_op = 'UPDATE' and old.status = 'Submitted' then raise exception 'A submitted assessment is kept as history' using errcode = '42501'; end if;
  new.updated_at := now(); new.submitted_at := case when new.status = 'Submitted' then now() end; return new; end $$;
create trigger assessments_guard before insert or update on public.assessments for each row execute function private.guard_assessment();
create table public.kyc_cases (user_id uuid primary key references public.profiles(id) on delete cascade, status text not null default 'Pending' check (status in ('Pending','Submitted','Under Review','Clarification Required','Verified','Rejected','Expired')),
  message text check (char_length(message) <= 2000), expires_on date, reviewer uuid, decided_by uuid, updated_at timestamptz not null default now());
create table public.kyc_notes (id bigint generated always as identity primary key, user_id uuid not null references public.profiles(id) on delete cascade, author uuid not null default auth.uid(), body text not null check (char_length(btrim(body)) between 1 and 2000), at timestamptz not null default now());
create table public.kyc_files (id bigint generated always as identity primary key, user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade, kind text not null check (kind in ('Identity','Address','Tax','Organisation','Authorised representative','Beneficial ownership','Other')),
  path text not null unique check (char_length(path) <= 300), name text not null check (char_length(name) <= 200), at timestamptz not null default now());
create function private.kyc_open() returns boolean language sql stable security definer set search_path = '' as $$
  select kyc_uploads_open from public.app_settings where exists (select 1 from public.profiles where id = auth.uid()) $$;
create function private.guard_kyc() returns trigger language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); begin
  if u is not null and pg_trigger_depth() = 1 and current_setting('is.kyc_submit', true) is distinct from 'yes' then
    if new.user_id = u then raise exception 'You cannot review your own KYC' using errcode = '42501'; end if;
    if new.status = 'Under Review' then new.reviewer := u; end if;
    if new.status in ('Verified','Rejected') and (tg_op = 'INSERT' or new.status <> old.status) then
      if private.two_people() and (tg_op = 'INSERT' or old.reviewer is null or old.reviewer = u) then raise exception 'Another person must decide this case' using errcode = '42501'; end if;
      new.decided_by := u; end if;
  end if; new.updated_at := now(); return new; end $$;
create trigger kyc_guard before insert or update on public.kyc_cases for each row execute function private.guard_kyc();
create function public.kyc_submit() returns void language plpgsql security definer set search_path = '' as $$
begin
  if not coalesce(private.kyc_open(), false) then raise exception 'KYC uploads are not open' using errcode = '42501'; end if;
  if not exists (select 1 from public.kyc_files where user_id = auth.uid()) then raise exception 'Add a document first' using errcode = '22023'; end if;
  if exists (select 1 from public.kyc_cases where user_id = auth.uid() and status not in ('Pending','Clarification Required','Expired','Rejected')) then raise exception 'This case is already with the team' using errcode = '42501'; end if;
  perform set_config('is.kyc_submit', 'yes', true);
  insert into public.kyc_cases (user_id, status) values (auth.uid(), 'Submitted') on conflict (user_id) do update set status = 'Submitted', reviewer = null;
  perform set_config('is.kyc_submit', '', true);
end $$;

-- ---------- requests: ownership, history and two-way messages ----------
alter table public.requests drop constraint requests_type_check, add constraint requests_type_check check (type in ('Investment enquiry','Meeting request','Callback request','Report clarification','Documentation','Liquidity or exit information','Technical support','Account recovery','Grievance')),
  add column product text references public.products(code), add column priority text not null default 'Normal' check (priority in ('Critical','High','Normal','Informational')), add column assignee text check (char_length(assignee) <= 160), add column due_on date,
  add column classification text check (char_length(classification) <= 80), add column escalated_to text check (char_length(escalated_to) <= 160), add column resolution text check (char_length(resolution) <= 2000);
grant insert (product, classification) on public.requests to authenticated;
grant update (priority, assignee, due_on, classification, escalated_to, resolution) on public.requests to authenticated;
create function private.team_request(t text) returns boolean language sql stable security definer set search_path = '' as $$ select private.can(case when t = 'Grievance' then 'grievance' else 'services' end) $$;
create table public.request_history (id bigint generated always as identity primary key, request_id bigint not null references public.requests(id) on delete cascade, status text not null, by_team boolean not null, at timestamptz not null default now());
insert into public.request_history (request_id, status, by_team, at) select id, status, false, created_at from public.requests;
create table public.request_messages (id bigint generated always as identity primary key, request_id bigint not null references public.requests(id) on delete cascade, author uuid not null default auth.uid(), from_team boolean not null default false, internal boolean not null default false,
  body text not null check (char_length(btrim(body)) between 1 and 4000), at timestamptz not null default now());
create function private.guard_message() returns trigger language plpgsql security definer set search_path = '' as $$
declare r public.requests; begin select * into r from public.requests where id = new.request_id;
  new.author := auth.uid(); new.from_team := r.user_id <> auth.uid(); if not new.from_team then new.internal := false; end if;
  if r.status = 'Closed' and not new.from_team then raise exception 'Reopen the request first' using errcode = '42501'; end if; return new; end $$;
create trigger messages_guard before insert on public.request_messages for each row execute function private.guard_message();
create function public.request_action(req bigint, act text) returns void language plpgsql security definer set search_path = '' as $$
declare s text; begin select status into s from public.requests where id = req and user_id = auth.uid();
  if s is null then raise exception 'Not found' using errcode = '42501'; end if;
  if act = 'resolve' and s not in ('Resolved','Closed') then update public.requests set status = 'Resolved' where id = req;
  elsif act = 'reopen' and s in ('Resolved','Closed') then update public.requests set status = 'Reopened' where id = req;
  else raise exception 'That step is not possible now' using errcode = '22023'; end if; end $$;

-- ---------- notifications ----------
create table public.notifications (id bigint generated always as identity primary key, user_id uuid not null references public.profiles(id) on delete cascade, category int not null check (category between 1 and 12), priority text not null default 'Normal' check (priority in ('Critical','High','Normal','Informational')),
  title text not null, link text, created_at timestamptz not null default now(), read_at timestamptz);
create index notifications_user_idx on public.notifications (user_id, created_at desc);
create table public.notification_prefs (user_id uuid primary key default auth.uid() references public.profiles(id) on delete cascade, muted int[] not null default '{}', email_alerts boolean not null default false);
create function private.tell(who uuid, cat int, prio text, t text, l text) returns void language sql security definer set search_path = '' as $$
  insert into public.notifications (user_id, category, priority, title, link) select p.id, cat, prio, left(t, 240), l from public.profiles p
  where p.id = who and (prio in ('Critical','High') or cat in (1, 2) or not exists (select 1 from public.notification_prefs n where n.user_id = who and cat = any (n.muted))) $$;
create function private.tell_all(aud text, cat int, prio text, t text, l text) returns void language sql security definer set search_path = '' as $$
  select private.tell(p.id, cat, prio, t, l) from public.profiles p where aud = 'all' or exists (select 1 from public.investor_access a where a.user_id = p.id and a.programme = aud and a.active) $$;
create function private.announce() returns trigger language plpgsql security definer set search_path = '' as $$
declare n text; begin
  if tg_table_name = 'reports' then
    if new.status = 'Published' and old.status <> 'Published' and private.enterprise_open(new.enterprise_id) then select name into n from public.enterprises where id = new.enterprise_id;
      perform private.tell_all('aif', case new.type when 'W' then 7 when 'R' then 8 else 6 end, 'Normal', case new.type when 'B' then 'Business Health Report' when 'W' then 'SWOT Analysis Report' when 'R' then 'Risk Analysis Report' else 'KPI update' end || ': ' || n || ', ' || new.period, 'enterprise-' || new.enterprise_id); end if;
  elsif tg_table_name = 'requests' then
    if new.status <> old.status then insert into public.request_history (request_id, status, by_team) values (new.id, new.status, new.user_id is distinct from auth.uid()); end if;
    if new.user_id is distinct from auth.uid() and (new.status <> old.status or new.reply is distinct from old.reply) then
      perform private.tell(new.user_id, case new.type when 'Liquidity or exit information' then 11 when 'Documentation' then 4 when 'Investment enquiry' then 3 else 12 end, 'Normal', 'Request IS-' || new.id || ': ' || new.status, 'request-' || new.id); end if;
  elsif tg_table_name = 'request_messages' then
    if new.from_team and not new.internal then perform private.tell((select user_id from public.requests where id = new.request_id), 12, 'Normal', 'New message on request IS-' || new.request_id, 'request-' || new.request_id); end if;
  elsif tg_table_name = 'kyc_cases' then if new.status <> 'Submitted' then perform private.tell(new.user_id, 2, 'High', 'KYC status: ' || new.status, 'kyc'); end if;
  elsif tg_table_name = 'investor_access' then if new.active and (tg_op = 'INSERT' or not old.active) then select name into n from public.products where code = new.programme; perform private.tell(new.user_id, 3, 'High', 'Access opened: ' || n, 'portfolio'); end if;
  elsif new.published and not old.published then
    case tg_table_name
      when 'holdings' then perform private.tell(new.user_id, 5, 'Normal', 'New valuation as of ' || to_char(new.as_of, 'DD Mon YYYY'), 'portfolio');
      when 'cash_flows' then perform private.tell(new.user_id, case new.kind when 'Exit proceeds' then 11 else 10 end, 'Normal', new.kind || ' recorded on ' || to_char(new.on_date, 'DD Mon YYYY'), 'performance');
      when 'notices' then perform private.tell_all(new.audience, 9, new.priority, new.title, 'notifications');
      when 'events' then perform private.tell_all(new.audience, 12, 'Informational', new.kind || ': ' || new.title || ', ' || to_char(new.on_date, 'DD Mon YYYY'), 'calendar');
      when 'documents' then if new.audience = 'person' then perform private.tell(new.user_id, 4, 'Normal', 'New document: ' || new.title, 'documents'); else perform private.tell_all(new.audience, 4, 'Normal', 'New document: ' || new.title, 'documents'); end if;
      when 'nav_records' then perform private.tell_all(new.product, 5, 'Normal', 'New NAV as of ' || to_char(new.as_of, 'DD Mon YYYY'), 'performance');
      else null; end case;
  end if; return null; end $$;
do $$ declare t text; begin
  foreach t in array array['reports','requests','holdings','cash_flows','notices','events','documents','nav_records'] loop execute format('create trigger %I after update on public.%I for each row execute function private.announce()', t || '_tell', t); end loop; end $$;
create trigger messages_tell after insert on public.request_messages for each row execute function private.announce();
create trigger kyc_tell after insert or update of status on public.kyc_cases for each row execute function private.announce();
create trigger access_tell after insert or update on public.investor_access for each row execute function private.announce();
create function private.first_status() returns trigger language plpgsql security definer set search_path = '' as $$ begin insert into public.request_history (request_id, status, by_team) values (new.id, new.status, false); return null; end $$;
create trigger requests_first after insert on public.requests for each row execute function private.first_status();

-- ---------- tamper-evident activity log ----------
alter table public.audit_log add column hash text;
create function private.chain(prev text, r public.audit_log) returns text language sql immutable set search_path = '' as $$
  select encode(sha256(convert_to(concat_ws('|', prev, r.id, extract(epoch from r.at), r.actor, r.action, r.record, r.detail), 'UTF8')), 'hex') $$;
create function private.seal() returns trigger language plpgsql security definer set search_path = '' as $$
begin perform pg_advisory_xact_lock(750); new.id := nextval(pg_get_serial_sequence('public.audit_log', 'id')); new.at := now(); new.hash := private.chain((select hash from public.audit_log where hash is not null order by id desc limit 1), new); return new; end $$;
create trigger audit_seal before insert on public.audit_log for each row execute function private.seal();
create function public.check_log() returns table (checked bigint, broken bigint) language plpgsql stable security definer set search_path = '' as $$
declare r public.audit_log; p text; c bigint := 0; b bigint := 0; begin
  if not private.can('audit') then raise exception 'Not allowed' using errcode = '42501'; end if;
  for r in select * from public.audit_log where hash is not null order by id loop c := c + 1; if r.hash <> private.chain(p, r) then b := b + 1; end if; p := r.hash; end loop; return query select c, b; end $$;
create or replace function private.audit() returns trigger language plpgsql security definer set search_path = '' as $$
declare r jsonb := to_jsonb(coalesce(new, old)); t text := tg_table_name; p text := case when (r ->> 'published')::boolean then ', published' || case when r ->> 'edited_by' = r ->> 'approved_by' then ' (prepared and approved by one person)' else '' end else ', draft' end;
begin
  insert into public.audit_log (actor, action, record, detail) values (auth.uid(), lower(tg_op), t || ' ' || coalesce(r ->> 'id', r ->> 'user_id', r ->> 'code', r ->> 'org_id'),
    left(case when t in ('requests','kyc_cases') then r ->> 'status' when t = 'app_settings' then concat_ws(', ', case when (r ->> 'registration_open')::boolean then 'Sign-ups open' else 'Sign-ups closed' end, case when (r ->> 'second_approver')::boolean then 'second approver on' end, case when (r ->> 'kyc_uploads_open')::boolean then 'KYC uploads open' end, 'privacy ' || (r ->> 'privacy_version'))
      when t = 'investor_access' then (select name from public.products where code = r ->> 'programme') || case when (r ->> 'active')::boolean then ', open' else ', waiting for approval' end
      when t = 'reports' then (r ->> 'period') || ', version ' || (r ->> 'version') || ', ' || (r ->> 'status') when t = 'products' then (r ->> 'name') || coalesce(', ' || (r ->> 'lifecycle'), '')
      when t = 'staff' then concat_ws(', ', r ->> 'name', r ->> 'role') when t = 'crm' then r ->> 'stage' when t = 'org_members' then r ->> 'title' when t = 'organisations' then r ->> 'name'
      when r ? 'published' then coalesce(r ->> 'name', r ->> 'title', r ->> 'item', r ->> 'field', r ->> 'kind', '') || coalesce(' as of ' || coalesce(r ->> 'as_of', r ->> 'on_date'), '') || p end, 400));
  return null;
end $$;
-- ---------- levels and team administration ----------
create function private.level(p uuid) returns int language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from public.holdings h join public.investor_access a on a.user_id = h.user_id and a.programme = h.programme and a.active where h.user_id = p and h.published) then 6
    when exists (select 1 from public.investor_access where user_id = p and active) then 5 when exists (select 1 from public.kyc_cases where user_id = p and status = 'Verified' and (expires_on is null or expires_on >= current_date)) then 4
    when exists (select 1 from public.assessments where user_id = p and kind = 'KY' and status = 'Submitted') then 3
    when (select email_checks_on from public.app_settings) and exists (select 1 from auth.users where id = p and email_confirmed_at is not null) then 2 else 1 end $$;
create function public.my_level() returns int language sql stable security definer set search_path = '' as $$ select private.level(auth.uid()) $$;
create function public.investor_levels() returns table (user_id uuid, level int) language sql stable security definer set search_path = '' as $$ select id, private.level(id) from public.profiles where private.is_staff() $$;
create function public.team_list() returns table (user_id uuid, email text, name text, role text, is_admin boolean, two_step boolean) language sql stable security definer set search_path = '' as $$
  select s.user_id, u.email::text, s.name, s.role, s.is_admin, exists (select 1 from auth.mfa_factors f where f.user_id = s.user_id and f.status = 'verified') from public.staff s join auth.users u on u.id = s.user_id where private.is_admin() $$;
create function public.team_set(person text, display text, new_role text) returns void language plpgsql security definer set search_path = '' as $$
declare p uuid; begin if not private.is_admin() then raise exception 'Not allowed' using errcode = '42501'; end if;
  select id into p from auth.users where lower(email) = lower(btrim(person)); if p is null then raise exception 'No account uses that email yet' using errcode = '22023'; end if;
  if exists (select 1 from public.staff where user_id = p and is_admin) then raise exception 'Admin accounts are changed only in Supabase' using errcode = '42501'; end if;
  if new_role is null then delete from public.staff where user_id = p; else insert into public.staff (user_id, name, role) values (p, display, new_role) on conflict (user_id) do update set name = excluded.name, role = excluded.role; end if; end $$;

-- ---------- contact form ----------
alter table public.web_submissions drop constraint web_submissions_kind_check, add constraint web_submissions_kind_check check (kind in ('registration','request','contact')),
  add constraint contact_complete check (kind <> 'contact' or (char_length(btrim(coalesce(full_name,''))) > 0 and coalesce(email,'') like '%_@_%._%' and char_length(btrim(coalesce(details,''))) > 0));
create function private.contact_ok() returns boolean language sql volatile security definer set search_path = '' as $$
  select (select contact_open from public.app_settings) and (select count(*) from public.web_submissions where created_at > now() - interval '1 day') < 300 and (select count(*) from public.web_submissions where created_at > now() - interval '1 minute') < 10 $$;
drop policy "Visitors add entries while forms are open" on public.web_submissions;
create policy "Visitors add entries while forms are open" on public.web_submissions for insert to anon, authenticated with check ((kind = 'contact' and private.contact_ok()) or (kind <> 'contact' and private.web_forms_ok()));

-- ---------- document access: opening is logged before the file can be read ----------
create function private.doc_visible(d public.documents) returns boolean language sql stable security definer set search_path = '' as $$ select d.published and private.sees(d.audience, d.user_id) $$;
create function private.doc_ready(p text) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.documents d join public.doc_events e on e.document_id = d.id and e.user_id = auth.uid() and e.kind = 'open' and e.at > now() - interval '2 minutes' where d.path = p and private.doc_visible(d)) $$;
create function private.can_open(d bigint) returns boolean language sql stable security definer set search_path = '' as $$ select exists (select 1 from public.documents x where x.id = d and private.doc_visible(x)) $$;

-- ---------- row rules ----------
revoke all on all functions in schema private from public;
grant execute on function private.is_staff(), private.is_admin(), private.can_register(text), private.has_access(text), private.enterprise_open(bigint), private.can(text), private.sees(text, uuid), private.my_org(bigint, boolean), private.kyc_open(), private.team_request(text), private.doc_ready(text), private.can_open(bigint) to authenticated;
grant execute on function private.web_forms_ok(), private.contact_ok() to anon, authenticated;
revoke all on function public.my_areas(), public.accept_privacy(), public.my_manager(), public.kyc_submit(), public.request_action(bigint, text), public.check_log(), public.my_level(), public.investor_levels(), public.team_list(), public.team_set(text, text, text) from public, anon;
grant execute on function public.my_areas(), public.accept_privacy(), public.my_manager(), public.kyc_submit(), public.request_action(bigint, text), public.check_log(), public.my_level(), public.investor_levels(), public.team_list(), public.team_set(text, text, text) to authenticated;
do $$ declare t text; a text; begin
  foreach t in array array['consents','crm','organisations','org_members','products','product_terms','metrics','nav_records','cash_flows','events','articles','documents','doc_events','assessments','kyc_cases','kyc_notes','kyc_files','request_history','request_messages','notifications','notification_prefs'] loop
    execute format('alter table public.%I enable row level security', t); execute format('revoke all on public.%I from anon, authenticated', t); execute format('grant select on public.%I to authenticated', t); end loop;
  foreach t in array array['crm','organisations','org_members','products','product_terms','metrics','nav_records','cash_flows','events','articles','documents','kyc_cases'] loop
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function private.audit()', t || '_audit', t); end loop;
  -- publishable records: area that prepares them
  foreach t in array array['enterprises','holdings','group_companies','notices','product_terms','metrics','nav_records','cash_flows','events','articles','documents'] loop
    a := case t when 'notices' then 'content' when 'events' then 'content' when 'articles' then 'content' when 'documents' then 'documents' when 'product_terms' then 'products' else 'records' end;
    execute format('drop policy if exists "Team adds records" on public.%I', t); execute format('drop policy if exists "Team changes records" on public.%I', t); execute format('drop policy if exists "Team removes drafts" on public.%I', t);
    execute format('create policy "Team adds records" on public.%I for insert to authenticated with check ((select private.can(%L)))', t, a);
    execute format('create policy "Team changes records" on public.%I for update to authenticated using ((select private.can(%L)) or (select private.can(''approve''))) with check ((select private.can(%L)) or (select private.can(''approve'')))', t, a, a);
    execute format('create policy "Team removes drafts" on public.%I for delete to authenticated using ((select private.can(%L)) and not published)', t, a);
    execute format('grant delete on public.%I to authenticated', t);
    if t not in ('enterprises','holdings','group_companies','notices') then execute format('create trigger %I before insert or update on public.%I for each row execute function private.guard_publish()', t || '_guard', t); end if; end loop;
end $$;
grant insert (currency, deployed, income_accrued, income_received, realised, org_id), update (currency, deployed, income_accrued, income_received, realised, org_id) on public.holdings to authenticated;
grant insert (priority), update (priority) on public.notices to authenticated;
grant insert (product, field, value, restricted), update (value, restricted, published) on public.product_terms to authenticated;
grant insert (product, item, value, as_of, source), update (value, source, as_of, published) on public.metrics to authenticated;
grant insert (product, as_of, nav, benchmark, currency, basis, source), update (nav, benchmark, currency, source, published) on public.nav_records to authenticated;
grant insert (user_id, programme, org_id, kind, amount, currency, on_date, note), update (kind, amount, currency, on_date, note, org_id, published) on public.cash_flows to authenticated;
grant insert (title, on_date, kind, audience, details), update (title, on_date, kind, audience, details, published) on public.events to authenticated;
grant insert (category, kind, title, body, url, is_public), update (category, kind, title, body, url, is_public, version, published) on public.articles to authenticated;
grant insert (title, category, audience, user_id, path, version, needs_ack), update (title, category, needs_ack, published) on public.documents to authenticated;
grant insert (document_id, kind) on public.doc_events to authenticated;
grant insert (user_id, stage, manager_name, manager_email, manager_phone, follow_up, notes), update (stage, manager_name, manager_email, manager_phone, follow_up, notes) on public.crm to authenticated;
grant insert (name, kind, country), update (name, kind, country), delete on public.organisations to authenticated;
grant insert (org_id, user_id, title, view_holdings), update (title, view_holdings), delete on public.org_members to authenticated;
grant insert (code, ref, seq, name), update (name, lifecycle, min_capacity, min_horizon, categories, blocked_countries, rules_approved) on public.products to authenticated;
grant select (code, ref, seq, name, lifecycle) on public.products to anon;
grant insert (kind, answers, status), update (answers, status), delete on public.assessments to authenticated;
grant insert (user_id, status, message, expires_on), update (status, message, expires_on) on public.kyc_cases to authenticated;
grant insert (user_id, body) on public.kyc_notes to authenticated;
grant insert (kind, path, name), delete on public.kyc_files to authenticated;
grant insert (request_id, body, internal) on public.request_messages to authenticated;
grant update (read_at) on public.notifications to authenticated;
grant insert (user_id, muted, email_alerts), update (user_id, muted, email_alerts) on public.notification_prefs to authenticated;
grant select on public.articles to anon;

drop policy "Admin gives access" on public.investor_access; drop policy "Admin removes access" on public.investor_access;
create policy "Access team proposes access" on public.investor_access for insert to authenticated with check ((select private.can('access')));
create policy "Approver opens access" on public.investor_access for update to authenticated using ((select private.can('approve'))) with check ((select private.can('approve')));
create policy "Access team removes access" on public.investor_access for delete to authenticated using ((select private.can('access')) or (select private.can('approve')));
drop policy "Investors see their own published valuations" on public.holdings;
create policy "Investors see their own published valuations" on public.holdings for select to authenticated using ((select private.is_staff()) or (published and private.has_access(programme) and (user_id = (select auth.uid()) or private.my_org(org_id, true))));
create policy "Investors see their own published cash flows" on public.cash_flows for select to authenticated using ((select private.is_staff()) or (published and private.has_access(programme) and (user_id = (select auth.uid()) or private.my_org(org_id, true))));
drop policy "Investors see notices meant for them" on public.notices;
create policy "Investors see notices meant for them" on public.notices for select to authenticated using ((select private.is_staff()) or (published and private.sees(audience, null)));
create policy "Investors see events meant for them" on public.events for select to authenticated using ((select private.is_staff()) or (published and private.sees(audience, null)));
drop policy "Team starts reports" on public.reports; drop policy "Team works on reports" on public.reports; drop policy "Team removes draft reports" on public.reports;
create policy "Team starts reports" on public.reports for insert to authenticated with check ((select private.can('reports')));
create policy "Team works on reports" on public.reports for update to authenticated using ((select private.can('reports'))) with check ((select private.can('reports')));
create policy "Team removes draft reports" on public.reports for delete to authenticated using ((select private.can('reports')) and status in ('Draft','Scheduled'));
drop policy "Read own requests, or all as staff" on public.requests; drop policy "Staff answer requests" on public.requests;
create policy "Read own requests, or as the right team" on public.requests for select to authenticated using (user_id = (select auth.uid()) or private.team_request(type));
create policy "The right team answers requests" on public.requests for update to authenticated using (private.team_request(type)) with check (private.team_request(type));
create policy "Read request history" on public.request_history for select to authenticated using (exists (select 1 from public.requests r where r.id = request_id));
create policy "Read request messages" on public.request_messages for select to authenticated using (exists (select 1 from public.requests r where r.id = request_id and (not internal or private.team_request(r.type))));
create policy "Write on a request you can see" on public.request_messages for insert to authenticated with check (exists (select 1 from public.requests r where r.id = request_id));
drop policy "Staff read the audit log" on public.audit_log;
create policy "Audit team reads the log" on public.audit_log for select to authenticated using ((select private.can('audit')));
drop policy "Staff read entries" on public.web_submissions; drop policy "Staff mark entries handled" on public.web_submissions;
create policy "Services team reads entries" on public.web_submissions for select to authenticated using ((select private.can('services')));
create policy "Services team marks entries handled" on public.web_submissions for update to authenticated using ((select private.can('services'))) with check ((select private.can('services')));
create policy "See own consents, or all as staff" on public.consents for select to authenticated using (user_id = (select auth.uid()) or (select private.is_staff()));
create policy "Relationship team only" on public.crm for all to authenticated using ((select private.can('investors'))) with check ((select private.can('investors')));
create policy "See own organisation" on public.organisations for select to authenticated using ((select private.is_staff()) or private.my_org(id, false));
create policy "Investor team manages organisations" on public.organisations for all to authenticated using ((select private.can('investors'))) with check ((select private.can('investors')));
create policy "See own membership" on public.org_members for select to authenticated using ((select private.is_staff()) or user_id = (select auth.uid()));
create policy "Access team manages members" on public.org_members for all to authenticated using ((select private.can('access'))) with check ((select private.can('access')) and user_id <> (select auth.uid()));
create policy "Anyone sees product names and stage" on public.products for select to anon, authenticated using (true);
create policy "Product team adds products" on public.products for insert to authenticated with check ((select private.can('products')));
create policy "Approver changes products" on public.products for update to authenticated using ((select private.can('approve'))) with check ((select private.can('approve')));
create policy "Investors see released terms" on public.product_terms for select to authenticated using ((select private.is_staff()) or (published and (not restricted or private.has_access(product))));
create policy "Investors see released figures" on public.metrics for select to authenticated using ((select private.is_staff()) or (published and private.has_access(product)));
create policy "Investors see released NAV" on public.nav_records for select to authenticated using ((select private.is_staff()) or (published and private.has_access(product)));
create policy "Visitors read public articles" on public.articles for select to anon using (published and is_public);
create policy "Members read published articles" on public.articles for select to authenticated using (published or (select private.is_staff()));
create policy "Investors see documents meant for them" on public.documents for select to authenticated using ((select private.can('documents')) or (select private.can('approve')) or (published and private.sees(audience, user_id)));
create policy "See own document log, or as staff" on public.doc_events for select to authenticated using (user_id = (select auth.uid()) or (select private.can('documents')) or (select private.can('audit')));
create policy "Log opening a visible document" on public.doc_events for insert to authenticated with check (user_id = (select auth.uid()) and private.can_open(document_id));
create policy "Read own assessments, or as investor team" on public.assessments for select to authenticated using (user_id = (select auth.uid()) or (select private.can('investors')));
create policy "Write own assessments" on public.assessments for insert to authenticated with check (user_id = (select auth.uid()));
create policy "Change own draft" on public.assessments for update to authenticated using (user_id = (select auth.uid()) and status = 'Draft') with check (user_id = (select auth.uid()));
create policy "Remove own draft" on public.assessments for delete to authenticated using (user_id = (select auth.uid()) and status = 'Draft');
create policy "Read own KYC status, or as staff" on public.kyc_cases for select to authenticated using (user_id = (select auth.uid()) or (select private.is_staff()));
create policy "KYC team opens cases" on public.kyc_cases for insert to authenticated with check ((select private.can('kyc')));
create policy "KYC team reviews cases" on public.kyc_cases for update to authenticated using ((select private.can('kyc'))) with check ((select private.can('kyc')));
create policy "KYC team notes" on public.kyc_notes for select to authenticated using ((select private.can('kyc')));
create policy "KYC team writes notes" on public.kyc_notes for insert to authenticated with check ((select private.can('kyc')));
create policy "Read own KYC files, or as KYC team" on public.kyc_files for select to authenticated using (user_id = (select auth.uid()) or (select private.can('kyc')));
create policy "Add own KYC files while open" on public.kyc_files for insert to authenticated with check (user_id = (select auth.uid()) and private.kyc_open() and path like (select auth.uid())::text || '/%');
create policy "Remove own KYC files before review" on public.kyc_files for delete to authenticated using (user_id = (select auth.uid()) and not exists (select 1 from public.kyc_cases c where c.user_id = kyc_files.user_id and c.status in ('Submitted','Under Review','Verified')));
create policy "Own notifications" on public.notifications for select to authenticated using (user_id = (select auth.uid()));
create policy "Mark own notifications" on public.notifications for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "Own notification choices" on public.notification_prefs for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- ---------- anyone who sets up two-step sign-in must use it for every private record ----------
create function private.session_ok() returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(auth.jwt() ->> 'aal', '') = 'aal2' or not exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified') $$;
grant execute on function private.session_ok() to authenticated;
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'public' and tablename not in ('app_settings','staff','products','articles') loop
    execute format('create policy "Two-step sign-in completed where set up" on public.%I as restrictive for all to authenticated using ((select private.session_ok())) with check ((select private.session_ok()))', t); end loop; end $$;

-- ---------- private file storage ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('documents','documents',false,20971520,array['application/pdf','image/png','image/jpeg']), ('kyc','kyc',false,5242880,array['application/pdf','image/png','image/jpeg']);
create policy "Document team uploads" on storage.objects for insert to authenticated with check (bucket_id = 'documents' and (select private.can('documents')));
create policy "Read a document after it is logged" on storage.objects for select to authenticated using (bucket_id = 'documents' and private.session_ok() and ((select private.can('documents')) or (select private.can('approve')) or private.doc_ready(name)));
create policy "Investors upload own KYC" on storage.objects for insert to authenticated with check (bucket_id = 'kyc' and (storage.foldername(name))[1] = (select auth.uid())::text and private.kyc_open());
create policy "Read own KYC files, or as KYC team" on storage.objects for select to authenticated using (bucket_id = 'kyc' and private.session_ok() and ((storage.foldername(name))[1] = (select auth.uid())::text or (select private.can('kyc'))));
commit;
select (select count(*) from pg_tables where schemaname = 'public') as tables, (select count(*) from pg_tables where schemaname = 'public' and not rowsecurity) as without_row_rules;
