\i h.sql
select create_union('HS','seoul') u \gset
select init_union(:'u','housing',false,'2026-01-01','after') \g /dev/null
select stage_add(:'u','union','2026-01-01') \g /dev/null
insert into segment_ratios(union_id,start_on,area_member) values (:'u','2026-01-01',100);
select join_import(:'u','[{"no":"1","name":"가일","fee":"30000000"},{"no":"2","name":"나이","fee":"30000000"},{"no":"3","name":"다삼","fee":"30000000"},{"no":"4","name":"라사","fee":"30000000"}]') \g /dev/null
select join_deposit(:'u','2026-02-01',(select array_agg(id) from join_contracts where union_id=:'u')) \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select join_to_trust(:'u','2026-04-01') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
insert into levies(union_id,name,penalty_rate) values (:'u','분담금',0) returning id l \gset
insert into levy_bills(levy_id,union_id,unit_id,seq,due_date,amount) select :'l',:'u',j.unit_id,s,make_date(2026+s,6,30),100000000 from join_contracts j, generate_series(1,2) s where j.union_id=:'u';
create function pg_temp.pay(u uuid,nm text,d date,v numeric) returns void language plpgsql as $$declare x uuid; begin
 perform import_deposits(u,jsonb_build_array(jsonb_build_object('date',d,'amount',v,'name',nm,'va','','memo','','seq',d::text)));
 select id into x from deposits where union_id=u and depositor=nm and paid_on=d;
 perform confirm_deposit(x,(select unit_id from join_contracts where union_id=u and name=nm and state='member'));
 perform pg_temp.j(u,d,nm||' 분담금','139','259',v); end$$;
select pg_temp.pay(:'u','가일','2027-06-30',100000000),pg_temp.pay(:'u','가일','2028-06-30',100000000),pg_temp.pay(:'u','나이','2027-06-30',100000000),pg_temp.pay(:'u','다삼','2027-06-30',100000000) \g /dev/null
select pg_temp.j(:'u','2028-03-01','공사비','169','139',500000000) \g /dev/null
select set_movein_date(:'u','2028-09-01') \g /dev/null
