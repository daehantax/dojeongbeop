-- TP-12·14·15·16·18~24 유형별 "중"·"하" 지적
\i h.sql
create function pg_temp.del(h uuid) returns void language sql as $$delete from journal_headers where id=h$$;
create function pg_temp.appr(h uuid) returns void language sql as $$update journal_headers set status='approved' where id=h$$;
-- 리모델링
select create_union('RM','seoul') r \gset
select init_union(:'r','remodel',false,'2026-01-01','after') \g /dev/null
select stage_add(:'r','union','2026-01-01') \g /dev/null
insert into budget_plans(union_id,seq,kind) values (:'r',1,'first') returning id bp \gset
insert into budget_plan_items(plan_id,union_id,account_code,amount) values (:'bp',:'r','160',6000),(:'bp',:'r','161',9000),(:'bp',:'r','162',3000);
select pg_temp.j(:'r','2026-05-01','공통','162','253',3000) \g /dev/null
select pg_temp.ck('TP12 도급액',(select amount from giseong_summary(:'r') where ord=1),18000);
select pg_temp.ck('TP12 장부',(select amount from giseong_summary(:'r') where ord=7),3000);
insert into sell_claims(union_id,owner,urged_on,claimed_on,price,state) values (:'r','가','2026-02-01','2026-05-01',700,'joined') returning id sc \gset
select pg_temp.er('TP15 참가한 사람 이전',format('select sell_transfer(%L,''2026-07-01'')',:'sc'),'참가했거나');
update sell_claims set state='claim' where id=:'sc';
select pg_temp.er('TP15 시가보다 큰 공탁',format('select sell_deposit(%L,''2026-06-01'',850)',:'sc'),'시가');
select pg_temp.er('TP15 청구일 앞 공탁',format('select sell_deposit(%L,''2026-04-01'',700)',:'sc'),'매도청구일');
select pg_temp.er('TP15 촉구일 앞 청구',format('update sell_claims set claimed_on=''2026-01-01'' where id=%L',:'sc'),'sell_claims_order_check');
select sell_deposit(:'sc','2026-06-01',700) hd \gset
select pg_temp.er('TP15 공탁일 앞 이전',format('select sell_transfer(%L,''2026-05-20'')',:'sc'),'앞선 날짜');
select sell_transfer(:'sc','2026-07-01') ht \gset
select pg_temp.er('공탁 전표 먼저 지우기 막힘',format('delete from journal_headers where id=%L',:'hd'),'이전 전표부터');
select pg_temp.del(:'ht') \g /dev/null
select pg_temp.ck('이전 지우면 공탁 상태',(select (state='deposit' and transfer_on is null)::int from sell_claims where id=:'sc'),1);
select pg_temp.del(:'hd') \g /dev/null
select pg_temp.ck('공탁 지우면 청구 상태',(select (state='claim' and deposit_amount=0)::int from sell_claims where id=:'sc'),1);
select pg_temp.ck('TP16 리모델링에 도정법 항목 없음',(select count(*) from legal_deadlines(:'r','2027-12-31') where basis ~ '도정법|표준정관'),0);
select create_union('RB','seoul') rb \gset
select pg_temp.ck('TP16 재건축은 그대로',(select count(*) from legal_deadlines(:'rb','2027-12-31') where basis ~ '도정법'),5);
insert into members(union_id,name) values (:'r','A') returning id m \gset
insert into units(union_id,dong,ho,member_id) values (:'r','1','1',:'m') returning id u1 \gset
insert into units(union_id,dong,ho,member_id,state) values (:'r','1','2',:'m','cash') returning id u2 \gset
select pg_temp.er('TP22 납기 역전',format('select remodel_levy_make(%L,''a'',''총회1'',%L,%L)',:'r',json_build_array(json_build_object('unit_id',:'u1','amount',100)),'[{"seq":1,"due":"2027-06-30","pct":50},{"seq":2,"due":"2027-01-31","pct":50}]'),'납기');
select pg_temp.er('TP23 현금청산 세대',format('select remodel_levy_make(%L,''a'',''총회1'',%L,%L)',:'r',json_build_array(json_build_object('unit_id',:'u2','amount',100)),'[{"seq":1,"due":"2027-06-30","pct":100}]'),'현금청산');
select remodel_levy_make(:'r','a','총회1',jsonb_build_array(jsonb_build_object('unit_id',:'u1','amount',100),jsonb_build_object('unit_id',:'u2','amount',-5)),'[{"seq":1,"due":"2027-06-30","pct":100}]') lv \gset
select pg_temp.ck('TP23 음수 건수 알려 줌',(:'lv'::jsonb->>'neg')::numeric,1);
select pg_temp.er('TP23 두 번 부과',format('select remodel_levy_make(%L,''a'',''총회1'',%L,%L)',:'r',json_build_array(json_build_object('unit_id',:'u1','amount',100)),'[{"seq":1,"due":"2027-06-30","pct":100}]'),'이미 부과');
select pg_temp.er('TP22 음수 면적',format('select remodel_set_areas(%L,''[{"dong":"1","ho":"1","before":"-80"}]'')',:'r'),'음수');
-- 재개발
select create_union('RD','seoul') d \gset
select init_union(:'d','redevelop',false,'2026-01-01','after') \g /dev/null
select stage_add(:'d','union','2026-01-01') \g /dev/null
select pg_temp.j(:'d','2026-01-05','차입','103','260',10000),pg_temp.j(:'d','2026-02-01','청산금 확정','170','269',700),pg_temp.j(:'d','2026-02-02','무상양수','170','907',1000),pg_temp.j(:'d','2026-02-03','권리가액','170','259',5000) \g /dev/null
insert into compensations(union_id,name,kind,amount,state) values (:'d','나','cash',300,'applied') returning id c1 \gset
insert into compensations(union_id,name,kind,amount,state) values (:'d','다','cash',400,'deposited') returning id c2 \gset
select pg_temp.er('TP14 재결 전 지급',format('select comp_pay(%L,''2026-03-01'')',:'c1'),'재결');
update compensations set state='ruled' where id=:'c1';
select comp_pay(:'c1','2026-03-01') h1 \gset
select pg_temp.del(:'h1') \g /dev/null
select pg_temp.ck('TP14 초안 지우면 되돌아감',(select (state='ruled' and paid_on is null)::int from compensations where id=:'c1'),1);
select comp_pay(:'c1','2026-03-01') h1 \gset
select pg_temp.appr(:'h1') \g /dev/null
select reverse_header(:'h1','2026-03-05') rv \gset
select pg_temp.er('취소 결재 전 재지급 막힘',format('select comp_pay(%L,''2026-03-06'')',:'c1'),'결재');
select pg_temp.appr(:'rv') \g /dev/null
select pg_temp.ck('취소 결재되면 되돌아감',(select (state='ruled' and header_id is null)::int from compensations where id=:'c1'),1);
select comp_pay(:'c2','2026-03-01') h2 \gset
select pg_temp.ck('TP14 공탁 상태 남음',(select (state='deposited')::int from compensations where id=:'c2'),1);
select pg_temp.er('공탁 두 번 막힘',format('select comp_pay(%L,''2026-03-06'')',:'c2'),'공탁 정리');
select pg_temp.appr(:'h2') \g /dev/null
select pg_temp.ck('공탁 30일 알림',(select count(*) from comp_checks(:'d','2026-04-01','2026-04-30') where cd='COMP_DEPOSIT'),1);
select comp_settle(:'c2','2026-04-10') h3 \gset
select pg_temp.er('공탁 전표 취소는 정리부터',format('select reverse_header(%L,''2026-04-11'')',:'h2'),'정리 전표부터');
select pg_temp.appr(:'h3') \g /dev/null
select pg_temp.ck('141 잔액 0',pg_temp.b(:'d','141','2026-12-31'),0);
select pg_temp.ck('269 남은 돈',pg_temp.b(:'d','269','2026-12-31'),-300);
select pg_temp.ck('정리 뒤 지급 완료',(select (state='paid')::int from compensations where id=:'c2'),1);
select pg_temp.ck('TP24 무상양수 줄',(select amount from fs_cost(:'d','2026-01-01','2026-12-31') where ord=125),1000);
select pg_temp.ck('TP24 용지매입액',(select amount from fs_cost(:'d','2026-01-01','2026-12-31') where ord=120),5700);
select pg_temp.ck('TP24 권리가액',(progress_calc_j(:'d','2026-12-31')->>'rights')::numeric,5000);
-- 주택조합
select create_union('H0','seoul') h0 \gset
select set_project_type(:'h0','housing') \g /dev/null
select pg_temp.ck('TP20 138 계정',(select count(*) from accounts where union_id=:'h0' and code='138'),1);
select create_union('HS','seoul') h \gset
select init_union(:'h','housing',false,'2026-01-01','after') \g /dev/null
select stage_add(:'h','union','2026-01-01') \g /dev/null
select pg_temp.er('TP21 너무 이른 입주일',format('select set_movein_date(%L,''2020-01-01'')',:'h'),'앞섭니다');
select pg_temp.er('TP21 너무 늦은 입주일',format('select set_movein_date(%L,''2099-01-01'')',:'h'),'연도');
select pg_temp.er('TP22 음수 가입비',format('select join_import(%L,''[{"no":"9","name":"가","fee":"-5"}]'')',:'h'),'음수');
select join_import(:'h','[{"no":"1","name":"가일","fee":"1000","applied_on":"2026-01-20"},{"no":"2","name":"나이","fee":"1000","applied_on":"2026-01-20"}]') \g /dev/null
select id j1 from join_contracts where union_id=:'h' and no='1' \gset
select id j2 from join_contracts where union_id=:'h' and no='2' \gset
select pg_temp.er('TP22 신청일 앞 예치',format('select join_deposit(%L,''2026-01-10'',array[%L]::uuid[])',:'h',:'j1'),'신청일');
select join_deposit(:'h','2026-02-01',array[:'j1',:'j2']::uuid[]) \g /dev/null
select pg_temp.ap(:'h') \g /dev/null
select refund_open(:'j1','leave','2026-04-01',300,'규약 제10조') rf \gset
select pg_temp.er('TP22 요청일 앞 확정',format('select refund_confirm(%L,''2026-03-01'')',:'rf'),'앞선 확정일');
select refund_confirm(:'rf','2026-04-05') \g /dev/null
select pg_temp.ck('TP19 기한 없는 환급',(select count(*) from housing_checks(:'h','2026-06-01','2026-06-30') where cd='REFUND_NODUE'),1);
select refund_due(:'rf','2026-06-15') \g /dev/null
select pg_temp.ck('TP19 기한 넣으면 늦음 알림',(select count(*) from housing_checks(:'h','2026-06-01','2026-06-30') where cd='REFUND_LATE'),1);
select pg_temp.ck('지급 전에는 138 알림 없음',(select count(*) from housing_checks(:'h','2026-06-01','2026-06-30') where cd='JOIN_DEDUCT'),0);
select refund_pay(:'rf','2026-06-20',700) \g /dev/null
select pg_temp.ck('TP24 공제금 138 남음',(select amt from housing_checks(:'h','2026-06-01','2026-06-30') where cd='JOIN_DEDUCT'),300);
select pg_temp.j(:'h','2026-06-25','공제금 받음','139','138',300) \g /dev/null
select pg_temp.ck('옮기면 알림 없음',(select count(*) from housing_checks(:'h','2026-06-01','2026-06-30') where cd='JOIN_DEDUCT'),0);
select join_to_trust(:'h','2026-07-01') \g /dev/null
select pg_temp.ap(:'h') \g /dev/null
select pg_temp.er('TP22 신탁 이전 앞 승계',format('select join_succeed(%L,''다'',''매매'',''2020-01-01'')',:'j2'),'앞선 날짜');
insert into land_parcels(union_id,lot,area,price,contract_on) values (:'h','1-1',10,500,'2026-08-01') returning id lp \gset
select pg_temp.er('TP22 중도금 먼저',format('select land_pay(%L,''2026-08-02'',''mid'',100)',:'lp'),'계약금을 먼저');
select land_pay(:'lp','2026-08-10','down',300) l1 \gset
select pg_temp.er('TP22 지급일 역전',format('select land_pay(%L,''2026-08-05'',''mid'',100)',:'lp'),'먼저 넣은');
update land_parcels set price=250 where id=:'lp';
select pg_temp.er('TP24 감액 금액 안내',format('select land_pay(%L,''2026-09-01'',''balance'',10)',:'lp'),'돌려받은 금액 50');
select land_pay(:'lp','2026-09-01','balance',50) l2 \gset
select pg_temp.ap(:'h') \g /dev/null
select pg_temp.ck('TP24 감액 정산 토지',pg_temp.b(:'h','170','2026-12-31'),250);
select pg_temp.ck('TP24 142 정리',pg_temp.b(:'h','142','2026-12-31'),0);
-- TP-18
select pg_temp.j(:'h','2026-10-01','설계비','181','139',50) x1 \gset
select trust_make(:'h','2026-10-01',array[:'x1']::uuid[]) tr \gset
select trust_set(:'tr','approved','2026-10-02') \g /dev/null
select reverse_header(:'x1','2026-10-03') xr \gset
select pg_temp.appr(:'xr') \g /dev/null
select pg_temp.er('TP18 취소된 전표 지급 완료',format('select trust_set(%L,''paid'',''2026-10-05'')',:'tr'),'취소된 전표');
select pg_temp.ck('TP18 알림',(select count(*) from housing_checks(:'h','2026-10-01','2026-10-31') where cd='TRUST_CANCELLED'),1);
select trust_set(:'tr','rejected','2026-10-06','전표 취소') \g /dev/null
select pg_temp.ck('반려하면 알림 없음',(select count(*) from housing_checks(:'h','2026-10-01','2026-10-31') where cd='TRUST_CANCELLED'),0);
select pg_temp.ck('TP16 주택조합 목록',(select count(*) from legal_deadlines(:'h','2027-05-31') where basis ~ '도정법|표준정관'),0);
select pg_temp.ck('시작 전 해의 제출은 대상 아님',(select (status='na')::int from legal_deadlines(:'h','2026-05-31') where code='ANNUAL'),1);
select pg_temp.ck('그다음 해는 대상',(select (status='due')::int from legal_deadlines(:'h','2027-05-31') where code='ANNUAL'),1);
rollback;
