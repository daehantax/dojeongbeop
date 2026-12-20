-- 조합 통합관리 프로그램(Supabase 프로젝트 johap-test)에 리모델링주택조합 전용 계정과 통장 자동 분류 규칙을 더합니다.
-- 아직 적용하지 않았습니다. 석제 세무사님 승인 뒤 SQL 편집기나 마이그레이션으로 한 번 실행합니다.
-- 먼저 20261220_주택조합_유형.sql(사업 유형 remodel 허용, seed_accounts_housing)을 적용한 뒤에 실행합니다.
--
-- 바꾸는 것: ① 리모델링 계정 6개를 넣는 seed_accounts_remodel
--            ② 통장 적요로 고르는 기본 규칙 3개(안전진단, 안전성 검토, 공탁)
--            ③ init_union·refresh_chart가 remodel이면 ①②도 넣게 함(주택조합 계정은 그대로 넣음)
-- 건드리지 않는 것: 추가분담금, 기존 계정·규칙, 이미 쓴 계정(분개가 있는 계정의 꼬리표는 바꾸지 않음)
-- 근거: docs/remodel/ 8·11·12장 "회계" 절. 계정 분류는 공식 기준이 없어 기본값입니다(조합이 이름·분류를 바꿀 수 있음).
--
-- 적용 전 확인(코드가 이미 쓰이는지): 아래가 0줄이어야 합니다. 줄이 나오면 코드를 바꿔서 적용합니다.
--   select union_id, code, name from accounts where code in ('140','175','176','178','184','273');
-- posting_rules의 열(priority, match_text, direction, account_code, note, builtin)은 화면 코드에서 읽은 것입니다.
-- 테이블에 이 밖의 필수 열이 있으면 ② 부분을 맞춰 고칩니다.

begin;

create or replace function public.seed_accounts_remodel(p_union uuid)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  -- 같은 코드나 같은 이름의 계정이 이미 있으면 넣지 않음
  insert into accounts(union_id, code, name, kind, budget_code, tax_tags, grp, sort)
  select p_union, v.c, v.n, v.k, nullif(v.b, ''), '{}'::jsonb, v.g, v.s from (values
    ('175', '공사원가-증축분(늘어난 면적)', 'asset', '', '사업비', 20),    -- 취득세 2.8% 과세표준 (12장)
    ('176', '공사원가-개수분(면적 증가 없음)', 'asset', '', '사업비', 21), -- 취득세 2% 과세표준 (12장)
    ('178', '공사원가-공통분(결산 때 배부)', 'asset', '', '사업비', 22),   -- 면적 비율로 175·176에 배부 (11장 3-2)
    ('184', '안전진단비·안전성 검토비', 'asset', '', '사업비', 23),         -- 공통분 성격, 과표 포함 여부 해석 없음 (11장)
    ('140', '매도청구 주택', 'asset', '', '재고자산', 15),                  -- 일반분양·재배정 대상 (8장)
    ('273', '세대별 취득세 미지급금(조합 대리 신고)', 'liability', '', '부채', 68) -- 조합이 조합원 취득세를 대신 낼 때 (11장)
  ) v(c, n, k, b, g, s)
  where not exists (select 1 from accounts a where a.union_id = p_union and (a.code = v.c or a.name = v.n));

  -- 공사원가 세 계정은 "공사 기성 시공사"(169)와 같은 꼬리표에서 시작(분개가 아직 없을 때만)
  update accounts a set tax_tags = tag_default('169') where a.union_id = p_union and a.code in ('175', '176', '178', '184')
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);

  -- 통장 적요 자동 분류 기본 규칙(같은 낱말 규칙이 있으면 넣지 않음)
  insert into posting_rules(union_id, priority, match_text, direction, account_code, note, builtin)
  select p_union, v.p, v.m, v.d, v.a, v.note, true from (values
    (510, '안전진단', 'out', '184', '리모델링 1·2차 안전진단비(4·9장)'),
    (511, '안전성검토', 'out', '184', '수직증축 안전성 검토비(6장)'),
    (512, '공탁', 'out', '107', '매도청구 대금 공탁(8장). 소유권 이전이 확정되면 140 매도청구 주택으로 대체')
  ) v(p, m, d, a, note)
  where exists (select 1 from accounts a where a.union_id = p_union and a.code = v.a)
    and not exists (select 1 from posting_rules r where r.union_id = p_union and r.partner_id is null and r.match_text = v.m);
end $function$;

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
  -- 리모델링: 늘어난 면적 3.16%(acq_rate_pct)에 더해 개수분 2.2%를 따로 둠(국민주택규모 이하는 2.96%·2.0%, 12장)
  if p_type = 'remodel' then
    insert into tax_params(union_id, key, value, note) values (p_union, 'acq_rate_repair_pct', 2.2, '기본값: 리모델링 개수분(국민주택규모 이하 2.0)')
      on conflict do nothing;
  end if;
  if p_type in ('housing', 'remodel') then perform seed_accounts_housing(p_union); end if;
  if p_type = 'remodel' then perform seed_accounts_remodel(p_union); end if;
end $function$;

create or replace function public.refresh_chart(p_union uuid)
 returns text
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if my_role(p_union) is distinct from 'tax' then raise exception '재무책임자만 할 수 있습니다.'; end if;
  perform seed_accounts(p_union);
  perform seed_accounts_more(p_union);
  update accounts a set tax_tags = tag_default(a.code) where a.union_id = p_union
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
  if (select project_type from unions where id = p_union) in ('housing', 'remodel') then perform seed_accounts_housing(p_union); end if;
  perform seed_rules(p_union);
  perform seed_card_rules(p_union);
  -- seed_rules 뒤에 넣어야 기본 규칙과 겹치지 않음
  if (select project_type from unions where id = p_union) = 'remodel' then perform seed_accounts_remodel(p_union); end if;
  return '완료';
end $function$;

commit;
