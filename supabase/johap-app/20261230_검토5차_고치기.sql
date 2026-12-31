-- v54 전 주기 검토 5차 고치기 (2026-12-30)
set local check_function_bodies = off;
-- 1) TX-06 세금계산서 발급 대상에서 대체·취소 전표를 뺀다  2) TX-07·TX-08 법인세 화면을 결산 장부와 같은 계약·진행률 누계로 계산
-- 3) BK-01 결재된 전표의 줄을 다른 전표로 옮기지 못하게 하고 차대 점검을 둔다  4) BK-02 첫 단계보다 앞선 전표를 막는다  5) BK-07 조합원 상가 분양수입(404)의 구분

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := pg_get_functiondef(f::regprocedure); c int := (length(d) - length(replace(d, o, ''))) / length(o);
begin
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
select pg_temp.fx('audit_checks(uuid,date,date)', $o$  chk as ($o$, $n$  chk as (
    select 'red' lv, 'UNBALANCED' cd, x.header_id::text rf, x.jdate jd, x.header_id hid, '전표'::text acc, null::text pn, x.d - x.c amt,
           '결재된 전표의 차변 합계와 대변 합계가 다릅니다. 재무책임자가 전표 이력을 확인해 바로잡습니다.' msg
    from (select h.id header_id, h.jdate, coalesce(sum(l.debit), 0) d, coalesce(sum(l.credit), 0) c from journal_headers h left join journal_lines l on l.header_id = h.id
          where h.union_id = p_union and can_read(p_union) and h.status = 'approved' and h.jdate between p_from and p_to group by h.id, h.jdate) x where x.d <> x.c
    union all
    select 'red', 'BEFORE_STAGE', h.id::text, h.jdate, h.id, '전표', null, (select sum(l.debit) from journal_lines l where l.header_id = h.id),
           '첫 단계 시작일보다 앞선 전표입니다. 재무상태표에는 빠지고 더존 자료에는 들어가 장부끼리 어긋납니다. 첫 단계 시작일을 앞당기거나 날짜를 바로잡습니다.'
    from journal_headers h where h.union_id = p_union and can_read(p_union) and h.status <> 'cancelled' and h.jdate <= p_to
      and h.jdate < (select min(s.start_on) from stages s where s.union_id = p_union)
    union all$n$);
select pg_temp.fx('guard_header()', $o$  if is_locked(v.union_id, v.jdate) or (tg_op = 'UPDATE' and is_locked(old.union_id, old.jdate)) then raise exception '마감된 기간입니다.'; end if;$o$, $n$  if is_locked(v.union_id, v.jdate) or (tg_op = 'UPDATE' and is_locked(old.union_id, old.jdate)) then raise exception '마감된 기간입니다.'; end if;
  if tg_op <> 'DELETE' and new.status <> 'cancelled' and (tg_op = 'INSERT' or new.jdate <> old.jdate or (new.status = 'approved' and old.status <> 'approved')) then
    select min(s.start_on) into f from stages s where s.union_id = new.union_id;
    if new.jdate < f then raise exception '첫 단계 시작일(%)보다 앞선 날짜(%)입니다. 날짜를 확인합니다. 그 전에 쓴 돈이면 첫 단계를 더 앞선 단계로 다시 넣거나 기초 금액으로 넣습니다.', f, new.jdate; end if;
  end if;$n$);
select pg_temp.fx('guard_header()', $o$headers;$o$, $n$headers; f date;$n$);
select pg_temp.fx('guard_line()', $o$  else$o$, $n$  else
    -- 다른 전표로 옮기는 줄은 떠나는 전표도 결재·마감 전이어야 한다
    if tg_op = 'UPDATE' and new.header_id is distinct from old.header_id then
      if exists (select 1 from journal_headers o where o.id = old.header_id and o.status = 'approved') then raise exception '결재된 전표의 줄은 다른 전표로 옮길 수 없습니다.'; end if;
      if exists (select 1 from journal_headers o where o.id = old.header_id and is_locked(o.union_id, o.jdate)) then raise exception '마감된 기간입니다.'; end if;
    end if;$n$);
select pg_temp.fx('invoices_to_issue(uuid,date,date)', $o$    where l.union_id = p_union and can_read(p_union) and h.jdate between p_from and p_to and l.credit > 0),$o$, $n$    where l.union_id = p_union and can_read(p_union) and h.jdate between p_from and p_to and l.credit > 0
      -- 취소한 전표와 취소전표, 기말 인식 전표, 선수금을 수입으로 옮기기만 한 전표는 돈을 받은 것이 아니다
      and h.reverses is null and _hdr_live(h.id)
      and not exists (select 1 from progress_periods pp where pp.header_id = h.id)
      and not (l.account_code in ('401', '402') and exists (select 1 from journal_lines z where z.header_id = h.id and z.debit > 0 and z.account_code in ('263', '268'))
               and not exists (select 1 from journal_lines z where z.header_id = h.id and z.debit > 0 and z.account_code < '110'))),$n$);
