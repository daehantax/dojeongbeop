-- 주택조합 계정 번호 고치기 (2026-12-25 석제 세무사님 승인으로 johap-test에 적용, 마이그레이션 housing_account_codes)
-- 까닭: 표준 계정표(seed_accounts)가 106·107·198·199를 이미 씀
--   106 보통예금(분양금), 107 보통예금(그 밖의 용도), 198·199 분양원가 대체액
--   그래서 20261220 SQL의 주택조합 계정 9개 중 4개(106 토지 계약금, 107 매도청구 공탁금,
--   198 업무대행비, 199 조합원 모집·분양대행 수수료)가 "이미 있음"으로 건너뛰어져 생기지 않았음.
-- 바꾸는 번호:
--   106 토지 계약금                → 142
--   107 매도청구 공탁금            → 141 (리모델링 계정표의 141 매도청구 공탁금과 같은 계정을 함께 씀)
--   198 업무대행비                 → 163
--   199 조합원 모집·분양대행 수수료 → 164
--   138·139·270·271·272는 그대로
-- 2026-12-25 기준 johap-test에는 주택조합·리모델링 유형 조합이 없어, 이미 잘못 들어간 계정은 없음.

create or replace function public.seed_accounts_housing(p_union uuid)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  -- 같은 코드나 같은 이름의 계정이 이미 있으면 넣지 않음(리모델링 계정표와 함께 돌아도 겹치지 않게)
  insert into accounts(union_id, code, name, kind, budget_code, tax_tags, grp, sort)
  select p_union, v.c, v.n, v.k, nullif(v.b, ''), tag_default(v.c), v.g, v.s from (values
    ('142', '토지 계약금(매입 진행 중)', 'asset', '', '채권·대여금', 13),
    ('141', '매도청구 공탁금', 'asset', '', '채권·대여금', 16),
    ('138', '가입비등 예치금(예치기관)', 'asset', '', '채권·대여금', 18),
    ('139', '신탁계좌 예금(자금관리 대리사무)', 'asset', '', '채권·대여금', 19),
    ('163', '업무대행비', 'asset', '사업비-외주용역비-기타외주용역비', '사업비', 47),
    ('164', '조합원 모집·분양대행 수수료', 'asset', '사업비-외주용역비-기타외주용역비', '사업비', 48),
    ('270', '가입비 예수금(청약 철회 기간)', 'liability', '', '부채', 65),
    ('271', '청약 철회 반환 미지급금', 'liability', '', '부채', 66),
    ('272', '탈퇴·제명 환급 미지급금', 'liability', '', '부채', 67)
  ) v(c, n, k, b, g, s)
  where not exists (select 1 from accounts a where a.union_id = p_union and (a.code = v.c or a.name = v.n));
  -- 꼬리표: 업무대행비는 정비사업전문관리용역비(183)와 같게, 모집·분양대행 수수료는 검토 꼬리표(185),
  -- 공탁금은 리모델링 쪽과 같게 토지(170)
  update accounts a set tax_tags = tag_default('183') where a.union_id = p_union and a.code = '163'
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
  update accounts a set tax_tags = tag_default('185') where a.union_id = p_union and a.code = '164'
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
  update accounts a set tax_tags = tag_default('170') where a.union_id = p_union and a.code = '141'
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
end $function$;

revoke execute on function public.seed_accounts_housing(uuid) from public, anon, authenticated;
