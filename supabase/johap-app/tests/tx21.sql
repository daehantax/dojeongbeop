-- TX-21 더존 전표 번호, TX-23 작은 것, RC-07 부과 지우기
\i h.sql
select create_union('X1','seoul') u \gset
select stage_add(:'u','union','2026-01-01') \g /dev/null
select pg_temp.j(:'u','2026-03-10','먼저 만든 초안','836','103',10,false) d1 \gset
select pg_temp.j(:'u','2026-03-10','가','836','103',20) a1 \gset
select pg_temp.j(:'u','2026-03-10','나','836','103',30) a2 \gset
select pg_temp.ck('처음 내보낸 번호',(select sum(no) from (select distinct no from douzone_export(:'u','2026-03-01','2026-03-31')) x),100003);
update journal_headers set status='approved' where id=:'d1';
select pg_temp.ck('뒤늦은 결재는 다음 번호',(select no from douzone_export(:'u','2026-03-01','2026-03-31') where debit=10),50003);
select pg_temp.ck('앞 번호 그대로',(select no from douzone_export(:'u','2026-03-01','2026-03-31') where debit=20),50001);
update journal_headers set dz_no=9 where id=:'a1';
select pg_temp.ck('손으로 못 바꿈',(select dz_no from journal_headers where id=:'a1'),1);
insert into tax_params(union_id,key,value) values (:'u','apt_over85_pct',100),(:'u','apt_bldg_pct',50) on conflict (union_id,key) do update set value=excluded.value;
select pg_temp.j(:'u','2026-04-01','계약금','103','263',2200),pg_temp.j(:'u','2026-05-01','해약 환급','263','103',2200) \g /dev/null
select pg_temp.ck('TX23 수정세금계산서 공급가액',(select supply from invoices_to_issue(:'u','2026-05-01','2026-05-31')),-1000);
select pg_temp.ck('받은 것은 그대로',(select supply from invoices_to_issue(:'u','2026-04-01','2026-04-30')),1000);
select pg_temp.j(:'u','2026-06-01','이자','103','901',500) \g /dev/null
select pg_temp.ck('TX23 이자 참고 줄',(select amount from progress_tax(:'u',2026) where item like '참고: 이자%'),500);
select amount b0 from progress_tax(:'u',2026) where ord=10 \gset
update unions set corp_kind='profit', completion_date='2027-03-01' where id=:'u';
select pg_temp.ck('영리면 익금 500, 운영비 60 전액 손금',(select amount from progress_tax(:'u',2026) where ord=10),440);
select pg_temp.ck('TX23 건물 취득세 기한',(select due-date '2027-03-01' from legal_deadlines(:'u','2027-03-02') where code='ACQ_BLDG'),60);
insert into members(union_id,name) values (:'u','A') returning id m \gset
insert into units(union_id,dong,ho,member_id) values (:'u','1','1',:'m') returning id un \gset
insert into levies(union_id,name) values (:'u','분담금') returning id l \gset
insert into levy_bills(levy_id,union_id,unit_id,seq,due_date,amount) values (:'l',:'u',:'un',1,'2028-06-30',100) returning id b \gset
select pg_temp.er('까닭 없음',format('select levy_delete(%L,'''')',:'l'),'까닭');
insert into deposits(union_id,paid_on,amount,depositor,dedupe_key) values (:'u','2028-06-30',100,'A','k') returning id dp \gset
insert into allocations(deposit_id,bill_id,union_id,kind,amount) values (:'dp',:'b',:'u','principal',100);
select pg_temp.er('받은 돈 있으면 막힘',format('select levy_delete(%L,''잘못'')',:'l'),'받은 돈');
delete from allocations where bill_id=:'b';
select levy_delete(:'l','두 번 만듦') \g /dev/null
select pg_temp.ck('부과·회차 지워짐',(select count(*) from levies where id=:'l')+(select count(*) from levy_bills where id=:'b'),0);
select pg_temp.ck('이력 남음',(select count(*) from change_history where tbl='levies' and row_id=:'l' and op='DELETE'),1);
insert into vat_area_plans(union_id,asof,stage,member_house,gen_large) values (:'u','2027-01-01','plan',50,50),(:'u','2027-06-01','change',20,80);
select save_journal(:'u','2027-02-01','설계',jsonb_build_array(jsonb_build_object('account','172','debit',1000),jsonb_build_object('account','135','debit',100),jsonb_build_object('account','253','credit',1100))) hv \gset
update journal_headers set status='approved' where id=:'hv';
select vat_alloc_post(:'u','2027-01-01','2027-03-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('TX23 변경 단계 정산 알림',(select count(*) from vat_area_checks(:'u','2027-06-01','2027-06-30') where cd='VAT_AREA_SETTLE'),1);
rollback;
