-- 조합 통합관리 프로그램(Supabase 프로젝트 johap-test)에 도시개발조합(환지방식) 유형을 더합니다.
-- 아직 적용하지 않았습니다. 석제 세무사님 승인 뒤 johap-test에 적용합니다.
-- 화면(docs/public/app/index.html)의 도시개발 선택지·환지 화면은 이 SQL을 적용한 뒤에 main에 합쳐야 합니다.
-- 주택조합·가로주택 SQL(이미 적용됨) 뒤에 적용하는 것을 전제로, 그 두 유형의 계정·동의율 계산은 그대로 둡니다.
--
-- 바꾸는 것: ① 사업 유형에 urban(도시개발조합, 환지방식) 허용
--            ② 도시개발용 계정 12개를 넣는 seed_accounts_urban(체비지 매각수입·선수금·원가·재고, 부과금, 청산금 선급금, 개발부담금 등)
--            ③ init_union·refresh_chart·set_project_type이 도시개발이면 ②와 동의율 기본값(토지면적 3분의 2, 소유자 총수 2분의 1)을 넣음
--            ④ consent_status에 도시개발조합 설립 동의율 계산을 더함(도시개발법 제13조 제3항). 다른 유형 계산은 그대로
--            ⑤ type_profile(화면 사업 유형 틀)에 도시개발 경우: 메뉴 "환지·체비지·청산금" 보이기, 재건축부담금·이주·임대·사업성 시뮬레이터 숨기기
--            ⑥ 새 표 4개: urban_info(환지 날짜·비례율), urban_parcels(환지 대장), urban_chebi(체비지·보류지 대장), urban_settle_pay(청산금 회차)
-- 건드리지 않는 것: 추가분담금, 기존 청산금 표(settlements), 기존 계정·규칙, 이미 쓴 계정, 다른 유형의 동의율
-- 근거: docs/urban/ 2·3·6·9·12·13장, research/2026-12-20-도시개발-자료대조/
-- 계정 번호는 표준 계정(106·107·119·150 포함)·주택조합(106·107·138·139·198·199·270~272)·가로주택(107·197·407·839)·리모델링(140·141·160·161·162·273)과 겹치지 않게 골랐습니다.
-- 2026-12-24 johap-test와 다시 대조: init_union·refresh_chart·set_project_type·type_profile은 그날 정의(app_v42·v43·remodel_accounts 반영)를 그대로 옮기고 도시개발 줄만 더했습니다. consent_status는 바뀌지 않아 그대로입니다.
-- 적용 전에 이 네 함수가 그 뒤로 또 바뀌지 않았는지 확인합니다(README의 대조 쿼리).
-- 2026-12-25 고침: 개발부담금 158→166, 부지조성·기반시설 공사비 159→167. 공사원가명세서(fs_cost)는 160~199만 읽고 재무상태표(fs_map)도
--   160~199를 미완성건물로 묶어서, 158·159에 적은 사업비가 공사원가에서 빠지고 비유동자산으로 잡혔습니다.
--   166·167은 주택조합·가로주택 번호 고친 안(132·141·163·164·165, seed_accounts_housing·seed_accounts_garo만 바꿈)과도 겹치지 않아
--   두 SQL은 어느 쪽을 먼저 적용해도 서로 되돌리지 않습니다(이 SQL은 그 두 함수를 바꾸지 않음).
-- 2026-12-25 다시 대조: 주택조합 채널이 housing_account_codes(01:47Z)를 적용해 seed_accounts_housing만 바뀌었고 주택조합 토지 계약금이 142가 됨.
--   이 SQL이 바꾸는 함수 다섯 개는 그대로(md5 같음). 체비지 매각 미수금을 142→146으로 옮겨, 주택조합에서 도시개발로 유형을 바꾼 조합에서도 겹치지 않게 함.
-- 2026-12-25 밤 다시 대조: 그사이 재개발 동의서 규칙·재개발 보상 계정·폐지 도로 무상양수(907)·임대주택 매각원가(454 표준 계정)·영리/비영리 구분이 적용됨.
--   init_union·refresh_chart·set_project_type에 재개발 계정 줄, consent_status에 조합설립 변경(est_change) 줄이 생겨 그 정의를 그대로 옮기고 도시개발 줄만 더함.
--   도시개발 줄을 빼면 다섯 함수 모두 그날 md5와 같음. 454가 모든 조합의 임대주택 매각원가가 되어 체비지 매각원가를 455로 옮김.
--   907은 재개발(폐지 기반시설 무상양수)과 같은 자산수증이익 계정이라 그대로 둠(재개발 조합에만 들어가므로 겹치지 않음).
-- 2026-12-29 다시 대조: book_edits(12-28)·app_v44_housing_ledgers(12-29) 뒤 type_profile의 주택조합 경우만 바뀜(가입·환급·토지·신탁 기능). 그 정의를 옮김. 나머지 네 함수와 계정 번호는 그대로.
-- 2026-12-31 다시 대조: 석제 님이 검토 2~13차를 적용한 뒤 init_union·set_project_type에 유형 잠금(_type_lock)과 주택조합 계정 줄이 생김. 그 정의를 옮기고 도시개발 줄만 더함. 다섯 함수 md5 일치.
-- 2027-01-01 대조: 사업소득_세율2퍼센트.sql(v65)·세무규칙표.sql(v66, 미적용 파일)과 견줌. 세무규칙표가 refresh_chart의 기본 꼬리표 줄을 rule_tags로 바꾸므로,
--   규칙표가 먼저 적용돼 있으면 같은 줄을 rule_tags로 맞추는 do 블록을 둠(아래). 다른 함수·계정 번호는 겹치지 않음.
-- 모든 비율은 기본값입니다. 조합이 설정 화면에서 바꿀 수 있습니다(urban_land_pct, urban_owner_pct).

