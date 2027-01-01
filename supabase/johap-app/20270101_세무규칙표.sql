-- 거래별 세무 규칙표(v66): 코드에 고정돼 있던 계정별 세무 기본값을 표(tax_rules)로 옮기고, 답이 갈리는 계정에는 용도 질문을 붙입니다.
-- 먼저 사업소득_세율2퍼센트.sql(v65)을 적용해야 합니다. 하나라도 어긋나면 아무것도 바뀌지 않습니다.
-- 이미 만든 조합의 계정 기본값과 전표는 이 파일로 바뀌지 않습니다. 재무책임자가 세무 > 세무 규칙에서 달라지는 목록을 보고 반영합니다.
begin;
do $chk$ begin
  if to_regclass('public.tax_rules') is not null then raise exception '이미 적용되어 있습니다. 다시 실행하지 않아도 됩니다.'; end if;
  if to_regprocedure('public.biz_rate(date,text)') is null then raise exception '사업소득_세율2퍼센트.sql을 먼저 적용해야 합니다.'; end if;
end $chk$;
set local check_function_bodies = off;

-- 1. 규칙표. 모든 조합이 함께 쓰고, 법이 바뀌면 시작일이 다른 줄을 하나 더한다. use_key 가 빈 줄이 그 계정의 기본값이다.
create table public.tax_rules(
  code text not null, use_key text not null default '', start_on date not null default date '1900-01-01', end_on date,
  sort int not null default 0,
  label text not null default '',      -- 기본 줄은 질문, 나머지 줄은 보기 글
  tags jsonb not null,                 -- 세금별 답. 용도 줄은 기본 줄과 다른 것만 적는다
  decision text, alt jsonb,            -- 조합이 추천안 대신 다른 안을 고르면 덧씌우는 답
  sure text not null default 'auto' check (sure in ('auto', 'ask', 'review')),
  hint text,                           -- 적요에 이 말이 있으면 그 용도로 본다
  basis text not null default '',
  primary key (code, use_key, start_on));
alter table public.tax_rules enable row level security;
create policy tax_rules_read on public.tax_rules for select using (true);
revoke all on public.tax_rules from public, anon, authenticated;
grant select on public.tax_rules to authenticated; grant all on public.tax_rules to service_role;

-- 조합이 고른 안(정하실 것 다섯 가지). 줄이 없으면 추천안이다.
create table public.tax_rule_picks(
  union_id uuid not null references public.unions(id) on delete cascade, decision text not null, pick text not null check (pick in ('rec', 'alt')),
  set_by uuid default auth.uid(), set_at timestamptz not null default now(), primary key (union_id, decision));
alter table public.tax_rule_picks enable row level security;
create policy tax_rule_picks_read on public.tax_rule_picks for select using (can_read(union_id));
revoke all on public.tax_rule_picks from public, anon, authenticated;
grant select on public.tax_rule_picks to authenticated; grant all on public.tax_rule_picks to service_role;

-- 2. 규칙 넣기: 계정 기본값. t1 귀속, t2 원가 성격, t3 매입세액, t4 진행률, t5 취득세, t6 부담금 개발비, t7 원천징수, t8 손금
create function pg_temp.r(c text, a text, sure text, q text, basis text, dcn text default null, alt jsonb default null) returns void language sql as $r$
  insert into public.tax_rules(code, label, tags, sure, basis, decision, alt)
  select x, q, jsonb_strip_nulls(jsonb_build_object('t1', v[1], 't2', v[2], 't3', v[3], 't4', v[4], 't5', v[5], 't6', v[6], 't7', v[7], 't8', v[8])), sure, basis, dcn, alt
  from unnest(string_to_array(c, ',')) x, (select string_to_array(a, ' ') v) s $r$;
create function pg_temp.u(c text, k text, n int, label text, tags jsonb, hint text, basis text, sure text default 'auto', dcn text default null, alt jsonb default null) returns void language sql as $r$
  insert into public.tax_rules(code, use_key, sort, label, tags, hint, basis, sure, decision, alt) values (c, k, n, label, tags, hint, basis, sure, dcn, alt) $r$;
