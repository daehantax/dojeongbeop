\i h.sql
select create_union('WEH','seoul') u \gset
select stage_add(:'u','union','2027-01-01') \g /dev/null
select import_partners(:'u','[{"name":"㈜가상통신","biz_no":"111-11-11111","kind":"business"},{"name":"가상철거","biz_no":"2222222222","kind":"business"},{"name":"가상매수인","biz_no":"3333333333","kind":"business"}]') \g /dev/null
\set w '''[{"src":"wehago","seq":1,"date":"2027-01-10","no":"WH-1","name":"가상통신 주식회사","item":"통신","supply":10000,"vat":1000,"total":11000,"account":"814"},{"src":"wehago","seq":2,"date":"2027-01-10","no":"WH-2","name":"가상통신 주식회사","item":"통신","supply":10000,"vat":1000,"total":11000,"account":"814"},{"src":"wehago","seq":1,"date":"2027-01-12","no":"WH-3","name":"가상철거","supply":500000,"vat":50000,"total":550000,"account":"999"}]'''
select pg_temp.ck('위하고 매입 올리기',import_invoices(:'u','buy','tax',:w),3),pg_temp.ck('다시 올려도 0건',import_invoices(:'u','buy','tax',:w),0);
select match_invoices(:'u') \g /dev/null
select pg_temp.ck('이름으로 거래처 잇기',(select count(*) from tax_invoices where union_id=:'u' and partner_id is not null),3);
select pg_temp.ck('홈택스로 다시 올리면 승인번호만 채움',import_invoices(:'u','buy','tax','[{"date":"2027-01-10","no":"A-1","biz_no":"111-11-11111","name":"(주)가상통신","supply":10000,"vat":1000,"total":11000}]'),0);
select pg_temp.ck('승인번호 바뀜',(select count(*) from tax_invoices where approval_no='A-1' and src='hometax'),1),pg_temp.ck('위하고 다시 올려도 안 늘어남',import_invoices(:'u','buy','tax',:w),0);
select invoice_to_journal(id,'814') h from tax_invoices where approval_no='A-1' \gset
select pg_temp.ck('통신비 매입세액 135',(select debit from journal_lines where header_id=:'h' and account_code='135'),1000);
select invoice_to_journal(id,'174') h from tax_invoices where approval_no='WH-3' \gset
select pg_temp.ck('철거비는 불공제라 원가에 포함',(select debit from journal_lines where header_id=:'h' and account_code='174'),550000);
select pg_temp.ck('더존 유형 54',(select count(*) from douzone_sales_export(:'u','2027-01-01','2027-01-31') where vat_type='54'),1);
select invoice_to_journal(id,'814','nd_exempt') h from tax_invoices where approval_no='WH-2' \gset
select pg_temp.ck('직접 고른 불공제',(select debit from journal_lines where header_id=:'h' and account_code='814'),11000);
select import_invoices(:'u','sell','tax','[{"src":"wehago","seq":1,"date":"2027-02-01","no":"WS-1","name":"가상매수인","supply":1000000,"vat":100000,"total":1100000},{"src":"wehago","seq":1,"date":"2027-02-02","no":"WS-2","name":"가상매수인","supply":-1000000,"vat":-100000,"total":-1100000}]') \g /dev/null
select import_invoices(:'u','sell','cash','[{"src":"wehago","seq":1,"date":"2027-02-03","no":"C1","name":"","supply":200000,"vat":20000,"total":220000}]') \g /dev/null
select match_invoices(:'u') \g /dev/null
select pg_temp.er('조합원 아파트분 세액 매출',format('select invoice_to_journal(%L,''259'')',(select id from tax_invoices where approval_no='WS-1')),'조합원 아파트분');
select invoice_to_journal(id,'402') h from tax_invoices where approval_no='WS-1' \gset
select pg_temp.ck('매출세액 255',(select credit from journal_lines where header_id=:'h' and account_code='255'),100000),pg_temp.ck('미수금',(select debit from journal_lines where header_id=:'h' and account_code='108'),1100000);
select invoice_to_journal(id,'402') h from tax_invoices where approval_no='WS-2' \gset
select pg_temp.ck('감액은 반대로',(select debit from journal_lines where header_id=:'h' and account_code='255'),100000);
select invoice_to_journal(id,'402') h from tax_invoices where approval_no='C1' \gset
select pg_temp.ck('현금영수증 거래처 없이',(select credit from journal_lines where header_id=:'h' and account_code='255'),20000);
select pg_temp.er('카드 매입은 카드 화면',format('select import_invoices(%L,''buy'',''card'',''[]'')',:'u'),'카드 확인');
insert into import_batches(union_id,source) values (:'u','card') returning id b \gset
\set c '''[{"src":"wehago","seq":1,"date":"2027-03-02","merchant":"가상택시","biz_no":"4444444444","amount":5500,"supply":5000,"vat":500,"deduct":"불공제","account":"812","approval":"W1"},{"src":"wehago","seq":2,"date":"2027-03-02","merchant":"가상택시","biz_no":"4444444444","amount":5500,"supply":5000,"vat":500,"deduct":"불공제","account":"812","approval":"W2"}]'''
select pg_temp.ck('같은 날 같은 금액 2건',import_card_rows(:'b',:c),2),pg_temp.ck('다시 올려도 0',import_card_rows(:'b',:c),0);
select pg_temp.ck('홈택스 카드와 겹치면 건너뜀',import_card_rows(:'b','[{"seq":1,"date":"2027-03-02","merchant":"가상택시(주)","biz_no":"4444444444","amount":5500,"card":"1234","approval":"9"}]'),0);
select classify_card(:'b') \g /dev/null
select pg_temp.ck('파일 계정 씀',(select count(*) from draft_rows where batch_id=:'b' and account_code='812' and flag='파일에 적힌 계정'),2);
select pg_temp.ck('위하고 불공제는 원가에 포함',(select count(*) from draft_rows where batch_id=:'b' and tax_tags->>'t3'='na'),2);
rollback;
