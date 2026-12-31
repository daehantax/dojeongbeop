-- 취득세 일반분양 비율은 구분경리 면적 비율을 먼저 쓴다
\i h.sql
select create_union('T23','seoul') u \gset
select stage_add(:'u','union','2026-01-01') \g /dev/null
insert into tax_params(union_id,key,value) values (:'u','general_pct',30) on conflict (union_id,key) do update set value=excluded.value;
select save_journal(:'u','2026-03-01','공사비','[{"account":"172","debit":1000000},{"account":"253","credit":1000000}]') a \gset
update journal_lines set tax_tags=tax_tags||'{"t5":"building"}' where header_id=:'a' and account_code='172';
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('비율이 없으면 설정값', (select amount from acquisition_tax(:'u') where ord=4), 300000);
insert into segment_ratios(union_id,start_on,basis,amt_general,amt_member) values (:'u','2026-01-01','amount',60,40);
select pg_temp.ck('면적이 없으면 가액 비율', (select amount from acquisition_tax(:'u') where ord=4), 600000);
update segment_ratios set area_general=25, area_member=75 where union_id=:'u';
select pg_temp.ck('가액 기준이어도 면적 비율 먼저', (select amount from acquisition_tax(:'u') where ord=4), 250000);
insert into segment_ratios(union_id,start_on,basis,area_general,area_member) values (:'u','2026-09-01','area',50,50);
update unions set completion_date='2026-08-31' where id=:'u';
select pg_temp.ck('준공일에 쓰던 비율', (select amount from acquisition_tax(:'u') where ord=4), 250000);
update unions set completion_date='2026-09-30' where id=:'u';
select pg_temp.ck('바뀐 뒤 준공이면 새 비율', (select amount from acquisition_tax(:'u') where ord=4), 500000);
select pg_temp.ck('세액', (select amount from acquisition_tax(:'u') where ord=6), 15800);
-- 감사 역할은 예산과목을 다시 채울 수 없다
select pg_temp.ck('재무책임자는 예산과목을 채움', (select (seed_budget_items(:'u') >= 0)::int), 1);
update memberships set role='auditor' where union_id=:'u';
select pg_temp.er('감사는 못 채움', format('select seed_budget_items(%L)',:'u'), '권한 없음');