do $seed$ begin
  -- 공사·설계
  perform pg_temp.r('169,172', 'common building common in building yes none', 'auto', '', '부가세: 조특령 제106조 제4항(국민주택 용역은 면세 계산서). 진행률: 법인세과-2354');
  perform pg_temp.r('173', 'common building common in building yes none', 'auto', '', '부가세: 부가가치세과-701(국민주택이라도 과세). 진행률: 법인세과-2354');
  perform pg_temp.r('177', 'common building common in building yes none', 'ask', '조합원만을 위한 공사인가요?', '조합원 전용이면 기타사업이고 매입세액을 공제하지 않습니다(부가세법 제39조)');
  perform pg_temp.r('176', 'common building common in review yes none', 'ask', '무슨 공사인가요?', '취득세: 지방세법 시행령 제18조 제2항, 조심2023지3662, 조심2025지1544');
  perform pg_temp.r('175', 'common land review out review yes none', 'ask', '단지 안 공사인가요, 밖 공사인가요?', '부가세: 대법원 2012두22447. 취득세: 조심2025지0592');
  -- 토지·이주
  perform pg_temp.r('170,178', 'common land na out land yes none', 'auto', '', '진행률: 법인세법 기본통칙 40-69…7. 취득세는 토지분으로 따로 신고합니다');
  perform pg_temp.r('179', 'common land na out review yes none', 'ask', '무엇에 대한 보상인가요?', '진행률: 수원지법 2020구합68265. 취득세: 지방세법 시행령 제18조 제2항');
  perform pg_temp.r('174', 'common land nd_land out review yes none', 'review', '', '부가세: 조심2016부3861(토지 관련). 취득세는 지방세정팀-5628(제외)과 조심2011지0524(포함)가 갈립니다');
  perform pg_temp.r('180', 'common common na out review yes review', 'review', '', '취득세: 조심2025지1228(이사비 제외)과 조심2025지0592(이주비 포함)가 갈립니다. 원천징수는 명목에 따라 다릅니다');
  perform pg_temp.r('181', 'member period na out building yes review no', 'review', '', '취득세: 대법원 2022두45944(조합이 부담한 이자는 포함). 법인세: 조심2024부5995(손금 아님). 배당 원천징수는 대법원 2024두42260과 서울고법 2023누63170이 갈립니다',
    'mig_interest', '{"t7":"div154"}');
  -- 용역: 진행률은 결정 사항(progress)
  perform pg_temp.r('182', 'common common review out building yes none', 'ask', '무엇을 위한 감정평가인가요?', '부가세: 대법원 2012두22447. 진행률: 수원지법 2020구합68265. 취득세: 서울행정법원 2020구합84990', 'progress', '{"t4":"in"}');
  perform pg_temp.r('171', 'common common review out building yes none', 'ask', '무엇을 위한 조사·측량인가요?', '부가세: 서울고법 2015누66082', 'progress', '{"t4":"in"}');
  perform pg_temp.r('183,184', 'common common common out building yes none', 'auto', '', '부가세: 서울고법 2015누66082(공통). 취득세: 대법원 2014두4429', 'progress', '{"t4":"in"}');
  perform pg_temp.r('187', 'common common review out building yes none', 'review', '', '부가세: 대법원 2012두22447(비용마다 따로 판단)', 'progress', '{"t4":"in"}');
  perform pg_temp.r('188', 'common common common out review yes none', 'ask', '어떤 용역인가요?', '이주관리 부가세: 부산지법 2017구합20478. 취득세: 서울고법 2025누4861', 'progress', '{"t4":"in"}');
  perform pg_temp.r('185', 'common common common out review yes none', 'review', '', '취득세는 건물 신축과 관련되는지를 봅니다(지방세법 시행령 제18조)');
  perform pg_temp.r('186', 'common common review out review yes none', 'ask', '어떤 소송·법무인가요?', '부가세: 대법원 2012두22447. 진행률: 수원지법 2020구합68265. 취득세: 대법원 2025두34052, 서울고법 2025누4861');
  perform pg_temp.r('195,196', 'common common common out review yes none', 'review', '', '진행률은 공사원가만 넣습니다(법인세법 시행령 제69조)');
  -- 부담금·등기·금융·분양
  perform pg_temp.r('189', 'common common na out building yes none', 'auto', '', '취득세: 지방세법 시행령 제18조 제1항, 지방세운영과-3861', 'progress', '{"t4":"in"}');
  perform pg_temp.r('190', 'common common na out review yes none', 'ask', '법령에 따른 의무 부담금인가요?', '취득세: 지방세법 시행령 제18조, 조심2025지1544', 'progress', '{"t4":"in"}');
  perform pg_temp.r('191', 'general common na review out yes none', 'review', '', '진행률: 법인세과-1018은 총공사예정비에 포함. 취득세: 조심2025지1544(제외)');
  perform pg_temp.r('192', 'common period na out out yes none', 'auto', '', '취득세: 조심2025지1544');
  perform pg_temp.r('193', 'common period na out review yes review', 'ask', '무엇에 쓴 대출의 이자인가요?', '취득세: 조심2025지1554(건물분 포함, 토지분 제외). 금융회사에 준 이자는 원천징수 대상이 아닙니다');
  perform pg_temp.r('194', 'general selling na out out yes none', 'auto', '', '취득세: 조심2025지1544');
  perform pg_temp.r('833', 'general selling common out out review none', 'auto', '', '취득세: 지방세법 시행령 제18조 제2항, 서면-2022-법규법인-3393');
  -- 운영비: 취득세는 결정 사항(ops_acq)
  perform pg_temp.r('840', 'common common common out review yes none', 'ask', '어느 회의에 쓴 돈인가요?', '취득세: 대법원 2025두34052(총회·대의원회비만 포함), 서울고법 2024누63122', 'ops_acq', '{"t5":"building"}');
  perform pg_temp.r('834', 'common period common out review yes none', 'ask', '어느 회의에 쓴 돈인가요?', '취득세: 대법원 2025두34052(총회·대의원회비만 포함), 서울고법 2024누63122', 'ops_acq', '{"t5":"building"}');
  perform pg_temp.r('801,802,803,805', 'common period na out out yes wage', 'auto', '', '취득세: 대법원 2025두34052. 조심2025지0592는 운영비도 포함으로 봅니다', 'ops_acq', '{"t5":"building"}');
  perform pg_temp.r('835', 'common period na out out yes wage', 'auto', '', '원천징수: 서면-2016-소득-4599(비상임감사의 직무수당은 근로소득). 취득세: 대법원 2025두34052', 'ops_acq', '{"t5":"building"}');
  perform pg_temp.r('813', 'common period nd_ent out out yes none limit', 'auto', '', '부가세: 부가세법 제39조. 법인세: 법인세법 제25조(한도 계산)', 'ops_acq', '{"t5":"building"}');
  perform pg_temp.r('806,818,821,817', 'common period na out out yes none', 'auto', '', '취득세: 대법원 2025두34052, 2025두35945', 'ops_acq', '{"t5":"building"}');
  perform pg_temp.r('811,812,814,815,819,820,826,829,830,831,836', 'common period common out out yes none', 'auto', '', '부가세: 부가세법 시행령 제81조(안분). 취득세: 대법원 2025두34052, 2025두35945', 'ops_acq', '{"t5":"building"}');
  perform pg_temp.r('212', 'common period common out out yes none', 'auto', '', '비품은 공사원가가 아닙니다');
  perform pg_temp.r('931', 'common period na out out yes none', 'auto', '', '운영비 차입금 이자');
  perform pg_temp.r('960', 'common period na out out review none', 'ask', '어떤 손실인가요?', '법인세: 법인세법 제21조(벌금·가산세는 손금 아님)');
  perform pg_temp.r('998', 'common period na out out no none no', 'auto', '', '법인세: 법인세법 제21조');
  -- 수입·선수금
  perform pg_temp.r('259,268,403,114,118,451', 'member none na', 'auto', '', '조특법 제104조의7, 대법원 2018두54040');
  perform pg_temp.r('404', 'member_store none na', 'auto', '', '조특법 제104조의7, 대법원 2018두54040');
  perform pg_temp.r('263,401', 'general none out_split', 'auto', '', '부가세: 조특령 제106조, 부가세법 시행령 제28조');
  perform pg_temp.r('452', 'general none out_split', 'auto', '', '일반분양 아파트 원가');
  perform pg_temp.r('402', 'store none out_tax', 'auto', '', '부가세: 부가세법 제26조(토지분 면세)');
  perform pg_temp.r('453', 'store none out_tax', 'auto', '', '일반분양 상가 원가');
  perform pg_temp.r('405', 'general none out_split', 'ask', '전용면적이 85㎡를 넘나요?', '부가세: 조특령 제106조 제4항');
  perform pg_temp.r('406', 'general none review', 'ask', '무엇을 팔았나요?', '부가세: 조특령 제106조 제4항(85㎡ 이하 주택 면세), 부가세법 제26조(토지분 면세)');
  perform pg_temp.r('407,454', 'rental none na', 'auto', '', '부가세: 부가세법 제26조(토지 면세)');
  perform pg_temp.r('901', 'general none na', 'auto', '', '법인세: 법인세법 제4조·제62조(이자는 수익사업, 분리과세 선택 가능)');
  perform pg_temp.r('904', 'common none na', 'ask', '누구에게 받은 연체료인가요?', '부가세: 서면3팀-3193(연체이자는 과세표준 아님)');
  perform pg_temp.r('906', 'common none na', 'review', '', '대가가 있는 돈인지 계약 내용을 봅니다. 직접 다룬 해석을 찾지 못했습니다');
  perform pg_temp.r('930', 'common none na', 'ask', '무슨 수입인가요?', '위약금 부가세: 부가세법 기본통칙 4-0…1. 지체상금 시기: 법인46012-1197');

  -- 3. 용도 줄
  perform pg_temp.u('177', 'all', 1, '조합 전체를 위한 공사', '{}', null, '조합원·일반분양에 함께 쓰는 공사');
  perform pg_temp.u('177', 'member', 2, '조합원만을 위한 공사', '{"t1":"member","t3":"nd_exempt"}', '조합원 ?(전용|세대)', '조합원분은 과세사업이 아닙니다(부가세법 제39조)');
  perform pg_temp.u('176', 'move', 1, '지장물 이설', '{"t5":"building"}', '이설', '조심2023지3662');
  perform pg_temp.u('176', 'inside', 2, '단지 안 인입공사', '{"t5":"building"}', '단지 ?(안|내)', '건물 신축에 쓰는 시설');
  perform pg_temp.u('176', 'outside', 3, '단지 밖 인입공사·분담금', '{"t4":"review","t5":"out"}', '단지 ?(밖|외)', '지방세법 시행령 제18조 제2항, 조심2025지1544. 진행률은 재무책임자가 정합니다', 'review');
  perform pg_temp.u('175', 'inside', 1, '단지 안', '{"t3":"common","t5":"building"}', '단지 ?(안|내)', '대법원 2012두22447, 조심2025지0592');
  perform pg_temp.u('175', 'outside', 2, '단지 밖(기부채납 도로·공원 등)', '{"t3":"common","t5":"out"}', '단지 ?(밖|외)', '대법원 2012두22447, 조심2025지0592');
  perform pg_temp.u('179', 'land', 1, '토지·건물 값(현금청산·수용)', '{"t5":"land"}', '토지|수용|현금청산|공탁', '토지 취득세로 신고합니다');
  perform pg_temp.u('179', 'biz', 2, '영업손실·이전비 등', '{"t5":"out"}', '영업|휴업', '수원지법 2020구합68265, 지방세법 시행령 제18조 제2항');
  perform pg_temp.u('179', 'late', 3, '지연이자·지연손해금', '{"t5":"out","t7":"review"}', '지연', '보상금과 나눠 적습니다. 위약·해약이면 기타소득일 수 있습니다', 'review');
  perform pg_temp.u('182', 'before', 1, '종전자산·현금청산 감정', '{"t3":"nd_land"}', '종전|현금청산|매도청구|수용|보상', '대법원 2012두22447(토지 관련 매입세액)');
  perform pg_temp.u('182', 'after', 2, '종후자산·분양가 감정', '{"t3":"common"}', '종후|분양가|분양 ?예정', '대법원 2012두22447, 서울행정법원 2020구합84990');
  perform pg_temp.u('171', 'demolish', 1, '철거·지장물 조사', '{"t3":"nd_land"}', '지장물|철거|석면', '서울고법 2015누66082');
  perform pg_temp.u('171', 'build', 2, '신축·분담금 산정을 위한 조사·측량', '{"t3":"common"}', '지질|지반|확정 ?측량|분담금', '서울고법 2015누66082');
  perform pg_temp.u('188', 'move', 1, '이주관리·범죄예방', '{"t3":"nd_land","t5":"building"}', '이주 ?(관리|촉진)|범죄 ?예방|방범|순찰', '부산지법 2017구합20478, 서울고법 2025누4861', 'auto', 'move_vat', '{"t3":"common"}');
  perform pg_temp.u('188', 'other', 2, '그 밖의 용역', '{}', null, '취득세는 재무책임자가 정합니다', 'review');
  perform pg_temp.u('186', 'eject', 1, '매도청구·명도', '{"t3":"nd_land","t5":"building"}', '매도 ?청구|명도|인도 ?청구|점유 ?이전', '조심2009서4079, 서울고법 2025누4861', 'auto', 'move_vat', '{"t3":"common"}');
  perform pg_temp.u('186', 'meeting', 2, '총회 무효·취소 소송', '{"t3":"common","t5":"building"}', '총회.*(무효|취소|효력)', '대법원 2012두22447, 서울고법 2025누4861');
  perform pg_temp.u('186', 'other', 3, '그 밖의 분쟁·법무', '{"t3":"common"}', null, '취득세는 재무책임자가 정합니다', 'review');
  perform pg_temp.u('190', 'duty', 1, '법령에 따른 의무 부담금', '{"t5":"building"}', '원인자|기반시설 ?부담|법정 ?부담', '지방세법 시행령 제18조 제1항');
  perform pg_temp.u('190', 'user', 2, '가스·수도 등 이용자 분담금', '{"t4":"review","t5":"out"}', '(가스|수도|전기|한전|난방).*분담금|시설 ?분담금', '지방세법 시행령 제18조 제2항, 조심2025지1544. 진행률은 재무책임자가 정합니다', 'review');
  perform pg_temp.u('193', 'build', 1, '공사비 등 건물분', '{"t5":"building"}', '공사|건축', '조심2025지1554');
  perform pg_temp.u('193', 'land', 2, '토지 매입·이주 등 토지분', '{"t5":"out"}', '토지|매입', '조심2025지1554');
  perform pg_temp.u('193', 'both', 3, '섞여 있음', '{}', null, '나누는 기준을 재무책임자가 정합니다', 'review');
  perform pg_temp.u(c, 'meeting', 1, '총회', '{"t5":"building"}', '총회', '대법원 2025두34052') from unnest(array['834','840']) c;
  perform pg_temp.u(c, 'delegate', 2, '대의원회', '{"t5":"building"}', '대의원', '대법원 2025두34052') from unnest(array['834','840']) c;
  perform pg_temp.u(c, 'board', 3, '이사회·그 밖의 회의', '{"t5":"out"}', '이사회', '서울고법 2024누63122', 'auto', 'ops_acq', '{"t5":"building"}') from unnest(array['834','840']) c;
  perform pg_temp.u(c, 'election', 4, '선거관리', '{"t5":"out"}', '선거|선관위', '서울고법 2024누63122', 'auto', 'ops_acq', '{"t5":"building"}') from unnest(array['834','840']) c;
  perform pg_temp.u('817', 'fine', 1, '가산세·과태료·벌금', '{"t8":"no"}', '가산세|가산금|과태료|벌금|범칙금', '법인세법 제21조');
  perform pg_temp.u('817', 'tax', 2, '그 밖의 세금·공과금', '{}', null, '');
  perform pg_temp.u('960', 'fine', 1, '가산세·과태료·벌금', '{"t6":"no","t8":"no"}', '가산세|가산금|과태료|벌금|범칙금', '법인세법 제21조');
  perform pg_temp.u('960', 'damage', 2, '손해배상금', '{"t8":"review"}', '손해 ?배상|배상금|위자료', '판결 배상금은 확정된 날이 든 해의 손금입니다. 손금인지는 재무책임자가 정합니다', 'review');
  perform pg_temp.u('960', 'other', 3, '그 밖의 손실', '{}', null, '');
  perform pg_temp.u('263', 'sale', 1, '분양대금', '{}', null, '조특령 제106조');
  perform pg_temp.u('263', 'balcony', 2, '발코니 확장(별도 계약)', '{"t3":"out_tax"}', '발코니', '별도 계약이면 85㎡ 이하여도 과세로 봅니다');
  perform pg_temp.u('401', 'sale', 1, '분양대금', '{}', null, '조특령 제106조');
  perform pg_temp.u('401', 'balcony', 2, '발코니 확장(별도 계약)', '{"t3":"out_tax"}', '발코니', '별도 계약이면 85㎡ 이하여도 과세로 봅니다');
  perform pg_temp.u('405', 'small', 1, '85㎡ 이하', '{"t3":"na"}', null, '조특령 제106조 제4항(면세)');
  perform pg_temp.u('405', 'big', 2, '85㎡ 초과', '{"t3":"out_split"}', null, '건물분 과세, 토지분 면세');
  perform pg_temp.u('406', 'small', 1, '주택 85㎡ 이하', '{"t3":"na"}', null, '조특령 제106조 제4항(면세)');
  perform pg_temp.u('406', 'big', 2, '주택 85㎡ 초과', '{"t3":"out_split"}', null, '건물분 과세, 토지분 면세');
  perform pg_temp.u('406', 'store', 3, '상가', '{"t1":"store","t3":"out_tax"}', '상가|점포', '건물분 과세, 토지분 면세(부가세법 제26조)');
  perform pg_temp.u('904', 'general', 1, '일반분양 받은 사람', '{"t1":"general"}', '일반 ?분양', '서면3팀-3193');
  perform pg_temp.u('904', 'member', 2, '조합원', '{}', '분담금|조합원', '수익사업인지 직접 다룬 해석을 찾지 못했습니다. 재무책임자가 정합니다', 'review');
  perform pg_temp.u('930', 'cancel', 1, '분양 해약 위약금', '{"t1":"general"}', '위약|해약|해지', '부가세법 기본통칙 4-0…1');
  perform pg_temp.u('930', 'delay', 2, '시공자 지체상금', '{}', '지체 ?상금', '법인46012-1197. 수익사업인지는 재무책임자가 정합니다', 'review');
  perform pg_temp.u('930', 'other', 3, '그 밖의 잡이익', '{}', null, '');
