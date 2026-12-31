\i hbase.sql
select progress_confirm(:'u','2028-12-31') h \gset
select pg_temp.ap(:'u') \g /dev/null
select refund_open(id,'leave','2029-01-10',0,null) f from join_contracts where union_id=:'u' and name='다삼' \gset
select reverse_header(:'h','2028-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select progress_undo(:'u','2028-12-31') \g /dev/null
select refund_confirm(:'f','2029-01-15') fh \gset
select pg_temp.ap(:'u') \g /dev/null
savepoint s;
select progress_confirm(:'u','2028-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('TP-02나 2028 수익 그대로 9.2억',pg_temp.pl(:'u','403','2028-01-01','2028-12-31'),920000000);
select pg_temp.ck('259 잔액 0(2028말)',pg_temp.b(:'u','259','2028-12-31'),0);
select progress_confirm(:'u','2029-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('2029 탈퇴분 −2.3억',pg_temp.pl(:'u','403','2029-01-01','2029-12-31'),-230000000);
select pg_temp.ck('2029말 미수금 3억',pg_temp.b(:'u','118','2029-12-31'),300000000);
select pg_temp.ck('2029말 259 0',pg_temp.b(:'u','259','2029-12-31'),0);
rollback to s;
select reverse_header(:'fh','2029-01-15') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select refund_cancel(:'f') \g /dev/null
select pg_temp.ck('TP-05 되돌리면 미납 회차 2줄',(select count(*) from levy_bills b join join_contracts j on j.unit_id=b.unit_id where j.union_id=:'u' and j.name='다삼'),2);
select pg_temp.ck('TP-05 계산 9.2억',(progress_calc_j(:'u','2028-12-31')->'cum'->>'rev_m_apt')::numeric,920000000);
select refund_open(id,'leave','2028-11-10',0,null) f2 from join_contracts where union_id=:'u' and name='다삼' \gset
select refund_confirm(:'f2','2028-12-01') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('기말 전 탈퇴는 빠짐 6.9억',(progress_calc_j(:'u','2028-12-31')->'cum'->>'rev_m_apt')::numeric,690000000);
rollback;
