\i h.sql
select create_union('MG','seoul') u \gset
select init_union(:'u','rebuild',false,'2022-05-10','after') \g /dev/null
select stage_add(:'u','union','2027-01-01','중간 도입') s \gset
insert into partners(union_id,code,kind,name) values(:'u','P1','business','가상건설') returning id pa \gset
insert into members(union_id,name) values(:'u','가일') returning id m \gset
insert into units(union_id,dong,ho,member_id,kind,prior_value) values(:'u','101','101',:'m','apt',800000000) returning id un \gset
select sale_import(:'u','contract','[{"seg":"조합원","dong":"101","ho":"101","buyer":"가일","price":"1000000000","price_land":"400000000","rights_value":"800000000","contract_on":"2026-02-01"},{"seg":"일반분양","dong":"201","ho":"301","buyer":"나이","price":"1000000000","price_land":"400000000","contract_on":"2026-06-01"}]') \g /dev/null
select sale_import(:'u','receipt','[{"dong":"201","ho":"301","paid_on":"2026-06-01","amount":"100000000","depositor":"나이"}]') \g /dev/null
insert into levies(union_id,name,penalty_rate) values (:'u','분담금',0) returning id l \gset
insert into levy_bills(levy_id,union_id,unit_id,seq,due_date,amount) values(:'l',:'u',:'un',1,'2026-03-01',50000000),(:'l',:'u',:'un',2,'2027-03-01',50000000);
select import_deposits(:'u','[{"date":"2026-03-01","amount":"50000000","name":"가일","va":"","memo":""}]') \g /dev/null
select confirm_deposit((select id from deposits where union_id=:'u'),:'un') \g /dev/null
select stage_open_manual(:'s') h \gset
insert into journal_lines(header_id,union_id,line_no,account_code,partner_id,debit,credit) values
(:'h',:'u',1,'103',null,150000000,0),(:'h',:'u',2,'169',null,900000000,0),(:'h',:'u',3,'170',null,800000000,0),
(:'h',:'u',4,'265',:'pa',0,900000000),(:'h',:'u',5,'259',null,0,850000000),(:'h',:'u',6,'263',null,0,100000000);
update journal_headers set status='approved' where id=:'h';
select pg_temp.ck('도입 전 조합원 입금 대사',(select diff from sale_recon(:'u','2027-01-31') where ord=1),0);
select pg_temp.ck('도입 전 일반분양 입금 대사',(select diff from sale_recon(:'u','2027-01-31') where ord=2),0);
select sale_import(:'u','receipt','[{"dong":"201","ho":"301","paid_on":"2027-02-01","amount":"70000000","depositor":"나이"}]') \g /dev/null
select pg_temp.ck('전표 없는 도입 뒤 입금은 차이로 보임',(select diff from sale_recon(:'u','2027-02-28') where ord=2),70000000);
select pg_temp.j(:'u','2027-02-01','중도금','103','263',70000000) \g /dev/null
select pg_temp.ck('전표를 넣으면 맞음',(select diff from sale_recon(:'u','2027-02-28') where ord=2),0);
select pg_temp.ck('거래처별 차입금 잔액',(select balance from partner_balances(:'u','265','2027-01-31') where partner='가상건설'),900000000);
select pg_temp.ck('기수 기본값',(select min(n) from fiscal_periods(:'u')),1);
select stage_set_first(:'s',6) \g /dev/null
select pg_temp.ck('이어지는 기수',(select n from fiscal_periods(:'u') where p_from='2028-01-01'),7);
savepoint a;
select pg_temp.er('기수 범위',format('select stage_set_first(%L,0)',:'s'),'1에서 99');
select stage_add(:'u','liquidation','2030-01-01') s2 \gset
select pg_temp.er('뒤 단계에는 못 넣음',format('select stage_set_first(%L,3)',:'s2'),'처음 쓰기 시작한');
select pg_temp.ck('청산은 1기부터',(select min(n) from fiscal_periods(:'u') where kind='liquidation'),1);
insert into auth.users(id,email) values ('00000000-0000-0000-0000-0000000000b2','b@example.com');
insert into memberships(union_id,user_id,role) values(:'u','00000000-0000-0000-0000-0000000000b2','staff');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000b2',true) \g /dev/null
select pg_temp.er('경리실무자는 못 바꿈',format('select stage_set_first(%L,3)',:'s'),'재무책임자만');
rollback;
