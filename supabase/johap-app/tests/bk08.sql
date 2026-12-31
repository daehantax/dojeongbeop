-- BK-08~BK-15 장부·결산 "중" 지적
\i h.sql
select create_union('BK8','seoul') u \gset
select stage_add(:'u','committee','2025-01-01') s1 \gset
select pg_temp.j(:'u','2025-01-05','운영자금 차입','103','260',100000000) h0 \gset
select pg_temp.j(:'u','2025-06-01','운영비','836','103',10000000) h1 \gset
select pg_temp.j(:'u','2025-10-10','원천세 예수','831','254',1000000) \g /dev/null
-- BK-08
select pg_temp.er('결재 뒤 출처',format('update journal_headers set source=''opening'' where id=%L',:'h1'),'결재');
select pg_temp.er('결재 뒤 적요',format('update journal_headers set memo=''x'' where id=%L',:'h1'),'결재');
select pg_temp.ck('자금수지 지출 그대로',(select sum(amount) from cash_flow(:'u','2025-01-01','2025-12-31') where code='836'),(select sum(amount) from cash_flow(:'u','2025-06-01','2025-06-01') where code='836'));
-- BK-09
savepoint s9;
select reverse_header(:'h1','2025-07-01') r \gset
update journal_lines set debit=case when debit>0 then 6000000 else 0 end, credit=case when credit>0 then 6000000 else 0 end where header_id=:'r';
select pg_temp.er('금액 바꾼 취소전표 결재',format('update journal_headers set status=''approved'' where id=%L',:'r'),'취소');
rollback to s9;
select reverse_header(:'h1','2025-07-01') r \gset
update journal_headers set status='approved' where id=:'r';
select pg_temp.ck('그대로면 결재됨',pg_temp.b(:'u','836','2025-12-31'),0);
rollback to s9;
-- BK-10, BK-11
select pg_temp.j(:'u','2026-01-20','1월 운영비','836','103',3000000) \g /dev/null
select stage_add(:'u','union','2026-02-11') s2 \gset
select stage_carry(:'s2') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.j(:'u','2026-03-05','3월 운영비','836','103',5000000) \g /dev/null
select pg_temp.ck('원장 기말 = 예금',(select balance from account_ledger(:'u','103','2026-01-01','2026-12-31') offset (select count(*)-1 from account_ledger(:'u','103','2026-01-01','2026-12-31'))),82000000);
select pg_temp.ck('손익 = 재무상태표 당기순이익',(select sum(case when section like '1%' then amount else -amount end) from income_statement(:'u','2026-01-01','2026-12-31')),-5000000);
-- BK-15
select pg_temp.ck('묵은 원천세 알림 3/31',(select count(*) from audit_checks(:'u','2026-03-01','2026-03-31') where code='WH_UNPAID'),1);
-- BK-13
select pg_temp.ck('차이 없을 때 알림 없음',(select count(*) from audit_checks(:'u','2026-03-01','2026-03-31') where code='STAGE_GAP'),0);
select pg_temp.j(:'u','2026-01-25','늦은 운영비','836','103',7000000) \g /dev/null
select pg_temp.ck('인계 차이 알림',(select count(*) from audit_checks(:'u','2026-03-01','2026-03-31') where code='STAGE_GAP' and level='red')::int::boolean::int,1);
select pg_temp.er('차이 있으면 닫기 막힘',format('select stage_close(%L,true)',:'s1'),'보정 전표');
select stage_carry_adjust(:'s2') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('보정 뒤 알림 없음',(select count(*) from audit_checks(:'u','2026-03-01','2026-03-31') where code='STAGE_GAP'),0);
select stage_close(:'s1',true) \g /dev/null
select pg_temp.ck('보정 뒤 닫힘',(select closed::int from stages where id=:'s1'),1);
-- BK-14
select pg_temp.j(:'u','2028-02-01','종전자산','170','259',2000000000),pg_temp.j(:'u','2028-03-01','기성','169','260',50000000) \g /dev/null
select pg_temp.ck('분양 전 기말 인식 알림 없음',(select count(*) from audit_checks(:'u','2029-06-01','2029-06-30') where code='PROG_TODO'),0);
select pg_temp.j(:'u','2028-04-01','계약금','103','263',100000000) \g /dev/null
select pg_temp.ck('분양 뒤에는 알림',(select count(*) from audit_checks(:'u','2029-06-01','2029-06-30') where code='PROG_TODO'),1);
-- BK-12
insert into tax_params(union_id,key,value) values (:'u','progress_total_cost',1000000000),(:'u','general_pct',30) on conflict (union_id,key) do update set value=excluded.value;
insert into segment_ratios(union_id,start_on,area_general,area_member) values (:'u','2026-01-01',30,70);
insert into sale_contracts(union_id,seg,dong,ho,buyer,price,vat,contract_on,status) values (:'u','general','1','101','갑',500000000,0,'2028-04-01','normal'),(:'u','general','1','102',null,500000000,0,null,'unsold');
insert into budget_plans(union_id,seq,kind) values (:'u',1,'first') returning id bp \gset
insert into budget_plan_items(plan_id,union_id,account_code,amount) values (:'bp',:'u','401',1000000000);
update unions set completion_date='2029-06-01' where id=:'u';
create function pg_temp.cos(u uuid,y int) returns numeric language sql as $$select coalesce(sum(l.debit-l.credit),0) from journal_lines l join journal_headers h on h.id=l.header_id where l.union_id=u and h.status='approved' and l.account_code between '451' and '459' and h.jdate between make_date(y,1,1) and make_date(y,12,31)$$;
create function pg_temp.fc(u uuid,y int) returns numeric language sql as $$select coalesce(sum(amount),0) from fs_cost(u,make_date(y,1,1),make_date(y,12,31))$$;
select progress_confirm(:'u','2029-12-31',100,null,'준공') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select unsold_draft(:'u','2029-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('분양원가가 있음',(pg_temp.cos(:'u',2029)>0)::int,1);
select pg_temp.ck('명세서 합 = 분양원가',pg_temp.fc(:'u',2029),pg_temp.cos(:'u',2029));
select pg_temp.ck('당기용지매입액 음수 아님',(select amount from fs_cost(:'u','2029-01-01','2029-12-31') where ord=120),0);
select pg_temp.j(:'u','2030-05-01','미분양 매각 원가','452','150',(pg_temp.b(:'u','150','2030-04-30')/2)::bigint) x \gset
select pg_temp.ck('완성주택 매각 해의 명세서',pg_temp.fc(:'u',2030),pg_temp.cos(:'u',2030));
select reverse_header(:'x','2030-06-01') rx \gset
update journal_headers set status='approved' where id=:'rx';
select pg_temp.ck('취소전표 뒤 명세서',pg_temp.fc(:'u',2030),0);
rollback;
