-- 조합 통합관리 프로그램(Supabase 프로젝트 johap-test)에 리모델링주택조합 전용 계정과 통장 자동 분류 규칙을 더합니다.
-- 2026-12-23 석제 세무사님 승인으로 johap-test에 적용했습니다(마이그레이션 remodel_accounts).
-- 주택조합 SQL(20261220)과 가로주택 SQL(20261221_가로주택)이 적용된 상태를 기준으로 썼습니다.
-- init_union·refresh_chart·set_project_type은 가로주택 SQL의 정의를 그대로 옮기고 리모델링 줄만 더했습니다.
--
-- 바꾸는 것: ① 리모델링 계정 6개를 넣는 seed_accounts_remodel(안에서만 부름, 실행 권한 막음)
--            ② 통장 적요로 고르는 기본 규칙 2개(안전성 검토 → 187, 공탁 → 141)
--            ③ init_union·refresh_chart·set_project_type이 remodel이면 ①②도 넣음(주택조합 계정은 지금처럼 넣음)
-- 건드리지 않는 것: 추가분담금, 기존 계정·규칙, 이미 쓴 계정(분개가 있는 계정의 꼬리표는 바꾸지 않음),
--                   재건축·재개발·주택조합·가로주택 동작, 동의율 계산(consent_status)
-- 근거: docs/remodel/ 8·11·12장 "회계" 절. 계정 분류는 공식 기준이 없어 기본값입니다(조합이 이름·분류를 바꿀 수 있음).
--
-- 적용 전 확인(코드가 이미 다른 이름으로 쓰이는지): 줄이 나오면 그 계정은 건너뜁니다(같은 코드·같은 이름이면 넣지 않음).
--   select union_id, code, name from accounts where code in ('140','141','160','161','162','273');
-- 2026-12-23 적용 전 확인: johap-test 계정·seed 함수 어디에도 이 번호가 없음. 처음 초안의 175·176·178·184는 이미 다른 계정이라 바꿈.
-- posting_rules의 열(priority, match_text, direction, account_code, note, builtin, partner_id)은 화면 코드에서 읽은 것입니다.

begin;

create or replace function public.seed_accounts_remodel(p_union uuid)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  -- 사업비 169~197번은 이미 다 쓰여 있어(175 정비기반시설공사비, 184 도시설계·정비계획용역비 등) 비어 있는 번호를 씀.
  -- 안전진단·안전성 검토비는 기존 187(안전진단·영향평가비)을 그대로 씀.
  -- 같은 코드나 같은 이름의 계정이 이미 있으면 넣지 않음
  insert into accounts(union_id, code, name, kind, budget_code, tax_tags, grp, sort)
  select p_union, v.c, v.n, v.k, nullif(v.b, ''), tag_default(v.c), v.g, v.s from (values
    ('160', '공사원가-증축분(늘어난 면적)', 'asset', '', '사업비', 20),    -- 취득세 2.8% 과세표준 (12장)
    ('161', '공사원가-개수분(면적 증가 없음)', 'asset', '', '사업비', 21), -- 취득세 2% 과세표준 (12장)
    ('162', '공사원가-공통분(결산 때 배부)', 'asset', '', '사업비', 22),   -- 면적 비율로 160·161에 배부 (11장 3-2)
    ('140', '매도청구 주택', 'asset', '', '재고자산', 15),                  -- 일반분양·재배정 대상 (8장)
    ('141', '매도청구 공탁금', 'asset', '', '채권·대여금', 16),             -- 대금 공탁 (8장). 107은 기존 예금 계정이라 따로 둠
    ('273', '세대별 취득세 미지급금(조합 대리 신고)', 'liability', '', '부채', 68) -- 조합이 조합원 취득세를 대신 낼 때 (11장)
  ) v(c, n, k, b, g, s)
  where not exists (select 1 from accounts a where a.union_id = p_union and (a.code = v.c or a.name = v.n));

  -- 공사원가 세 계정은 "공사비(건축시설)"(169), 공탁금은 토지(170)와 같은 꼬리표에서 시작(분개가 아직 없을 때만)
  update accounts a set tax_tags = tag_default('169') where a.union_id = p_union and a.code in ('160', '161', '162')
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
  update accounts a set tax_tags = tag_default('170') where a.union_id = p_union and a.code = '141'
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);

  -- 통장 적요 자동 분류 기본 규칙(정규식, 같은 낱말 규칙이 있으면 넣지 않음). "안전진단"은 기본 규칙 72번이 이미 187로 보냄
  insert into posting_rules(union_id, priority, match_text, direction, account_code, note, builtin)
  select p_union, v.p, v.m, v.d, v.a, v.note, true from (values
    (73, '안전성 ?검토|구조안전성', 'out', '187', '리모델링 수직증축 안전성 검토비(6장)'),
    (79, '공탁', 'out', '141', '매도청구 대금 공탁(8장). 소유권 이전이 확정되면 140 매도청구 주택으로 대체')
  ) v(p, m, d, a, note)
  where exists (select 1 from accounts a where a.union_id = p_union and a.code = v.a)
    and not exists (select 1 from posting_rules r where r.union_id = p_union and r.partner_id is null and r.match_text = v.m);
end $function$;

-- 다른 seed 함수처럼 안에서만 부름: 화면·외부에서 직접 부르지 못하게 함
revoke execute on function public.seed_accounts_remodel(uuid) from public, anon, authenticated;

create or replace function public.init_union(p_union uuid, p_type text, p_spec boolean, p_est date, p_ct text)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if my_role(p_union) is distinct from 'tax' then raise exception '재무책임자만 할 수 있습니다.'; end if;
  update unions set project_type = coalesce(p_type, project_type), speculative_zone = coalesce(p_spec, false), est_date = p_est,
    contractor_timing = coalesce(p_ct, contractor_timing) where id = p_union;
  insert into tax_params(union_id, key, value, note) values (p_union, 'acq_rate_pct', 3.16, '기본값'), (p_union, 'sale_rate_pct', 100, '기본값')
    on conflict do nothing;
  if p_type in ('housing', 'remodel') and to_regprocedure('public.seed_accounts_housing(uuid)') is not null then
    execute 'select public.seed_accounts_housing($1)' using p_union;
  end if;
  if p_type = 'garo' then perform seed_accounts_garo(p_union); end if;
  if p_type = 'remodel' then perform seed_accounts_remodel(p_union); end if;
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
  perform seed_rules(p_union);
  perform seed_card_rules(p_union);
  -- seed_rules 뒤에 넣어야 기본 규칙과 겹치지 않음. 공사원가 계정 꼬리표도 위의 일괄 갱신 뒤에 맞춤
  if v_type = 'remodel' then perform seed_accounts_remodel(p_union); end if;
  return '완료';
end $function$;

-- 사업 유형을 화면에서 리모델링으로 바꿨을 때도 계정·규칙을 넣습니다(가로주택 줄은 그대로).
create or replace function public.set_project_type(p_union uuid, p_v text)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if my_role(p_union) is distinct from 'tax' and my_role(p_union) is distinct from 'chair' then raise exception '조합장·재무책임자만 바꿀 수 있습니다.'; end if;
  update unions set project_type = p_v where id = p_union;
  if p_v = 'garo' then perform seed_accounts_garo(p_union); end if;
  if p_v = 'remodel' then
    if to_regprocedure('public.seed_accounts_housing(uuid)') is not null then
      execute 'select public.seed_accounts_housing($1)' using p_union;
    end if;
    perform seed_accounts_remodel(p_union);
  end if;
end $function$;

commit;
