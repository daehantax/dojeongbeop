-- 검토 14차: 사업 중간에 프로그램을 들여온 조합의 자료 이전, 경기 표준 예산과목, 손실보상비 세목 고치기입니다.
-- 하나라도 어긋나면 아무것도 바뀌지 않습니다. 두 번 실행하면 "이미 적용되어 있습니다"라고 나오고 멈춥니다.
begin;
do $chk$ begin
  if to_regprocedure('public.stage_set_first(uuid,integer)') is not null then raise exception '이미 적용되어 있습니다. 다시 실행하지 않아도 됩니다.'; end if;
  if to_regprocedure('public._vat_split(uuid)') is null then raise exception '검토8-13차_한번에.sql을 먼저 적용해야 합니다.'; end if;
end $chk$;

-- 검토 14차 고치기(v64): 사업 중간에 프로그램을 들여온 조합
set local check_function_bodies = off;
alter table stages add column if not exists first_n int not null default 1;
do $d$ begin
  if not exists (select 1 from pg_constraint where conname = 'stages_first_n_check') then
    alter table stages add constraint stages_first_n_check check (first_n between 1 and 99); end if;
end $d$;

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
select pg_temp.fx('budget_item_catalog(text)', $o$  from al order by ord, n$o$, $n$  from al
  -- 서울 시스템에만 있는 과목이다. 경기 별지 제10호·제11호의 표준항목에는 없다
  where p_region is distinct from 'gyeonggi' or coalesce(mok, hang) not in ('기타조사측량비', '기타설계감리비', '기타각종보상비', '기타제세·공과금', '기타 금융비용', '기타상가사업비',
                                                                             '기타일반운영비', '세금과공과금', '기타제세공과금', '기타상가운영비')
  order by ord, n$n$);
select pg_temp.fx('cash_std(uuid,date,date)', $o$ll then substr(i.code, length(i.parent_code) + 2) end, c.$o$, $n$ll then case when i.code like i.parent_code || '-%' then substr(i.code, length(i.parent_code) + 2) else regexp_replace(i.code, '^.*-', '') end end, c.$n$);
select pg_temp.fx('comp_pay(uuid,date,text)', $o$ 0 then a.budget_code end, ca$o$, $n$ 0 then case when a.code = '179' then '사업비-각종보상비-손실보상비-' || case c.kind when 'business' then '영업손실보상' else '기타손실보상' end else a.budget_code end end, ca$n$);
select pg_temp.fx('fiscal_periods(uuid)', $o$  select seq, kind, (row_number() over (partition by seq order by yr))::int,
         stage_label(kind) || ' 제' || row_number() over (partition by seq order by yr) || '기',$o$, $n$  select seq, kind, (row_number() over (partition by seq order by yr))::int + first_n - 1,
         stage_label(kind) || ' 제' || (row_number() over (partition by seq order by yr) + first_n - 1) || '기',$n$);
select pg_temp.fx('fiscal_periods(uuid)', $o$end_on, g::int y$o$, $n$end_on, s.first_n, g::int y$n$);
select pg_temp.fx('sale_recon(uuid,date)', $o$  select 2, '일반분양·상가·보류지 수납', coalesce((select sum(paid) from l where seg in ('general', 'general_store', 'reserve', 'rental')), 0), bk.g + rf.g,
         coalesce((select sum(paid) from l where seg in ('general', 'general_store', 'reserve', 'rental')), 0) - bk.g - rf.g,
         '장부는 예금이 들어온 전표의 일반분양 선수금(263)과 부가세예수금(255)에서 환불 전표를 뺀 금액입니다' from bk, rf$o$, $n$  select 2, '일반분양·상가·보류지 수납', coalesce((select sum(paid) from l where seg in ('general', 'general_store', 'reserve', 'rental')), 0), bk.g + rf.g + o2.g,
         coalesce((select sum(paid) from l where seg in ('general', 'general_store', 'reserve', 'rental')), 0) - bk.g - rf.g - o2.g,
         '장부는 예금이 들어온 전표의 일반분양 선수금(263)과 부가세예수금(255)에서 환불 전표를 뺀 금액입니다' || case when o2.g <> 0 then '. 기초 금액 ' || to_char(o2.g, 'FM999,999,999,999,999') || '원을 더했습니다' else '' end from bk, rf, o2$n$);