begin;

alter table public.unions drop constraint if exists unions_project_type_check;
alter table public.unions add constraint unions_project_type_check
  check (project_type = any (array['rebuild'::text, 'redevelop'::text, 'housing'::text, 'remodel'::text, 'garo'::text, 'urban'::text]));

create or replace function public.seed_accounts_urban(p_union uuid)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  insert into accounts(union_id, code, name, kind, budget_code, tax_tags, grp, sort)
  select p_union, c, n, k, nullif(b, ''), t, g, s from (values
    ('144', '체비지(준공 뒤 남은 재고)', 'asset', '', tag_default('170'), '사업비', 45),
    ('145', '청산금 선급금(환지처분 전 지급)', 'asset', '', tag_default('118'), '채권·대여금', 17),
    ('146', '체비지 매각 미수금', 'asset', '', tag_default('146'), '채권·대여금', 17),
    ('143', '조합원 부과금 미수금', 'asset', '', tag_default('118'), '채권·대여금', 17),
    ('166', '개발부담금', 'asset', '사업비-각종부담금-기타부담금', tag_default('190'), '사업비', 39),
    ('167', '부지조성·기반시설 공사비', 'asset', '사업비-공사비-정비기반시설공사비',
       '{"t1":"common","t2":"land","t3":"nd_land","t4":"in","t5":"out","t6":"no","t7":"none"}'::jsonb, '사업비', 24),
    ('275', '체비지 매각선수금', 'liability', '', tag_default('263'), '부채', 64),
    ('274', '미지급 부담금(개발·광역교통 등)', 'liability', '', tag_default('274'), '부채', 64),
    ('408', '체비지 매각수입', 'revenue', '', '{"t1":"general","t2":"none","t3":"na"}'::jsonb, '수익', 74),
    ('409', '조합원 부과금 수입(비수익)', 'revenue', '', tag_default('259'), '수익', 74),
    ('455', '체비지 매각원가', 'expense', '', '{"t1":"general","t2":"none","t3":"na"}'::jsonb, '분양원가', 77),
    ('907', '자산수증이익(무상귀속 토지)', 'revenue', '', tag_default('907'), '수익', 70)
  ) v(c, n, k, b, t, g, s)
  on conflict (union_id, code) do nothing;
  -- 조성공사비(167)는 체비지 진행률 원가에 넣고(T4 포함), 토지 조성이라 매입세액 불공제(T3)가 기본값입니다(도시개발 9장).
  -- 체비지 공급은 부가세 면세라 매출 과세 꼬리표를 쓰지 않습니다(408 T3 대상 아님).
  insert into tax_params(union_id, key, value, note) values
    (p_union, 'urban_land_pct', 66.67, '도시개발조합 설립 토지면적 동의율(3분의 2, 도시개발법 제13조 제3항)'),
    (p_union, 'urban_owner_pct', 50, '도시개발조합 설립 토지 소유자 총수 동의율(2분의 1 이상, 도시개발법 제13조 제3항)')
  on conflict do nothing;
end $function$;

-- 다른 seed 함수처럼 안에서만 부름: 화면·외부에서 직접 부르지 못하게 함
revoke execute on function public.seed_accounts_urban(uuid) from public, anon, authenticated;

