-- 거래별 세무 규칙표(v66)
\i h.sql
select create_union('R66','seoul') u \gset
select init_union(:'u','redevelop',false,'2026-01-01','after') \g /dev/null
insert into partners(union_id,code,kind,name) values (:'u','a','business','가나감정'),(:'u','k','bank','국민은행'),(:'u','m','business','다라측량');
select id pa from partners where union_id=:'u' and code='a' \gset
select id pk from partners where union_id=:'u' and code='k' \gset
select id pm from partners where union_id=:'u' and code='m' \gset
create function pg_temp.t(n text, t jsonb, want text) returns text language sql as $$select pg_temp.ck(n||' '||want, (select count(*) from unnest(string_to_array(want,' ')) w where t->>split_part(w,'=',1) is distinct from nullif(split_part(w,'=',2),''))::numeric, 0)$$;
-- 새 조합의 기본값
select pg_temp.t('감정평가', acct_tags(:'u','182'), 't3=review t4=out t5=building');
select pg_temp.t('정비업체', acct_tags(:'u','183'), 't3=common t4=out t5=building');
select pg_temp.t('이주비이자', acct_tags(:'u','181'), 't4=out t5=building t7=review t8=no');
select pg_temp.t('감사수당', acct_tags(:'u','835'), 't7=wage');
select pg_temp.t('공사비', acct_tags(:'u','169'), 't3=common t4=in t5=building t8=');
select pg_temp.t('이자수익', acct_tags(:'u','901'), 't1=general');
select pg_temp.ck('진행률에 드는 계정은 다섯', count(*), 5) from accounts where union_id=:'u' and tax_tags->>'t4'='in';
-- 적요로 용도를 정함
select pg_temp.t('종전 감정', tx_tags(:'u','182','종전자산 감정평가수수료'), 'q_use=before t3=nd_land');
select pg_temp.t('분양가 감정', tx_tags(:'u','182','분양가 산정 감정'), 'q_use=after t3=common');
select pg_temp.t('둘 다 적히면 묻는다', tx_tags(:'u','182','종전·종후 감정평가'), 'q_use= t3=review');
select pg_temp.t('명도 소송', tx_tags(:'u','186','명도소송 착수금'), 'q_use=eject t3=nd_land t5=building');
select pg_temp.t('대의원회', tx_tags(:'u','834','제3차 대의원회 회의비'), 'q_use=delegate t5=building');
select pg_temp.t('이사회', tx_tags(:'u','834','이사회 회의비'), 'q_use=board t5=out');
select pg_temp.t('총회 선거관리는 묻는다', tx_tags(:'u','840','총회 선거관리비'), 'q_use= t5=review');
select pg_temp.t('이주관리', tx_tags(:'u','188','이주관리 용역 5월'), 'q_use=move t3=nd_land');
select pg_temp.t('은행 이자는 원천징수 없음', tx_tags(:'u','193','공사비 대출이자',:'pk'), 'q_use=build t5=building t7=none');
select pg_temp.t('업체 이자는 확인', tx_tags(:'u','193','대여금 이자',:'pa'), 't7=review t5=review');
-- 전표와 질문
select save_journal(:'u','2027-01-10','감정평가수수료',jsonb_build_array(jsonb_build_object('account','182','debit',10000000,'partner',:'pa'),jsonb_build_object('account','135','debit',1000000),jsonb_build_object('account','253','credit',11000000,'partner',:'pa'))) h1 \gset
select id l1 from journal_lines where header_id=:'h1' and account_code='182' \gset
select pg_temp.ck('용도를 묻는 점검', count(*), 1) from audit_checks(:'u','2027-01-01','2027-01-31') where code='RULE_ASK';
select pg_temp.t('용도 답: 종전', answer_tags('line',:'l1',null,null,null,'before',true), 't3=nd_land t4=out t5=building manual= q_use=before');
select pg_temp.ck('답하면 점검이 사라짐', count(*), 0) from audit_checks(:'u','2027-01-01','2027-01-31') where code='RULE_ASK';
select pg_temp.t('이 거래처는 다음부터 같은 용도', tx_tags(:'u','182','감정평가수수료',:'pa'), 'q_use=before t3=nd_land');
select pg_temp.t('적요가 우선', tx_tags(:'u','182','종후자산 감정',:'pa'), 'q_use=after t3=common');
select pg_temp.t('다른 거래처는 그대로 물음', tx_tags(:'u','182','감정평가수수료',:'pm'), 'q_use= t3=review');
select pg_temp.er('없는 용도', format($$select answer_tags('line',%L,null,null,null,'zzz')$$,:'l1'), '없는 용도');
-- 세 질문과 함께
select pg_temp.t('대지·건물 공통을 그대로 두면 진행률은 제외 유지', tags_from_answers('183','all','both','tax'), 't4=out t3=common t5=building');
select pg_temp.t('종전 감정에 세금계산서', tags_from_answers('182','all','both','tax',false,'before'), 't3=nd_land');
select pg_temp.t('용도를 안 고르면 세금계산서만으로 공제하지 않음', tags_from_answers('182','all','both','tax'), 't3=review');
select pg_temp.t('영수증', tags_from_answers('182','all','both','none',false,'after'), 't3=na');
select pg_temp.t('철거비에 세금계산서', tags_from_answers('174','all','land','tax'), 't3=nd_land');
select pg_temp.t('업무추진비는 불공제 유지', tags_from_answers('813','all','ops','tax'), 't3=nd_ent');
select pg_temp.t('조합원분으로 바꿈', tags_from_answers('169','member','building','tax'), 't1=member t3=nd_exempt t4=in');
select pg_temp.t('보류지 상가', tags_from_answers('406',null,null,null,true,'store'), 't1=store t3=out_tax');
select pg_temp.t('보류지 85 이하', tags_from_answers('406','general',null,null,true,'small'), 't1=general t3=na');
select pg_temp.t('일반분양 수입 그대로', tags_from_answers('263','general',null,null,true), 't3=out_split');
-- 정하실 것을 바꿈
select pg_temp.ck('정하실 것 여덟', count(*), 8) from tax_decisions(:'u') where pick='rec';
select set_rule_pick(:'u','progress','alt') \g /dev/null
select pg_temp.t('넓은 진행률', rule_tags(:'u','183'), 't4=in'), pg_temp.t('소송비는 그대로 제외', rule_tags(:'u','186'), 't4=out');
select pg_temp.ck('달라지는 계정 여덟', count(*), 8) from rule_diff(:'u') where new_tags ? 't4';
select set_rule_pick(:'u','progress','rec') \g /dev/null
select pg_temp.ck('되돌리면 달라지는 계정 없음', count(*), 0) from rule_diff(:'u');
select set_rule_pick(:'u','move_vat','alt') \g /dev/null
select pg_temp.t('이주관리 안분', tx_tags(:'u','188','이주관리 용역'), 't3=common');
select pg_temp.er('없는 항목', format($$select set_rule_pick(%L,'zzz','alt')$$,:'u'), '없는 항목');
-- 먼저 만든 조합: 옛 기본값과 옛 전표
update accounts set tax_tags='{"t1":"common","t2":"common","t3":"common","t4":"in","t5":"review","t6":"yes","t7":"none"}' where union_id=:'u' and code in ('183','182');
select pg_temp.j(:'u','2027-02-10','정비업체 용역비','183','103',5000000) o1 \gset
select pg_temp.j(:'u','2027-02-11','종전자산 감정','182','103',3000000) o2 \gset
update journal_lines set tax_tags='{"t1":"common","t2":"common","t3":"common","t4":"in","t5":"review","t6":"yes","t7":"none"}' where header_id=:'o2' and account_code='182';
select pg_temp.t('반영 전에는 옛 기본값으로 들어감', tax_tags, 't4=in t5=review') from journal_lines where header_id=:'o1' and account_code='183';
select pg_temp.ck('달라지는 줄 금액', sum(amount), 8000000), pg_temp.ck('달라지는 계정', count(*), 2) from rule_diff(:'u') where code<>'166';  -- 166은 이주관리·명도 안을 바꾸면 함께 바뀐다
select pg_temp.t('적요에 종전이 있는 옛 줄은 불공제', new_tags, 't3=nd_land q_use=before t4=out t5=building') from rule_diff_lines(:'u','182');
select pg_temp.t('옛 기본값인 조합에서 용도를 답함', answer_tags('line',(select id from journal_lines where header_id=:'o2' and account_code='182'),null,null,null,'after'), 't4=in t3=common');
select pg_temp.t('용도를 고른 줄도 그 용도의 답으로 맞춤', new_tags, 't4=out t5=building q_use=') from rule_diff_lines(:'u','182');
select pg_temp.ck('앞으로 넣을 것만', rule_apply(:'u',array['183'],false), 0);
select pg_temp.t('옛 전표는 그대로', tax_tags, 't4=in') from journal_lines where header_id=:'o1' and account_code='183';
select pg_temp.t('계정 기본값은 바뀜', acct_tags(:'u','183'), 't4=out t5=building');
select pg_temp.ck('기본값을 먼저 바꿔도 옛 줄이 목록에 남음', n_lines, 1) from rule_diff(:'u') where code='183';
select pg_temp.ck('전표까지', rule_apply(:'u',array['182','183'],true), 2);
select pg_temp.t('옛 전표도 바뀜', tax_tags, 't4=out t5=building') from journal_lines where header_id=:'o1' and account_code='183';
select pg_temp.ck('다 반영하면 목록이 비어 있음', count(*), 0) from rule_diff(:'u') where code<>'166';
-- 재무책임자가 따로 정한 줄은 건드리지 않음
select set_account_t4(:'u','185','in',false) \g /dev/null
select pg_temp.ck('진행률 표에서 고친 계정은 목록에 나옴', count(*), 1) from rule_diff(:'u') where code='185';
-- 법이 바뀌면 시작일이 다른 줄 하나만 더함
insert into tax_rules(code,use_key,start_on,tags,basis) select '821','','2027-06-01',tags||'{"t3":"common"}','시험' from tax_rules where code='821' and use_key='';
select pg_temp.t('시작일 전 거래는 옛 규칙', tx_tags(:'u','821','보험료',null,'2027-05-31'), 't3=na'), pg_temp.t('시작일 뒤 거래는 새 규칙', tx_tags(:'u','821','보험료',null,'2027-06-01'), 't3=common');
-- 손금불산입 표시
select pg_temp.j(:'u','2027-03-10','부가세 가산세','817','103',700000) \g /dev/null
select pg_temp.ck('손금불산입 표시 합계', amount, 700000) from progress_tax(:'u',2027) where ord=13;
-- 권한
insert into auth.users(id,email) values ('00000000-0000-0000-0000-0000000000b2','s@example.com');
insert into memberships(union_id,user_id,role) values (:'u','00000000-0000-0000-0000-0000000000b2','staff');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000b2',true) \g /dev/null
select pg_temp.er('실무자는 정할 수 없음', format($$select set_rule_pick(%L,'progress','alt')$$,:'u'), '재무책임자만');
select pg_temp.er('실무자는 반영할 수 없음', format($$select rule_apply(%L,array['185'],true)$$,:'u'), '재무책임자만');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000c3',true) \g /dev/null
select pg_temp.ck('다른 사람은 볼 수 없음', (select count(*) from rule_diff(:'u'))+(select count(*) from tax_decisions(:'u'))+(select count(*) from tax_rule_list(:'u'))+(select count(*) from rule_diff_lines(:'u')), 0);
rollback;
