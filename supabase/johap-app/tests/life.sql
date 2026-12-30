\i h.sql
-- 정상 흐름: 추진위 → 조합 → 청산. 재건축. 고치기 전후 결과가 같아야 한다.
select create_union('LIFE','seoul') u \gset
select init_union(:'u',:'typ',false,'2026-02-11','after') \g /dev/null
select stage_add(:'u','committee','2025-03-01') \g /dev/null
insert into tax_params(union_id,key,value) values (:'u','vat_taxable_pct',30),(:'u','progress_total_cost',3000000000),(:'u','general_pct',30) on conflict (union_id,key) do update set value=excluded.value;
create function pg_temp.buy(u uuid,d date,a text,v numeric) returns uuid language plpgsql as $$declare h uuid; begin
 h:=save_journal(u,d,'용역비',jsonb_build_array(jsonb_build_object('account',a,'debit',v*10),jsonb_build_object('account','135','debit',v),jsonb_build_object('account','103','credit',v*11)));
 update journal_lines set tax_tags=tax_tags||'{"t3":"common"}' where header_id=h; update journal_headers set status='approved' where id=h; return h; end$$;
select pg_temp.j(:'u','2025-03-02','차입','103','260',500000000),pg_temp.j(:'u','2025-05-02','운영비','836','103',14000000),pg_temp.buy(:'u','2025-06-02','172',2000000) \g /dev/null
select vat_alloc_post(:'u','2025-04-01','2025-06-30') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select stage_add(:'u','union','2026-02-11') s1 \gset
select stage_carry(:'s1') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
insert into segment_ratios(union_id,start_on,area_general,area_member) values (:'u','2026-02-11',30,70);
insert into members(union_id,name) select :'u','조합원'||g from generate_series(1,4) g;
insert into units(union_id,dong,ho,member_id) select :'u','1',(100+row_number() over (order by name))::text,id from members where union_id=:'u';
insert into levies(union_id,name,penalty_rate) values (:'u','분담금',0) returning id l \gset
insert into levy_bills(levy_id,union_id,unit_id,seq,due_date,amount) select :'l',:'u',n.id,s,make_date(2027+s,6,30),100000000 from units n, generate_series(1,3) s where n.union_id=:'u';
insert into sale_contracts(union_id,seg,dong,ho,buyer,price,vat,contract_on,status) values (:'u','general','2','101','갑',900000000,0,'2028-02-01','normal'),(:'u','general','2','102','을',900000000,0,'2029-02-01','normal');
select pg_temp.j(:'u','2027-01-05','종전자산','170','259',2000000000) \g /dev/null
do $$ declare u uuid:=(select id from unions where name='LIFE'); y int; n record; x uuid; begin
 for y in 2028..2030 loop
  perform import_deposits(u,(select jsonb_agg(jsonb_build_object('date',make_date(y,6,28),'amount',100000000,'name',name,'va','','memo','','seq',name)) from members where union_id=u));
  perform match_deposits(u);
  for x in select id from deposits where union_id=u and status in ('suggested','auto') loop perform confirm_deposit(x); end loop;
  perform pg_temp.j(u,make_date(y,6,28),'분담금','103','259',400000000);
  perform pg_temp.j(u,make_date(y,3,2),'분양대금','103','263',500000000);
  perform pg_temp.buy(u,make_date(y,8,1),'169',80000000);
  perform vat_alloc_post(u,make_date(y,7,1),make_date(y,9,30)); perform pg_temp.ap(u);
  if y=2029 then perform vat_area_save(u,'2029-10-01','mgmt','{"member_house":700,"gen_large":300}'::jsonb,null,null,null); end if;
  perform progress_confirm(u,make_date(y,12,31)); perform pg_temp.ap(u);
 end loop; end $$;
select stage_add(:'u','liquidation','2031-04-01') s2 \gset
select stage_carry(:'s2') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.j(:'u','2031-05-01','잔금','103','263',300000000) \g /dev/null
select status,count(*),sum(amount) from deposits where union_id=:'u' group by 1;
select kind,sum(amount) from allocations where union_id=:'u' group by 1 order by 1;
select p_to,rate,due_ratio,rev_cur,cost_cur,cum from progress_periods where union_id=:'u' order by 1;
select h.jdate,h.source,l.line_no,l.account_code,l.debit,l.credit,l.memo from journal_headers h join journal_lines l on l.header_id=h.id where h.union_id=:'u' order by 1,2,4,5,6,7;
select e.d,(progress_calc_j(:'u',e.d))-'p_to' from (values ('2027-12-31'::date),('2028-12-31'),('2030-12-31'),('2031-12-31')) e(d);
select e.d,t.* from (values ('2025-12-31'::date),('2028-12-31'),('2030-12-31'),('2031-12-31')) e(d), lateral (select account_code,sum(debit),sum(credit) from journal_lines l join journal_headers h on h.id=l.header_id where l.union_id=:'u' and h.status='approved' and h.jdate<=e.d and h.jdate>=stage_start(:'u',e.d) group by 1) t order by 1,2;
select e.d,x.bucket,x.jdate,x.account,x.vat,x.deductible,x.nondeductible from (values (2025),(2028),(2030)) e(d), lateral vat_allocation(:'u',make_date(e.d,1,1),make_date(e.d,12,31)) x order by 1,3;
select cd,rf,amt,msg from progress_checks(:'u','2025-01-01','2031-12-31') where cd is not null;
select '차대', sum(debit)-sum(credit) from journal_lines where union_id=:'u';
rollback;
