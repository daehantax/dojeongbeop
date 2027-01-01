-- 비용 분류·적격증빙·귀속 시기(v67)
\i h.sql
select create_union('C67','seoul') u \gset
select init_union(:'u','rebuild',false,'2025-01-01','after') \g /dev/null
insert into partners(union_id,code,kind,name,biz_no) values (:'u','a','business','가나산업','111-11-11111'),(:'u','b','person','홍길동',null),(:'u','c','public','서울동부지방법원',null);
select id pa from partners where union_id=:'u' and code='a' \gset
select id pb from partners where union_id=:'u' and code='b' \gset
select id pc from partners where union_id=:'u' and code='c' \gset
create function pg_temp.v(u uuid,d date,m text,a text,p uuid,v numeric,c text default '103') returns uuid language plpgsql as $$declare h uuid; begin
  h:=save_journal(u,d,m,jsonb_build_array(jsonb_build_object('account',a,'debit',v,'partner',p,'memo',m),jsonb_build_object('account',c,'credit',v)));
  update journal_headers set status='approved' where id=h; return h; end$$;
create function pg_temp.n(u uuid,c text,h uuid default null) returns numeric language sql as $$select count(*) from audit_checks(u,'2026-01-01','2027-12-31') where code=c and (h is null or header_id=h)$$;
create function pg_temp.rule(u uuid,m text) returns numeric language sql as $$select account_code::numeric from posting_rules where union_id=u and partner_id is null and direction='out' and m ~* match_text order by priority limit 1$$;
-- 분류
select pg_temp.ck('총회비는 165', pg_temp.rule(:'u','정기총회 대관료'), 165);
select pg_temp.ck('강제집행은 166', pg_temp.rule(:'u','집행관 강제집행 예납'), 166);
select pg_temp.ck('집행을 맡긴 변호사는 186', pg_temp.rule(:'u','법무법인 강제집행 착수금'), 186);
select pg_temp.ck('손해배상은 961', pg_temp.rule(:'u','손해배상금 지급'), 961);
select pg_temp.ck('손실보상은 그대로 179', pg_temp.rule(:'u','영업손실보상'), 179);
select pg_temp.ck('새 계정 꼬리표', count(*), 3) from accounts where union_id=:'u' and (code='165' and tax_tags->>'t5'='review' and kind='asset' or code='166' and tax_tags->>'t3'='nd_land' or code='961' and tax_tags->>'t2'='period' and kind='expense');
select pg_temp.v(:'u','2027-03-10','정기총회 대관료','165',:'pa',5000000) h1 \gset
select pg_temp.v(:'u','2027-03-11','손해배상금 2027-02-10 확정','961',:'pb',1000000) h2 \gset
select pg_temp.ck('총회비는 공사원가명세서 사업비', sum(amount), 5000000) from fs_cost(:'u','2027-01-01','2027-12-31') where item='총회비';
select pg_temp.ck('운영비에는 없음', count(*), 0) from fs_op(:'u','2027-01-01','2027-12-31') where grp='2.조합운영비';
select pg_temp.ck('배상금은 정비사업외비용', sum(amount), 1000000) from fs_op(:'u','2027-01-01','2027-12-31') where grp='3.정비사업외비용';
select pg_temp.ck('총회비 예산과목', sum(executed), 5000000) from fs_proj(:'u','2027-01-01','2027-12-31') where code='사업비-총회비';
select pg_temp.ck('추천안이면 165는 점검 없음', pg_temp.n(:'u','ACCT_PICK'), 0);
-- 안 바꾸기
select set_rule_pick(:'u','meet_acct','alt'), set_rule_pick(:'u','eject_acct','alt'), set_rule_pick(:'u','damage_acct','alt') \g /dev/null
select pg_temp.ck('다른 안: 총회비 840', pg_temp.rule(:'u','정기총회 대관료'), 840);
select pg_temp.ck('다른 안: 강제집행 186', pg_temp.rule(:'u','강제집행 예납'), 186);
select pg_temp.ck('다른 안: 배상금 196', pg_temp.rule(:'u','손해배상금'), 196);
select pg_temp.ck('옛 계정에 남은 줄을 알림', pg_temp.n(:'u','ACCT_PICK',:'h1'), 1);
select refresh_chart(:'u') \g /dev/null
select pg_temp.ck('계정표를 맞춰도 고른 안 유지', pg_temp.rule(:'u','정기총회 대관료'), 840);
select set_rule_pick(:'u','meet_acct','rec') \g /dev/null
select pg_temp.ck('추천안으로 되돌림', pg_temp.rule(:'u','정기총회 대관료'), 165);
select pg_temp.ck('정하실 것 여덟', count(*), 8) from tax_decisions(:'u');
-- 배상금 꼬리표
select pg_temp.ck('개인은 원천징수 검토', count(*), 1) from (select tx_tags(:'u','961','계약 해제 위약금',:'pb','2027-03-01') t) z where t->>'t7'='review' and t->>'q_use'='contract';
select pg_temp.ck('법인은 원천징수 없음', count(*), 1) from (select tx_tags(:'u','961','계약 해제 위약금',:'pa','2027-03-01') t) z where t->>'t7'='none';
select pg_temp.ck('징벌 배상은 손금 아님', count(*), 1) from (select tx_tags(:'u','961','징벌적 배상',:'pa','2027-03-01') t) z where t->>'t8'='no';
-- 적격증빙
select pg_temp.ck('증빙 없는 지출', pg_temp.n(:'u','EVID_NONE',:'h1'), 1);
select pg_temp.ck('가산세 2%', sum(penalty), 100000) from evid_missing(:'u','2027-01-01','2027-12-31') where header_id=:'h1';
select pg_temp.v(:'u','2027-04-01','복사용지','829',:'pa',30000) h3 \gset
select pg_temp.v(:'u','2027-04-02','복사용지','829',:'pa',30001) h4 \gset
select pg_temp.v(:'u','2027-04-03','전화요금','814',:'pa',90000) h5 \gset
select pg_temp.v(:'u','2027-04-04','강제집행 예납금','166',:'pc',900000) h6 \gset
select pg_temp.ck('3만원까지는 없음', pg_temp.n(:'u','EVID_NONE',:'h3'), 0);
select pg_temp.ck('3만원 초과는 나옴', pg_temp.n(:'u','EVID_NONE',:'h4'), 1);
select pg_temp.ck('통신요금은 예외', pg_temp.n(:'u','EVID_NONE',:'h5'), 0);
select pg_temp.ck('법원은 예외', pg_temp.n(:'u','EVID_NONE',:'h6'), 0);
select answer_tags('line',(select id from journal_lines where header_id=:'h4' and debit>0),null,null,'card') \g /dev/null
select pg_temp.ck('카드로 답하면 없어짐', pg_temp.n(:'u','EVID_NONE',:'h4'), 0);
select answer_tags('line',(select id from journal_lines where header_id=:'h4' and debit>0),null,null,'none') \g /dev/null
select pg_temp.ck('없음으로 답하면 남음', pg_temp.n(:'u','EVID_NONE',:'h4'), 1);
select save_journal(:'u','2027-04-05','강사료',jsonb_build_array(jsonb_build_object('account','188','debit',1000000,'partner',:'pa'),jsonb_build_object('account','254','credit',33000),jsonb_build_object('account','103','credit',967000))) h7 \gset
select pg_temp.ck('원천징수한 지출은 예외', pg_temp.n(:'u','EVID_NONE',:'h7'), 0);
select pg_temp.v(:'u','2027-04-06','거래처 식사','813',null,50000) h8 \gset
select pg_temp.v(:'u','2027-04-07','거래처 경조금','813',null,200000) h9 \gset
select pg_temp.v(:'u','2027-04-08','거래처 결혼 축의금','813',null,200001) h10 \gset
select pg_temp.ck('업무추진비 3만원 초과', pg_temp.n(:'u','EVID_ENT',:'h8'), 1);
select pg_temp.ck('경조금 20만원까지', pg_temp.n(:'u','EVID_ENT',:'h9'), 0);
select pg_temp.ck('경조금 20만원 초과', pg_temp.n(:'u','EVID_ENT',:'h10'), 1);
update journal_headers set pay_method='card' where id=:'h8';
select pg_temp.ck('카드로 낸 업무추진비', pg_temp.n(:'u','EVID_ENT',:'h8'), 0);
-- 세금계산서가 올라오면 증빙 경고는 없어지고 작성일을 본다
insert into tax_invoices(union_id,direction,kind,issue_date,approval_no,biz_no,name,supply,vat,total) values (:'u','buy','exempt','2026-12-28','X1','111-11-11111','가나산업',700000,0,700000),(:'u','buy','exempt','2027-06-25','X2','111-11-11111','가나산업',800000,0,800000),(:'u','buy','exempt','2027-05-25','X3','111-11-11111','가나산업',900000,0,900000);
select pg_temp.v(:'u','2027-01-10','용역비','188',:'pa',700000) i1 \gset
select pg_temp.v(:'u','2027-07-05','용역비','188',:'pa',800000) i2 \gset
select pg_temp.v(:'u','2027-06-05','용역비','188',:'pa',900000) i3 \gset
select match_invoices(:'u') \g /dev/null
select pg_temp.ck('계산서 있으면 경고 없음', pg_temp.n(:'u','EVID_NONE',:'i1'), 0);
select pg_temp.ck('작성일이 다른 해', count(*), 1) from audit_checks(:'u','2027-01-01','2027-12-31') where code='TIME_INV' and header_id=:'i1' and message like '%다른 해입니다%';
select pg_temp.ck('작성일이 다른 과세기간', count(*), 1) from audit_checks(:'u','2027-01-01','2027-12-31') where code='TIME_INV' and header_id=:'i2' and message like '%반기%';
select pg_temp.ck('같은 과세기간이면 없음', pg_temp.n(:'u','TIME_INV',:'i3'), 0);
-- 적요의 귀속
select pg_temp.ck('적요 귀속: '||m, pg_temp.n(:'u','TIME_PAST',pg_temp.v(:'u',d::date,m,'819',:'pa',100000)), w) from (values
  ('2027-01-05','12월분 임차료',1),('2027-01-05','2026년 12월분 임차료',1),('2027-02-05','1월분 임차료',0),('2027-02-05','2027년 12월 분담금',0),('2027-02-05','2026년 귀속 임차료',1),('2027-06-05','6월 분기 임차료',0)) v(d,m,w);
