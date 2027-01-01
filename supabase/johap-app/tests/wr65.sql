-- 사업소득 원천징수세율 2%(2027.1.1. 지급분부터)
\i h.sql
select create_union('W65','seoul') u \gset
select init_union(:'u','redevelop',false,'2025-01-01','after') \g /dev/null
insert into partners(union_id,code,kind,name,withholding) values (:'u','b','person','용역','biz3.3');
create function pg_temp.w(u uuid,d date,v numeric,t numeric) returns uuid language plpgsql as $$declare h uuid; p uuid; begin
 select id into p from partners where union_id=u and name='용역';
 h:=save_journal(u,d,'용역',jsonb_build_array(jsonb_build_object('account','831','debit',v,'partner',p),jsonb_build_object('account','254','credit',t),jsonb_build_object('account','103','credit',v-t)));
 update journal_headers set status='approved' where id=h; return h; end$$;
select pg_temp.w(:'u','2026-12-31',1000000,33000) a \gset
select pg_temp.w(:'u','2027-01-01',1000000,22000) \g /dev/null
select pg_temp.ck('2026년 지급 3%',rate,3),pg_temp.ck('차이 0',diff,0) from withholding_list(:'u','2026-12-01');
select pg_temp.ck('2027년 지급 2%',rate,2),pg_temp.ck('차이 0',diff,0),pg_temp.ck('안내에 세율',(note like '2%(지방 0.2%)%')::int,1) from withholding_list(:'u','2027-01-01');
select reverse_header(:'a','2027-02-05') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('2026년 지급을 2027년에 취소하면 3%로 되돌림',rate,3),pg_temp.ck('세액',income_tax+local_tax,-33000),pg_temp.ck('차이 0',diff,0) from withholding_list(:'u','2027-02-01');
select tax t1 from pay_import(:'u','biz','[{"ym":"2026-12","pay_date":"2026-12-30","name":"가","gross":1000000,"account":"831"}]') \gset
select pg_temp.ck('올리기 2026년',:t1,33000);
select tax t2, coalesce(warn,'') w2 from pay_import(:'u','biz','[{"ym":"2026-12","pay_date":"2027-03-05","name":"가","gross":1000000,"account":"831"},{"ym":"2026-12","pay_date":"2027-03-05","name":"나","income_kind":"방문판매원","gross":1000000,"account":"831"},{"ym":"2026-12","pay_date":"2027-03-05","name":"다","income_kind":"봉사료수취자","gross":1000000,"account":"831"}]') \gset
select pg_temp.ck('귀속은 2026년이어도 지급일로 2%, 방문판매 3%, 봉사료 5%',:t2,22000+33000+55000),pg_temp.ck('알림 없음',length(:'w2'),0);
select coalesce(warn,'') w3, tax t3 from pay_import(:'u','biz','[{"ym":"2027-04","pay_date":"2027-04-05","name":"가","gross":1000000,"rate":3,"itax":30000,"ltax":3000,"account":"831"}]') \gset
select pg_temp.ck('파일이 3%면 파일 금액을 쓰고 알림',:t3,33000),pg_temp.ck('세율 알림',(:'w3' like '%지급일 기준 세율 2\%%')::int,1);
rollback;
