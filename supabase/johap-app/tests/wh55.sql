-- 원천세 목록(TX-10·11·12, TP-11), 거래처 없는 이자(TX-22), 지급명세서 기한(TX-19)
\i h.sql
select create_union('W5','seoul') u \gset
select init_union(:'u','redevelop',false,'2025-01-01','after') \g /dev/null
insert into partners(union_id,code,kind,name,withholding) values (:'u','a','person','자문','other8.8'),(:'u','b','person','용역','biz3.3'),(:'u','c','person','대여','interest27.5'),(:'u','d','bank','은행','none');
create function pg_temp.w(u uuid,d date,pn text,a text,v numeric,t numeric default 0) returns uuid language plpgsql as $$declare h uuid; p uuid; begin
 select id into p from partners where union_id=u and name=pn;
 h:=save_journal(u,d,pn,jsonb_build_array(jsonb_build_object('account',a,'debit',v,'partner',p),jsonb_build_object('account','254','credit',t),jsonb_build_object('account','103','credit',v-t)));
 delete from journal_lines where header_id=h and debit=0 and credit=0; update journal_headers set status='approved' where id=h; return h; end$$;
create function pg_temp.wl(u uuid,m date,n text) returns table(k text,g numeric,t numeric,w numeric,d numeric) language sql as $$select kind,gross,income_tax+local_tax,withheld,diff from withholding_list(u,m) where partner like '%'||n||'%'$$;
select pg_temp.w(:'u','2027-05-10','자문','831',100000) \g /dev/null
select pg_temp.w(:'u','2027-05-11','용역','831',30000) \g /dev/null
select pg_temp.w(:'u','2027-05-12','대여','193',10000000,1000000) \g /dev/null
select pg_temp.w(:'u','2027-05-13','은행','193',7000000) \g /dev/null
select pg_temp.ck('과세최저한 이하는 0',t,0),pg_temp.ck('차이 0',d,0) from pg_temp.wl(:'u','2027-05-01','자문');
select pg_temp.ck('과세최저한 점검 빨강 없음',(select count(*) from audit_checks(:'u','2027-05-10','2027-05-10') where code='WH_PERSON'),0);
select pg_temp.ck('사업소득은 1,000원 미만도 뗌',t,660) from pg_temp.wl(:'u','2027-05-01','용역');
select pg_temp.ck('거래처 이자 설정을 따름',d,-1750000) from pg_temp.wl(:'u','2027-05-01','대여');
select pg_temp.ck('은행 이자는 안 나옴',(select count(*) from pg_temp.wl(:'u','2027-05-01','은행')),0);
select pg_temp.w(:'u','2027-05-20','자문','831',2000000,176000) a \gset
savepoint s;
select reverse_header(:'a','2027-05-25') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('같은 달 취소는 빠짐',(select count(*) from pg_temp.wl(:'u','2027-05-01','자문')),1);
rollback to s;
select reverse_header(:'a','2027-06-25') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('다른 달 취소: 앞 달 그대로',(select sum(g) from pg_temp.wl(:'u','2027-05-01','자문')),2100000);
select pg_temp.ck('다른 달 취소: 뒤 달 음수',g,-2000000),pg_temp.ck('뗀 금액도 음수',w,-176000),pg_temp.ck('차이 0',d,0) from pg_temp.wl(:'u','2027-06-01','자문');
rollback to s;
-- 프로그램이 만든 전표
insert into compensations(union_id,name,kind,amount,wht,state) values (:'u','명도인','eviction',10000000,2200000,'agreed') returning id c1 \gset
insert into compensations(union_id,name,kind,amount,wht,state) values (:'u','이사조합원','member_move',5000000,770000,'agreed') returning id c2 \gset
select comp_pay(:'c1','2027-07-01'),comp_pay(:'c2','2027-07-01') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('명도 합의금 22%',t,2200000),pg_temp.ck('차이 0',d,0) from pg_temp.wl(:'u','2027-07-01','명도인');
select pg_temp.ck('조합원 이사비 배당 15.4%',t,770000),pg_temp.ck('차이 0',d,0) from pg_temp.wl(:'u','2027-07-01','이사조합원');
select pg_temp.j(:'u','2027-08-01','손으로','179','103',900000,false) x \gset
insert into journal_lines(header_id,union_id,line_no,account_code,debit,credit,tax_tags) values (:'x',:'u',3,'179',100000,0,'{}'),(:'x',:'u',4,'254',0,100000,'{}');
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('예수금만 있는 전표도 검토로 나옴',(select withheld from withholding_list(:'u','2027-08-01')),100000);
select pg_temp.j(:'u','2027-09-01','이자','931','103',1000000) \g /dev/null
select pg_temp.ck('거래처 없는 이자 노랑',(select count(*) from audit_checks(:'u','2027-09-01','2027-09-30') where code='WH_INTEREST_WHO'),1);
select pg_temp.ck('지급명세서 2월 말',(select due-'2033-02-28' from legal_deadlines(:'u','2033-01-10') where code='TAX_STMT2'),0),pg_temp.ck('3월 10일',(select due-'2033-03-10' from legal_deadlines(:'u','2033-01-10') where code='TAX_STMT'),0),pg_temp.ck('윤년',(select due-'2028-02-29' from legal_deadlines(:'u','2028-02-29') where code='TAX_STMT2'),0);
rollback;
