-- TP-04 환급 접수 뒤 더 낸 돈
\i hbase.sql
select id k from join_contracts where union_id=:'u' and name='라사' \gset
select refund_open(:'k','leave','2027-07-01') f \gset
select pg_temp.ck('접수 때 3천만',(select paid_in from refunds where id=:'f'),30000000);
select pg_temp.pay(:'u','라사','2027-07-03',50000000) \g /dev/null
select pg_temp.er('낸 돈이 바뀌면 확정 막힘',format('select refund_confirm(%L,''2027-07-10'')',:'f'),'다시 계산');
select pg_temp.ck('알림',(select count(*) from housing_checks(:'u','2027-01-01','2027-07-10') where cd='REFUND_PAID_DIFF'),1);
select refund_refresh(:'f') \g /dev/null
select refund_confirm(:'f','2027-07-10') h \gset
select pg_temp.ck('확정 8천만',(select sum(debit) from journal_lines where header_id=:'h'),80000000);
select pg_temp.ck('확정 뒤 알림 없음',(select count(*) from housing_checks(:'u','2027-01-01','2027-07-10') where cd='REFUND_PAID_DIFF'),0);
rollback;
