-- BK-17·20·21·22, TP-17 전표·마감 규칙과 사업 유형 확인
\i h.sql
select create_union('B17','seoul') u \gset
select stage_add(:'u','committee','2025-01-01') \g /dev/null
insert into budgets(union_id,fiscal_year,budget_code,amount) select :'u',2025,budget_code,1000000 from accounts where union_id=:'u' and code='836';
select pg_temp.j(:'u','2025-01-10','가수금','103','257',1000) a \gset
select pg_temp.j(:'u','2025-02-10','운영비','836','103',100) b \gset
select pg_temp.j(:'u','2025-03-10','운영비','836','103',50) c \gset
select pg_temp.er('앞 달이 열려 있으면 마감 막음',format('select lock_month(%L,%L)',:'u','2025-03-01'),'앞선 달이 아직 열려');
select pg_temp.er('시작 전 달 마감 막음',format('select lock_month(%L,%L)',:'u','2024-05-01'),'시작하기 전');
select pg_temp.er('오지 않은 달 마감 막음',format('select lock_month(%L,%L)',:'u','2099-05-01'),'아직 오지 않은');
select lock_month(:'u','2025-01-01'), lock_month(:'u','2025-02-01') \g /dev/null
select pg_temp.ck('차례대로 마감', (select count(*) from period_locks where union_id=:'u'), 2);
select id lb from journal_lines where header_id=:'b' and account_code='836' \gset
select id lc from journal_lines where header_id=:'c' and account_code='836' \gset
select pg_temp.er('마감 달 꼬리표 막음',format('select set_tags(%L,%L,%L)','line',:'lb','{"t1":"member"}'),'마감된 달');
select pg_temp.er('마감 달 예산과목 막음',format('update journal_lines set budget_code=%L where id=%L','x',:'lb'),'마감된 달');
select pg_temp.er('계정 구분 한꺼번에 바꾸기 막음',format('select set_account_t4(%L,%L,%L,true)',:'u','836',(select case when tax_tags->>'t4'='review' then 'out' else 'review' end from accounts where union_id=:'u' and code='836')),'줄 있습니다');
select set_tags('line',:'lc','{"t1":"member"}') \g /dev/null
select pg_temp.ck('열린 달 꼬리표는 고침', (select count(*) from journal_lines where id=:'lc' and tax_tags->>'t1'='member'), 1);
select unlock_month(:'u','2025-02-01','시험') \g /dev/null
select set_tags('line',:'lb','{"t1":"member"}') \g /dev/null
select pg_temp.ck('마감을 풀면 고침', (select count(*) from journal_lines where id=:'lb' and tax_tags->>'t1'='member'), 1);
-- 날짜
select pg_temp.er('취소전표가 앞 날짜면 막음',format('select reverse_header(%L,%L)',:'c','2025-02-20'),'앞섭니다');
select pg_temp.j(:'u','2025-03-20','반려','836','103',7,false) d \gset
update journal_headers set status='cancelled' where id=:'d';
select pg_temp.er('반려 전표 바로 결재 막음',format('update journal_headers set status=''approved'' where id=%L',:'d'),'반려된');
update journal_headers set status='draft' where id=:'d'; update journal_headers set status='approved' where id=:'d';
select pg_temp.ck('초안으로 되돌리면 결재됨', (select count(*) from journal_headers where id=:'d' and status='approved'), 1);
-- 닫힌 단계
select stage_add(:'u','union','2025-06-01') s2 \gset
select pg_temp.ap(:'u') \g /dev/null
select id s1 from stages where union_id=:'u' and seq=1 \gset
select stage_close(:'s1',true) \g /dev/null
select pg_temp.er('닫힌 단계 전표를 다음 단계 날짜로 취소 막음',format('select reverse_header(%L,%L)',:'c','2025-07-01'),'닫힌 단계');
select stage_close(:'s1',false) \g /dev/null
select reverse_header(:'c','2025-05-31') r \gset
update journal_headers set status='approved' where id=:'r';
select pg_temp.ck('다시 열면 그 단계 날짜로 취소', (select count(*) from journal_headers where id=:'r' and status='approved'), 1);
-- 유형
select pg_temp.er('재건축에 보상 대장 막음',format('insert into compensations(union_id,name) values(%L,%L)',:'u','가'),'재개발에서만');
select pg_temp.er('재건축에 가입 계약 막음',format('select join_import(%L,%L)',:'u','[{"no":"1","name":"가"}]'),'주택조합에서만');
select pg_temp.er('재건축에 리모델링 배부 막음',format('select remodel_cost_alloc_draft(%L,%L,1,1)',:'u','2025-07-01'),'리모델링에서만');
select pg_temp.er('전표 있는 조합 init_union 유형 막음',format('select init_union(%L,%L,false,null,null)',:'u','housing'),'전표가 생긴');
select create_union('B18','seoul') v \gset
select set_project_type(:'v','housing') \g /dev/null
select join_import(:'v','[{"no":"1","name":"가"}]') \g /dev/null
select pg_temp.er('대장 있으면 유형 바꾸기 막음',format('select set_project_type(%L,%L)',:'v','rebuild'),'가입 계약 대장');
delete from join_contracts where union_id=:'v';
select set_project_type(:'v','remodel') \g /dev/null
select pg_temp.ck('비우면 바꿀 수 있음', (select count(*) from unions where id=:'v' and project_type='remodel'), 1);
rollback;
