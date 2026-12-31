\i h.sql
select create_union('RC','seoul') u \gset
\set f1 '[{"date":"2027-03-02","amount":100,"name":"김일","va":"","memo":"","seq":"0"},{"date":"2027-03-05","amount":200,"name":"이이","va":"","memo":"","seq":"1"},{"date":"2027-03-05","amount":200,"name":"이이","va":"","memo":"","seq":"2"}]'
\set f2 '[{"date":"2027-03-05","amount":200,"name":"이이","va":"","memo":"","seq":"0"},{"date":"2027-03-05","amount":200,"name":"이이","va":"","memo":"","seq":"1"},{"date":"2027-03-09","amount":300,"name":"박삼","va":"","memo":"","seq":"2"}]'
\set f3 '[{"date":"2027-03-05","amount":200,"name":"이이","va":"","memo":"","seq":"0"},{"date":"2027-03-05","amount":200,"name":"이이","va":"","memo":"","seq":"1"},{"date":"2027-03-05","amount":200,"name":"이이","va":"","memo":"","seq":"2"}]'
select pg_temp.ck('첫 파일 3건', import_deposits(:'u',:'f1'), 3);
select pg_temp.ck('같은 파일 다시 0건', import_deposits(:'u',:'f1'), 0);
select pg_temp.ck('기간 겹친 파일은 새 1건만', import_deposits(:'u',:'f2'), 1);
select pg_temp.ck('같은 날 같은 사람 세 번째 입금은 들어감', import_deposits(:'u',:'f3'), 1);
select pg_temp.ck('합계', (select sum(amount) from deposits where union_id=:'u'), 1000);
rollback;
