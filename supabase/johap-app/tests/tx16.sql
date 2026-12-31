-- TX-16·17·18, TP-08 세금에 영향이 있는 것
\i h.sql
select create_union('T16','seoul') u \gset
select stage_add(:'u','union','2026-01-01') \g /dev/null
insert into tax_params(union_id,key,value) values (:'u','vat_taxable_pct',40),(:'u','general_pct',30),(:'u','progress_total_cost',1000000) on conflict (union_id,key) do update set value=excluded.value;
-- TX-18: 불공제 900 + 공통 100, 세액 100 → 불공제 90, 공통 10
select save_journal(:'u','2026-03-01','철거·설계','[{"account":"174","debit":900},{"account":"172","debit":100},{"account":"135","debit":100},{"account":"253","credit":1100}]') a \gset
update journal_lines set tax_tags=tax_tags||'{"t3":"nd_land"}' where header_id=:'a' and account_code='174';
update journal_lines set tax_tags=tax_tags||'{"t3":"common"}' where header_id=:'a' and account_code='172';
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('불공제 몫', (select sum(vat) from vat_allocation(:'u','2026-01-01','2026-03-31') where bucket='nondeduct'), 90);
select pg_temp.ck('공통 공제', (select sum(deductible) from vat_allocation(:'u','2026-01-01','2026-03-31')), 4);
select pg_temp.ck('세액 합계 그대로', (select sum(vat) from vat_allocation(:'u','2026-01-01','2026-03-31')), 100);
select save_journal(:'u','2026-03-02','끝수','[{"account":"172","debit":1},{"account":"173","debit":1},{"account":"176","debit":1},{"account":"135","debit":100},{"account":"253","credit":103}]') b \gset
select pg_temp.ck('끝수도 합계가 맞음', (select sum(vat) from _vat_split(:'b')), 100);
delete from journal_headers where id=:'b';
select vat_alloc_post(:'u','2026-01-01','2026-03-31') v \gset
select pg_temp.ck('대체 전표 174 몫', (select debit from journal_lines where header_id=:'v' and account_code='174'), 90);
select pg_temp.ck('대체 전표 172 몫', (select debit from journal_lines where header_id=:'v' and account_code='172'), 6);
select pg_temp.ck('쓴 비율은 전표마다 한 줄', (select count(*) from vat_alloc_items where alloc_header=:'v'), 1);
select reverse_header(:'a','2026-04-02') r \gset
update journal_headers set status='approved' where id=:'r';
select pg_temp.ck('취소하면 음수로 같은 몫', (select sum(vat) from vat_allocation(:'u','2026-04-01','2026-04-30') where bucket='nondeduct'), -90);
-- TX-17
select save_journal(:'u','2026-05-01','섞인 계산서','[{"account":"174","debit":900},{"account":"172","debit":100},{"account":"135","debit":100},{"account":"253","credit":1100}]') c \gset
update journal_lines set tax_tags=tax_tags||'{"t3":"nd_land"}' where header_id=:'c' and account_code='174';
update journal_lines set tax_tags=tax_tags||'{"t3":"common"}' where header_id=:'c' and account_code='172';
select save_journal(:'u','2026-05-03','세액 다름','[{"account":"172","debit":100},{"account":"135","debit":9},{"account":"253","credit":109}]') d \gset
select pg_temp.ap(:'u') \g /dev/null
insert into tax_invoices(union_id,direction,kind,issue_date,approval_no,name,supply,vat,total,matched_line,status) values
 (:'u','buy','tax','2026-05-01','A1','가',1000,100,1100,(select id from journal_lines where header_id=:'c' and account_code='253'),'matched'),
 (:'u','buy','tax','2026-05-02','A2','나',500,50,550,null,'nobook'),
 (:'u','buy','tax','2026-05-03','A3','다',100,10,110,(select id from journal_lines where header_id=:'d' and account_code='253'),'matched');
