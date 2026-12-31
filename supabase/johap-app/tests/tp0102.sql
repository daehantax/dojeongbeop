\i hbase.sql
select pg_temp.ck('기준 계산 9.2억',(progress_calc_j(:'u','2028-12-31')->'cur'->>'rev_m_apt')::numeric,920000000);
select pg_temp.pay(:'u','나이','2029-01-20',100000000) \g /dev/null
select progress_confirm(:'u','2028-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('TP-02가 2028 수익 9.2억',pg_temp.pl(:'u','403','2028-01-01','2028-12-31'),920000000);
select pg_temp.ck('TP-02가 2028말 미수금 4억',pg_temp.b(:'u','118','2028-12-31'),400000000);
select progress_confirm(:'u','2029-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('2029 수익 변동 0',pg_temp.pl(:'u','403','2029-01-01','2029-12-31'),0);
select pg_temp.ck('2029말 미수금 3억',pg_temp.b(:'u','118','2029-12-31'),300000000);
select stage_add(:'u','liquidation','2030-04-01') s1 \gset
select stage_carry(:'s1') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.pay(:'u','라사','2030-05-01',100000000) \g /dev/null
select pg_temp.ck('TP-01 청산 뒤 계산 수익 0',(progress_calc_j(:'u','2030-12-31')->'cur'->>'rev_m_apt')::numeric,0);
select progress_confirm(:'u','2030-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('TP-01 2030 수익 0',pg_temp.pl(:'u','403','2030-04-01','2030-12-31'),0);
select pg_temp.ck('TP-01 원가 변동 0',pg_temp.pl(:'u','451','2030-04-01','2030-12-31'),0);
select pg_temp.ck('TP-01 미수금 2억',pg_temp.b(:'u','118','2030-12-31'),200000000);
select pg_temp.ck('TP-01 259 = 0',pg_temp.b(:'u','259','2030-12-31'),0);
rollback;
