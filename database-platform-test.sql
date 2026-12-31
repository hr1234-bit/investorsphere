do $t$ declare i uuid:=gen_random_uuid(); k uuid:=gen_random_uuid(); f uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); r uuid:=gen_random_uuid(); u uuid:=gen_random_uuid();
 n int; m int; ok int:=0; tot int:=0; bad text:=''; q bigint; g bigint; d bigint; e bigint; x bigint; o bigint;
begin
 insert into auth.users(id,email) values(i,'i@x.test'),(k,'k@x.test'),(f,'f@x.test'),(c,'c@x.test'),(a,'a@x.test'),(b,'b@x.test'),(r,'r@x.test'),(u,'u@x.test');
 insert into public.staff(user_id,is_admin,role) values(f,false,'fund'),(c,false,'compliance'),(a,true,null),(b,false,'approver'),(r,false,'relationship'),(u,false,'auditor');
 insert into public.profiles(id,full_name,category,privacy_version,email) values(i,'I','Large family office','preview','x'),(k,'K','Large family office','preview','x');
 set local role authenticated;
 -- scoped roles
 perform set_config('request.jwt.claims',json_build_object('sub',f)::text,true);
 tot:=tot+1; begin insert into public.investor_access(user_id,programme) values(i,'pf'); bad:=bad||' [fund role gives access]'; exception when insufficient_privilege then ok:=ok+1; end;
 tot:=tot+1; begin insert into public.kyc_cases(user_id,status) values(i,'Verified'); bad:=bad||' [fund role verifies KYC]'; exception when insufficient_privilege then ok:=ok+1; end;
 tot:=tot+1; select count(*) into n from public.audit_log; if n=0 then ok:=ok+1; else bad:=bad||' [fund reads log]'; end if;
 insert into public.nav_records(product,as_of,nav,benchmark) values('od','2026-01-31',100,100) returning id into q; insert into public.metrics(product,item,value,as_of,source) values('pf','Guarantee provider','T','2026-01-01','S'); insert into public.product_terms(product,field,value,restricted) values('pf','Horizon','5y',false),('pf','Fees','1%',true);
 insert into public.cash_flows(user_id,programme,kind,amount,on_date) values(i,'pf','Contribution',10,'2026-01-01'),(k,'pf','Contribution',7,'2026-01-01'); insert into public.documents(title,category,audience,path) values('D',4,'pf','p1.pdf') returning id into d; insert into public.documents(title,category,audience,user_id,path) values('K only',1,'person',k,'p2.pdf');
 tot:=tot+1; begin update public.nav_records set published=true where id=q; bad:=bad||' [fund publishes NAV]'; exception when insufficient_privilege then ok:=ok+1; end;
 tot:=tot+1; update public.products set lifecycle='Active' where code='pf'; get diagnostics n=row_count; if n=0 then ok:=ok+1; else bad:=bad||' [fund changes lifecycle]'; end if;
 -- compliance proposes access, approver opens it
 perform set_config('request.jwt.claims',json_build_object('sub',c)::text,true); insert into public.investor_access(user_id,programme) values(i,'pf');
 tot:=tot+1; begin update public.investor_access set active=true where user_id=i; get diagnostics n=row_count; if n=0 then ok:=ok+1; else bad:=bad||' [compliance opens access]'; end if; exception when insufficient_privilege then ok:=ok+1; end;
 perform set_config('request.jwt.claims',json_build_object('sub',a)::text,true); update public.nav_records set published=true where true; update public.metrics set published=true where true; update public.product_terms set published=true where true; update public.cash_flows set published=true where true; update public.documents set published=true where true;
 perform set_config('request.jwt.claims',json_build_object('sub',i)::text,true);
 tot:=tot+1; select (select count(*) from public.metrics)*10+(select count(*) from public.product_terms)+(select count(*) from public.cash_flows)*100+(select count(*) from public.documents)*1000 into n; if n=1 then ok:=ok+1; else bad:=bad||' [pending access reads '||n||']'; end if;
 perform set_config('request.jwt.claims',json_build_object('sub',b)::text,true); update public.investor_access set active=true where user_id=i;
 perform set_config('request.jwt.claims',json_build_object('sub',i)::text,true);
 tot:=tot+1; select (select count(*) from public.metrics)*10+(select count(*) from public.product_terms)+(select count(*) from public.cash_flows)*100+(select count(*) from public.documents)*1000 into n; if n=1112 then ok:=ok+1; else bad:=bad||' [programme records '||n||']'; end if;
 tot:=tot+1; select count(*) into n from public.nav_records; if n=0 then ok:=ok+1; else bad:=bad||' [other product NAV leaks]'; end if;
 tot:=tot+1; select count(*) into n from public.notifications where category=3; if n=1 then ok:=ok+1; else bad:=bad||' [no access notification]'; end if;
 tot:=tot+1; if private.can_open(d) then ok:=ok+1; else bad:=bad||' [document not visible]'; end if;
 tot:=tot+1; if not private.doc_ready('p1.pdf') then ok:=ok+1; else bad:=bad||' [file open before log]'; end if; insert into public.doc_events(document_id,kind) values(d,'open');
 tot:=tot+1; if private.doc_ready('p1.pdf') and not private.doc_ready('p2.pdf') then ok:=ok+1; else bad:=bad||' [file rule]'; end if;
 tot:=tot+1; begin insert into public.doc_events(document_id,kind) select id,'open' from public.documents where path='p2.pdf'; get diagnostics n=row_count; if n=0 then ok:=ok+1; else bad:=bad||' [opens other person document]'; end if; exception when insufficient_privilege then ok:=ok+1; end;
 -- investor cannot raise own standing
 tot:=tot+1; begin insert into public.kyc_cases(user_id,status) values(i,'Verified'); bad:=bad||' [self KYC]'; exception when insufficient_privilege then ok:=ok+1; end;
 tot:=tot+1; begin perform public.kyc_submit(); bad:=bad||' [KYC while closed]'; exception when insufficient_privilege then ok:=ok+1; end;
 tot:=tot+1; begin insert into public.kyc_files(kind,path,name) values('Identity',i||'/a.pdf','a'); bad:=bad||' [KYC file while closed]'; exception when insufficient_privilege then ok:=ok+1; end;
 tot:=tot+1; begin insert into storage.objects(bucket_id,name) values('kyc',i||'/a.pdf'); bad:=bad||' [KYC upload while closed]'; exception when insufficient_privilege then ok:=ok+1; end;
 insert into public.assessments(kind,answers,status) values('KY','{"0":1}','Draft') returning id into x; update public.assessments set status='Submitted' where id=x;
 tot:=tot+1; update public.assessments set answers='{}' where id=x; get diagnostics n=row_count; if n=0 then ok:=ok+1; else bad:=bad||' [history edited]'; end if;
 tot:=tot+1; if public.my_level()=5 then ok:=ok+1; else bad:=bad||' [level '||public.my_level()||']'; end if;
 -- requests and grievances
 insert into public.requests(type,details) values('Meeting request','hello') returning id into q; insert into public.requests(type,details,classification) values('Grievance','g','Service') returning id into g; insert into public.request_messages(request_id,body) values(q,'more');
 tot:=tot+1; begin insert into public.requests(user_id,type,details) values(k,'Grievance','x'); bad:=bad||' [request as other]'; exception when insufficient_privilege then ok:=ok+1; end;
 perform set_config('request.jwt.claims',json_build_object('sub',k)::text,true);
 tot:=tot+1; select (select count(*) from public.requests)+(select count(*) from public.request_messages)+(select count(*) from public.request_history)+(select count(*) from public.assessments)+(select count(*) from public.notifications where user_id<>k) into n; if n=0 then ok:=ok+1; else bad:=bad||' [investor B reads A: '||n||']'; end if;
 tot:=tot+1; begin insert into public.request_messages(request_id,body) values(q,'x'); bad:=bad||' [B writes on A]'; exception when insufficient_privilege then ok:=ok+1; end;
 perform set_config('request.jwt.claims',json_build_object('sub',r)::text,true);
 tot:=tot+1; select count(*) into n from public.requests where user_id=i; if n=1 then ok:=ok+1; else bad:=bad||' [relationship sees grievance]'; end if;
 insert into public.request_messages(request_id,body,internal) values(q,'secret note',true),(q,'answer',false); update public.requests set status='Response Provided' where id=q; insert into public.crm(user_id,manager_name,notes) values(i,'M','private');
 perform set_config('request.jwt.claims',json_build_object('sub',i)::text,true);
 tot:=tot+1; select count(*) into n from public.request_messages where request_id=q; if n=2 then ok:=ok+1; else bad:=bad||' [internal note leaks]'; end if;
 tot:=tot+1; select count(*) into n from public.crm; select count(*) into m from public.my_manager(); if n=0 and m=1 then ok:=ok+1; else bad:=bad||' [crm]'; end if;
 perform public.request_action(q,'resolve'); perform public.request_action(q,'reopen');
 tot:=tot+1; select count(*) into n from public.request_history where request_id=q; if n=4 then ok:=ok+1; else bad:=bad||' [history '||n||']'; end if;
 -- two-person approval
 perform set_config('request.jwt.claims',json_build_object('sub',a)::text,true); update public.app_settings set second_approver=true where id;
 tot:=tot+1; begin update public.app_settings set second_approver=false where id; bad:=bad||' [switched off]'; exception when insufficient_privilege then ok:=ok+1; end;
 insert into public.enterprises(name,invested,value,as_of) values('T',1,1,'2026-01-01') returning id into e;
 tot:=tot+1; begin update public.enterprises set published=true where id=e; bad:=bad||' [self approve]'; exception when insufficient_privilege then ok:=ok+1; end;
 insert into public.investor_access(user_id,programme) values(k,'aif');
 tot:=tot+1; begin update public.investor_access set active=true where user_id=k; bad:=bad||' [self approve access]'; exception when insufficient_privilege then ok:=ok+1; end;
 insert into public.reports(enterprise_id,type,period) values(e,'B','Jan') returning id into x; update public.reports set data='{"0a":"1"}' where id=x; update public.reports set status='In review' where id=x;
 tot:=tot+1; begin update public.reports set status='Published' where id=x; bad:=bad||' [shortcut with two people]'; exception when insufficient_privilege then ok:=ok+1; end;
 tot:=tot+1; begin update public.reports set status='Verified' where id=x; bad:=bad||' [self verify]'; exception when insufficient_privilege then ok:=ok+1; end;
 perform set_config('request.jwt.claims',json_build_object('sub',b)::text,true); update public.enterprises set published=true where id=e; update public.investor_access set active=true where user_id=k; update public.reports set status='Verified' where id=x; update public.reports set status='Awaiting approval' where id=x; update public.reports set status='Approved' where id=x; update public.reports set status='Published' where id=x;
 perform set_config('request.jwt.claims',json_build_object('sub',k)::text,true);
 tot:=tot+1; select count(*) into n from public.reports where id=x; select count(*) into m from public.notifications where category=6; if n=1 and m=1 then ok:=ok+1; else bad:=bad||' [approved report '||n||m||']'; end if;
 perform set_config('request.jwt.claims',json_build_object('sub',b)::text,true);
 tot:=tot+1; begin update public.enterprises set value=9 where id=e; bad:=bad||' [published changed]'; exception when insufficient_privilege then ok:=ok+1; end;
 -- KYC review by two people
 perform set_config('request.jwt.claims',json_build_object('sub',c)::text,true); insert into public.kyc_cases(user_id,status) values(i,'Under Review');
 tot:=tot+1; begin update public.kyc_cases set status='Verified' where user_id=i; bad:=bad||' [one-person KYC]'; exception when insufficient_privilege then ok:=ok+1; end;
 perform set_config('request.jwt.claims',json_build_object('sub',a)::text,true); update public.kyc_cases set status='Verified' where user_id=i;
 -- organisation
 insert into public.organisations(name) values('Org') returning id into o; insert into public.org_members(org_id,user_id,view_holdings) values(o,i,false),(o,k,false); insert into public.holdings(user_id,programme,invested,value,as_of,org_id) values(k,'pf',1,1,'2026-01-01',o);
 perform set_config('request.jwt.claims',json_build_object('sub',b)::text,true); update public.holdings set published=true where org_id=o;
 perform set_config('request.jwt.claims',json_build_object('sub',i)::text,true); select count(*) into n from public.holdings; perform set_config('request.jwt.claims',json_build_object('sub',a)::text,true); update public.org_members set view_holdings=true where user_id=i; perform set_config('request.jwt.claims',json_build_object('sub',i)::text,true); select count(*) into m from public.holdings;
 tot:=tot+1; if n=0 and m=1 then ok:=ok+1; else bad:=bad||' [organisation '||n||m||']'; end if;
 -- log, settings and team
 perform set_config('request.jwt.claims',json_build_object('sub',u)::text,true);
 tot:=tot+1; select broken into n from public.check_log(); if n=0 then ok:=ok+1; else bad:=bad||' [log chain '||n||']'; end if;
 tot:=tot+1; begin perform public.team_set('k@x.test','K','fund'); bad:=bad||' [auditor adds team]'; exception when insufficient_privilege then ok:=ok+1; end;
 perform set_config('request.jwt.claims',json_build_object('sub',a)::text,true); perform public.team_set('k@x.test','K','fund'); perform public.team_set('k@x.test',null,null);
 tot:=tot+1; begin update public.app_settings set kyc_uploads_open=true where id; bad:=bad||' [KYC opened without safeguards]'; exception when check_violation then ok:=ok+1; end;
 reset role; insert into auth.mfa_factors(id,user_id,status,factor_type,created_at,updated_at) values(gen_random_uuid(),i,'verified','totp',now(),now()); set local role authenticated; perform set_config('request.jwt.claims',json_build_object('sub',i,'aal','aal1')::text,true); select (select count(*) from public.profiles)+(select count(*) from public.holdings) into n; perform set_config('request.jwt.claims',json_build_object('sub',i,'aal','aal2')::text,true); select count(*) into m from public.profiles;
 tot:=tot+1; if n=0 and m=1 then ok:=ok+1; else bad:=bad||' [two-step skipped '||n||m||']'; end if;
 reset role; update public.audit_log set detail='changed' where id=(select id from public.audit_log where hash is not null order by id offset 3 limit 1);
 perform set_config('request.jwt.claims',json_build_object('sub',u)::text,true); tot:=tot+1; select broken into n from public.check_log(); if n>0 then ok:=ok+1; else bad:=bad||' [tampering missed]'; end if;
 perform set_config('request.jwt.claims','',true); set local role anon;
 tot:=tot+1; begin perform 1 from public.metrics; bad:=bad||' [visitor reads figures]'; exception when insufficient_privilege then ok:=ok+1; end;
 insert into public.web_submissions(ref,kind,full_name,email,topic,details) values('IS-TESTTEST','contact','N','n@x.test','General','hi');
 tot:=tot+1; begin perform 1 from public.web_submissions; bad:=bad||' [visitor reads entries]'; exception when insufficient_privilege then ok:=ok+1; end;
 tot:=tot+1; begin insert into public.web_submissions(ref,kind,full_name,email) values('IS-TESTTES2','registration','N','n@x.test'); bad:=bad||' [closed form open]'; exception when insufficient_privilege then ok:=ok+1; end;
 tot:=tot+1; select count(*) into n from public.products; if n>=6 then ok:=ok+1; else bad:=bad||' [products]'; end if;
 reset role; raise exception 'TEST RESULT: % of % passed. Failures:%',ok,tot,coalesce(nullif(bad,''),' none'); end $t$;
