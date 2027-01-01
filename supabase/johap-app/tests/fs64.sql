-- 별지 서식 대조: 완성건물 재고, 손실보상비 세목, 선급금 예산과목
\i h.sql
select create_union('FS','seoul') u \gset
select init_union(:'u','redevelop',false,'2026-01-01','after') \g /dev/null
select stage_add(:'u','union','2026-01-01') \g /dev/null
select pg_temp.j(:'u','2026-01-05','차입','103','260',100000),pg_temp.j(:'u','2026-02-01','공사','169','103',10000),pg_temp.j(:'u','2026-12-31','미분양','150','198',4000),pg_temp.j(:'u','2026-12-31','원가','452','198',6000),pg_temp.j(:'u','2027-03-01','미분양 매각','452','150',1000) \g /dev/null
create function pg_temp.k8(y int) returns numeric language sql as $$ select sum(case when ord=600 or ord<500 or ord=700 then amount else 0 end) from fs_cost((select id from unions where name='FS'),make_date(y,1,1),make_date(y,12,31)) $$;
create function pg_temp.h0(y int) returns numeric language sql as $$ select coalesce((select sum(amount) from fs_bs((select id from unions where name='FS'),make_date(y,12,31)) where ord=1203),0) + coalesce((select sum(amount) from fs_cost((select id from unions where name='FS'),make_date(y,1,1),make_date(y,12,31)) where ord in (610,620)),0) $$;
select pg_temp.ck('당기공사원가(완성주택 몫 포함)',pg_temp.k8(2026),10000);
select pg_temp.ck('기초완성건물 첫해 0',pg_temp.h0(2026),0);
select pg_temp.ck('기초완성건물 다음 해',pg_temp.h0(2027),4000);
select pg_temp.ck('다음 해 당기공사원가 0',pg_temp.k8(2027),0);
select pg_temp.ck('분양원가 = 기초 + 당기 - 기말',(select sum(amount) from fs_op(:'u','2027-01-01','2027-12-31') where grp='1.분양원가'),1000);
insert into compensations(union_id,name,kind,amount,state) values (:'u','가','business',300,'talk') returning id c1 \gset
insert into compensations(union_id,name,kind,amount,state) values (:'u','나','eviction',200,'talk') returning id c2 \gset
select comp_pay(:'c1','2026-05-01') h1 \gset
select comp_pay(:'c2','2026-05-01') h2 \gset
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('영업손실보상 세목',(select amount from cash_std(:'u','2026-05-01','2026-05-31') where semok='영업손실보상'),300);
select pg_temp.ck('명도 합의금 세목',(select amount from cash_std(:'u','2026-05-01','2026-05-31') where semok='기타손실보상'),200);
-- 선급금에 예산과목을 달면 준 때 집행액, 원가로 돌린 때 발생액
select budget_code dc from accounts where union_id=:'u' and code='172' \gset
select save_journal(:'u','2026-06-01','선급',jsonb_build_array(jsonb_build_object('account','131','debit',500,'budget',:'dc'),jsonb_build_object('account','103','credit',500))) s1 \gset
select save_journal(:'u','2027-06-01','정산',jsonb_build_array(jsonb_build_object('account','172','debit',800),jsonb_build_object('account','131','credit',500,'budget',:'dc'),jsonb_build_object('account','103','credit',300))) s2 \gset
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('선급 준 해 집행액',(select executed from fs_proj(:'u','2026-01-01','2026-12-31') where code=:'dc'),500);
select pg_temp.ck('선급 정산한 해 집행액',(select executed from fs_proj(:'u','2027-01-01','2027-12-31') where code=:'dc'),300);
select pg_temp.ck('선급 정산한 해 발생액',(select accrued from fs_proj(:'u','2027-01-01','2027-12-31') where code=:'dc'),800);