end $seed$;

-- 4. 규칙을 읽는 함수
create or replace function public.tag_default(p_code text) returns jsonb language sql stable set search_path to 'public' as $f$
  select coalesce((select tags from tax_rules where code = p_code and use_key = '' and current_date between start_on and coalesce(end_on, 'infinity') order by start_on desc limit 1),
                  '{"t1":"common","t2":"none","t3":"na"}'::jsonb) $f$;

-- 유형마다 번호를 달리 쓰는 계정은 성격이 같은 계정의 규칙을 쓴다
create function public.rule_code(p_union uuid, p_code text) returns text language sql stable set search_path to 'public' as $f$
  select case
    when p_code = '141' then '170'
    when t = 'garo' and p_code = '107' then '170' when t = 'garo' and p_code = '197' then '190' when t = 'garo' and p_code = '407' then '405'
    when t in ('housing', 'remodel') and p_code = '163' then '183' when t in ('housing', 'remodel') and p_code = '164' then '185'
    when t = 'remodel' and p_code in ('160', '161', '162') then '169'
    else p_code end from (select (select project_type from unions where id = p_union) t) z $f$;

-- 용도 한 줄의 답. 조합이 다른 안을 골랐으면 그 답을 덧씌운다
create function public.rule_row(p_union uuid, p_code text, p_use text, p_date date default current_date) returns jsonb language sql stable set search_path to 'public' as $f$
  select r.tags || case when r.alt is not null and exists (select 1 from tax_rule_picks k where k.union_id = p_union and k.decision = r.decision and k.pick = 'alt') then r.alt else '{}'::jsonb end
         || case when r.use_key <> '' then jsonb_build_object('q_use', r.use_key) else '{}'::jsonb end
  from tax_rules r where r.code = p_code and r.use_key = p_use and p_date between r.start_on and coalesce(r.end_on, 'infinity') order by r.start_on desc limit 1 $f$;

