\i h.sql
select create_union('RM','seoul') u \gset
select init_union(:'u','remodel',false,'2025-01-01','after') \g /dev/null
select stage_add(:'u','union','2025-01-01') \g /dev/null
select pg_temp.j(:'u','2027-03-01','증축','160','253',6000000000),pg_temp.j(:'u','2027-03-01','개수','161','253',9000000000),pg_temp.j(:'u','2027-03-01','공통','162','253',3000000000) \g /dev/null
select remodel_cost_alloc_draft(:'u','2027-12-31',100,50) a \gset
select pg_temp.er('초안 뒤 앞 날짜 막힘',format('select remodel_cost_alloc_draft(%L,''2027-09-30'',100,50)',:'u'),'배부');
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.er('앞 날짜로 다시 막힘',format('select remodel_cost_alloc_draft(%L,''2027-09-30'',100,50)',:'u'),'배부');
select pg_temp.er('같은 날짜 막힘',format('select remodel_cost_alloc_draft(%L,''2027-12-31'',100,50)',:'u'),'잔액이 없');
select pg_temp.ck('162 잔액 0',pg_temp.b(:'u','162','2028-12-31'),0);
select pg_temp.j(:'u','2028-05-01','공통2','162','253',300000000) \g /dev/null
savepoint s;
select remodel_cost_alloc_draft(:'u','2028-12-31',100,50) \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('다음 해 배부는 됨(162=0)',pg_temp.b(:'u','162','2028-12-31'),0);
select pg_temp.ck('160 = 60억+11억',pg_temp.b(:'u','160','2028-12-31'),7100000000);
rollback to s;
select reverse_header(:'a','2027-12-31') r \gset
select pg_temp.er('취소전표가 초안이면 막힘',format('select remodel_cost_alloc_draft(%L,''2028-12-31'',100,50)',:'u'),'결재');
select pg_temp.ap(:'u') \g /dev/null
select remodel_cost_alloc_draft(:'u','2027-09-30',100,50) \g /dev/null
select pg_temp.ck('취소 결재 뒤 앞 날짜로 다시 됨',(select count(*) from journal_headers where union_id=:'u' and status='draft'),1);
select pg_temp.ap(:'u') \g /dev/null
select stage_add(:'u','liquidation','2029-04-01') s1 \gset
select stage_carry(:'s1') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('청산 인계 뒤 증축분이 장부와 같음',(remodel_cost_alloc(:'u','2029-06-30',100,50)->>'b160')::numeric,pg_temp.b(:'u','160','2029-06-30'));
rollback;