create or replace function public.init_union(p_union uuid, p_type text, p_spec boolean, p_est date, p_ct text)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if my_role(p_union) is distinct from 'tax' then raise exception '재무책임자만 할 수 있습니다.'; end if;
  if p_type is not null and (select coalesce(project_type, 'rebuild') from unions where id = p_union) is distinct from p_type and _type_lock(p_union) is not null then raise exception '%', _type_lock(p_union); end if;
  update unions set project_type = coalesce(p_type, project_type), speculative_zone = coalesce(p_spec, false), est_date = p_est,
    contractor_timing = coalesce(p_ct, contractor_timing) where id = p_union;
  insert into tax_params(union_id, key, value, note) values (p_union, 'acq_rate_pct', 3.16, '기본값')
    on conflict do nothing;
  if p_type in ('housing', 'remodel') and to_regprocedure('public.seed_accounts_housing(uuid)') is not null then
    execute 'select public.seed_accounts_housing($1)' using p_union;
  end if;
  if p_type = 'garo' then perform seed_accounts_garo(p_union); end if;
  if p_type = 'redevelop' then perform seed_accounts_redevelop(p_union); end if;
  if p_type = 'remodel' then perform seed_accounts_remodel(p_union); end if;
  if p_type = 'urban' then perform seed_accounts_urban(p_union); end if;
end $function$;

create or replace function public.refresh_chart(p_union uuid)
 returns text
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_type text;
begin
  if my_role(p_union) is distinct from 'tax' then raise exception '재무책임자만 할 수 있습니다.'; end if;
  perform seed_accounts(p_union);
  perform seed_accounts_more(p_union);
  update accounts a set tax_tags = tag_default(a.code) where a.union_id = p_union
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
  select project_type into v_type from unions where id = p_union;
  if v_type in ('housing', 'remodel') and to_regprocedure('public.seed_accounts_housing(uuid)') is not null then
    execute 'select public.seed_accounts_housing($1)' using p_union;
  end if;
  if v_type = 'garo' then perform seed_accounts_garo(p_union); end if;
  if v_type = 'redevelop' then perform seed_accounts_redevelop(p_union); end if;
  if v_type = 'urban' then
    perform seed_accounts_urban(p_union);
    -- 위의 "기본 꼬리표로 되돌리기"가 도시개발 계정 꼬리표를 표준값으로 덮으므로, 아직 안 쓴 도시개발 계정만 다시 맞춥니다.
    update accounts a set tax_tags = '{"t1":"common","t2":"land","t3":"nd_land","t4":"in","t5":"out","t6":"no","t7":"none"}'::jsonb
      where a.union_id = p_union and a.code = '167' and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
    update accounts a set tax_tags = '{"t1":"general","t2":"none","t3":"na"}'::jsonb
      where a.union_id = p_union and a.code in ('408', '455') and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
    update accounts a set tax_tags = tag_default(case a.code when '144' then '170' when '145' then '118' when '143' then '118' when '166' then '190' when '275' then '263' when '409' then '259' end)
      where a.union_id = p_union and a.code in ('144', '145', '143', '166', '275', '409') and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
  end if;
  perform seed_rules(p_union);
  perform seed_card_rules(p_union);
  if v_type = 'remodel' then perform seed_accounts_remodel(p_union); end if;
  return '완료';
end $function$;

-- 사업 유형을 화면에서 바꿨을 때도 계정·기본값을 넣습니다(가로주택·리모델링 줄과 전표가 있으면 못 바꾸는 막음은 그대로).
-- 세무규칙표.sql(v66)을 이미 적용한 데이터베이스라면, 그 파일이 refresh_chart에 바꿔 넣은 줄(rule_tags)을 그대로 살립니다.
-- 아직 적용하지 않았다면 그대로 두고, 나중에 세무규칙표.sql이 이 줄을 바꿉니다. 어느 순서로 적용해도 서로 되돌리지 않습니다.
do $rt$ begin
  if to_regclass('public.tax_rules') is not null and to_regprocedure('public.rule_tags(uuid,text,text,date)') is not null then
    execute replace(pg_get_functiondef('public.refresh_chart(uuid)'::regprocedure), 'set tax_tags = tag_default(a.code)', 'set tax_tags = rule_tags(p_union, a.code)');
  end if;
end $rt$;