-- 규칙표대로라면 이 계정(과 용도)의 답
create function public.rule_tags(p_union uuid, p_code text, p_use text default '', p_date date default current_date) returns jsonb language sql stable set search_path to 'public' as $f$
  select coalesce(rule_row(p_union, c, '', p_date), '{"t1":"common","t2":"none","t3":"na"}'::jsonb)
         || case when coalesce(p_use, '') = '' then '{}'::jsonb else coalesce(rule_row(p_union, c, p_use, p_date), '{}'::jsonb) end
  from (select rule_code(p_union, p_code) c) z $f$;

-- 이 조합이 지금 쓰는 계정 기본값(재무책임자가 반영했거나 고친 값)
create function public.acct_tags(p_union uuid, p_code text) returns jsonb language sql stable set search_path to 'public' as $f$
  select coalesce((select tax_tags from accounts where union_id = p_union and code = p_code and tax_tags ? 't1'), rule_tags(p_union, p_code)) $f$;

-- 적요로 용도를 짐작한다. 둘 이상에 걸리면 정하지 않고 묻는다. 적요로 모르면 이 거래처에 기억해 둔 용도를 쓴다
create function public.tx_use(p_union uuid, p_code text, p_memo text, p_partner uuid default null, p_date date default current_date) returns text language plpgsql stable set search_path to 'public' as $f$
declare c text := rule_code(p_union, p_code); k text[]; m text;
begin
  select array_agg(distinct use_key) into k from tax_rules where code = c and use_key <> '' and hint is not null and coalesce(p_memo, '') ~* hint and p_date between start_on and coalesce(end_on, 'infinity');
  if cardinality(k) = 1 then return k[1]; end if;
  if cardinality(k) > 1 or p_partner is null then return null; end if;
  select r.tax_tags->>'q_use' into m from posting_rules r where r.union_id = p_union and r.partner_id = p_partner and r.account_code = p_code and r.tax_tags->>'q_keep' = 'true' order by r.priority limit 1;
  return (select m where exists (select 1 from tax_rules where code = c and use_key = m));
