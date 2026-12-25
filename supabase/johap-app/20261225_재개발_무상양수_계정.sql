-- 재개발: 무상양수한 폐지 정비기반시설은 총액으로 처리(170 토지 / 907 자산수증이익)
-- 신설 시설 공사비(175)는 기말 원가 인식·원가 대체에서 분양원가로 가므로 전표를 따로 만들지 않는다.
create or replace function public.seed_accounts_redevelop(p_union uuid)
returns void language plpgsql security definer set search_path to 'public' as $function$
begin
  insert into accounts(union_id, code, name, kind, budget_code, tax_tags, grp, sort)
  select p_union, '141', '수용보상금 공탁금', 'asset', '사업비-각종보상비-손실보상비', tag_default('170'), '채권·대여금', 16
  where not exists (select 1 from accounts a where a.union_id = p_union and a.code = '141');
  insert into accounts(union_id, code, name, kind, budget_code, tax_tags, grp, sort)
  select p_union, '907', '자산수증이익(폐지 기반시설 무상양수)', 'revenue', null, tag_default('907'), '수익', 78
  where not exists (select 1 from accounts a where a.union_id = p_union and a.code = '907');
end $function$;
revoke all on function public.seed_accounts_redevelop(uuid) from public, anon, authenticated;
