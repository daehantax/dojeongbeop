-- BK-01 줄 옮기기, BK-02 첫 단계 전 날짜, BK-07 조합원 상가 분양수입
\i h.sql
select create_union('B1','seoul') u \gset
select pg_temp.j(:'u','2025-02-01','단계 넣기 전','836','103',1000000) h0 \gset
savepoint z;
select stage_add(:'u','committee','2025-02-01') \g /dev/null
-- BK-01
select pg_temp.j(:'u','2025-04-01','결재','836','103',10000000) h1 \gset
select pg_temp.j(:'u','2025-04-02','초안','836','103',2000000,false) h2 \gset
select pg_temp.j(:'u','2025-04-02','초안2','836','103',3000000,false) h3 \gset
savepoint b;
select pg_temp.er('결재된 줄 옮기기 막힘',format('update journal_lines set header_id=%L where header_id=%L and credit>0',:'h2',:'h1'),'옮길 수 없습니다');
select pg_temp.er('결재 전표로 옮기기 막힘',format('update journal_lines set header_id=%L where header_id=%L and credit>0',:'h1',:'h2'),'고칠 수 없습니다');
update journal_lines set header_id=:'h2',line_no=line_no+10 where header_id=:'h3';
select pg_temp.ck('초안끼리는 옮김',(select count(*) from journal_lines where header_id=:'h2'),4);
rollback to b;
update journal_headers set jdate='2025-05-02' where id=:'h2';
update journal_headers set jdate='2025-04-02',status='approved' where id=:'h3';
insert into period_locks(union_id,month) values (:'u','2025-05-01');
select pg_temp.j(:'u','2025-06-02','초안4','836','103',3000000,false) h4 \gset
select pg_temp.er('마감된 달 초안 줄 옮기기 막힘',format('update journal_lines set header_id=%L where header_id=%L and credit>0',:'h4',:'h2'),'마감된 기간');
rollback to b;
alter table journal_lines disable trigger trg_guard_line;
delete from journal_lines where header_id=:'h1' and credit>0;
alter table journal_lines enable trigger trg_guard_line;
select pg_temp.ck('차대 다른 전표 빨강 점검',(select amount from audit_checks(:'u','2025-04-01','2025-04-30') where code='UNBALANCED' and level='red'),10000000);
rollback to b;
select pg_temp.ck('정상이면 점검 없음',(select count(*) from audit_checks(:'u','2025-01-01','2025-12-31') where code in ('UNBALANCED','BEFORE_STAGE')),0);
rollback to z;
-- BK-02
select stage_add(:'u','committee','2025-01-15') \g /dev/null
select pg_temp.er('첫 단계 전 날짜 저장 막힘',format('select pg_temp.j(%L,''2025-01-14'',''운영비'',''836'',''103'',7000000)',:'u'),'첫 단계 시작일');
select pg_temp.j(:'u','2025-01-15','첫날','836','103',500000,false) d1 \gset
select pg_temp.ck('첫날은 됨',count(*),1) from journal_headers where id=:'d1';
select pg_temp.er('날짜를 앞으로 고치기 막힘',format('update journal_headers set jdate=''2025-01-01'' where id=%L',:'d1'),'첫 단계 시작일');
delete from journal_headers where id=:'d1';
update stages set start_on='2025-03-01' where union_id=:'u';
select pg_temp.ck('이미 있는 앞 전표는 빨강 점검',(select amount from audit_checks(:'u','2025-03-01','2025-03-31') where code='BEFORE_STAGE'),1000000);
rollback to z;
-- BK-07
select stage_add(:'u','union','2025-01-01') \g /dev/null
insert into segment_ratios(union_id,start_on,area_general,area_member,area_member_store) values (:'u','2025-01-01',30,60,10);
select pg_temp.j(:'u','2027-04-01','상가 분담금','103','268',30000000),pg_temp.j(:'u','2027-05-01','수입','268','404',30000000) \g /dev/null
update journal_lines set tax_tags=tax_tags||'{"t1":"member"}' where union_id=:'u' and account_code='404';
select set_store_separate(:'u',true) \g /dev/null
select pg_temp.ck('상가 칸 3천만',-(select member_store from seg_split(:'u','2027-01-01','2027-12-31','2027-12-31',true) where code='404'),30000000);
select pg_temp.ck('조합원 칸 0',(select member from seg_split(:'u','2027-01-01','2027-12-31','2027-12-31',true) where code='404'),0);
select set_store_separate(:'u',false) \g /dev/null
select pg_temp.ck('따로 안 나누면 조합원 칸',-(select member from seg_split(:'u','2027-01-01','2027-12-31','2027-12-31',true) where code='404'),30000000);
select pg_temp.ck('새 조합 404 꼬리표',(select count(*) from accounts where union_id=:'u' and code='404' and tax_tags->>'t1'='member_store'),1);
rollback;