end $f$;

-- 거래 한 줄의 꼬리표: 계정 기본값 + 용도의 답 + 상대방
create function public.tx_tags(p_union uuid, p_code text, p_memo text default null, p_partner uuid default null, p_date date default current_date) returns jsonb language plpgsql stable set search_path to 'public' as $f$
declare c text := rule_code(p_union, p_code); d date := coalesce(p_date, current_date); k text; t jsonb;
begin
  if p_code is null then return '{}'; end if;
  -- 거래일에 쓰던 규칙이 오늘 규칙과 다른 줄이면 거래일의 규칙을 쓴다
  if (select max(start_on) from tax_rules where code = c and use_key = '' and start_on <= d) is distinct from (select max(start_on) from tax_rules where code = c and use_key = '' and start_on <= current_date)
    then t := rule_tags(p_union, p_code, '', d); else t := acct_tags(p_union, p_code); end if;
  k := tx_use(p_union, p_code, p_memo, p_partner, d);
  if k is not null then t := t || coalesce(rule_row(p_union, c, k, d), '{}'); end if;
  if c = '193' and t->>'t7' = 'review' and (select kind from partners where id = p_partner) in ('bank', 'public') then t := t || '{"t7":"none"}'; end if;
  return t;
end $f$;

-- 5. 질문의 답으로 꼬리표를 정하는 함수: 용도(p_use)를 더한다
drop function public.tags_from_answers(text, text, text, text, boolean);
create function public.tags_from_answers(p_code text, p_who text, p_what text, p_evid text, p_inc boolean default false, p_use text default null, p_union uuid default null) returns jsonb
language plpgsql stable set search_path to 'public' as $f$
declare t jsonb := case when p_union is null then tag_default(p_code) else acct_tags(p_union, p_code) end; t3 text; w0 text; land boolean; c text := rule_code(p_union, p_code); u jsonb;
begin
  if coalesce(p_use, '') <> '' then
    u := rule_row(p_union, c, p_use);
    if u is null then raise exception '이 계정에 없는 용도입니다.'; end if;
    t := t || u;
  end if;
  if p_who is not null and p_who is distinct from (case when t->>'t1' in ('member', 'member_store', 'general', 'store') then t->>'t1' else 'all' end) then
    t := t || jsonb_build_object('t1', case when p_who in ('member', 'member_store', 'general', 'store') then p_who else 'common' end);
    if p_inc then t := t || jsonb_build_object('t3', case p_who when 'general' then 'out_split' when 'store' then 'out_tax' else 'na' end); end if;
  end if;
  if p_inc then return t || jsonb_strip_nulls(jsonb_build_object('q_who', p_who, 'q_inc', true)); end if;
  -- 계정의 원래 성격과 다르게 고른 때만 진행률과 취득세 답을 바꾼다
  w0 := case t->>'t2' when 'land' then 'land' when 'building' then 'building' when 'common' then 'both' when 'period' then 'ops' when 'selling' then 'ops' end;
  if p_what is distinct from w0 then
    if p_what = 'land' then t := t || '{"t2":"land","t4":"out","t5":"land"}';
    elsif p_what = 'building' then t := t || '{"t2":"building","t4":"in","t5":"building"}';
    elsif p_what = 'both' then t := t || jsonb_build_object('t2', 'common', 't4', case when t->>'t4' = 'in' then 'in' else 'review' end, 't5', 'review');
    elsif p_what = 'ops' then t := t || '{"t2":"period","t4":"out","t5":"out"}';
    end if;
  end if;
  if p_evid is not null then
    land := p_what = 'land' and (p_what is distinct from w0 or t->>'t3' <> 'review' and not coalesce(u ? 't3', false));
    t3 := case
      when p_evid <> 'tax' then 'na'
      when land then 'nd_land'
      when t->>'t3' like 'nd\_%' then t->>'t3'
      when t->>'t1' in ('member', 'member_store') then 'nd_exempt'
      when t->>'t1' = 'store' then 'deduct'
      when t->>'t1' = 'general' then 'review'
      when t->>'t3' = 'review' then 'review'
      else 'common' end;
    t := t || jsonb_build_object('t3', t3);
  end if;
  return t || jsonb_strip_nulls(jsonb_build_object('q_who', p_who, 'q_what', p_what, 'q_evid', p_evid));
end $f$;

