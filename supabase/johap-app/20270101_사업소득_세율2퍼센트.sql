-- 사업소득 원천징수세율(v65): 2027.1.1. 이후 지급분부터 3% → 2%입니다(지방소득세를 더하면 3.3% → 2.2%).
-- 근거: 소득세법 제129조 제1항 제3호, 부칙(법률 제22151호, 2026.12.22.) 제16조. 2026년까지 지급한 것은 3% 그대로입니다.
-- 하나라도 어긋나면 아무것도 바뀌지 않습니다. 두 번 실행하면 "이미 적용되어 있습니다"라고 나오고 멈춥니다.
begin;
do $chk$ begin
  if to_regprocedure('public.biz_rate(date,text)') is not null then raise exception '이미 적용되어 있습니다. 다시 실행하지 않아도 됩니다.'; end if;
  if to_regprocedure('public.stage_set_first(uuid,integer)') is null then raise exception '자료이전_검토14차.sql을 먼저 적용해야 합니다.'; end if;
end $chk$;
set local check_function_bodies = off;

-- 지급일과 소득구분으로 세율을 정한다. 세율이 또 바뀌면 이 함수에 날짜 한 줄만 더한다.
create function public.biz_rate(p_date date, p_income text default null) returns numeric
language sql immutable set search_path to 'public' as $f$
  select case
    when coalesce(p_income, '') ~ '봉사료' then 5
    when p_date < date '2027-01-01' then 3
    -- 의료보건 용역, 보험모집, 방문판매, 음료품 배달은 2027년에도 3%다
    when coalesce(p_income, '') ~ '보험설계|보험모집|방문판매|방판|외판|음료|병의원|병원|의료|간호|안마' then 3
    else 2 end::numeric $f$;
revoke all on function public.biz_rate(date, text) from public, anon;
grant execute on function public.biz_rate(date, text) to authenticated, service_role;

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;

-- 원천세 목록: 취소한 지급은 처음 지급한 날의 세율로 되돌린다
select pg_temp.fx('withholding_list(uuid,date)', $o$l.credit, h.sg, h.jdate, p.name pname, p.kind pkind,$o$,
 $n$l.credit, h.sg, h.jdate, p.name pname, p.kind pkind,
      biz_rate(coalesce((select o.jdate from journal_headers o where o.id = h.reverses), h.jdate), (select y.income_kind from payees y where y.partner_id = l.partner_id and y.kind = 'biz' order by y.code limit 1)) brt,$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$when k = 'biz33' then 3 when$o$, $n$when k = 'biz33' then brt when$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$else '3%(지방 0.3%). 계속·반복해서$o$,
 $n$else coalesce(z.rate, x.rt)::float8 || '%(지방 ' || (coalesce(z.rate, x.rt) / 10)::float8 || '%). 2027년 1월 1일 지급분부터 2%이고 의료보건·보험모집·방문판매·음료배달은 3%입니다(소득세법 제129조). 계속·반복해서$n$);

-- 소득자료 올리기: 파일에 세율이 없으면 지급일로 정하고, 파일의 세율이 다르면 알린다
select pg_temp.fx('pay_import(uuid,text,jsonb,text)', $o$if p_kind = 'biz' then v_rate := coalesce((r.x->>'rate')::numeric, case when coalesce(r.x->>'income_kind', e.income_kind, '') ~ '봉사료' then 5 else 3 end); t7 := 'biz33';$o$,
 $n$if p_kind = 'biz' then
          v := biz_rate(g.d, coalesce(r.x->>'income_kind', e.income_kind)); v_rate := coalesce((r.x->>'rate')::numeric, v); t7 := 'biz33';
          if v_rate <> v then w := w || (e.name || ': 파일 세율 ' || v_rate::float8 || '%, 지급일 기준 세율 ' || v::float8 || '%'); end if;$n$);
select pg_temp.fx('legal_deadlines(uuid,date)', $o$용역비(3.3%)$o$, $n$개인 용역비(2.2%, 2026년 지급분은 3.3%)$n$);

do $cr$ declare r record; begin
  for r in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and position(chr(13) in p.prosrc) > 0 loop
    execute replace(pg_get_functiondef(r.oid), chr(13), '');
  end loop;
end $cr$;
notify pgrst, 'reload schema';
select '적용 끝: 함수 '||count(*)||'개(311개면 정상)' as 결과 from pg_proc where pronamespace='public'::regnamespace and prokind='f';
commit;
