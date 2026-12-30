-- BK-03 인계 때 구분 꼬리표, BK-04 분양원가 대체와 지출 누계, BK-06 미분양 대체의 토지 성격 사업비
\i h.sql
select create_union('BK3','seoul') u \gset
select stage_add(:'u','union','2027-01-01') \g /dev/null
insert into tax_params(union_id,key,value) values (:'u','progress_total_cost',1000000000),(:'u','general_pct',30) on conflict (union_id,key) do update set value=excluded.value;
insert into segment_ratios(union_id,start_on,area_general,area_member) values (:'u','2027-01-01',30,70);
insert into sale_contracts(union_id,seg,dong,ho,buyer,price,vat,contract_on,status) values (:'u','general','1','101','갑',500000000,0,'2028-02-01','normal'),(:'u','general','1','102',null,500000000,0,null,'unsold');
insert into members(union_id,name) values (:'u','A') returning id m \gset
insert into units(union_id,dong,ho,member_id) values (:'u','9','1',:'m') returning id un \gset
insert into levies(union_id,name) values (:'u','분담금') returning id l \gset
insert into levy_bills(levy_id,union_id,unit_id,seq,due_date,amount) values (:'l',:'u',:'un',1,'2028-06-30',100000000),(:'l',:'u',:'un',2,'2029-06-30',100000000);
select pg_temp.j(:'u','2027-02-01','종전자산','170','259',2000000000),pg_temp.j(:'u','2028-02-01','계약금','103','263',100000000),pg_temp.j(:'u','2028-05-01','기성','169','260',1000000000) \g /dev/null
select code dem from accounts where union_id=:'u' and tax_tags->>'t2'='land' and code not in ('170','178','199') and code between '160' and '197' order by code limit 1 \gset
select pg_temp.j(:'u','2028-05-02','철거비',:'dem','260',100000000) \g /dev/null
create temp table seg0(k text, code text, g numeric, m numeric);
savepoint a;
-- BK-04
select spent_to(:'u','2028-12-31') sp \gset
select (progress_calc_j(:'u','2028-12-31')->>'cum_cost')::numeric cc \gset
select sum(general) g0, sum(member) m0 from segment_bs(:'u','2028-12-31') where cls='split' and section='1.자산' \gset
select closing_draft(:'u','2028-12-31','cost') c \gset
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('지출 누계 그대로',spent_to(:'u','2028-12-31'),:sp);
select pg_temp.ck('진행률 누적 공사비 그대로',(progress_calc_j(:'u','2028-12-31')->>'cum_cost')::numeric,:cc);
select pg_temp.ck('전망 실적 합 그대로',(select sum(actual) from forecast_total(:'u','2028-12-31')),1100000000);
select pg_temp.ck('일반분양원가',-pg_temp.pl(:'u','452','2028-01-01','2028-12-31'),:g0);
select pg_temp.ck('조합원분양원가',-pg_temp.pl(:'u','451','2028-01-01','2028-12-31'),:m0);
select pg_temp.ck('구분별 원가 잔액 0',(select sum(abs(g)+abs(m)) from (select sum(general) g,sum(member) m from segment_bs(:'u','2028-12-31') where cls='split' and section='1.자산') x),0);
select pg_temp.ck('건설용지 = 170 - 199 = 0',pg_temp.b(:'u','170','2028-12-31')+pg_temp.b(:'u','199','2028-12-31'),0);
select pg_temp.er('두 번은 막힘',format('select closing_draft(%L,''2028-12-31'',''cost'')',:'u'),'없습니다');
rollback to a;
-- BK-06
insert into budget_plans(union_id,seq,kind) values (:'u',1,'first') returning id bp \gset
insert into budget_plan_items(plan_id,union_id,account_code,amount) values (:'bp',:'u','401',1000000000);
select progress_confirm(:'u','2028-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
update unions set completion_date='2029-06-01' where id=:'u';
select progress_confirm(:'u','2029-12-31',100,null,'준공') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select unsold_draft(:'u','2029-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('완성주택 = 일반분양분 9.3억의 절반',pg_temp.b(:'u','150','2029-12-31'),465000000);
select pg_temp.ck('준공 뒤 건설용지 0',pg_temp.b(:'u','170','2029-12-31')+pg_temp.b(:'u','199','2029-12-31'),0);
select pg_temp.ck('준공 뒤 미완성건물 0',(select sum(pg_temp.b(:'u',c,'2029-12-31')) from (select distinct account_code c from journal_lines where union_id=:'u' and account_code between '160' and '198' and account_code<>'170') x),0);
-- BK-03
insert into seg0 select 'a',code,general,member from segment_bs(:'u','2029-12-31') where section='1.자산';
select pg_temp.b(:'u','150','2029-12-31') b150 \gset
select stage_add(:'u','liquidation','2030-01-01') s2 \gset
select stage_carry(:'s2') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('인계 전후 구분 칸 차이 0',(select sum(abs(coalesce(x.general,0)-coalesce(s.g,0))+abs(coalesce(x.member,0)-coalesce(s.m,0))) from seg0 s full join (select * from segment_bs(:'u','2030-01-01') where section='1.자산') x on x.code=s.code),0);
select pg_temp.er('인계 뒤 미분양 대체 다시 만들면 막힘',format('select unsold_draft(%L,''2030-01-31'')',:'u'),'옮길 미분양 원가가 없습니다');
select pg_temp.ck('인계 차이 점검 0',(select count(*) from stage_gap(:'u')),0);
rollback;