select pg_temp.ck('51 공제 몫', (select vat from douzone_sales_export(:'u','2026-05-01','2026-05-31') where vat_type='51'), 10);
select pg_temp.ck('54 불공제 몫', (select supply from douzone_sales_export(:'u','2026-05-01','2026-05-31') where vat_type='54'), 900);
select pg_temp.ck('나누어도 합계는 같음', (select sum(total) from douzone_sales_export(:'u','2026-05-01','2026-05-31')), 1100);
select pg_temp.ck('빠진 계산서 목록', (select count(*) from douzone_sales_missing(:'u','2026-05-01','2026-05-31')), 2);
select pg_temp.ck('까닭을 알려 줌', (select count(*) from douzone_sales_missing(:'u','2026-05-01','2026-05-31') where why like '장부에 없%' or why like '장부 세액%'), 2);
-- TX-16: 토지 1,000 + 공사비 400,000, 구분경리 일반 50%, 진행률 40%
select create_union('T17','seoul') w \gset
select stage_add(:'w','union','2026-01-01') \g /dev/null
insert into tax_params(union_id,key,value) values (:'w','general_pct',30),(:'w','progress_total_cost',1000000) on conflict (union_id,key) do update set value=excluded.value;
insert into segment_ratios(union_id,start_on,area_general,area_member) values (:'w','2026-01-01',50,50);
insert into sale_contracts(union_id,dong,ho,buyer,seg,status,price,contract_on) values (:'w','1','1','가','general','normal',800000,'2026-02-01');
select pg_temp.j(:'w','2026-02-01','토지','170','259',100000) \g /dev/null
select pg_temp.j(:'w','2026-03-01','공사비','169','253',400000) \g /dev/null
select pg_temp.j(:'w','2026-03-01','운영비','836','253',1000) \g /dev/null
select progress_calc_j(:'w','2026-12-31') j \gset
select pg_temp.ck('법인세 손금 = 장부 일반분양 원가', (select amount from progress_tax(:'w',2026) where item like '당기 손금: 일반분양 원가%'), (:'j'::jsonb->'cum'->>'cost_g')::numeric);
select pg_temp.ck('토지도 진행률만큼 들어감', (:'j'::jsonb->'cum'->>'c199_g')::numeric, 20000);
select pg_temp.ck('운영비는 구분경리 비율 50%', (select amount from progress_tax(:'w',2026) where ord=9 and item like '%운영비%'), 500);
update unions set corp_kind='profit' where id=:'w';
select pg_temp.ck('영리법인도 설명이 비지 않음', (select count(*) from progress_tax(:'w',2026) where note is null), 0);
-- TP-08
select create_union('T18','seoul') x \gset
select init_union(:'x','remodel',false,'2026-01-01','after') \g /dev/null
select stage_add(:'x','union','2026-01-01') \g /dev/null
insert into tax_params(union_id,key,value) values (:'x','progress_total_cost',1000) on conflict (union_id,key) do update set value=excluded.value;
insert into sell_claims(union_id,owner,urged_on,claimed_on,price,state) values (:'x','가','2026-01-05','2026-03-10',900,'claim') returning id s \gset
select sell_transfer(:'s','2026-06-01') t \gset
select pg_temp.ap(:'x') \g /dev/null
select pg_temp.ck('용도를 안 고르면 알림', (select count(*) from sell_checks(:'x','2026-01-01','2026-12-31') where cd='SELL_USE'), 1);
select pg_temp.er('용도를 안 고르면 기말 확정 막음',format('select progress_confirm(%L,%L)',:'x','2026-12-31'),'용도를 고르지');
update sell_claims set use_as='sale' where id=:'s';
insert into segment_ratios(union_id,start_on,area_general,area_member) values (:'x','2026-01-01',50,50);
insert into sale_contracts(union_id,dong,ho,buyer,seg,status,price,contract_on) values (:'x','1','1','가','general','normal',2000,'2026-02-01');
select pg_temp.j(:'x','2026-07-01','공사비','160','253',500) \g /dev/null
select progress_calc_j(:'x','2026-12-31') k \gset
select pg_temp.ck('진행률 50%면 산 집 원가 절반', (:'k'::jsonb->'cum'->>'c199_g')::numeric, 450);
update sell_claims set use_as='member' where id=:'s';
select pg_temp.ck('조합원 몫으로 바꾸면 일반분양 원가에서 빠짐', (progress_calc_j(:'x','2026-12-31')->'cum'->>'c199_g')::numeric, 0);
update sell_claims set use_as='sale' where id=:'s';
select progress_confirm(:'x','2026-12-31') \g /dev/null
select pg_temp.ap(:'x') \g /dev/null
select pg_temp.ck('확정 전표에 산 집 원가', (select sum(credit) from journal_lines l join progress_periods p on p.header_id=l.header_id where p.union_id=:'x' and l.account_code='199'), 450);
rollback;
