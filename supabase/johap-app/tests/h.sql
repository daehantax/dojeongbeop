\set QUIET 1
\pset tuples_only on
\pset format unaligned
begin;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000a1',true) \g /dev/null
insert into auth.users(id,email) values ('00000000-0000-0000-0000-0000000000a1','t@example.com');
create function pg_temp.ck(n text, got numeric, want numeric) returns text language sql as $$select case when got is not distinct from want then 'PASS ' else 'FAIL ' end||n||'  got='||coalesce(got::text,'null')||' want='||coalesce(want::text,'null')$$;
create function pg_temp.er(n text, s text, want text) returns text language plpgsql as $$begin
  begin execute s; exception when others then return case when sqlerrm like '%'||want||'%' then 'PASS ' else 'FAIL ' end||n||'  ['||sqlerrm||']'; end;
  return 'FAIL '||n||'  (막히지 않음)'; end$$;
create function pg_temp.j(u uuid,d date,m text,a text,b text,v numeric,ap boolean default true) returns uuid language plpgsql as $$declare h uuid; begin
  h:=save_journal(u,d,m,jsonb_build_array(jsonb_build_object('account',a,'debit',v),jsonb_build_object('account',b,'credit',v)));
  if ap then update journal_headers set status='approved' where id=h; end if; return h; end$$;
create function pg_temp.ap(u uuid) returns void language sql as $$update journal_headers set status='approved' where union_id=u and status='draft'$$;
create function pg_temp.b(u uuid,c text,d date) returns numeric language sql as $$select coalesce(sum(l.debit-l.credit),0) from journal_lines l join journal_headers h on h.id=l.header_id where l.union_id=u and l.account_code=c and h.status='approved' and h.jdate<=d and h.jdate>=stage_start(u,d)$$;
create function pg_temp.pl(u uuid,c text,f date,d date) returns numeric language sql as $$select coalesce(sum(l.credit-l.debit),0) from journal_lines l join journal_headers h on h.id=l.header_id where l.union_id=u and l.account_code=c and h.status='approved' and h.jdate between f and d$$;