create or replace function public.set_project_type(p_union uuid, p_v text)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if my_role(p_union) is distinct from 'tax' and my_role(p_union) is distinct from 'chair' then raise exception '조합장·재무책임자만 바꿀 수 있습니다.'; end if;
  if (select coalesce(project_type, 'rebuild') from unions where id = p_union) is distinct from p_v and _type_lock(p_union) is not null then raise exception '%', _type_lock(p_union); end if;
  update unions set project_type = p_v where id = p_union;
  if p_v = 'garo' then perform seed_accounts_garo(p_union); end if;
  if p_v = 'redevelop' then perform seed_accounts_redevelop(p_union); end if;
  if p_v = 'housing' then perform seed_accounts_housing(p_union); end if;
  if p_v = 'remodel' then
    if to_regprocedure('public.seed_accounts_housing(uuid)') is not null then
      execute 'select public.seed_accounts_housing($1)' using p_union;
    end if;
    perform seed_accounts_remodel(p_union);
  end if;
  if p_v = 'urban' then perform seed_accounts_urban(p_union); end if;
end $function$;

-- 도시개발 환지 기본 정보: 날짜 셋(실시계획인가일·환지계획인가일·환지처분 공고일)과 비례율(비우면 환지 대장으로 계산)
create table if not exists public.urban_info (
  union_id uuid primary key references public.unions(id) on delete cascade,
  impl_approved date,           -- 실시계획 인가일(지특법 제74조 제3항 체비지 취득세 경감은 2020.1.1. 이후 인가분)
  plan_approved date,           -- 환지계획 인가일(2021.6.4. 전이면 증환지 청산금이 수익사업 익금)
  notice_date date,             -- 환지처분 공고일(다음 날 청산금 확정·취득시기, 5년 시효 시작)
  ratio_pct numeric,            -- 비례율(%) 직접 넣을 때. 비우면 환지 대장 합계로 계산
  settle_rate_pct numeric,      -- 청산금 분할 징수·교부 이자율(정관·시행규정, 시행령 제68조)
  memo text,
  updated_at timestamptz default now()
);

-- 환지 대장: 조합원 필지마다 종전 토지와 환지, 청산금
create table if not exists public.urban_parcels (
  id uuid primary key default gen_random_uuid(),
  union_id uuid not null references public.unions(id) on delete cascade,
  seq integer,
  owner_name text not null,
  owner_key text,                     -- 같은 사람 표시(여러 필지 소유자 묶기)
  jibun text,                         -- 종전 지번
  area_before numeric default 0,      -- 종전 면적(㎡)
  value_before numeric default 0,     -- 종전 평가액(원)
  acquired_on date,                   -- 종전 토지 취득일(조합원 세금 안내용)
  kind text not null default '환지' check (kind in ('환지', '부지정', '입체환지')),
  lot text,                           -- 환지 블록·롯트
  area_after numeric default 0,       -- 환지 면적(㎡)
  unit_after numeric default 0,       -- 환지 위치 정리 후 ㎡당 평가 단가(원)
  value_after numeric,                -- 환지 평가액(원). 비우면 면적 × 단가
  settle_fixed numeric,               -- 환지계획에서 정한 청산금(원, +징수 −교부). 비우면 계산값
  memo text,
  created_at timestamptz default now()
);
create index if not exists urban_parcels_union on public.urban_parcels(union_id, seq);

-- 체비지·보류지 대장
create table if not exists public.urban_chebi (
  id uuid primary key default gen_random_uuid(),
  union_id uuid not null references public.unions(id) on delete cascade,
  lot text not null,                  -- 블록·롯트
  kind text not null default '체비지' check (kind in ('체비지', '보류지')),
  use_type text,                      -- 용도(단독·공동주택용지, 상업용지 등)
  area numeric default 0,
  planned_price numeric default 0,    -- 책정 가격(예정가)
  buyer text,
  contract_on date,
  contract_amount numeric default 0,
  received numeric default 0,         -- 받은 돈 누계
  handover_on date,                   -- 인도·사용 개시일
  paid_off_on date,                   -- 잔금일
  registered_on date,                 -- 매수인 소유권 등기일
  memo text,
  created_at timestamptz default now()
);
create index if not exists urban_chebi_union on public.urban_chebi(union_id, lot);

-- 청산금 회차(분할 징수·교부, 공탁, 징수 위탁)
create table if not exists public.urban_settle_pay (
  id uuid primary key default gen_random_uuid(),
  union_id uuid not null references public.unions(id) on delete cascade,
  parcel_id uuid not null references public.urban_parcels(id) on delete cascade,
  seq integer not null default 1,
  due_on date,
  amount numeric default 0,           -- 원금(원, 양수로 적음. 징수·교부 방향은 환지 대장 청산금의 부호)
  interest numeric default 0,         -- 분할 이자
  paid_on date,
  paid_amount numeric default 0,
  deposited boolean default false,    -- 공탁(받기 거부·받을 수 없음)
  entrusted boolean default false,    -- 시장·군수·구청장에게 징수 위탁
  memo text,
  unique (parcel_id, seq)
);

