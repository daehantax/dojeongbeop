\i h.sql
select create_union('PAY','seoul') u \gset
select stage_add(:'u','union','2027-01-01') \g /dev/null
-- 급여: 가짜 사람만 쓴다
select payee_save(:'u','wage','{"code":"101","name":"가상조합장","rrn":"9001011234567","grade":"조합장","join_on":"2027-01-01","np_base":"3000000"}') e1 \gset
select pg_temp.er('주민번호 자리수',format('select payee_save(%L,''wage'',''{"name":"나","rrn":"123"}'')',:'u'),'13자리');
select pg_temp.er('코드 겹침',format('select payee_save(%L,''wage'',''{"code":"101","name":"다른이"}'')',:'u'),'이미');
select payee_save(:'u','wage','{"name":"가상조합장","rrn":"900101-1234567","phone":"0100"}') e2 \gset
select pg_temp.ck('같은 주민번호는 같은 사람',(:'e1'=:'e2')::int,1);
select pg_temp.ck('주민번호는 앞 6자리만 보임',(select count(*) from payees where rrn_front='900101'),1);
select header_id h, people, gross, tax, net from pay_import(:'u','wage','[
 {"ym":"2027-01","pay_date":"2027-01-25","code":"101","gross":3200000,"pays":{"기본급":3000000,"식대":200000},"deds":{"국민연금":150000,"건강보험":100000,"장기요양보험료":13000,"고용보험":0,"소득세":80000,"지방소득세":8000,"국민연금지원금":-20000},"ded_total":331000,"net":2869000},
 {"ym":"2027-01","pay_date":"2027-01-25","code":"102","name":"가상직원","gross":2500000,"pays":{"기본급":2000000,"상여":500000},"deds":{"고용보험":22500,"소득세":30000,"지방소득세":3000},"ded_total":55500,"net":2444500}]') \gset
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('801 임원급여',pg_temp.b(:'u','801','2027-12-31'),3200000),pg_temp.ck('802 직원',pg_temp.b(:'u','802','2027-12-31'),2000000),pg_temp.ck('803 상여',pg_temp.b(:'u','803','2027-12-31'),500000);
select pg_temp.ck('254 예수금',pg_temp.b(:'u','254','2027-12-31'),-386500),pg_temp.ck('253 미지급',pg_temp.b(:'u','253','2027-12-31'),-5313500);
select pg_temp.ck('원천세 목록 급여 소득세',(select sum(income_tax) from withholding_list(:'u','2027-01-01')),110000),pg_temp.ck('지방',(select sum(local_tax) from withholding_list(:'u','2027-01-01')),11000),pg_temp.ck('뗀 원천세(4대보험 빼고)',(select sum(withheld) from withholding_list(:'u','2027-01-01')),121000);
select pg_temp.er('같은 달 급여 두 번',format('select pay_import(%L,''wage'',''[{"ym":"2027-01","pay_date":"2027-01-25","code":"101","gross":1,"pays":{"기본급":1}}]'')',:'u'),'이미');
select pg_temp.er('수당 합계 불일치',format('select pay_import(%L,''wage'',''[{"ym":"2027-02","pay_date":"2027-02-25","code":"101","gross":100,"pays":{"기본급":90}}]'')',:'u'),'수당을 더한');
-- 취소하면 다시 올릴 수 있다
select reverse_header(:'h','2027-01-25') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('취소 뒤 목록 빔',(select count(*) from withholding_list(:'u','2027-01-01')),0);
select header_id h1 from pay_import(:'u','wage','[{"ym":"2027-01","pay_date":"2027-01-25","code":"102","gross":1000,"pays":{"기본급":1000}}]','103') \gset
select pg_temp.ck('통장 바로 지급',(select sum(credit) from journal_lines where header_id=:'h1' and account_code='103'),1000);
delete from journal_headers where id=:'h1';
select pg_temp.ck('초안을 지우면 대장도 지움',(select count(*) from pay_runs where header_id=:'h1'),0);
-- 사업소득
select header_id h, tax, warn from pay_import(:'u','biz','[
 {"ym":"2027-02","pay_date":"2027-02-10","name":"가상강사","rrn":"8501012234567","income_kind":"기타인적용역자","gross":1234567,"rate":3,"itax":37037.01,"ltax":3703.701,"account":"188"},
 {"ym":"2027-02","pay_date":"2027-02-10","name":"가상보조","rrn":"8601011234567","gross":30000,"account":"831"},
 {"ym":"2027-02","pay_date":"2027-02-10","name":"가상차이","rrn":"8701011234567","gross":1000000,"itax":50000,"ltax":5000,"account":"831"}]') \gset
select pg_temp.ck('사업소득 원 단위 버림 + 파일 금액',:tax,37030+3700+600+60+55000);
\echo 알림 :warn
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('사업소득 차이 표시',(select sum(diff) from withholding_list(:'u','2027-02-01')),33000);
select pg_temp.ck('개인 원천 누락 거짓 알림 없음',(select count(*) from audit_checks(:'u','2027-02-01','2027-02-28') where code in ('WH_PERSON','PAY_EDITED')),0);
select pg_temp.er('같은 지급 두 번',format('select pay_import(%L,''biz'',''[{"ym":"2027-02","pay_date":"2027-02-10","name":"가상보조","rrn":"8601011234567","gross":30000,"account":"831"}]'')',:'u'),'이미 넣었');
select pg_temp.er('계정 없음',format('select pay_import(%L,''biz'',''[{"ym":"2027-02","pay_date":"2027-02-10","name":"새사람","gross":30000}]'')',:'u'),'비용 계정');
-- 기타소득
select header_id h, tax from pay_import(:'u','etc','[
 {"ym":"2027-03","pay_date":"2027-03-10","name":"가상자문","income_kind":"79.자문료 등","gross":1000000,"account":"831"},
 {"ym":"2027-03","pay_date":"2027-03-10","name":"가상소액","income_kind":"76.강연료 등","gross":125000,"account":"831"},
 {"ym":"2027-03","pay_date":"2027-03-10","name":"가상사례","income_kind":"60.필요경비 없는 기타소득","gross":100000,"account":"831"},
 {"ym":"2027-03","pay_date":"2027-03-10","name":"가상상금","income_kind":"71.상금","gross":1000000,"account":"831"}]') \gset
select pg_temp.ck('기타소득 세액(60%,과세최저한,0%,80%)',:tax,88000+0+22000+44000);
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('목록 차이 없음',(select sum(abs(diff)) from withholding_list(:'u','2027-03-01')),0),pg_temp.ck('목록 뗀 세액',(select sum(withheld) from withholding_list(:'u','2027-03-01')),154000);
select partner,rate,income_tax,local_tax from withholding_list(:'u','2027-03-01') order by 1;
select pg_temp.er('주민번호 풀기 사유',format('select * from payee_rrns(%L,'''')',:'u'),'사유');
select pg_temp.ck('주민번호 풀기',(select count(*) from payee_rrns(:'u','지급명세서') where rrn='8501012234567'),1);
select pg_temp.er('지급 자료 있는 사람 지우기',format('select payee_delete(%L)',:'e1'),'지울 수 없');
select pg_temp.ck('차대',(select sum(debit)-sum(credit) from journal_lines where union_id=:'u'),0);
set local role authenticated;
select pg_temp.er('주민번호 표 직접 읽기','select * from payee_secrets','permission denied');
select pg_temp.er('대장 직접 고치기','update pay_items set gross=1','permission denied');
select pg_temp.ck('화면에서 대장 읽기',(select count(*) from pay_items),9);
reset role;
rollback;
