-- 조합 설정 "법인 구분": 비영리(기본) / 영리
-- 비영리: 일반분양분만 법인세 과세(지금까지와 같은 계산)
-- 영리: 조합원분 수익·원가도 과세 계산에 넣고, 운영비 등 기간비용은 전액 손금
alter table public.unions add column if not exists corp_kind text not null default 'nonprofit';
alter table public.unions add constraint unions_corp_kind_check check (corp_kind in ('nonprofit', 'profit'));

create or replace function public.set_corp_kind(p_union uuid, p_v text) returns void
language plpgsql security definer set search_path to 'public' as $f$
begin
  if my_role(p_union) is distinct from 'tax' then raise exception '재무책임자만 바꿀 수 있습니다.'; end if;
  if p_v is null or p_v not in ('nonprofit', 'profit') then raise exception '비영리와 영리 중에서 고릅니다.'; end if;
  update unions set corp_kind = p_v where id = p_union;
end $f$;
revoke execute on function public.set_corp_kind(uuid, text) from public, anon;
grant execute on function public.set_corp_kind(uuid, text) to authenticated, service_role;

-- progress_tax(법인세 추정)에 영리 계산을 더한다. 바꿀 글자가 정확히 한 번 있을 때만 고친다.
do $m$
declare d text := pg_get_functiondef('public.progress_tax(uuid,integer)'::regprocedure); a text[]; r text[][] := array[
  ['v_lp uuid;', 'v_lp uuid; v_profit boolean := false; j1 jsonb; j0 jsonb; v_mrev numeric := 0; v_mcost numeric := 0; v_pgp numeric;'],
  ['v_inc := v_rev_cur - v_cost_cur - round(v_period * v_gp / 100);', $n$select corp_kind = 'profit' into v_profit from unions where id = p_union;
  v_pgp := case when v_profit then 100 else v_gp end;
  if v_profit then
    -- 조합원분: 결산(수익·원가 인식)과 같은 납입기일 도래 비율로, 올해 말 누계에서 작년 말 누계를 뺀다
    j1 := progress_calc_j(p_union, make_date(p_year, 12, 31)); j0 := progress_calc_j(p_union, make_date(p_year - 1, 12, 31));
    v_mrev := (j1->'cum'->>'rev_m_apt')::numeric + (j1->'cum'->>'rev_m_store')::numeric - (j0->'cum'->>'rev_m_apt')::numeric - (j0->'cum'->>'rev_m_store')::numeric;
    v_mcost := (j1->'cum'->>'cost_m')::numeric + (j1->'cum'->>'cost_s')::numeric - (j0->'cum'->>'cost_m')::numeric - (j0->'cum'->>'cost_s')::numeric;
  end if;
  v_inc := v_rev_cur - v_cost_cur + v_mrev - v_mcost - round(v_period * v_pgp / 100);$n$],
  ['ord := 7; item := ''당기 손금: 운영비 등 기간비용 × 일반분양 비율''; amount := round(v_period * v_gp / 100); note := ''조합원분은 비수익사업''; return next;',
   $n$if v_profit then
    ord := 7; item := '당기 익금: 조합원분 분양 수입'; amount := v_mrev; note := '영리법인: 권리가액 + 분담금 × 납입기일 도래 비율(결산과 같은 기준)'; return next;
    ord := 8; item := '당기 손금: 조합원분 분양 원가'; amount := v_mcost; note := '영리법인: 토지(종전자산)·공사비 등 조합원 몫' || case when (j1->'pool'->>'unalloc')::numeric <> 0 then '. 안분 비율이 없어 공통 원가 ' || to_char((j1->'pool'->>'unalloc')::numeric, 'FM999,999,999,999,999') || '원이 빠져 있습니다' else '' end; return next;
  end if;
  ord := 9; item := '당기 손금: 운영비 등 기간비용' || case when v_profit then ' 전액' else ' × 일반분양 비율' end; amount := round(v_period * v_pgp / 100); note := case when v_profit then '영리법인: 조합원분도 과세 사업' else '조합원분은 비수익사업' end; return next;$n$],
  ['ord := 8; item := ''과세표준', 'ord := 10; item := ''과세표준'],
  ['ord := 9; item := ''법인세 산출', 'ord := 11; item := ''법인세 산출'],
  ['ord := 10; item := ''법인지방', 'ord := 12; item := ''법인지방']];