drop function public.answer_tags(text, uuid, text, text, text);
create function public.answer_tags(p_kind text, p_id uuid, p_who text, p_what text, p_evid text, p_use text default null, p_keep boolean default false) returns jsonb
language plpgsql set search_path to 'public' as $f$
declare acc text; inc boolean; v jsonb; u uuid; p uuid; dir text; r uuid;
begin
  if p_kind = 'draft' then
    select account_code, amount_in > 0, union_id, partner_id into acc, inc, u, p from draft_rows where id = p_id;
    if acc is null then raise exception '계정을 먼저 고르세요.'; end if;
    update draft_rows set tax_tags = tags_from_answers(acc, p_who, p_what, p_evid, inc, p_use, u) where id = p_id returning tax_tags into v;
  else
    select account_code, credit > 0, union_id, partner_id into acc, inc, u, p from journal_lines where id = p_id;
    update journal_lines set tax_tags = tags_from_answers(acc, p_who, p_what, p_evid, inc, p_use, u) || case when coalesce(p_use, '') <> '' and p_who is null and p_what is null and p_evid is null then '{}' else '{"manual":true}' end::jsonb where id = p_id returning tax_tags into v;
  end if;
  if v is null then raise exception '권한이 없거나 없는 줄입니다.'; end if;
  if p_keep and coalesce(p_use, '') <> '' then
    if p is null then raise exception '거래처가 있는 줄만 다음에도 같은 용도로 기억할 수 있습니다. 거래처를 먼저 고릅니다.'; end if;
    dir := case when inc then 'in' else 'out' end;
    select id into r from posting_rules where union_id = u and partner_id = p and account_code = acc and direction is not distinct from dir order by priority limit 1;
    if r is not null then update posting_rules set tax_tags = tax_tags || jsonb_build_object('q_use', p_use, 'q_keep', true) where id = r;
    else insert into posting_rules(union_id, priority, partner_id, direction, account_code, budget_code, tax_tags, learned)
      values (u, 6, p, dir, acc, (select budget_code from accounts a where a.union_id = u and a.code = acc), jsonb_build_object('q_use', p_use, 'q_keep', true), true); end if;
  end if;
  return v;
end $f$;

-- 6. 재무책임자 화면: 규칙 목록, 정하실 것, 달라지는 목록, 반영
create function public.tax_rule_list(p_union uuid) returns table(code text, name text, use_key text, sort int, label text, tags jsonb, sure text, basis text, decision text, hint text, start_on date, end_on date)
language sql stable set search_path to 'public' as $f$
  select a.code, a.name, r.use_key, r.sort, r.label, rule_tags(p_union, a.code, r.use_key), r.sure, r.basis, r.decision, r.hint, r.start_on, r.end_on
  from accounts a join tax_rules r on r.code = rule_code(p_union, a.code) and current_date between r.start_on and coalesce(r.end_on, 'infinity')
  where a.union_id = p_union and can_read(p_union) order by a.code, r.sort $f$;

create function public.tax_decisions(p_union uuid) returns table(decision text, question text, rec text, alt text, why text, pick text, set_at timestamptz)
language sql stable set search_path to 'public' as $f$
  select v.d, v.q, v.r, v.a, v.w, coalesce(k.pick, 'rec'), k.set_at from (values
    (1, 'mig_interest', '조합이 부담한 이주비 이자(181)의 원천징수', '건마다 재무책임자가 확인', '모두 배당소득(15.4%)으로 봄', '어느 쪽이든 법인세 손금에서는 뺍니다. 서울고법 2023누63170은 배당으로 보았고, 배당 처분을 취소한 확정판결(대법원 2024두42260)도 있습니다.'),
    (2, 'ops_acq', '조합 운영비의 취득세 과세표준', '총회·대의원회비만 포함', '운영비도 모두 포함', '대법원 2025두34052는 총회·대의원회비만 넣었고, 조심2025지0592는 운영비도 넣었습니다. 추천안은 덜 신고했다고 볼 위험이 남습니다.'),
    (3, 'progress', '작업진행률 원가의 범위', '공사비·설계비·감리비·이설비·추가공사비만', '조사측량·감정평가·용역비·부담금도 포함', '수원지법 2020구합68265(대법원 2022두48547로 확정)는 소송비·감정비·영업보상비를 공사원가로 보지 않았습니다. 이미 신고한 해가 있으면 바꾸기 전에 영향을 계산합니다.'),
    (4, 'move_vat', '이주관리·명도 비용의 매입세액', '불공제(토지 관련)', '공통으로 안분', '부산지법 2017구합20478과 조심2009서4079는 불공제, 조심2018중1592는 일부 공제입니다.'),
    (5, 'early_vat', '면적이 정해지기 전의 공통매입세액', '안분 보류로 모아 둠', '설정한 과세 비율로 바로 안분', '서울고법 2015누66082는 분양신청 전에는 조합원분 매입세액을 산정할 수 없다고 보았습니다. 추천안은 예정사용면적 표나 과세 비율을 넣기 전까지 원가로 넘기지 않습니다.')
  ) v(n, d, q, r, a, w) left join tax_rule_picks k on k.union_id = p_union and k.decision = v.d
  where can_read(p_union) order by v.n $f$;

create function public.set_rule_pick(p_union uuid, p_decision text, p_pick text) returns void language plpgsql security definer set search_path to 'public' as $f$
declare o text;
begin
  if my_role(p_union) is distinct from 'tax' then raise exception '세무 규칙은 재무책임자만 정합니다.'; end if;
  select pick into o from tax_decisions(p_union) where decision = p_decision;
  if o is null then raise exception '없는 항목입니다.'; end if;
  if p_pick is null or p_pick not in ('rec', 'alt') then raise exception '두 안 중에서 고릅니다.'; end if;
  insert into tax_rule_picks(union_id, decision, pick) values (p_union, p_decision, p_pick)
    on conflict (union_id, decision) do update set pick = excluded.pick, set_by = auth.uid(), set_at = now();
  insert into change_history(union_id, tbl, row_id, op, old_row, new_row) values (p_union, 'tax_rule_picks', p_decision, 'UPDATE', jsonb_build_object('pick', o), jsonb_build_object('pick', p_pick));
end $f$;

