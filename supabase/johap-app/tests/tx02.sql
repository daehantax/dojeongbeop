\i h.sql
select create_union('TX','seoul') u \gset
insert into tax_params(union_id,key,value) values (:'u','vat_taxable_pct',30) on conflict (union_id,key) do update set value=30;
create function pg_temp.buy(u uuid,d date,v numeric) returns uuid language plpgsql as $$declare h uuid; begin
 h:=save_journal(u,d,'설계비',jsonb_build_array(jsonb_build_object('account','172','debit',v*10),jsonb_build_object('account','135','debit',v),jsonb_build_object('account','103','credit',v*11)));
 update journal_lines set tax_tags=tax_tags||'{"t3":"common"}' where header_id=h; update journal_headers set status='approved' where id=h; return h; end$$;
select pg_temp.buy(:'u','2027-03-31',10000000) \g /dev/null
select pg_temp.buy(:'u','2027-04-01',10000000) \g /dev/null
select vat_alloc_post(:'u','2027-01-01','2027-03-31') a1 \gset
select pg_temp.ck('1분기 대체 700만',(select sum(debit) from journal_lines where header_id=:'a1'),7000000);
select pg_temp.er('초안이어도 겹치면 막힘',format('select vat_alloc_post(%L,''2027-01-01'',''2027-06-30'')',:'u'),'겹');
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.er('반기로 겹치면 막힘',format('select vat_alloc_post(%L,''2027-01-01'',''2027-06-30'')',:'u'),'겹');
select pg_temp.er('하루만 겹쳐도 막힘',format('select vat_alloc_post(%L,''2027-03-31'',''2027-06-30'')',:'u'),'겹');
savepoint s;
select vat_alloc_post(:'u','2027-04-01','2027-06-30') a2 \gset
select pg_temp.ck('이어지는 기간은 됨',(select sum(debit) from journal_lines where header_id=:'a2'),7000000);
rollback to s;
select reverse_header(:'a1','2027-03-31') r1 \gset
select pg_temp.er('취소전표가 초안이면 막힘',format('select vat_alloc_post(%L,''2027-01-01'',''2027-06-30'')',:'u'),'결재');
select pg_temp.ap(:'u') \g /dev/null
select vat_alloc_post(:'u','2027-01-01','2027-06-30') a3 \gset
select pg_temp.ck('취소 결재 뒤 반기로 다시 1400만',(select sum(debit) from journal_lines where header_id=:'a3'),14000000);
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('135 잔액 = 공제분 600만',pg_temp.b(:'u','135','2027-06-30'),6000000);
rollback;
