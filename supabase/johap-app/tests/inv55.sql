-- 세금계산서 짝짓기(TX-13·14·15), 부가세 환급 전표(TX-09), 면적 표를 지울 때(TX-20)
\i h.sql
select create_union('I5','seoul') u \gset
insert into partners(union_id,code,kind,name,biz_no) values (:'u','a','business','설계','1111111111') returning id p \gset
create function pg_temp.n(u uuid,p uuid,d date,a text,v numeric,t numeric,b text) returns uuid language plpgsql as $$declare h uuid; begin
 h:=save_journal(u,d,'x',(select jsonb_agg(e) from (values (jsonb_build_object('account',a,'debit',v,'partner',p)),(case when t>0 then jsonb_build_object('account','135','debit',t,'partner',p) end),(jsonb_build_object('account',b,'credit',v+t,'partner',p))) q(e) where e is not null));
 update journal_headers set status='approved' where id=h; return h; end$$;
create function pg_temp.iv(u uuid,d date,n text,s numeric,v numeric,t numeric) returns uuid language plpgsql as $$begin perform import_invoices(u,'buy','tax',jsonb_build_array(jsonb_build_object('date',d,'no',n,'biz_no','111-11-11111','name','설계','item','용역','supply',s,'vat',v,'total',t))); return (select id from tax_invoices where union_id=u and approval_no=n); end$$;
savepoint a;
-- TX-13
select pg_temp.n(:'u',:'p','2027-03-10','172',100000000,10000000,'253') \g /dev/null
select pg_temp.ck('계산서 없으면 나옴',(select count(*) from lines_without_invoice(:'u','2027-01-01','2027-12-31')),1);
select pg_temp.iv(:'u','2027-03-10','A1',100000000,10000000,110000000) \g /dev/null
select pg_temp.ck('짝 1건',match_invoices(:'u'),1);
select pg_temp.ck('짝지은 지출은 안 나옴',(select count(*) from lines_without_invoice(:'u','2027-01-01','2027-12-31')),0);
rollback to a;
-- TX-14
select pg_temp.n(:'u',:'p','2027-05-10','183',110000000,0,'253') h1 \gset
select pg_temp.n(:'u',:'p','2027-05-20','253',110000000,0,'103') \g /dev/null
select pg_temp.iv(:'u','2027-05-20','A2',100000000,10000000,110000000) \g /dev/null
select match_invoices(:'u') \g /dev/null
select pg_temp.ck('183 줄과 짝지음',(select count(*) from tax_invoices i join journal_lines l on l.id=i.matched_line where i.approval_no='A2' and l.account_code='183'),1);
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('매입세액 나눔',pg_temp.b(:'u','135','2027-12-31'),10000000);
-- 감액 수정계산서
select pg_temp.iv(:'u','2027-06-20','A3',-50000000,-5000000,-55000000) i3 \gset
select match_invoices(:'u') \g /dev/null
select invoice_to_journal(:'i3','172') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('감액: 원가',pg_temp.b(:'u','172','2027-12-31'),-50000000),pg_temp.ck('감액: 매입세액',pg_temp.b(:'u','135','2027-12-31'),5000000),pg_temp.ck('감액: 미지급금',pg_temp.b(:'u','253','2027-12-31'),55000000);
select pg_temp.n(:'u',:'p','2027-07-10','253',22000000,0,'183') \g /dev/null
select pg_temp.iv(:'u','2027-07-10','A4',-20000000,-2000000,-22000000) \g /dev/null
select match_invoices(:'u') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('감액 전표도 세액 나눔',pg_temp.b(:'u','135','2027-12-31'),3000000);
select pg_temp.er('합계가 안 맞으면 거절',format('select pg_temp.iv(%L,''2027-08-01'',''A5'',100000000,5000000,200000000)',:'u'),'합계금액과 다른');
rollback to a;
-- TX-09
select pg_temp.n(:'u',:'p','2028-07-10','172',10000000,1000000,'253') n1 \gset
update journal_lines set tax_tags=tax_tags||'{"t3":"common"}' where union_id=:'u' and account_code='172';
select pg_temp.j(:'u','2028-07-25','부가세 환급','103','135',500000) r \gset
select pg_temp.ck('환급 전표는 안분 목록에 없음',(select count(*) from vat_allocation(:'u','2028-07-01','2028-09-30')),1);
select pg_temp.er('면적 표와 비율이 없으면 안분 보류',format('select vat_alloc_post(%L,''2028-07-01'',''2028-09-30'')',:'u'),'안분 보류');
select set_rule_pick(:'u','early_vat','alt') \g /dev/null
select vat_alloc_post(:'u','2028-07-01','2028-09-30') is not null;
select pg_temp.j(:'u','2028-10-25','비용 없이 세액만','135','103',500000) \g /dev/null
select pg_temp.ck('세액만 있는 매입은 여전히 검토',(select count(*) from vat_allocation(:'u','2028-10-01','2028-10-31') where bucket='review'),1);
select reverse_header(:'r','2028-11-01') \g /dev/null
select pg_temp.ap(:'u') \g /dev/null
select pg_temp.ck('환급 취소전표도 안 나옴',(select count(*) from vat_allocation(:'u','2028-11-01','2028-11-30')),0);
rollback to a;
-- TX-20
insert into tax_params(union_id,key,value) values (:'u','vat_taxable_pct',30) on conflict (union_id,key) do update set value=30;
select vat_area_save(:'u','2027-01-01','mgmt','{"member_house":800,"gen_large":200}'::jsonb,null,null,null) v1 \gset
select vat_area_save(:'u','2028-01-01','change','{"member_house":700,"gen_large":300}'::jsonb,null,null,null) v2 \gset
select vat_area_delete(:'v2') \g /dev/null
select pg_temp.ck('남은 표의 비율',tparam(:'u','vat_taxable_pct',0),20);
select vat_area_delete(:'v1') \g /dev/null
select pg_temp.ck('다 지우면 직접 넣은 30',tparam(:'u','vat_taxable_pct',0),30);
rollback;
