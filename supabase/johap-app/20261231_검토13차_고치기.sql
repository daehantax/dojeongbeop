set local check_function_bodies = off;
-- v63 취득세 화면이 구분경리 면적 비율을 쓴다(없으면 가액 비율, 그것도 없으면 세무 설정값)
-- 감사 역할은 예산과목 표를 다시 채울 수 없다(보기만)

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
select pg_temp.fx('acquisition_tax(uuid)', $o$note := '조합원분 건축물은 조합원이 원시취득(지방세법 제7조 제8항)'; return$o$, $n$note := v_src || '. ' || case v_type when 'redevelop' then '조합원분 건축물은 소유자가 원시취득(지방세법 제7조 제16항)' when 'garo' then '조합원분 건축물의 취득자는 관할 구청에 확인이 필요합니다' else '조합원분 건축물은 조합원이 취득(지방세법 제7조 제8항)' end; return$n$);
select pg_temp.fx('acquisition_tax(uuid)', $o$  v_gp := tparam(p_union, 'general_pct', 0); v_rate := tparam(p_union, 'acq_rate_pct', 3.16);$o$, $n$  select completion_date, project_type into v_done, v_type from unions where id = p_union;
  -- 취득하는 것은 건물 면적이므로 면적 비율을 먼저 쓴다. 준공일이 있으면 그날 쓰던 비율
  select * into sr from seg_ratio(p_union, coalesce(v_done, current_date));
  if sr.ga + sr.ma + sr.sa > 0 then
    v_gp := round(sr.ga * 100 / (sr.ga + sr.ma + sr.sa), 2); v_src := '구분경리 면적 비율(' || sr.start_on || '부터)';
  elsif sr.gm + sr.mm + sr.sm > 0 then
    v_gp := round(sr.gm * 100 / (sr.gm + sr.mm + sr.sm), 2); v_src := '구분경리 가액 비율(' || sr.start_on || '부터). 면적을 넣으면 면적 비율을 씁니다';
  else
    v_gp := tparam(p_union, 'general_pct', 0); v_src := '구분경리 비율이 없어 세무 설정값을 썼습니다';
  end if;
  v_rate := tparam(p_union, 'acq_rate_pct', 3.16);$n$);
select pg_temp.fx('acquisition_tax(uuid)', $o$ue date;$o$, $n$ue date; v_done date; v_type text; v_src text; sr record;$n$);
select pg_temp.fx('seed_budget_items(uuid)', $o$ull and my_role(p_union) is null then ra$o$, $n$ull and coalesce(my_role(p_union), '') not in ('tax', 'staff', 'chair') then ra$n$);
