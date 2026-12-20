-- 조합 통합관리 프로그램(Supabase 프로젝트 johap-test)에 가로주택정비사업 유형을 더합니다.
-- 2026-12-21 석제 세무사님 승인으로 johap-test에 적용했습니다(마이그레이션 garo_union_type). 주택조합 SQL을 먼저 적용한 뒤입니다.
-- 화면(docs/public/app/index.html)의 가로주택 선택지는 이 SQL을 적용한 뒤에 main에 합쳐야 합니다.
-- 주택조합 SQL(20261220_주택조합_유형.sql)과 어느 순서로 적용해도 됩니다. 사업 유형 목록에 둘 다 넣고,
-- 주택조합 계정 함수는 있을 때만 부릅니다.
--
-- 바꾸는 것: ① 사업 유형에 garo(가로주택정비사업) 허용
--            ② 가로주택용 계정 4개를 넣는 seed_accounts_garo
--            ③ init_union·refresh_chart가 가로주택이면 ②도 넣고, 동의율 기본값(75%·66.67%)을 설정값에 넣음
--            ④ consent_status에 가로주택 조합설립 동의율 계산을 더함(재건축·재개발 계산은 그대로)
-- 건드리지 않는 것: 추가분담금, 기존 계정·규칙, 이미 쓴 계정, 재건축·재개발 동의율
-- 근거: docs/garo/ 2·3·8·10·11장, research/2026-12-20-가로주택-자료대조/
-- 모든 숫자는 기본값입니다. 조합이 설정 화면에서 바꿀 수 있습니다(garo_consent_pct, garo_land_pct, garo_other_land_pct).

begin;

alter table public.unions drop constraint if exists unions_project_type_check;
alter table public.unions add constraint unions_project_type_check
  check (project_type = any (array['rebuild'::text, 'redevelop'::text, 'housing'::text, 'remodel'::text, 'garo'::text]));

create or replace function public.seed_accounts_garo(p_union uuid)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  insert into accounts(union_id, code, name, kind, budget_code, tax_tags, grp, sort)
  select p_union, c, n, k, nullif(b, ''), tag_default(c), g, s from (values
    ('107', '매도청구·현금청산 공탁금', 'asset', '사업비-각종보상비-손실보상비', '채권·대여금', 14),
    ('197', '개발부담금', 'asset', '사업비-각종부담금-기타부담금', '사업비', 46),
    ('407', '임대주택 매각수입(부속토지)', 'revenue', '분양금수입-일반분양금수입-임대및보금자리아파트', '수익', 73),
    ('839', '조합설립 전 미추인비용', 'expense', '', '운영비', 99)
  ) v(c, n, k, b, g, s)
  on conflict (union_id, code) do nothing;
  -- 공탁금은 토지(170)와 같은 꼬리표, 개발부담금은 부담금(190)과 같은 꼬리표가 기본값입니다(토지원가로 볼지 공통비로 볼지는 확인 필요, 7장·11장).
  update accounts a set tax_tags = tag_default('170') where a.union_id = p_union and a.code = '107'
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
  update accounts a set tax_tags = tag_default('190') where a.union_id = p_union and a.code = '197'
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
  update accounts a set tax_tags = tag_default('405') where a.union_id = p_union and a.code = '407'
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = a.code);
  -- 기존 405는 건축물분으로 이름만 바꿉니다(아직 쓰지 않은 경우).
  update accounts set name = '임대주택 매각수입(건축물)' where union_id = p_union and code = '405'
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = '405');
  insert into tax_params(union_id, key, value, note) values
    (p_union, 'garo_consent_pct', 75, '가로주택 조합설립 토지등소유자 동의율(2026.2.27. 이후 인가 신청분 4분의 3, 그 전 10분의 8)'),
    (p_union, 'garo_land_pct', 66.67, '가로주택 조합설립 토지면적 동의율(3분의 2)'),
    (p_union, 'garo_other_land_pct', 50, '공동주택 외 건축물 토지면적 동의율(2분의 1)')
  on conflict do nothing;
end $function$;

-- 다른 seed 함수처럼 안에서만 부름: 화면·외부에서 직접 부르지 못하게 함
revoke execute on function public.seed_accounts_garo(uuid) from public, anon, authenticated;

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
  return '완료';
end $function$;

-- 사업 유형을 화면에서 가로주택으로 바꿨을 때도 계정·기본값을 넣습니다.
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
end $function$;

-- 동의율 계산: 재건축·재개발 부분은 지금 함수 그대로이고, 가로주택 부분만 더했습니다.
-- 가로주택(소규모주택정비법 제23조 제1항): 토지등소유자 4분의 3 + 토지면적 3분의 2 + 공동주택 동별 구분소유자 과반수
--   + 공동주택 외 건축물은 그 토지면적 2분의 1 이상 토지소유자. 명부에서 동을 비우거나 "단독"으로 적은 물건을 공동주택 외 건축물로 봅니다.
--   공동주택 외 건축물 요건의 정확한 계산 방법(사람 수인지 면적인지)은 확인 필요라서 기본값은 면적 2분의 1로 두고 설정에서 바꿀 수 있습니다.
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

  if p_kind = 'committee' then
    ord := 1; scope := '토지등소유자 (과반수)';
    select count(distinct person), count(distinct person) filter (where yes) into total, agreed from consent_people(p_union, p_kind);
    need_pct := 50; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
    ok := total > 0 and agreed * 2 > total; need_more := greatest(floor(total / 2) + 1 - agreed, 0);
    note := '추진위원회 구성: 토지등소유자 과반수(도정법 제31조)'; return next; return;
  end if;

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
