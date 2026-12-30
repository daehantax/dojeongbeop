-- RC-03 닫힌 대출의 뒤 달 이자, RC-04 상계 달 이자 일할
\i h.sql
select create_union('MV','seoul') u \gset
insert into members(union_id,name) values (:'u','갑') returning id m \gset
insert into units(union_id,dong,ho,member_id) values (:'u','1','101',:'m') returning id un \gset
insert into move_sources(union_id,name,structure,burden,rate,calc,resolution_no) values (:'u','기본','A','member',12,'monthly','1') returning id s \gset
insert into move_loans(union_id,unit_id,source_id,loan_on,principal) values (:'u',:'un',:'s','2027-01-01',100000000) returning id l \gset
select move_interest_run(:'u','2027-01-01','2027-12-31') \g /dev/null
select pg_temp.ck('12달 1,200만',(select sum(amount) from move_interest where loan_id=:'l'),12000000);
savepoint a;
select move_settle(:'u',:'un','2027-06-16','levy',0,'1',null) st \gset
select pg_temp.ck('뒤 달 이자 없음',(select count(*) from move_interest where loan_id=:'l' and month>'2027-06-01'),0);
select pg_temp.ck('상계 달은 15일치 50만',(select amount from move_interest where loan_id=:'l' and month='2027-06-01'),500000);
select pg_temp.ck('상계 이자 550만',(select recv_offset from move_settlements where id=:'st'),5500000);
select move_interest_run(:'u','2027-01-01','2027-12-31') \g /dev/null
select pg_temp.ck('다시 계산해도 550만',(select sum(amount) from move_interest where loan_id=:'l'),5500000);
select pg_temp.ck('남은 돈 0',(select remain from move_unit_summary(:'u','2027-12-31')),0);
select header_id sh from move_settlements where id=:'st' \gset
savepoint b;
select move_settle_undo(:'st') \g /dev/null
select pg_temp.ck('상계 취소 뒤 6월 한 달치',(select amount from move_interest where loan_id=:'l' and month='2027-06-01'),1000000);
select pg_temp.ck('대출 다시 열림',(select count(*) from move_loans where id=:'l' and closed_on is null),1);
rollback to b;
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.er('결재된 상계는 취소전표부터',format('select move_settle_undo(%L)',:'st'),'취소전표');
select reverse_header(:'sh','2027-06-20') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('취소전표 결재로 상계도 취소',(select count(*) from move_settlements where unit_id=:'un'),0);
select pg_temp.ck('대출 원금 되살아남',(select principal_a from move_unit_summary(:'u','2027-12-31')),100000000);
rollback to a;
select move_accrue(:'u','2027-07-01') ac \gset
select pg_temp.er('뒤 달 미수이자 전표가 있으면 막힘',format('select move_settle(%L,%L,''2027-06-16'',''levy'',0,''1'',null)',:'u',:'un'),'미수이자');
select pg_temp.ap(:'u') \g /dev/null
select reverse_header(:'ac','2027-07-31') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select move_settle(:'u',:'un','2027-06-16','levy',0,'1',null) \g /dev/null
select pg_temp.ck('취소 결재 뒤에는 상계됨',(select count(*) from move_settlements where unit_id=:'un'),1);
rollback to a;
select transfer_unit(:'un','을','매매','2027-06-01','2027-06-16') u2 \gset
select move_interest_run(:'u','2027-01-01','2027-12-31') \g /dev/null
select pg_temp.ck('승계 전후 이자 합 1,200만',(select sum(amount) from move_interest where union_id=:'u'),12000000);
select pg_temp.ck('앞 조합원 몫 550만',(select sum(amount) from move_interest where loan_id=:'l'),5500000);
rollback;