alter table public.urban_info enable row level security;
alter table public.urban_parcels enable row level security;
alter table public.urban_chebi enable row level security;
alter table public.urban_settle_pay enable row level security;
drop policy if exists urban_info_read on public.urban_info;
create policy urban_info_read on public.urban_info for select using (can_read(union_id));
drop policy if exists urban_info_w on public.urban_info;
create policy urban_info_w on public.urban_info for all using (can_write(union_id)) with check (can_write(union_id));
drop policy if exists urban_parcels_read on public.urban_parcels;
create policy urban_parcels_read on public.urban_parcels for select using (can_read(union_id));
drop policy if exists urban_parcels_w on public.urban_parcels;
create policy urban_parcels_w on public.urban_parcels for all using (can_write(union_id)) with check (can_write(union_id));
drop policy if exists urban_chebi_read on public.urban_chebi;
create policy urban_chebi_read on public.urban_chebi for select using (can_read(union_id));
drop policy if exists urban_chebi_w on public.urban_chebi;
create policy urban_chebi_w on public.urban_chebi for all using (can_write(union_id)) with check (can_write(union_id));
drop policy if exists urban_settle_pay_read on public.urban_settle_pay;
create policy urban_settle_pay_read on public.urban_settle_pay for select using (can_read(union_id));
drop policy if exists urban_settle_pay_w on public.urban_settle_pay;
create policy urban_settle_pay_w on public.urban_settle_pay for all using (can_write(union_id)) with check (can_write(union_id));
-- 청산금 회차의 필지가 같은 조합 것인지 확인(다른 조합 필지에 회차를 붙이지 못하게)
create or replace function public.urban_settle_pay_check()
 returns trigger
 language plpgsql
 set search_path to 'public'
as $function$
begin
  if not exists (select 1 from urban_parcels p where p.id = new.parcel_id and p.union_id = new.union_id) then
    raise exception '같은 조합의 환지 대장 필지에만 청산금 회차를 붙일 수 있습니다.';
  end if;
  return new;
end $function$;
drop trigger if exists urban_settle_pay_check on public.urban_settle_pay;
create trigger urban_settle_pay_check before insert or update on public.urban_settle_pay for each row execute function public.urban_settle_pay_check();

-- 화면의 사업 유형 틀(v42): 2026-12-24 johap-test 정의 그대로이고, 도시개발(urban) 경우만 더했습니다.
-- features에 urban이 있으면 메뉴 "환지·체비지·청산금"이 보이고, hide의 메뉴(재건축부담금·이주·임대·사업성 시뮬레이터)는 숨깁니다.
create or replace function public.type_profile(p_union uuid)
 returns jsonb
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select case when my_role(p_union) is null then null else jsonb_build_object('type', t.t, 'has_journal', exists (select 1 from journal_headers h where h.union_id = p_union)) || case t.t
    when 'redevelop' then jsonb_build_object('label', '재개발', 'law', '도시 및 주거환경정비법', 'member_model', 'rights', 'ready', true,
      'features', jsonb_build_array('comp', 'rental_sale'), 'hide', jsonb_build_array(), 'rename', jsonb_build_object(),
      'notes', jsonb_build_array('재개발은 토지등소유자 전원이 조합원입니다.', '세입자 주거이전비, 영업손실보상, 수용재결은 사업 진행 > 보상 대장에서 관리합니다.', '의무 임대주택 매각은 수납대장에 "임대주택 매각" 구분으로 넣습니다.', '재건축부담금은 없습니다.'))
    when 'remodel' then jsonb_build_object('label', '리모델링주택조합', 'law', '주택법', 'member_model', 'levy_only', 'ready', true,
      'features', jsonb_build_array('remodel', 'sell'), 'hide', jsonb_build_array('rental', 'rebuild', 'sim'), 'rename', jsonb_build_object('plan', '사업비 계획(권리변동계획)'),
      'notes', jsonb_build_array('전후 면적, 분담금 배분, 공사원가 배부, 세대별 취득세 계산은 사업 진행 > 리모델링 계산에서 합니다.', '매도청구는 사업 진행 > 매도청구 대장에서 관리합니다.', '공사비는 160 증축분, 161 개수분, 162 공통분으로 나눠 적습니다.', '종전자산과 비례율은 쓰지 않습니다.'))
    when 'housing' then jsonb_build_object('label', '지역·직장주택조합', 'law', '주택법', 'member_model', 'contract', 'ready', true,
      'features', jsonb_build_array('join', 'refund', 'land', 'trust', 'sell'), 'hide', jsonb_build_array('consent', 'reloc', 'move', 'rental', 'rebuild', 'sim'), 'rename', jsonb_build_object(),
      'notes', jsonb_build_array('가입 신청과 가입비등 예치, 청약 철회, 신탁계좌 이전은 가입 계약 대장에서 합니다.', '탈퇴·제명·자격 상실 환급은 탈퇴·환급 대장에서, 땅은 토지 확보 대장에서 관리합니다.', '신탁계좌(139)에서 나가는 돈은 인출 요청서로 묶어 요청합니다.', '종전자산과 비례율은 쓰지 않습니다.'))
    when 'garo' then jsonb_build_object('label', '가로주택정비사업', 'law', '빈집 및 소규모주택 정비에 관한 특례법', 'member_model', 'rights', 'ready', true,
      'features', jsonb_build_array(), 'hide', jsonb_build_array(), 'rename', jsonb_build_object(), 'notes', jsonb_build_array())
    when 'urban' then jsonb_build_object('label', '도시개발조합(환지방식)', 'law', '도시개발법', 'member_model', 'land', 'ready', true,
      'features', jsonb_build_array('urban'), 'hide', jsonb_build_array('rebuild', 'reloc', 'rental', 'sim'), 'rename', jsonb_build_object(),
      'notes', jsonb_build_array('조합원은 땅을 조합에 넘기지 않고 환지로 돌려받습니다. 관리처분계획·조합원입주권·정비조합 법인세 특례가 없습니다.', '환지 대장·체비지 대장·청산금·조합원 세금 안내는 사업 진행 > 환지·체비지·청산금에서 합니다.', '체비지 매각은 법인세 수익사업이고 부가세는 면세(계산서)입니다.', '종전자산을 조합 장부에 넣지 않습니다(토지를 넘기지 않음).'))
    else jsonb_build_object('label', '재건축', 'law', '도시 및 주거환경정비법', 'member_model', 'rights', 'ready', true,
      'features', jsonb_build_array(), 'hide', jsonb_build_array(), 'rename', jsonb_build_object(), 'notes', jsonb_build_array()) end end
  from (select coalesce(project_type, 'rebuild') t from unions where id = p_union) t