select pg_temp.ck('적요 선급: '||m, pg_temp.n(:'u','TIME_NEXT',pg_temp.v(:'u',d::date,m,'821',:'pa',100000)), w) from (values
  ('2027-06-05','화재보험 1년분',1),('2027-01-02','화재보험 1년분',0),('2027-06-05','화재보험 2027.6~2028.5',1),('2027-06-05','화재보험료',0)) v(d,m,w);
select pg_temp.ck('확정일이 적혀 있고 같은 해', pg_temp.n(:'u','TIME_DAMAGE',:'h2'), 0);
select pg_temp.ck('확정일 없음', pg_temp.n(:'u','TIME_DAMAGE',pg_temp.v(:'u','2027-05-01','손해배상금','961',:'pa',100000)), 1);
select pg_temp.v(:'u','2027-05-02','손해배상금 2026-11-20 확정','961',:'pa',100000) d1 \gset
select pg_temp.ck('지난해 확정', count(*), 1) from audit_checks(:'u','2027-01-01','2027-12-31') where code='TIME_DAMAGE' and header_id=:'d1' and message like '2026년%';
select pg_temp.v(:'u','2027-01-10','급여','802',:'pb',100000) w1 \gset
insert into pay_runs(union_id,kind,ym,pay_date,header_id) values (:'u','wage','2026-12','2027-01-10',:'w1');
select pg_temp.ck('지난해 급여', pg_temp.n(:'u','TIME_PAY',:'w1'), 1);
select pg_temp.ck('새 점검은 마감을 막지 않음', count(*), 0) from tax_checks(:'u','2026-01-01','2027-12-31') where lv='red';
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000ff',true) \g /dev/null
set local role authenticated;
select pg_temp.ck('다른 사람은 볼 수 없음', (select count(*) from evid_missing(:'u','2026-01-01','2027-12-31'))+(select count(*) from tax_checks(:'u','2026-01-01','2027-12-31')), 0);
rollback;
