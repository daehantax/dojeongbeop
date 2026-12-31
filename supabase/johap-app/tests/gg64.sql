\i h.sql
select create_union('GG','gyeonggi') u \gset
select init_union(:'u','rebuild',false,'2026-01-01','after') \g /dev/null
select create_union('SS','seoul') s \gset
select init_union(:'s','rebuild',false,'2026-01-01','after') \g /dev/null
select pg_temp.ck('경기 표준항목에 서울 전용 과목 없음',(select count(*) from budget_item_catalog('gyeonggi') where coalesce(mok,hang) in ('세금과공과금','기타 금융비용','기타상가사업비')),0);
select pg_temp.ck('서울은 그대로',(select count(*) from budget_item_catalog('seoul'))-(select count(*) from budget_item_catalog('gyeonggi')),10);
select pg_temp.ck('경기: 연결 안 된 과목은 서울과 같은 손실보상비뿐',(select count(*) from budget_items where union_id=:'u' and code<>'사업비-각종보상비-손실보상비' and not is_standard and parent_code is null),0);
select pg_temp.ck('경기: 계정의 예산과목이 모두 있음',(select count(*) from accounts a where a.union_id=:'u' and a.budget_code is not null and not exists(select 1 from budget_items b where b.union_id=a.union_id and b.code=a.budget_code)),0);
select stage_add(:'u','union','2026-01-01') \g /dev/null
select pg_temp.j(:'u','2026-02-01','주민세','817','103',62500) \g /dev/null
select pg_temp.ck('경기 공개 서식은 기타운영비로',(select sum(amount) from cash_std(:'u','2026-02-01','2026-02-28') where std_code='운영비-기타운영비' and sub_item='세금과공과금'),62500);
select set_union_rules(:'u','seoul',null,null) \g /dev/null
select pg_temp.ck('서울로 바꾸면 표준 과목',(select count(*) from budget_items where union_id=:'u' and code='운영비-제세공과금-세금과공과금' and is_standard and parent_code is null),1);
rollback;
