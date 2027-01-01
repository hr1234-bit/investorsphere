-- Two investors with access to the same programmes. B tries to read, open, change, delete or add to everything that belongs to A. Everything is undone at the end.
do $t$ declare a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); e uuid:=gen_random_uuid(); f uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); n int; m int; ok int:=0; tot int:=0; bad text:=''; t text; r record; o bigint; q bigint; d bigint; k bigint; own text[];
 tabs text[]; key text; begin
 insert into auth.users(id,email,email_confirmed_at) select x, x::text||'@x.test', now() from unnest(array[a,b,s,e,f,u]) x;
 insert into public.staff(user_id,is_admin) values(s,true); insert into public.staff(user_id,is_admin,role) values(e,false,'content'),(f,false,'auditor');
 update public.app_settings set require_two_step=false, privacy_version='1.3', privacy_text='t', kyc_uploads_open=true where id;
 insert into public.profiles(id,full_name,category,privacy_version,email) values(a,'Investor A','Large family office','x','a'),(b,'Investor B','Large family office','x','b');
 insert into public.investor_access(user_id,programme,active) select x,p,true from unnest(array[a,b]) x, unnest(array['aif','cic']) p on conflict do nothing; update public.investor_access set active=true where user_id in(a,b);
 insert into public.organisations(name) values('Org A') returning id into o; insert into public.org_members(org_id,user_id,view_holdings) values(o,a,true),(o,b,false);
 insert into public.holdings(user_id,programme,invested,value,as_of,published,org_id) values(a,'aif',1,1,current_date,true,o),(a,'cic',1,1,current_date,true,null);
 insert into public.cash_flows(user_id,programme,kind,amount,on_date,published) values(a,'aif','Contribution',1,current_date,true);
 insert into public.documents(title,category,audience,user_id,path,published) values('A statement',5,'person',a,'a-doc.pdf',true) returning id into d;
 insert into public.doc_events(document_id,user_id,kind) values(d,a,'open');
 insert into public.assessments(user_id,kind,status,answers) values(a,'KY','Submitted','{}');
 insert into public.kyc_cases(user_id,status) values(a,'Pending') on conflict do nothing; insert into public.kyc_files(user_id,kind,path,name) values(a,'Identity',a||'/id.pdf','id.pdf') returning id into k;
 insert into public.kyc_notes(user_id,author,body) values(a,s,'x'); insert into public.crm(user_id,stage,notes) values(a,'New','x') on conflict do nothing;
 perform set_config('request.jwt.claims',json_build_object('sub',a,'aal','aal1')::text,true); insert into public.requests(user_id,type,details) values(a,'Grievance','x') returning id into q; insert into public.request_messages(request_id,author,body) values(q,a,'x');
 perform set_config('request.jwt.claims','{}',true); insert into public.notification_prefs(user_id) values(a) on conflict do nothing; perform private.tell(a,5,'High','For A','portfolio');
 insert into storage.objects(bucket_id,name) values('documents','a-doc.pdf'),('kyc',a||'/id.pdf');
 -- every table that has an owner column is checked, so a table added later cannot be forgotten
 select array_agg(c.table_name::text order by 1) into tabs from information_schema.columns c where c.table_schema='public' and c.column_name='user_id' and c.table_name not in('staff','kyc_opens','audit_log');
 foreach t in array tabs loop execute format('select count(*) from public.%I where user_id=$1',t) into n using a; if n=0 then bad:=bad||' [no sample in '||t||']'; end if; end loop;
 perform set_config('request.jwt.claims',json_build_object('sub',b,'aal','aal1')::text,true); set local role authenticated;
 foreach t in array tabs loop tot:=tot+1; execute format('select count(*) from public.%I where user_id=$1',t) into n using a; if n=0 then ok:=ok+1; else bad:=bad||' [B reads '||t||' of A]'; end if; end loop;
 tot:=tot+1; select count(*) into n from public.profiles where id<>b; if n=0 then ok:=ok+1; else bad:=bad||' [B reads profiles]'; end if;
 tot:=tot+1; select (select count(*) from public.request_messages where request_id=q)+(select count(*) from public.request_history where request_id=q) into n; if n=0 then ok:=ok+1; else bad:=bad||' [B reads conversation]'; end if;
 tot:=tot+1; select (select count(*) from public.audit_log)+(select count(*) from public.staff)+(select count(*) from public.web_submissions)+(select count(*) from public.kyc_opens) into n; if n=0 then ok:=ok+1; else bad:=bad||' [B reads team records]'; end if;
 tot:=tot+1; select count(*) into n from storage.objects where name in('a-doc.pdf',a||'/id.pdf') or bucket_id='kyc'; if n=0 then ok:=ok+1; else bad:=bad||' [B finds files of A]'; end if;
 tot:=tot+1; begin insert into storage.objects(bucket_id,name) values('kyc',a||'/planted.pdf'); bad:=bad||' [B adds file to A]'; exception when insufficient_privilege then ok:=ok+1; end;
 tot:=tot+1; begin insert into public.kyc_files(kind,path,name) values('Identity',a||'/id2.pdf','x'); bad:=bad||' [B links file of A]'; exception when insufficient_privilege or unique_violation then ok:=ok+1; end;
 tot:=tot+1; begin insert into public.doc_events(document_id,kind) values(d,'open'); bad:=bad||' [B opens document of A]'; exception when insufficient_privilege then ok:=ok+1; end;
 tot:=tot+1; begin insert into public.request_messages(request_id,body) values(q,'x'); bad:=bad||' [B writes to A]'; exception when insufficient_privilege or others then ok:=ok+1; end;
 tot:=tot+1; begin perform public.request_action(q,'close'); select 1 into n; bad:=bad||' [B closes request of A]'; exception when others then ok:=ok+1; end;
 tot:=tot+1; begin insert into public.investor_access(user_id,programme) values(b,'domestic'); bad:=bad||' [B gives access]'; exception when others then ok:=ok+1; end;
 tot:=tot+1; begin insert into public.org_members(org_id,user_id,view_holdings) values(o,b,true); bad:=bad||' [B joins org]'; exception when others then ok:=ok+1; end;
 tot:=tot+1; begin update public.org_members set view_holdings=true where user_id=b; get diagnostics n=row_count; if n=0 then ok:=ok+1; else bad:=bad||' [B raises own rights]'; end if; exception when insufficient_privilege then ok:=ok+1; end;
 tot:=tot+1; begin update public.profiles set full_name='x' where id=a; get diagnostics n=row_count; if n=0 then ok:=ok+1; else bad:=bad||' [B edits A]'; end if; exception when insufficient_privilege then ok:=ok+1; end;
 tot:=tot+1; begin delete from storage.objects where name=a||'/id.pdf'; get diagnostics n=row_count; if n=0 then ok:=ok+1; else bad:=bad||' [B deletes file]'; end if; exception when others then ok:=ok+1; end;
 tot:=tot+1; begin select count(*) into n from public.investor_levels(); if n=0 then ok:=ok+1; else bad:=bad||' [B lists investors]'; end if; exception when others then ok:=ok+1; end;
 tot:=tot+1; begin select count(*) into n from public.team_list(); if n=0 then ok:=ok+1; else bad:=bad||' [B lists team]'; end if; exception when others then ok:=ok+1; end;
 tot:=tot+1; select count(*) into n from public.investor_access where user_id=b and active; if n=2 then ok:=ok+1; else bad:=bad||' [B lost own access]'; end if;
 -- A still sees what is A's
 perform set_config('request.jwt.claims',json_build_object('sub',a,'aal','aal1')::text,true);
 tot:=tot+1; select (select count(*) from public.holdings)+(select count(*) from public.cash_flows)+(select count(*) from public.documents where user_id=a)+(select count(*) from public.kyc_files) into n; if n=5 then ok:=ok+1; else bad:=bad||' [A sees '||n||' of 5]'; end if;
 tot:=tot+1; begin insert into public.doc_events(document_id,kind) values(d,'open'); select count(*) into n from storage.objects where name='a-doc.pdf'; if n=1 then ok:=ok+1; else bad:=bad||' [A cannot open own file]'; end if; exception when others then bad:=bad||' [A cannot open own document]'; end;
 -- someone who only signed up, and a visitor who did not
 perform set_config('request.jwt.claims',json_build_object('sub',u,'aal','aal1')::text,true); m:=0; foreach t in array tabs loop execute format('select count(*) from public.%I',t) into n; m:=m+n; end loop;
 tot:=tot+1; select m+count(*) into m from storage.objects; if m=0 then ok:=ok+1; else bad:=bad||' [new account reads '||m||']'; end if;
 -- the team: a content editor sees no investors, an auditor sees no money
 perform set_config('request.jwt.claims',json_build_object('sub',e,'aal','aal1')::text,true); tot:=tot+1; select (select count(*) from public.profiles)+(select count(*) from public.holdings)+(select count(*) from public.cash_flows)+(select count(*) from public.kyc_cases)+(select count(*) from public.kyc_files)+(select count(*) from public.investor_access)+(select count(*) from public.documents where user_id=a)+(select count(*) from storage.objects where bucket_id in('kyc','documents')) into n; if n=0 then ok:=ok+1; else bad:=bad||' [editor reads '||n||']'; end if;
 perform set_config('request.jwt.claims',json_build_object('sub',f,'aal','aal1')::text,true); tot:=tot+1; select (select count(*) from public.holdings)+(select count(*) from public.cash_flows)+(select count(*) from public.kyc_files)+(select count(*) from storage.objects where bucket_id in('kyc','documents')) into n; if n=0 then ok:=ok+1; else bad:=bad||' [auditor reads '||n||']'; end if;
 perform set_config('request.jwt.claims',json_build_object('sub',s,'aal','aal1')::text,true); tot:=tot+1; select (select count(*) from public.profiles where id in(a,b))+(select count(*) from public.holdings where user_id=a) into n; if n=4 then ok:=ok+1; else bad:=bad||' [admin sees '||n||' of 4]'; end if;
 tot:=tot+1; begin insert into public.documents(title,category,audience,path) values('id',1,'all','y.pdf'); bad:=bad||' [identity document for everyone]'; exception when check_violation then ok:=ok+1; end;
 set local role anon; perform set_config('request.jwt.claims','{}',true); foreach t in array tabs||array['profiles','audit_log'] loop tot:=tot+1; begin execute format('select count(*) from public.%I',t) into n; if n=0 then ok:=ok+1; else bad:=bad||' [visitor reads '||t||']'; end if; exception when insufficient_privilege then ok:=ok+1; end; end loop;
 reset role; tot:=tot+1; select count(*) into n from pg_class c join pg_namespace x on x.oid=c.relnamespace where x.nspname='public' and c.relkind='r' and not c.relrowsecurity; if n=0 then ok:=ok+1; else bad:=bad||' [table without rules]'; end if;
 tot:=tot+1; select count(*) into n from storage.buckets where id in('kyc','documents') and public; if n=0 then ok:=ok+1; else bad:=bad||' [public files]'; end if;
 raise exception 'TEST RESULT: % of % passed in % tables. Failures:%',ok,tot,array_length(tabs,1),coalesce(nullif(bad,''),' none'); end $t$;