select pg_temp.fx('invoices_to_issue(uuid,date,date)', $o$      case when l.account_code in ('402', '268') or l.tax_tags->>'t3' = 'out_tax' then 'tax'$o$, $n$      case when l.account_code in ('402', '268') or l.account_code in ('263', '401') and (l.tax_tags->>'t1' = 'store' or (
             exists (select 1 from sale_receipts sr join sale_contracts sc on sc.id = sr.contract_id where sr.union_id = p_union and sr.paid_on = h.jdate and sr.amount = l.credit and sc.seg in ('general_store', 'reserve'))
             and not exists (select 1 from sale_receipts sr join sale_contracts sc on sc.id = sr.contract_id where sr.union_id = p_union and sr.paid_on = h.jdate and sr.amount = l.credit and sc.seg not in ('general_store', 'reserve')))) or l.tax_tags->>'t3' = 'out_tax' then 'tax'$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$  ord := 3; item := '누적 진행률(%)'; amount := round(v_rate * 100, 2); note := '전년 말 ' || round(v_prate * 100, 2) || '%'; return next;
  ord := 4; item := '일반분양 수입 총액(계획)'; amount := v_rev; note := '최신 사업비 계획의 일반분양수입(401·402)'; return next;
  ord := 5; item := '당기 익금: 일반분양 수입 × 분양률 × 당기 진행률'; amount := v_rev_cur; note := '분양률 ' || v_sale || '%'; return next;
  ord := 6; item := '당기 손금: 당기 발생원가 × 일반분양 비율'; amount := v_cost_cur; note := '일반분양 비율 ' || v_gp || '%'; return next;$o$, $n$  ord := 3; item := '누적 진행률(%)'; amount := round(v_rate * 100, 2); note := '전년 말 ' || round(v_prate * 100, 2) || '%. ' || case when c1 then '올해 말' else '올해 말은 확정 전이라 지금 장부와 계획으로 계산한 값입니다. 전년 말' end
    || case when c1 and c0 then '과 전년 말 모두 확정한 값입니다' when c1 then '은 확정한 값, 전년 말은 확정 전 계산값입니다' when c0 then '은 확정한 값입니다' else '도 확정 전 계산값입니다' end; return next;
  ord := 4; item := '일반분양 계약금액(' || p_year || '년 말, 부가세 제외)'; amount := v_rev; note := j1->>'gen_src'; return next;
  ord := 5; item := '당기 익금: 계약금액 × 누적 진행률 − 앞 해까지의 누계'; amount := v_rev_cur; note := '누계 ' || to_char(v_rcum, 'FM999,999,999,999,990') || '원, 앞 해까지 ' || to_char(v_rprev, 'FM999,999,999,999,990') || '원. 계약 해제와 총공사예정비 변경은 그해에 한꺼번에 반영됩니다'; return next;
  ord := 6; item := '당기 손금: 누적 발생원가 × 일반분양 비율 × 분양된 비율 − 앞 해까지의 누계'; amount := v_cost_cur; note := '일반분양 비율 ' || v_gp || '%, 분양된 비율 ' || round((j1->>'sold')::numeric * 100, 2) || '%(앞 해 ' || round((j0->>'sold')::numeric * 100, 2) || '%)'; return next;$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$note := case when tparam(p_union, 'progress_total_cost', 0) > 0 then '설정값' else '최신 사업비 계획 중 T4 "포함" 과목' end; return$o$, $n$note := j1->>'total_src'; return$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$    j1 := progress_calc_j(p_union, make_date(p_year, 12, 31)); j0 := progress_calc_j(p_union, make_date(p_year - 1, 12, 31));
    v_mrev := round(((j1->>'mem_apt')::numeric + (j1->>'mem_store')::numeric) * (v_rate - v_prate));$o$, $n$    v_mrev := round(((j1->>'mem_apt')::numeric + (j1->>'mem_store')::numeric) * v_rate) - round(((j0->>'mem_apt')::numeric + (j0->>'mem_store')::numeric) * v_prate);$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$  v_rate := case when v_total > 0 then least(v_cum / v_total, 1) else 0 end;
  v_prate := case when v_total > 0 then least(v_prev / v_total, 1) else 0 end;
  select coalesce(sum(bi.amount), 0) into v_rev from budget_plan_items bi where bi.plan_id = v_lp and bi.account_code in ('401', '402');
  v_sale := tparam(p_union, 'sale_rate_pct', 100); v_gp := tparam(p_union, 'general_pct', 0);
  v_rev_cur := round(v_rev * v_sale / 100 * (v_rate - v_prate));
  v_cost_cur := round((v_cum - v_prev) * v_gp / 100);$o$, $n$  v_rate := (j1->>'rate')::numeric; v_prate := (j0->>'rate')::numeric; v_gp := tparam(p_union, 'general_pct', 0);
  v_rev := (j1->>'gen_apt')::numeric + (j1->>'gen_store')::numeric;
  v_rcum := (j1->'cum'->>'rev_g_apt')::numeric + (j1->'cum'->>'rev_g_store')::numeric;
  v_rprev := (j0->'cum'->>'rev_g_apt')::numeric + (j0->'cum'->>'rev_g_store')::numeric;
  v_rev_cur := v_rcum - v_rprev;
  -- 손금도 분양된 몫만큼, 누계로 계산해 앞 해까지의 몫을 뺀다(인도 기준이면 입주한 해에 한꺼번에)
  s1 := (j1->>'sold')::numeric * case when coalesce((j1->>'gen_delivery')::boolean, false) then v_rate else 1 end;
  s0 := (j0->>'sold')::numeric * case when coalesce((j0->>'gen_delivery')::boolean, false) then v_prate else 1 end;
  v_cost_cur := round(v_cum * v_gp / 100 * s1) - round(v_prev * v_gp / 100 * s0);$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$  select id into v_lp from budget_plans where union_id = p_union order by seq desc limit 1;
  v_total := tparam(p_union, 'progress_total_cost', 0);
  if v_total = 0 then
    select coalesce(sum(i.amount), 0) into v_total from budget_plan_items i join accounts a on a.union_id = p_union and a.code = i.account_code
    where i.plan_id = v_lp and a.tax_tags->>'t4' = 'in'; end if;
  select coalesce(sum(l.debit - l.credit) filter (where h.jdate <= make_date(p_year, 12, 31)), 0),
         coalesce(sum(l.debit - l.credit) filter (where h.jdate <= make_date(p_year - 1, 12, 31)), 0)
    into v_cum, v_prev
  from journal_lines l join journal_headers h on h.id = l.header_id and h.status in ('approved', show_draft()) and h.source <> 'opening'
  where l.union_id = p_union and l.tax_tags->>'t4' = 'in' and is_spend(p_union, l.account_code);$o$, $n$  -- 결산 장부와 같은 계약금액·진행률 누계를 쓴다. 그해 말을 확정했으면 확정한 기록, 아니면 지금 장부와 계획으로 계산한 값
  select pp.calc into j1 from progress_periods pp where pp.union_id = p_union and pp.p_to = make_date(p_year, 12, 31);
  c1 := j1 is not null; j1 := coalesce(j1, progress_calc_j(p_union, make_date(p_year, 12, 31)));
  select pp.calc into j0 from progress_periods pp where pp.union_id = p_union and pp.p_to = make_date(p_year - 1, 12, 31);
  c0 := j0 is not null; j0 := coalesce(j0, progress_calc_j(p_union, make_date(p_year - 1, 12, 31)));
  v_total := (j1->>'total_cost')::numeric; v_cum := (j1->>'cum_cost')::numeric; v_prev := (j0->>'cum_cost')::numeric;$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$declare v_total numeric; v_cum numeric; v_prev numeric; v_rate numeric; v_prate numeric; v_rev numeric; v_gp numeric; v_sale numeric;
  v_rev_cur numeric; v_cost_cur numeric; v_period numeric; v_inc numeric; v_tax numeric; v_new boolean := p_year >= 2026; v_lp uuid; v_profit boolean := false; j1 jsonb; j0 jsonb; v_mrev numeric := 0; v_mcost numeric := 0; v_pgp numeric;$o$, $n$declare v_total numeric; v_cum numeric; v_prev numeric; v_rate numeric; v_prate numeric; v_rev numeric; v_gp numeric; s1 numeric; s0 numeric; v_rcum numeric; v_rprev numeric; c1 boolean; c0 boolean;
  v_rev_cur numeric; v_cost_cur numeric; v_period numeric; v_inc numeric; v_tax numeric; v_new boolean := p_year >= 2026; v_profit boolean := false; j1 jsonb; j0 jsonb; v_mrev numeric := 0; v_mcost numeric := 0; v_pgp numeric;$n$);
select pg_temp.fx('seg_split(uuid,date,date,date,boolean)', $o$       coalesce(nullif(l.tax_tags->>'t1', ''), nullif(a.tax_tags->>'t1', ''), 'common') t1, l.d$o$, $n$       case when a.code = '404' then 'member_store' else coalesce(nullif(l.tax_tags->>'t1', ''), nullif(a.tax_tags->>'t1', ''), 'common') end t1, l.d$n$);
select pg_temp.fx('tag_default(text)', $o$    when p_code in ('268','404') then '{"t1":"member","t2":"none","t3":"na"}'$o$, $n$    when p_code = '404' then '{"t1":"member_store","t2":"none","t3":"na"}'
    when p_code = '268' then '{"t1":"member","t2":"none","t3":"na"}'$n$);
-- 이미 만든 조합의 404 기본 꼬리표를 상가로 바꾼다(전표 줄에 남은 옛 꼬리표는 seg_split 이 상가로 읽는다)
update public.accounts set tax_tags = tax_tags || '{"t1":"member_store"}' where code = '404' and tax_tags->>'t1' = 'member';
