-- 조합 통합관리 프로그램(Supabase 프로젝트 johap-test)에 주택조합 유형을 더합니다.
-- 2026-12-21 석제 세무사님 승인으로 johap-test에 적용했습니다(마이그레이션 housing_union_type, housing_seed_revoke_public).
-- 화면(docs/public/app/index.html)의 주택조합 선택지는 이 SQL을 적용한 뒤에 main에 합쳐야 합니다.
-- 바꾸는 것: ① 사업 유형에 housing(지역·직장주택조합), remodel(리모델링주택조합) 허용
--            ② 주택조합용 계정 9개를 넣는 seed_accounts_housing
--            ③ init_union·refresh_chart가 주택조합이면 ②도 넣게 함
-- 건드리지 않는 것: 추가분담금, 기존 계정·규칙, 이미 쓴 계정
-- 계정 분류는 공식 기준이 없어 기본값입니다(조합이 이름·분류를 바꿀 수 있음). 근거: docs/housing/ 3·5·6·13장.

begin;

alter table public.unions drop constraint if exists unions_project_type_check;
alter table public.unions add constraint unions_project_type_check
  check (project_type = any (array['rebuild'::text, 'redevelop'::text, 'housing'::text, 'remodel'::text]));

create or replace function public.seed_accounts_housing(p_union uuid)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  insert into accounts(union_id, code, name, kind, budget_code, tax_tags, grp, sort)
  select p_union, c, n, k, nullif(b, ''), tag_default(c), g, s from (values
    ('106', '토지 계약금(매입 진행 중)', 'asset', '', '채권·대여금', 13),
    ('107', '매도청구 공탁금', 'asset', '', '채권·대여금', 14),
    ('138', '가입비등 예치금(예치기관)', 'asset', '', '채권·대여금', 18),
    ('139', '신탁계좌 예금(자금관리 대리사무)', 'asset', '', '채권·대여금', 19),
    ('198', '업무대행비', 'asset', '사업비-외주용역비-기타외주용역비', '사업비', 47),
    ('199', '조합원 모집·분양대행 수수료', 'asset', '사업비-외주용역비-기타외주용역비', '사업비', 48),
    ('270', '가입비 예수금(청약 철회 기간)', 'liability', '', '부채', 65),
    ('271', '청약 철회 반환 미지급금', 'liability', '', '부채', 66),
    ('272', '탈퇴·제명 환급 미지급금', 'liability', '', '부채', 67)
  ) v(c, n, k, b, g, s)
  on conflict (union_id, code) do nothing;
  -- 업무대행비는 정비사업전문관리용역비(183)와 같은 꼬리표, 모집·분양대행 수수료는 판매비 성격이라 검토 꼬리표
  update accounts a set tax_tags = tag_default('183') where a.union_id = p_union and a.code = '198'
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
  update accounts a set tax_tags = tag_default('185') where a.union_id = p_union and a.code = '199'
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
end $function$;

-- 다른 seed 함수처럼 안에서만 부름: 화면·외부에서 직접 부르지 못하게 함
revoke execute on function public.seed_accounts_housing(uuid) from public, anon, authenticated;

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
  if p_type in ('housing', 'remodel') then perform seed_accounts_housing(p_union); end if;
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
  return '완료';
end $function$;

commit;
