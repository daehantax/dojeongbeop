-- RC-02 일반분양 연체료, TX-01 대체 뒤 바뀐 과세 비율, TX-05 원천세 여러 명
\i h.sql
select create_union('R2','seoul') u \gset
insert into sale_contracts(union_id,seg,dong,ho,buyer,price,contract_on,penalty_rate) values (:'u','general','1','101','갑',300000000,'2028-01-01',0.10) returning id c \gset
insert into sale_bills(union_id,contract_id,seq,due_date,amount) values (:'u',:'c',1,'2028-01-01',100000000),(:'u',:'c',2,'2028-07-01',100000000),(:'u',:'c',3,'2029-01-01',100000000);
select pg_temp.ck('두 회차 연체는 회차마다 센다',(select penalty from sale_ledger(:'u','2028-07-31')),round(100000000*0.10*212/365)+round(100000000*0.10*30/365));
insert into sale_receipts(union_id,contract_id,paid_on,amount) values (:'u',:'c','2028-04-10',50000000),(:'u',:'c','2028-07-11',100000000);
select pg_temp.ck('일부 낸 날부터 남은 원금으로',(select penalty from sale_ledger(:'u','2028-07-31')),round((100000000.0*100+50000000*92.0)*0.10/365)+round((100000000.0*10+50000000*20.0)*0.10/365));
select pg_temp.ck('회차 합 = 물건 합',(select sum((b->>'penalty')::numeric) from jsonb_array_elements(sale_detail(:'c','2028-07-31')->'bills') b),(select penalty from sale_ledger(:'u','2028-07-31')));
update sale_contracts set penalty_paid=4000000 where id=:'c';
select pg_temp.ck('받은 연체료를 뺀다',(sale_detail(:'c','2028-07-31')->'settle'->>'penalty')::numeric,4000000+547945-4000000);
select pg_temp.ck('납기 안이면 0',(select penalty from sale_ledger(:'u','2028-01-01')),0);
-- TX-01
insert into tax_params(union_id,key,value) values (:'u','vat_taxable_pct',30) on conflict (union_id,key) do update set value=30;
create function pg_temp.buy(u uuid,d date,v numeric) returns uuid language plpgsql as $$declare h uuid; begin
 h:=save_journal(u,d,'설계비',jsonb_build_array(jsonb_build_object('account','172','debit',v*10),jsonb_build_object('account','135','debit',v),jsonb_build_object('account','103','credit',v*11)));
 update journal_lines set tax_tags=tax_tags||'{"t3":"common"}' where header_id=h and account_code='172'; update journal_headers set status='approved' where id=h; return h; end$$;
select pg_temp.buy(:'u','2026-03-31',10000000),pg_temp.buy(:'u','2027-03-31',10000000) \g /dev/null
select vat_alloc_post(:'u','2026-01-01','2026-03-31') a1 \gset
select pg_temp.ap(:'u') \g /dev/null
select vat_area_save(:'u','2027-01-01','plan','{"member_house":80,"gen_large":20}') \g /dev/null
select pg_temp.ck('대체한 기간은 실제 쓴 30%로 보여 줌',(select sum(deductible) from vat_allocation(:'u','2026-01-01','2026-12-31')),3000000);
select pg_temp.ck('화면 공제 = 장부 135',(select sum(deductible) from vat_allocation(:'u','2026-01-01','2026-12-31')),pg_temp.b(:'u','135','2026-12-31'));
select vat_alloc_post(:'u','2027-01-01','2027-03-31') a2 \gset
select pg_temp.ap(:'u') \g /dev/null
select vat_area_save(:'u','2027-02-01','change','{"member_house":60,"gen_large":40}') \g /dev/null
select pg_temp.ck('대체 뒤 소급한 표는 알림',(select amt from vat_area_checks(:'u','2026-01-01','2027-12-31') where cd='VAT_AREA_RETRO'),2000000);
select vat_area_save(:'u','2028-01-01','final','{"member_house":78,"gen_large":22}') pl \gset
select vat_settle_post(:'pl','2028-01-10') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('확정 정산 뒤 135 = 2,000만의 22%',pg_temp.b(:'u','135','2028-12-31'),4400000);
select pg_temp.ck('정산 뒤 소급 알림 없음',(select count(*) from vat_area_checks(:'u','2026-01-01','2028-12-31')),0);
select pg_temp.er('정산한 대체전표는 정산부터',format('select reverse_header(%L,''2028-02-01'')',:'a1'),'정산 전표부터');
-- TX-05
insert into partners(union_id,code,kind,name,withholding) values (:'u','T1','card','김갑','other8.8') returning id p1 \gset
insert into partners(union_id,code,kind,name,withholding) values (:'u','T2','card','이을','other8.8') returning id p2 \gset
create function pg_temp.wh(u uuid,d date,ls jsonb) returns uuid language plpgsql as $$declare h uuid; begin
 insert into journal_headers(union_id,jdate,memo) values (u,d,'수당') returning id into h;
 insert into journal_lines(header_id,union_id,line_no,account_code,partner_id,debit,credit,tax_tags) select h,u,o,e->>0,nullif(e->>1,'')::uuid,(e->>2)::numeric,(e->>3)::numeric,'{}' from jsonb_array_elements(ls) with ordinality x(e,o); update journal_headers set status='approved' where id=h; return h; end$$;
select pg_temp.wh(:'u','2027-03-05',jsonb_build_array(jsonb_build_array('835',:'p1',1000000,0),jsonb_build_array('835',:'p2',1000000,0),jsonb_build_array('254',:'p1',0,88000),jsonb_build_array('254',:'p2',0,88000),jsonb_build_array('103','',0,1824000))) \g /dev/null
select pg_temp.ck('두 사람: 각각 88,000',(select max(withheld)+max(abs(diff)) from withholding_list(:'u','2027-03-01')),88000);
select pg_temp.wh(:'u','2027-04-05',jsonb_build_array(jsonb_build_array('835',:'p1',1000000,0),jsonb_build_array('835',:'p2',2000000,0),jsonb_build_array('254','',0,264000),jsonb_build_array('103','',0,2736000))) \g /dev/null
select pg_temp.ck('254 한 줄(거래처 없음): 차이 0',(select sum(abs(diff)) from withholding_list(:'u','2027-04-01')),0);
select pg_temp.wh(:'u','2027-05-05',jsonb_build_array(jsonb_build_array('835',:'p1',1000000,0),jsonb_build_array('835',:'p2',1000000,0),jsonb_build_array('254',:'p1',0,88000),jsonb_build_array('103','',0,1912000))) \g /dev/null
select pg_temp.ck('한 사람만 안 뗐으면 그 사람만 차이',(select diff from withholding_list(:'u','2027-05-01') where partner='이을'),-88000);
select pg_temp.ck('뗀 사람은 차이 0',(select diff from withholding_list(:'u','2027-05-01') where partner='김갑'),0);
rollback;