select pg_temp.fx('sale_recon(uuid,date)', $o$  select 1, '조합원 분담금 수납(아파트·상가)', coalesce((select sum(paid) from l where seg in ('member', 'member_store')), 0), bk.m,
         coalesce((select sum(paid) from l where seg in ('member', 'member_store')), 0) - bk.m,
         '장부는 예금이 들어온 전표의 조합원 분양선수금(259·268) 금액입니다' from bk$o$, $n$  select 1, '조합원 분담금 수납(아파트·상가)', coalesce((select sum(paid) from l where seg in ('member', 'member_store')), 0), bk.m + o2.m0 - o2.r,
         coalesce((select sum(paid) from l where seg in ('member', 'member_store')), 0) - bk.m - o2.m0 + o2.r,
         '장부는 예금이 들어온 전표의 조합원 분양선수금(259·268) 금액입니다' || case when o2.m0 <> 0 then '. 기초 금액 ' || to_char(o2.m0, 'FM999,999,999,999,999') || '원에서 권리가액 ' || to_char(o2.r, 'FM999,999,999,999,990') || '원을 뺀 금액을 더했습니다' else '' end from bk, o2$n$);
select pg_temp.fx('sale_recon(uuid,date)', $o$         from journal_lines jl join cash on cash.id = jl.header_id where jl.union_id = p_union),$o$, $n$         from journal_lines jl join cash on cash.id = jl.header_id where jl.union_id = p_union),
  -- 프로그램을 들여오기 전에 받은 돈은 직접 넣은 기초 금액에 들어 있다. 조합원 쪽은 권리가액(종전자산과 짝)을 빼고 본다
  op as (select coalesce(sum(jl.credit - jl.debit) filter (where jl.account_code in ('259', '268')), 0) m0,
                coalesce(sum(jl.debit - jl.credit) filter (where jl.account_code = '170'), 0) land,
                coalesce(sum(jl.credit - jl.debit) filter (where jl.account_code = '263'), 0) g
         from journal_lines jl join journal_headers h on h.id = jl.header_id and h.status in ('approved', show_draft()) and h.source = 'opening_manual' and h.jdate <= p_to and h.reverses is null and _hdr_live(h.id)
         where jl.union_id = p_union),
  rv as (select coalesce(sum(rights_value) filter (where seg in ('member', 'member_store') and status = 'normal'), 0) v from l),
  o2 as (select op.g, op.m0, least(rv.v, greatest(op.land, 0), greatest(op.m0, 0)) r from op, rv),$n$);
select pg_temp.fx('seed_budget_items(uuid)', $o$  get diagnostics n = row_count;$o$, $n$  get diagnostics n = row_count;
  -- 경기: 표준항목에 없는데 쓰고 있는 과목은 "기타 사업비", "기타운영비" 아래 세부 과목으로 둔다
  if rg = 'gyeonggi' then
    update budget_items b set parent_code = case b.kind when 'project' then '사업비-기타사업비-기타 사업비' else '운영비-기타운영비' end
    where b.union_id = p_union and not b.is_standard and b.parent_code is null and b.kind in ('project', 'operating')
      and exists (select 1 from budget_item_catalog('seoul') c where c.code = b.code);
  end if;$n$);
select pg_temp.fx('seed_budget_items(uuid)', $o$= true, sort = e$o$, $n$= true, parent_code = null, sort = e$n$);
CREATE OR REPLACE FUNCTION public.stage_set_first(p_stage uuid, p_n integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s stages;
begin
  select * into s from stages where id = p_stage;
  if s.id is null or my_role(s.union_id) is distinct from 'tax' then raise exception '시작 기수는 재무책임자만 정합니다.'; end if;
  if s.seq <> 1 then raise exception '시작 기수는 프로그램에서 처음 쓰기 시작한 단계에만 넣습니다.'; end if;
  if p_n is null or p_n not between 1 and 99 then raise exception '시작 기수는 1에서 99 사이의 숫자로 넣습니다.'; end if;
  update stages set first_n = p_n where id = s.id;
  perform log_access(s.union_id, 'stages', s.id::text, 'first_n', '시작 기수 ' || p_n);
end $function$
;
revoke all on function public.stage_set_first(uuid, int) from public, anon;
grant execute on function public.stage_set_first(uuid, int) to authenticated, service_role;

-- 경기 조합이 있으면 예산과목을 새 표준항목으로 맞춘다
do $gg$ begin perform seed_budget_items(id) from unions where region = 'gyeonggi'; end $gg$;

-- 새로 만든 함수에 남은 윈도우 줄바꿈 글자를 지운다
do $cr$ declare r record; begin
  for r in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and position(chr(13) in p.prosrc) > 0 loop
    execute replace(pg_get_functiondef(r.oid), chr(13), '');
  end loop;
end $cr$;
notify pgrst, 'reload schema';
select '적용 끝: 함수 '||count(*)||'개(310개면 정상)' as 결과 from pg_proc where pronamespace='public'::regnamespace and prokind='f';
commit;
