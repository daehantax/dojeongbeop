-- TX-06 세금계산서 대상 겹침, TX-07·08 법인세 화면 익금 누계
\i h.sql
select create_union('T6','seoul') u \gset
select stage_add(:'u','union','2026-01-01') \g /dev/null
insert into tax_params(union_id,key,value) values (:'u','progress_total_cost',1000000000),(:'u','general_pct',30),(:'u','apt_over85_pct',50),(:'u','apt_bldg_pct',60) on conflict (union_id,key) do update set value=excluded.value;
insert into segment_ratios(union_id,start_on,area_general,area_member) values (:'u','2026-01-01',30,70);
insert into budget_plans(union_id,seq,kind) values (:'u',1,'first') returning id bp \gset
insert into budget_plan_items(plan_id,union_id,account_code,amount) values (:'bp',:'u','401',2000000000);
insert into sale_contracts(union_id,seg,dong,ho,buyer,price,vat,contract_on,status) values (:'u','general','1','101','갑',1000000000,0,'2027-02-01','normal') returning id c1 \gset
insert into sale_contracts(union_id,seg,dong,ho,buyer,price,vat,contract_on,status) values (:'u','general','1','102',null,1000000000,0,null,'unsold') returning id c2 \gset
create function pg_temp.pt(u uuid,y int,o int) returns numeric language sql as $$select amount from progress_tax(u,y) where ord=o$$;
select pg_temp.j(:'u','2026-05-01','설계','172','260',100000000),pg_temp.j(:'u','2027-05-01','기성','169','260',150000000),pg_temp.j(:'u','2027-03-01','대금','103','263',400000000) \g /dev/null
savepoint a;
-- TX-07
select pg_temp.ck('분양 전 해 익금 0',pg_temp.pt(:'u',2026,5),0);
select pg_temp.ck('계약한 1채만: 10억 x 25%',pg_temp.pt(:'u',2027,5),250000000);
select pg_temp.ck('손금: 2.5억 x 30% x 절반',pg_temp.pt(:'u',2027,6),37500000);
-- TX-08 확정한 뒤 예정비가 바뀜
select progress_confirm(:'u','2027-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('장부 수익과 같음',pg_temp.pl(:'u','401','2027-01-01','2027-12-31'),pg_temp.pt(:'u',2027,5));
update tax_params set value=1250000000 where union_id=:'u' and key='progress_total_cost';
select pg_temp.j(:'u','2028-05-01','기성','169','260',250000000) \g /dev/null
select pg_temp.ck('예정비 변경 뒤 앞 해 그대로',pg_temp.pt(:'u',2027,5),250000000);
select pg_temp.ck('두 해 합 = 누계 40%',pg_temp.pt(:'u',2027,5)+pg_temp.pt(:'u',2028,5),400000000);
select progress_confirm(:'u','2028-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
-- 계약 해제와 뒤늦은 분양
select sale_cancel(:'c1','2029-06-01',0,'해제') \g /dev/null
select pg_temp.ck('해제한 해 익금 음수',pg_temp.pt(:'u',2029,5),-400000000);
select pg_temp.ck('해제한 해 손금도 되돌림',pg_temp.pt(:'u',2029,6),-75000000);
update sale_contracts set buyer='을',contract_on='2030-03-01',status='normal' where id=:'c2';
select pg_temp.ck('다시 판 해 누계 한꺼번에',pg_temp.pt(:'u',2030,5),400000000);
update unions set corp_kind='profit' where id=:'u';
select pg_temp.ck('영리법인도 계산됨',(select count(*) from progress_tax(:'u',2028)),12);
rollback to a;
-- 수납대장을 쓰지 않는 조합
delete from sale_contracts where union_id=:'u';
select pg_temp.ck('분양률 비우면 0',pg_temp.pt(:'u',2027,5),0);
insert into tax_params(union_id,key,value) values (:'u','sale_rate_pct',80);
select pg_temp.ck('분양률 80%, 두 해 합',pg_temp.pt(:'u',2026,5)+pg_temp.pt(:'u',2027,5),400000000);
rollback to a;
-- TX-06
create function pg_temp.inv(u uuid) returns numeric language sql as $$select sum(supply) from invoices_to_issue(u,'2027-01-01','2027-12-31')$$;
select pg_temp.j(:'u','2027-04-01','조합원 상가','103','268',110000000),pg_temp.j(:'u','2027-04-02','상가 대금','103','263',220000000) r \g /dev/null
select pg_temp.ck('안분 1.2억/1.1 + 268 1억 + 상가(구분 모름) 6.6천/1.1',pg_temp.inv(:'u'),109090909+100000000+60000000);
insert into sale_contracts(union_id,seg,dong,ho,buyer,price,vat,contract_on,status) values (:'u','general_store','상','1','병',1000000000,0,'2027-02-01','normal') returning id c3 \gset
insert into sale_receipts(union_id,contract_id,paid_on,amount) values (:'u',:'c3','2027-04-02',220000000);
select pg_temp.ck('수납대장의 상가 입금은 전액 과세',pg_temp.inv(:'u'),109090909+100000000+200000000);
delete from sale_receipts where contract_id=:'c3';
update journal_lines set tax_tags=tax_tags||'{"t1":"store"}' where union_id=:'u' and account_code='263' and credit=220000000;
select pg_temp.ck('줄 구분이 상가면 전액 과세',pg_temp.inv(:'u'),109090909+100000000+200000000);
select pg_temp.inv(:'u') i0 \gset
select progress_confirm(:'u','2027-12-31') h \gset
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('인식 전표 뒤에도 그대로',pg_temp.inv(:'u'),:i0);
select reverse_header(:'h','2027-12-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select progress_undo(:'u','2027-12-31') \g /dev/null
select pg_temp.ck('확정 취소 뒤에도 그대로',pg_temp.inv(:'u'),:i0);
select closing_draft(:'u','2027-12-31','revenue') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('선수금 대체 전표 뒤에도 그대로',pg_temp.inv(:'u'),:i0);
select pg_temp.j(:'u','2027-06-01','잘못 넣은 입금','103','268',55000000) w \gset
select reverse_header(:'w','2027-06-02') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('취소한 입금은 빠짐',pg_temp.inv(:'u'),:i0);
select pg_temp.j(:'u','2027-06-03','바로 수입으로 받음','103','402',11000000) \g /dev/null
select pg_temp.ck('돈 받고 바로 수입 잡은 것은 나옴',pg_temp.inv(:'u'),:i0+10000000);
rollback;