begin
  foreach a slice 1 in array r loop
    if (length(d) - length(replace(d, a[1], ''))) <> length(a[1]) then raise exception '바꿀 곳을 찾지 못했습니다: %', a[1]; end if;
    d := replace(d, a[1], a[2]);
  end loop;
  execute d;
end $m$;

-- [2차 마이그레이션 corp_kind_member_progress_rate]
-- 조합원분을 납입기일 도래 비율이 아니라 일반분양분과 같은 작업진행률로 잡는다.
-- 이유: 공사 초기에 분담금 납기만 먼저 오면 수입이 원가보다 훨씬 커져 세금이 부풀려진다.
do $m$
declare d text := pg_get_functiondef('public.progress_tax(uuid,integer)'::regprocedure); a text[]; r text[][] := array[
  ['-- 조합원분: 결산(수익·원가 인식)과 같은 납입기일 도래 비율로, 올해 말 누계에서 작년 말 누계를 뺀다', '-- 조합원분도 일반분양분과 같은 작업진행률로 잡는다. 토지는 진행률만큼, 나머지 원가는 쓴 만큼'],
  ['v_mrev := (j1->''cum''->>''rev_m_apt'')::numeric + (j1->''cum''->>''rev_m_store'')::numeric - (j0->''cum''->>''rev_m_apt'')::numeric - (j0->''cum''->>''rev_m_store'')::numeric;',
   $n$v_mrev := round(((j1->>'mem_apt')::numeric + (j1->>'mem_store')::numeric) * (v_rate - v_prate));$n$],
  ['v_mcost := (j1->''cum''->>''cost_m'')::numeric + (j1->''cum''->>''cost_s'')::numeric - (j0->''cum''->>''cost_m'')::numeric - (j0->''cum''->>''cost_s'')::numeric;',
   $n$j1 := j1->'pool'; j0 := j0->'pool';
    v_mcost := round((j1->>'m_nl')::numeric + (j1->>'s_nl')::numeric + ((j1->>'m_l1')::numeric + (j1->>'m_l2')::numeric + (j1->>'s_l1')::numeric + (j1->>'s_l2')::numeric) * v_rate)
      - round((j0->>'m_nl')::numeric + (j0->>'s_nl')::numeric + ((j0->>'m_l1')::numeric + (j0->>'m_l2')::numeric + (j0->>'s_l1')::numeric + (j0->>'s_l2')::numeric) * v_prate);$n$],
  ['영리법인: 권리가액 + 분담금 × 납입기일 도래 비율(결산과 같은 기준)', '영리법인: 조합원 분양 총액(최신 사업비 계획의 403·404) × 당기 진행률'],
  ['영리법인: 토지(종전자산)·공사비 등 조합원 몫', '영리법인: 쓴 공사비 등의 조합원 몫 + 종전자산(토지) × 진행률'],
  ['(j1->''pool''->>''unalloc'')::numeric <> 0', '(j1->>''unalloc'')::numeric <> 0'],
  ['to_char((j1->''pool''->>''unalloc'')::numeric', 'to_char((j1->>''unalloc'')::numeric']];
begin
  foreach a slice 1 in array r loop
    if (length(d) - length(replace(d, a[1], ''))) <> length(a[1]) then raise exception '바꿀 곳을 찾지 못했습니다: %', a[1]; end if;
    d := replace(d, a[1], a[2]);
  end loop;
  execute d;
end $m$;
