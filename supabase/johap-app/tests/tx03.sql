-- TX-03 취소·음수 매입세액, TX-04 정산 뒤 결재된 앞 날짜 전표
\i h.sql
select create_union('TX','seoul') u \gset
insert into tax_params(union_id,key,value) values (:'u','vat_taxable_pct',25) on conflict (union_id,key) do update set value=25;
create function pg_temp.buy(u uuid,d date,v numeric,ap boolean default true) returns uuid language plpgsql as $$declare h uuid; begin
 h:=save_journal(u,d,'설계비',jsonb_build_array(jsonb_build_object('account','172','debit',v*10),jsonb_build_object('account','135','debit',v),jsonb_build_object('account','131','credit',v*11)));
 update journal_lines set tax_tags=tax_tags||'{"t3":"common"}' where header_id=h and account_code='172'; if ap then update journal_headers set status='approved' where id=h; end if; return h; end$$;
savepoint a;
select pg_temp.buy(:'u','2028-04-10',10000000) b1 \gset
savepoint q;
select vat_alloc_post(:'u','2028-04-01','2028-04-30') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select reverse_header(:'b1','2028-05-10') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select vat_alloc_post(:'u','2028-05-01','2028-05-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('뒤 기간에 취소하면 135 도 0',pg_temp.b(:'u','135','2028-12-31'),0);
select pg_temp.ck('172 도 0',pg_temp.b(:'u','172','2028-12-31'),0);
rollback to q;
select reverse_header(:'b1','2028-05-10') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.er('같은 기간 매입과 취소는 대체 0',format('select vat_alloc_post(%L,''2028-04-01'',''2028-06-30'')',:'u'),'없습니다');
select pg_temp.buy(:'u','2028-06-10',2000000) \g /dev/null
select vat_alloc_post(:'u','2028-04-01','2028-06-30') p \gset
select pg_temp.ck('남은 매입 200만의 75%',(select sum(debit) from journal_lines where header_id=:'p'),1500000);
rollback to a;
select vat_area_save(:'u','2027-01-01','plan','{"member_house":75,"gen_large":25}') \g /dev/null
select vat_area_save(:'u','2028-01-01','final','{"member_house":78,"gen_large":22}') pl \gset
select pg_temp.buy(:'u','2027-10-01',20000000) b1 \gset
select pg_temp.buy(:'u','2027-11-01',10000000,false) b2 \gset
select vat_settle_post(:'pl','2028-01-10') s1 \gset
update journal_headers set status='approved' where id=:'s1';
select pg_temp.ck('정산 뒤 차액 0',(select sum(diff) from vat_settle_preview(:'pl')),0);
update journal_headers set status='approved' where id=:'b2';
select pg_temp.ck('뒤늦게 결재된 전표 차액 -30만',(select sum(diff) from vat_settle_preview(:'pl')),-300000);
select pg_temp.ck('알림이 뜸',(select count(*) from vat_area_checks(:'u','2027-01-01','2028-02-01') where cd='VAT_AREA_SETTLE'),1);
select vat_settle_post(:'pl','2028-01-20') s2 \gset
select pg_temp.ap(:'u') \g /dev/null
select vat_alloc_post(:'u','2027-01-01','2027-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('135 = 3,000만의 22%',pg_temp.b(:'u','135','2028-12-31'),6600000);
select pg_temp.ck('추가 정산 뒤 알림 없음',(select count(*) from vat_area_checks(:'u','2027-01-01','2028-02-01') where cd='VAT_AREA_SETTLE'),0);
select pg_temp.er('더 정산할 것 없음',format('select vat_settle_post(%L,''2028-01-21'')',:'pl'),'이미 정산');
select pg_temp.er('첫 정산부터 취소하면 막힘',format('select reverse_header(%L,''2028-01-25'')',:'s1'),'추가 정산');
select reverse_header(:'b1','2027-12-01') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('정산한 전표를 앞 날짜로 취소하면 +60만',(select sum(diff) from vat_settle_preview(:'pl')),600000);
select reverse_header(:'s2','2028-01-25') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select reverse_header(:'s1','2028-01-25') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select vat_settle_post(:'pl','2028-01-30') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('모두 되돌리고 다시 정산: 차액 0',(select sum(diff) from vat_settle_preview(:'pl')),0);
rollback;
