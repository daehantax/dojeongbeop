-- BK-16·18·19, TP-09 결산과 보고서
\i h.sql
select create_union('B16','seoul') u \gset
select stage_add(:'u','union','2026-01-01') \g /dev/null
insert into budgets(union_id,fiscal_year,budget_code,amount) select :'u',2026,budget_code,1000 from accounts where union_id=:'u' and code='172';
select budget_code bc from accounts where union_id=:'u' and code='172' \gset
-- 부가세 포함 1,100이 나가면 예산 1,000 초과
select save_journal(:'u','2026-03-01','용역','[{"account":"172","debit":950},{"account":"135","debit":95},{"account":"253","credit":1045}]') a \gset
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('안 준 돈은 초과가 아님', (select count(*) from audit_checks(:'u','2026-03-01','2026-03-31') where code='BUDGET_OVER'), 0);
select pg_temp.ck('안 준 돈까지 주면 넘는다고 알림', (select amount from audit_checks(:'u','2026-03-01','2026-03-31') where code='BUDGET_DUE'), 45);
select pg_temp.j(:'u','2026-03-20','지급','253','103',1045) \g /dev/null
select pg_temp.ck('부가세 포함으로 초과', (select amount from audit_checks(:'u','2026-03-01','2026-03-31') where code='BUDGET_OVER'), 45);
select pg_temp.ck('화면과 같은 집행액', (select actual from budget_vs_cash(:'u',2026,'2026-01-01','2026-03-31') where budget_code=:'bc'), 1045);
select pg_temp.ck('집행 화면 잔액도 같음', (select remain from budget_exec(:'u',2026,'2026-03-31') where code=:'bc'), -45);
-- 사업 끝내기
select create_union('B19','seoul') v \gset
select stage_add(:'v','liquidation','2026-01-01') s \gset
select pg_temp.j(:'v','2026-02-01','공사비','172','253',700) \g /dev/null
select pg_temp.j(:'v','2026-02-02','용지','170','253',300) \g /dev/null
select pg_temp.er('원가로 안 돌린 사업비가 있으면 막음',format('select stage_offset_draft(%L,%L)',:'s','2026-06-30'),'아직 분양원가로');
select pg_temp.j(:'v','2026-03-01','원가','451','198',700) \g /dev/null
select pg_temp.j(:'v','2026-03-01','원가','451','199',300) \g /dev/null
select pg_temp.er('부채가 남으면 끝내기 막음',format('select stage_finish(%L,%L)',:'s','2026-06-30'),'잔액이 남아');
select pg_temp.j(:'v','2026-04-01','면제','253','403',1000) \g /dev/null
select stage_offset_draft(:'s','2026-06-30') o \gset
select pg_temp.ck('맞지우기 전표 차대', (select sum(debit)-sum(credit) from journal_lines where header_id=:'o'), 0);
update journal_headers set status='approved' where id=:'o';
select pg_temp.ck('사업비 계정이 0', (select count(*) from balance_sheet(:'v','2026-06-30') where code between '160' and '199' and amount<>0), 0);
select pg_temp.ck('손익은 그대로', (select sum(amount) from income_statement(:'v','2026-01-01','2026-06-30') where code='451'), 1000);
select stage_finish(:'s','2026-06-30') \g /dev/null
select pg_temp.ck('끝냄', (select count(*) from stages where id=:'s' and closed), 1);
-- 수익 인식은 한 가지만
select create_union('B20','seoul') w \gset
select stage_add(:'w','union','2026-01-01') \g /dev/null
select pg_temp.j(:'w','2026-02-01','분양','103','263',500) \g /dev/null
select closing_draft(:'w','2026-12-31','revenue') c \gset
update journal_headers set status='approved' where id=:'c';
select pg_temp.er('초안 뒤 기말 확정 막음',format('select progress_confirm(%L,%L)',:'w','2026-12-31'),'수익이 두 번');
select reverse_header(:'c','2026-12-31') \g /dev/null
select pg_temp.ap(:'w') \g /dev/null
select pg_temp.er('취소하면 이 까닭으로는 안 막음',format('select progress_confirm(%L,%L)',:'w','2026-12-31'),'인식할 수익·원가가 없습니다');
rollback;
