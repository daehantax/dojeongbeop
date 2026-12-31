\i h.sql
select create_union('BK','seoul') u \gset
select stage_add(:'u','union','2027-01-01') \g /dev/null
insert into tax_params(union_id,key,value) values (:'u','progress_total_cost',1000000000),(:'u','general_pct',100) on conflict (union_id,key) do update set value=excluded.value;
insert into sale_contracts(union_id,seg,dong,ho,buyer,price,vat,contract_on,status) values (:'u','general','1','101','갑',500000000,0,'2028-02-01','normal');
select pg_temp.j(:'u','2028-02-01','계약금','103','263',100000000),pg_temp.j(:'u','2028-05-01','기성','169','103',400000000) \g /dev/null
\i seg.sql
select progress_confirm(:'u','2028-12-31') h \gset
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.pl(:'u','401','2028-01-01','2028-12-31') r1 \gset
\echo 수익 :r1
select reverse_header(:'h','2028-12-31') rv \gset
select pg_temp.er('취소전표가 초안이면 확정 취소 막힘',format('select progress_undo(%L,''2028-12-31'')',:'u'),'결재');
select pg_temp.ap(:'u') \g /dev/null
select progress_undo(:'u','2028-12-31') \g /dev/null
select progress_confirm(:'u','2028-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('취소 결재 뒤 재확정 수익 같음',pg_temp.pl(:'u','401','2028-01-01','2028-12-31'),:r1);
select header_id h2 from progress_periods where union_id=:'u' \gset
select pg_temp.er('인식 전표 취소전표는 기말일로만',format('select reverse_header(%L,''2029-03-10'')',:'h2'),'기말일');
rollback;