$function$;

-- 동의율 계산: 재건축·재개발·가로주택 부분은 지금 함수 그대로이고, 도시개발 부분만 앞에 더했습니다.
-- 도시개발(도시개발법 제13조 제3항): 토지면적 3분의 2 이상 토지 소유자 + 토지 소유자 총수 2분의 1 이상.
--   공유토지는 "공유 묶음"(대표 공유자 1명, 묶음 전원 동의서가 있어야 동의), 여러 필지는 "같은 사람 표시"로 1명(시행령 제31조, 제6조 제4항).
--   국공유지는 관리청을 명부에 한 줄로 넣고 면적을 적습니다. 관리청을 총수에 1명으로 넣는지는 확인 필요(도시개발 2장).
create or replace function public.consent_status(p_union uuid, p_kind text)
 returns table(ord integer, scope text, total numeric, agreed numeric, ratio numeric, need_pct numeric, need_more numeric, ok boolean, note text)
 language plpgsql
 stable
 set search_path to 'public'
as $function$
declare v_type text; r record; v_p numeric; v_l numeric; v_o numeric;
begin
  if not can_read(p_union) then return; end if;
  select project_type into v_type from unions where id = p_union;

  if v_type = 'urban' then
    if p_kind = 'committee' then
      ord := 1; scope := '도시개발조합에는 추진위원회 동의가 없습니다'; total := 0; agreed := 0; ratio := null; need_pct := null; need_more := 0; ok := true;
      note := '도시개발법에는 정비사업 추진위원회 같은 법정 단계가 없고, 토지 소유자 7명 이상이 정관을 만들어 조합설립 인가를 신청합니다(도시개발법 제13조 제1항, 도시개발 2장)'; return next; return;
    end if;
    select coalesce(max(value) filter (where key = 'urban_land_pct'), 66.67), coalesce(max(value) filter (where key = 'urban_owner_pct'), 50)
      into v_l, v_p from tax_params where union_id = p_union;
    ord := 1; scope := '토지면적 (' || (case when v_l = 66.67 then '3분의 2' else (case when v_l = trunc(v_l) then trunc(v_l)::text else regexp_replace(v_l::text, '0+$', '') end) || '%' end) || ')';
    select coalesce(sum(area), 0), coalesce(sum(area) filter (where yes), 0) into total, agreed from consent_people(p_union, p_kind);
    need_pct := v_l; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
    ok := total > 0 and (case when v_l = 66.67 then agreed * 3 >= total * 2 else agreed * 100 >= total * v_l end);
    need_more := greatest(case when v_l = 66.67 then total * 2 / 3 else total * v_l / 100 end - agreed, 0);
    note := '㎡. 국공유지 면적도 넣어 셉니다(시행령 제31조, 제6조 제4항 제1호). 66.67은 3분의 2로 계산'; return next;
    ord := 2; scope := '토지 소유자 총수 (' || (case when v_p = 50 then '2분의 1' else (case when v_p = trunc(v_p) then trunc(v_p)::text else regexp_replace(v_p::text, '0+$', '') end) || '%' end) || ')';
    select count(distinct person), count(distinct person) filter (where yes) into total, agreed from consent_people(p_union, p_kind);
    need_pct := v_p; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
    ok := total > 0 and agreed * 100 >= total * v_p; need_more := greatest(ceil(total * v_p / 100) - agreed, 0);
    note := '도시개발조합 설립(도시개발법 제13조 제3항). 2분의 1 "이상"이라 절반이면 충족. 공유토지는 공유 묶음 1명(대표 공유자), 여러 필지는 같은 사람 표시로 1명(시행령 제6조 제4항 제2호·제2호의2)'; return next;
    return;
  end if;

  if p_kind = 'committee' then
    ord := 1; scope := '토지등소유자 (과반수)';
    select count(distinct person), count(distinct person) filter (where yes) into total, agreed from consent_people(p_union, p_kind);
    need_pct := 50; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
    ok := total > 0 and agreed * 2 > total; need_more := greatest(floor(total / 2) + 1 - agreed, 0);
    note := '추진위원회 구성: 토지등소유자 과반수(도정법 제31조)'; return next; return;
  end if;

  -- 재건축·재개발의 조합설립 변경은 동의서가 아니라 총회에서 조합원 3분의 2 이상 찬성으로 정한다(도정법 제35조 제5항)
  if p_kind = 'est_change' and v_type is distinct from 'garo' then return; end if;

  if v_type = 'garo' then
    select coalesce(max(value) filter (where key = 'garo_consent_pct'), 75), coalesce(max(value) filter (where key = 'garo_land_pct'), 66.67),
           coalesce(max(value) filter (where key = 'garo_other_land_pct'), 50)
      into v_p, v_l, v_o from tax_params where union_id = p_union;
    ord := 1; scope := '토지등소유자 (' || (case when v_p = trunc(v_p) then trunc(v_p)::text else regexp_replace(v_p::text, '0+$', '') end) || '%)';
    select count(distinct person), count(distinct person) filter (where yes) into total, agreed from consent_people(p_union, p_kind);
    need_pct := v_p; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
    ok := total > 0 and agreed * 100 >= total * v_p; need_more := greatest(ceil(total * v_p / 100) - agreed, 0);
    note := '가로주택 조합설립(소규모주택정비법 제23조 제1항). 2026.2.27. 이후 인가 신청분 4분의 3, 그 전 신청분 10분의 8(설정에서 바꿈)'; return next;
    ord := 2; scope := '토지면적 (' || (case when v_l = trunc(v_l) then trunc(v_l)::text else regexp_replace(v_l::text, '0+$', '') end) || '%)';
    select coalesce(sum(area), 0), coalesce(sum(area) filter (where yes), 0) into total, agreed from consent_people(p_union, p_kind);
    need_pct := v_l; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
    ok := total > 0 and (case when v_l = 66.67 then agreed * 3 >= total * 2 else agreed * 100 >= total * v_l end); need_more := greatest(case when v_l = 66.67 then total * 2 / 3 else total * v_l / 100 end - agreed, 0); note := '㎡(66.67은 3분의 2로 계산)'; return next;
    ord := 3;
    for r in select dong, count(distinct person) t, count(distinct person) filter (where yes) a
             from consent_people(p_union, p_kind) where coalesce(dong, '') !~ '^(단독)?$' and not coalesce(welfare, false)
             group by dong order by dong loop
      scope := r.dong || ' 동 구분소유자 과반수'; total := r.t; agreed := r.a; need_pct := 50;
      ratio := case when r.t > 0 then round(r.a * 100.0 / r.t, 2) end;
      ok := r.a * 2 > r.t; need_more := greatest(floor(r.t / 2) + 1 - r.a, 0); note := '공동주택 동별 요건'; return next; ord := ord + 1;
    end loop;
    if exists (select 1 from consent_people(p_union, p_kind) where coalesce(dong, '') ~ '^(단독)?$' or coalesce(welfare, false)) then
      scope := '공동주택 외 건축물 토지면적 (' || (case when v_o = trunc(v_o) then trunc(v_o)::text else regexp_replace(v_o::text, '0+$', '') end) || '%)';
      select coalesce(sum(area), 0), coalesce(sum(area) filter (where yes), 0) into total, agreed
        from consent_people(p_union, p_kind) where coalesce(dong, '') ~ '^(단독)?$' or coalesce(welfare, false);
      need_pct := v_o; ratio := round(agreed * 100.0 / nullif(total, 0), 2);
      ok := total > 0 and agreed * 100 >= total * v_o; need_more := greatest(total * v_o / 100 - agreed, 0);
      note := '동이 비었거나 "단독"·상가로 적은 물건. 계산 방법 확인 필요(가로주택 3장)'; return next;
    end if;
    return;
  end if;

  if v_type = 'redevelop' then
    ord := 1; scope := '토지등소유자 (4분의 3)';
    select count(distinct person), count(distinct person) filter (where yes) into total, agreed from consent_people(p_union, p_kind);
    need_pct := 75; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
    ok := total > 0 and agreed * 4 >= total * 3; need_more := greatest(ceil(total * 0.75) - agreed, 0);
    note := '재개발 조합설립(도정법 제35조 제2항)'; return next;
    ord := 2; scope := '토지면적 (2분의 1)';
    select coalesce(sum(area), 0), coalesce(sum(area) filter (where yes), 0) into total, agreed from consent_people(p_union, p_kind);
    need_pct := 50; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
    ok := agreed * 2 >= total and total > 0; need_more := greatest(total * 0.5 - agreed, 0); note := '㎡'; return next;
    return;
  end if;

  ord := 1; scope := '주택단지 전체 구분소유자 (100분의 70)';
  select count(distinct person), count(distinct person) filter (where yes) into total, agreed from consent_people(p_union, p_kind) where cx;
  need_pct := 70; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
  ok := total > 0 and agreed * 10 >= total * 7; need_more := greatest(ceil(total * 0.7) - agreed, 0);
  note := '도정법 제35조 제3항(2025. 5. 1. 시행, 종전 4분의 3)'; return next;
  ord := 2; scope := '주택단지 토지면적 (100분의 70)';
  select coalesce(sum(area), 0), coalesce(sum(area) filter (where yes), 0) into total, agreed from consent_people(p_union, p_kind) where cx;
  need_pct := 70; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
  ok := agreed * 10 >= total * 7 and total > 0; need_more := greatest(total * 0.7 - agreed, 0); note := '㎡'; return next;
  ord := 3;
  for r in select dong, bool_or(welfare) w, count(distinct person) t, count(distinct person) filter (where yes) a
           from consent_people(p_union, p_kind) where cx group by dong order by dong loop
    scope := r.dong || (case when r.w then ' (복리시설 전체 1개 동)' else ' 동' end) || ' 과반수';
    total := r.t; agreed := r.a; need_pct := 50; ratio := case when r.t > 0 then round(r.a * 100.0 / r.t, 2) end;
    if r.t <= 5 then ok := true; need_more := 0; note := '구분소유자 5명 이하 동은 동별 요건 제외';
    else ok := r.a * 2 > r.t; need_more := greatest(floor(r.t / 2) + 1 - r.a, 0);
      note := case when r.w then '대통령령으로 정하는 복리시설은 3분의 1 이상(해당 여부 확인 필요)' else '' end; end if;
    return next; ord := ord + 1;
  end loop;
  if exists (select 1 from consent_people(p_union, p_kind) where not cx) then
    scope := '주택단지 밖 소유자 (4분의 3)';
    select count(distinct person), count(distinct person) filter (where yes) into total, agreed from consent_people(p_union, p_kind) where not cx;
    need_pct := 75; ratio := round(agreed * 100.0 / nullif(total, 0), 2); ok := total > 0 and agreed * 4 >= total * 3; need_more := greatest(ceil(total * 0.75) - agreed, 0);
    note := '도정법 제35조 제4항'; return next; ord := ord + 1;
    scope := '주택단지 밖 토지면적 (3분의 2)';
    select coalesce(sum(area), 0), coalesce(sum(area) filter (where yes), 0) into total, agreed from consent_people(p_union, p_kind) where not cx;
    need_pct := 66.67; ratio := round(agreed * 100.0 / nullif(total, 0), 2); ok := agreed * 3 >= total * 2 and total > 0; need_more := greatest(total * 2 / 3 - agreed, 0);
    note := '㎡'; return next;
  end if;
end $function$;

commit;