-- 규칙표대로 바꾸면 달라지는 전표 줄. 사람이 고친 줄과 기초 금액은 빼고, 용도를 이미 고른 줄은 그 용도의 답과 견준다
create function public.rule_diff_lines(p_union uuid, p_code text default null) returns table(line_id uuid, header_id uuid, jdate date, code text, memo text, partner text, amount numeric, old_tags jsonb, new_tags jsonb, locked boolean)
language sql stable set search_path to 'public' as $f$
  with a as materialized (select a.code, a.tax_tags o from accounts a where a.union_id = p_union and can_read(p_union) and (p_code is null or a.code = p_code) and exists (select 1 from tax_rules r where r.code = rule_code(p_union, a.code))),
  l as (select l.id, l.header_id, h.jdate, l.account_code, l.memo, l.partner_id, l.debit + l.credit amt, l.tax_tags t, a.o, h.source src, rule_tags(p_union, l.account_code, coalesce(l.tax_tags->>'q_use', tx_use(p_union, l.account_code, l.memo, l.partner_id, h.jdate)), h.jdate) n
        from a join journal_lines l on l.union_id = p_union and l.account_code = a.code join journal_headers h on h.id = l.header_id and h.status <> 'cancelled' and h.source not like 'opening%'
        where not l.tax_tags ?| array['manual', 'q_who', 'q_what']),
  d as (select l.*, (select coalesce(jsonb_object_agg(e.key, e.value), '{}') from jsonb_each(l.n) e
                     where e.value is distinct from l.t->e.key and case e.key
                       -- 카드·계산서·급여 자료·대장이 줄마다 정해 둔 답은 그대로 둔다
                       when 't1' then l.t->>'t1' = 'common' or l.t->'t1' is not distinct from l.o->'t1'
                       when 't3' then l.src <> 'card' and not l.t ? 'q_evid' and (l.t ? 'q_use' or coalesce(l.t->>'t3', '') not in ('na', 'deduct', 'nd_land', 'nd_exempt', 'nd_ent'))
                       when 't7' then not l.t ? 'pi' and (l.account_code = '835' and l.t->>'t7' = 'other88' or l.t->'t7' is not distinct from l.o->'t7')
                       else true end) c from l)
  select d.id, d.header_id, d.jdate, d.account_code, d.memo, p.name, d.amt, (select coalesce(jsonb_object_agg(k, d.t->k), '{}') from jsonb_object_keys(d.c) k where d.t ? k), d.c, is_locked(p_union, d.jdate)
  from d left join partners p on p.id = d.partner_id where d.c - 'q_use' <> '{}' order by d.jdate, d.id $f$;

create function public.rule_diff(p_union uuid) returns table(code text, name text, old_tags jsonb, new_tags jsonb, n_lines bigint, amount numeric, n_locked bigint)
language sql stable set search_path to 'public' as $f$
  with x as (select d.code, count(*) n, sum(d.amount) amt, count(*) filter (where d.locked) lk from rule_diff_lines(p_union) d group by 1),
  a as (select a.code, a.name, a.tax_tags o, rule_tags(p_union, a.code) n from accounts a where a.union_id = p_union and can_read(p_union) and exists (select 1 from tax_rules r where r.code = rule_code(p_union, a.code))),
  c as (select a.*, (select coalesce(jsonb_object_agg(e.key, e.value), '{}') from jsonb_each(a.n) e where e.value is distinct from a.o->e.key) ch from a)
  select c.code, c.name, (select coalesce(jsonb_object_agg(k, c.o->k), '{}') from jsonb_object_keys(c.ch) k where c.o ? k), c.ch, coalesce(x.n, 0), coalesce(x.amt, 0), coalesce(x.lk, 0)
  from c left join x on x.code = c.code where c.ch <> '{}' or x.n > 0 order by c.code $f$;

-- 고른 계정의 기본값을 규칙표대로 맞춘다. p_lines 이면 위 목록의 전표 줄도 함께 바꾼다(바뀐 기록은 이력에 남는다)
create function public.rule_apply(p_union uuid, p_codes text[], p_lines boolean default false) returns integer language plpgsql set search_path to 'public' as $f$
declare n int := 0; k int; c text;
begin
  if my_role(p_union) is distinct from 'tax' then raise exception '세무 규칙은 재무책임자만 반영합니다.'; end if;
  foreach c in array coalesce(p_codes, '{}') loop
    if p_lines then
      select count(*) into k from rule_diff_lines(p_union, c) where locked;
      if k > 0 then raise exception '% 계정은 마감된 달에 바뀔 줄이 %줄 있습니다. 마감을 풀고 반영하거나, 앞으로 넣을 전표에만 반영합니다.', c, k; end if;
      update journal_lines l set tax_tags = l.tax_tags || d.new_tags from (select * from rule_diff_lines(p_union, c)) d where l.id = d.line_id;
      get diagnostics k = row_count; n := n + k;
    end if;
    update draft_rows r set tax_tags = r.tax_tags || (rule_tags(p_union, c, coalesce(r.tax_tags->>'q_use', tx_use(p_union, c, r.description, r.partner_id, r.tx_date)), r.tx_date) - 't3')
        || case when r.tax_tags->'t3' is not distinct from a.tax_tags->'t3' then jsonb_build_object('t3', rule_tags(p_union, c, coalesce(r.tax_tags->>'q_use', tx_use(p_union, c, r.description, r.partner_id, r.tx_date)), r.tx_date)->'t3') else '{}'::jsonb end
      from accounts a where a.union_id = p_union and a.code = c and r.union_id = p_union and r.account_code = c and r.posted_header is null and not r.tax_tags ?| array['q_who', 'q_what', 'q_evid'] and coalesce(r.flag, '') !~ '꼬리표 수동 변경';
    update accounts set tax_tags = tax_tags || rule_tags(p_union, c) where union_id = p_union and code = c;
  end loop;
  return n;
end $f$;

do $g$ declare f text; begin
  foreach f in array array['rule_code(uuid,text)', 'rule_row(uuid,text,text,date)', 'rule_tags(uuid,text,text,date)', 'acct_tags(uuid,text)', 'tx_use(uuid,text,text,uuid,date)', 'tx_tags(uuid,text,text,uuid,date)',
    'tags_from_answers(text,text,text,text,boolean,text,uuid)', 'answer_tags(text,uuid,text,text,text,text,boolean)', 'tax_rule_list(uuid)', 'tax_decisions(uuid)', 'set_rule_pick(uuid,text,text)', 'rule_diff_lines(uuid,text)', 'rule_diff(uuid)', 'rule_apply(uuid,text[],boolean)'] loop
    execute format('revoke all on function public.%s from public, anon', f); execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop; end $g$;

