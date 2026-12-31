-- TP-09 주택조합 신탁계좌를 자금으로 본다
\i hbase.sql
\echo ---
select pg_temp.ck('자금 = 신탁계좌 잔액', cash_at(:'u','2028-12-31'), pg_temp.b(:'u','139','2028-12-31'));
select pg_temp.ck('가입비등 이전은 수입 한 줄', (select sum(amount) from cash_flow(:'u','2026-01-01','2026-12-31') where section='1.수입'), 120000000);
select pg_temp.ck('이전에 지출 줄 없음', (select count(*) from cash_flow(:'u','2026-01-01','2026-12-31') where section='2.지출'), 0);
select pg_temp.ck('3월 말 예치금은 참고 줄', (select amount from cash_flow(:'u','2026-01-01','2026-03-31') where section like '9.참고%'), 120000000);
select pg_temp.ck('기초+수입-지출=기말', (select sum(case when section like '0%' or section like '1%' then amount when section like '2%' then -amount when section like '9.기말%' then -amount else 0 end) from cash_flow(:'u','2027-01-01','2028-12-31')), 0);
select pg_temp.ck('결산 현금수지도 맞음', (select sum(case when sec like 'Ⅰ%' or ord=400 then amount else -amount end) from fs_cash(:'u','2026-01-01','2028-12-31')), 0);
select pg_temp.ck('연도별 자금도 신탁계좌', (select coalesce(max(1),0) from fs_map('139','asset','x') where ord=1101), 1);
rollback;
