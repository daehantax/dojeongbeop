-- TP-03 가입·신탁 이전, TP-06 토지, TP-10 환급 지급: 전표를 지우거나 취소하면 대장도 되돌아가는지
\i h.sql
select create_union('HS','seoul') u \gset
select init_union(:'u','housing',false,'2026-01-01','after') \g /dev/null
select stage_add(:'u','union','2026-01-01') \g /dev/null
select join_import(:'u','[{"no":"1","name":"가일","fee":"30000000"},{"no":"2","name":"나이","fee":"30000000"},{"no":"3","name":"다삼","fee":"30000000"}]') \g /dev/null
create function pg_temp.dep(n text) returns uuid language sql as $$select (join_deposit(union_id,'2026-02-01',array[id])->>'header')::uuid from join_contracts where name=n$$;
select pg_temp.dep('가일') d1 \gset
select pg_temp.dep('나이') d2 \gset
select pg_temp.dep('다삼') d3 \gset
delete from journal_headers where id=:'d2';
select pg_temp.ck('예치 초안을 지우면 신청 상태로',(select count(*) from join_contracts where name='나이' and state='apply' and deposit_on is null),1);
select pg_temp.ap(:'u') \g /dev/null
select reverse_header(:'d3','2026-02-10') r3 \gset
select pg_temp.er('취소전표 결재 전에는 이전 막힘',format('select join_to_trust(%L,''2026-04-01'')',:'u'),'결재 전');
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('예치 취소 결재 뒤 신청 상태로',(select count(*) from join_contracts where name='다삼' and state='apply'),1);
select join_to_trust(:'u','2026-04-01')->>'header' tr \gset
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('이전은 살아 있는 1명 3천만',pg_temp.b(:'u','139','2026-12-31'),30000000);
select pg_temp.ck('138 잔액 0',pg_temp.b(:'u','138','2026-12-31'),0);
select pg_temp.ck('270 잔액 0',pg_temp.b(:'u','270','2026-12-31'),0);
select pg_temp.er('이전 뒤 예치만 취소하면 막힘',format('select reverse_header(%L,''2026-04-02'')',:'d1'),'신탁');
savepoint s;
select reverse_header(:'tr','2026-04-02') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('이전을 취소하면 예치 중으로',(select count(*) from join_contracts where name='가일' and state='deposit' and trust_on is null and unit_id is not null),1);
select join_to_trust(:'u','2026-04-03') \g /dev/null
select pg_temp.ck('다시 넘겨도 물건은 하나',(select count(*) from units where union_id=:'u'),1);
rollback to s;
-- 토지
insert into land_parcels(union_id,lot,area,price,contract_on) values (:'u','C',100,1000000000,'2026-04-01') returning id c \gset
insert into land_parcels(union_id,lot,area,price,contract_on) values (:'u','D',100,1000000000,'2026-04-01') returning id d \gset
select land_pay(:'c','2026-04-05','down',100000000) c1 \gset
select land_pay(:'d','2026-04-05','down',100000000) dd \gset
delete from journal_headers where id=:'dd';
select pg_temp.ck('계약금 초안을 지우면 준 돈 0',(select paid from land_parcels where id=:'d'),0);
select pg_temp.ap(:'u') \g /dev/null
select reverse_header(:'c1','2026-04-06') \g /dev/null
select pg_temp.er('취소 결재 전 지급 막힘',format('select land_pay(%L,''2026-05-01'',''balance'',900000000)',:'c'),'결재 전');
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('취소 뒤 준 돈 0, 상태 없음',(select paid from land_parcels where id=:'c' and state='none'),0);
select pg_temp.er('잔금 9억은 거절',format('select land_pay(%L,''2026-05-01'',''balance'',900000000)',:'c'),'1000000000');
select land_pay(:'c','2026-05-01','down',100000000) c2 \gset
select land_pay(:'c','2026-06-01','balance',900000000) c3 \gset
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.er('잔금 뒤 계약금부터 취소하면 막힘',format('select reverse_header(%L,''2026-06-02'')',:'c2'),'뒤의 전표부터');
select reverse_header(:'c3','2026-06-02') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('잔금 취소 뒤 준 돈 1억, 계약',(select paid from land_parcels where id=:'c' and state='contract' and reg_on is null),100000000);
select pg_temp.ck('142 장부 = 대장',pg_temp.b(:'u','142','2026-12-31'),(select sum(paid) from land_parcels where union_id=:'u'));
select land_pay(:'c','2026-07-01','forfeit',0) c4 \gset
delete from journal_headers where id=:'c4';
select pg_temp.ck('해약 초안을 지우면 계약으로',(select paid from land_parcels where id=:'c' and state='contract' and contract_on='2026-04-01'),100000000);
-- 환급 지급
select refund_open((select id from join_contracts where name='가일'),'leave','2026-08-01') f \gset
select refund_confirm(:'f','2026-08-01') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select refund_pay(:'f','2026-08-10',30000000,1000000,220000) p \gset
select pg_temp.ck('지급 뒤 완료',(select count(*) from refunds where id=:'f' and state='paid'),1);
select pg_temp.ap(:'u') \g /dev/null
select reverse_header(:'p','2026-08-11') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('지급 취소 뒤 남은 돈 3천만',(select amount-paid_total+interest_total+wht_total from refunds where id=:'f' and state='confirmed'),30000000);
select refund_pay(:'f','2026-08-12',30000000,0,0) \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('272 잔액 0',pg_temp.b(:'u','272','2026-12-31'),0);
select pg_temp.er('취소전표의 취소는 막힘',format('select reverse_header((select id from journal_headers where reverses=%L),''2026-08-13'')',:'p'),'다시 취소하지');
rollback;