-- 7. 이미 있는 함수는 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;

-- 통장 자동분류, 대체 전표, 카드, 세금계산서: 적요와 거래처로 용도까지 정한다
select pg_temp.fx('auto_classify(uuid)', $o$coalesce(a.tax_tags,'{}')$o$, $n$tx_tags(d.union_id, a.code, d.description, coalesce(d.partner_id, p.id), d.tx_date)$n$);
select pg_temp.fx('save_journal(uuid,date,text,jsonb)', $o$a.budget_code), a.tax_tags, coalesce$o$, $n$a.budget_code), tx_tags(p_union, a.code, coalesce(r->>'memo', p_memo), nullif(r->>'partner','')::uuid, p_date), coalesce$n$);
select pg_temp.fx('classify_card(uuid)', $o$else tag_default(acct) end$o$, $n$else tx_tags(d.union_id, acct, d.description, d.partner_id, d.tx_date) end$n$);
select pg_temp.fx('invoice_to_journal(uuid,text,text)', $o$t := tag_default(p_account);$o$, $n$t := tx_tags(i.union_id, p_account, i.item, i.partner_id, i.issue_date);$n$);
select pg_temp.fx('post_rows(uuid[])', $o$tag_default('904')$o$, $n$acct_tags(d.union_id, '904') || '{"q_use":"member"}'$n$);
select pg_temp.fx('opening_line_tags()', $o$tag_default(new.account_code)$o$, $n$acct_tags(new.union_id, new.account_code)$n$);
select pg_temp.fx('vat_alloc_post(uuid,date,date)', $o$tag_default(r.account)$o$, $n$acct_tags(p_union, r.account)$n$);
select pg_temp.fx('vat_settle_post(uuid,date)', $o$tag_default(r.account)$o$, $n$acct_tags(p.union_id, r.account)$n$);
select pg_temp.fx('refresh_chart(uuid)', $o$set tax_tags = tag_default(a.code)$o$, $n$set tax_tags = rule_tags(p_union, a.code)$n$);
select pg_temp.fx('apply_tag_defaults(uuid)', $o$tag_default(code)$o$, $n$rule_tags(p_union, code)$n$);

-- 면적이 정해지기 전의 공통매입세액은 보류(추천안). 다른 안을 고르거나 면적 표·과세 비율을 넣으면 대체할 수 있다
select pg_temp.fx('vat_alloc_post(uuid,date,date)', $o$  -- 기간이 하루라도 겹치는$o$, $n$  if not exists (select 1 from vat_area_plans where union_id = p_union) and tparam(p_union, 'vat_taxable_pct', 0) = 0
     and not exists (select 1 from tax_rule_picks where union_id = p_union and decision = 'early_vat' and pick = 'alt')
     and exists (select 1 from vat_allocation(p_union, p_from, p_to) where bucket = 'common') then
    raise exception '예정사용면적 표와 과세 비율이 아직 없어 공통매입세액을 안분 보류로 모아 두고 있습니다. 세무 > 부가세에서 면적 표를 넣은 뒤 대체합니다. 바로 나누려면 재무책임자가 세무 > 세무 규칙에서 다른 안을 고릅니다.'; end if;
  -- 기간이 하루라도 겹치는$n$);

-- 점검: 용도를 고르지 않은 줄을 알린다. 감사수당은 근로소득이라 소액이면 뗄 세금이 없을 수 있다
select pg_temp.fx('audit_checks(uuid,date,date)', $o$    union all
    select 'yellow', 'WH_UNPAID'$o$, $n$    union all
    select 'yellow', 'RULE_ASK', ln.id::text, ln.jdate, ln.header_id, ln.account_code || ' ' || ln.aname, ln.pname, ln.debit + ln.credit,
           '용도에 따라 세금이 달라지는 거래입니다. ' || r.label || ' 전표의 [용도]를 눌러 고릅니다.'
    from ln join tax_rules r on r.code = rule_code(p_union, ln.account_code) and r.use_key = '' and r.sure = 'ask' and ln.jdate between r.start_on and coalesce(r.end_on, 'infinity')
    where not ln.tax_tags ?| array['q_use', 'manual'] and ln.source not in ('vatalloc', 'reverse', 'stage') and _hdr_live(ln.header_id)
    union all
    select 'yellow', 'WH_UNPAID'$n$);
select pg_temp.fx('audit_checks(uuid,date,date)', $o$'other8.8' then 'other88' end) = 'other88')$o$, $n$'other8.8' then 'other88' end) = 'other88') and not (ln.account_code = '835' and ln.debit <= 1000000 and ln.tax_tags->>'t7' = 'wage')$n$);
select pg_temp.fx('month_close_status(uuid,date)', $o$^t[1-7]$$o$, $n$^t[1-8]$$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$'법인세 과세표준에 1~2.5%'; return next;$o$, $n$'법인세 과세표준에 1~2.5%'; return next;
  select coalesce(sum(l.debit - l.credit), 0) into v_int from journal_lines l join journal_headers h on h.id = l.header_id and h.status in ('approved', show_draft()) and h.source not like 'opening%'
    where l.union_id = p_union and l.tax_tags->>'t8' = 'no' and l.account_code <> '998' and extract(year from h.jdate) = p_year;
  if v_int <> 0 then
    ord := 13; item := '참고: 손금불산입으로 표시한 지출(T8)'; amount := v_int; note := '이주비 이자, 가산세·과태료 등입니다. 위 과세표준에는 반영하지 않았으니 세무조정에서 더합니다'; return next;
  end if;$n$);

do $cr$ declare r record; begin
  for r in select pg_get_functiondef(oid) d from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f' and prosrc like '%' || chr(13) || '%' loop execute replace(r.d, chr(13), ''); end loop;
end $cr$;
update public.tax_rules set label = replace(label, chr(13), '') where label like '%' || chr(13) || '%';
notify pgrst, 'reload schema';
select count(*) || '개 함수, 규칙 ' || (select count(*) from public.tax_rules) || '줄' as "적용 결과" from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f';
commit;
