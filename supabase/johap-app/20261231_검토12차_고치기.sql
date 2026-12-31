set local check_function_bodies = off;
-- 12차 고치기(v62): 세금에 영향이 있는 것(TX-16 법인세 원가, TX-17 더존 매입매출, TX-18 섞인 전표, TP-08 매도청구 주택)
-- 전표 한 건의 매입세액(135)을 원가 줄의 금액 비율로 나눈다. 구분(공제·불공제·공통)과 계정마다 한 줄. 끝수는 뒤 줄에서 맞춘다
create or replace function public._vat_split(p_header uuid)
 returns table(account_code text, partner_id uuid, bk text, cost numeric, vat numeric)
 language sql stable set search_path to 'public' as $function$
  with h as (select h.id, coalesce(h.reverses, h.id) src, case when h.reverses is null then 1 else -1 end sg,
      (select sum(l.debit - l.credit) from journal_lines l where l.header_id = h.id and l.account_code = '135') vat,
      (select l.tax_tags->>'t3' from journal_lines l where l.header_id = h.id and l.account_code = '135' and l.tax_tags ? 't3' limit 1) vt,
      (select l.partner_id from journal_lines l where l.header_id = h.id and l.account_code = '135' and l.partner_id is not null limit 1) vp
    from journal_headers h where h.id = p_header),
  l0 as (select l.account_code, l.partner_id, l.debit, l.credit, coalesce(l.tax_tags->>'t3', h.vt) t3
    from h join journal_lines l on l.header_id = h.src  -- 취소전표는 원래 전표의 원가 계정과 꼬리표를 따른다
    where l.account_code <> '135' and not _is_cash(l.account_code) and l.account_code not in ('253', '262', '254', '255') and l.debit + l.credit <> 0),
  l1 as (select l0.*, case when debit > 0 then debit else credit end w,
      case when t3 = 'deduct' then 'deduct' when t3 in ('nd_land', 'nd_exempt', 'nd_ent') then 'nondeduct' when t3 = 'common' then 'common' else 'review' end b
    from l0 where debit > 0 or not exists (select 1 from l0 z where z.debit > 0)),
  -- 매입세액과 상관없는 줄(t3 = na)은 다른 원가 줄이 있으면 세액을 나눠 받지 않는다
  l2 as (select * from l1 where t3 is distinct from 'na' or not exists (select 1 from l1 z where z.t3 is distinct from 'na')),
  g as (select account_code, b, (array_agg(partner_id order by w desc) filter (where partner_id is not null))[1] pid, sum(debit) d, sum(w) w from l2 group by 1, 2),
  c as (select g.*, sum(w) over (order by w desc, account_code, b) c1, sum(w) over () t from g)
  select c.account_code, coalesce(c.pid, h.vp), c.b, c.d * h.sg, round(h.vat * c.c1 / c.t) - round(h.vat * (c.c1 - c.w) / c.t) from c, h where h.vat <> 0
  union all
  select null, h.vp, 'review', 0, h.vat from h where h.vat <> 0 and not exists (select 1 from c)
$function$;

-- 계산서마다 장부와 맞는지와 불공제 몫. why 가 비어 있으면 맞은 것
create or replace function public._dz_inv(p_union uuid, p_from date, p_to date)
 returns table(id uuid, why text, nd numeric)
 language sql stable set search_path to 'public' as $function$
  select i.id,
    case when i.matched_line is null then case i.status when 'nopartner' then '거래처가 등록되지 않았습니다' else '장부에 없습니다' end
         when not _hdr_live(m.header_id) then '짝지은 전표가 취소됐습니다'
         when x.v <> 0 and x.v <> x.iv then '장부 세액(' || to_char(x.v, 'FM999,999,999,999,990') || '원)과 다릅니다' end,
    case when i.direction <> 'buy' or i.kind <> 'tax' or i.vat = 0 or m.header_id is null then 0
         when x.v <> 0 then (select coalesce(sum(s.vat) filter (where s.bk = 'nondeduct'), 0) / sum(s.vat) from _vat_split(m.header_id) s)
         when exists (select 1 from journal_lines z where z.header_id = m.header_id and z.tax_tags->>'t3' like 'nd\_%') then 1 else 0 end
  from tax_invoices i left join journal_lines m on m.id = i.matched_line
  left join lateral (select (select coalesce(sum(case when i.direction = 'buy' then z.debit - z.credit else z.credit - z.debit end), 0) from journal_lines z where z.header_id = m.header_id and z.account_code = case when i.direction = 'buy' then '135' else '255' end) v,
      (select coalesce(sum(y.vat), 0) from tax_invoices y join journal_lines ym on ym.id = y.matched_line where ym.header_id = m.header_id and y.direction = i.direction) iv) x on m.id is not null
  where i.union_id = p_union and can_read(p_union) and i.issue_date between p_from and p_to
$function$;

-- 더존 매입매출 내보내기에서 빠진 계산서
create or replace function public.douzone_sales_missing(p_union uuid, p_from date, p_to date)
 returns table(issue_date date, direction text, name text, item text, supply numeric, vat numeric, total numeric, approval_no text, why text)
 language sql stable set search_path to 'public' as $function$
  select i.issue_date, i.direction, i.name, coalesce(i.item, ''), i.supply, i.vat, i.total, case when i.src = 'wehago' then '' else i.approval_no end, d.why
  from _dz_inv(p_union, p_from, p_to) d join tax_invoices i on i.id = d.id where d.why is not null order by 1, 3
$function$;

-- 매도청구로 산 집의 용도를 바꾸면 이전 전표의 140 줄도 같은 구분으로 바꾼다
create or replace function public.sell_use_sync() returns trigger
 language plpgsql set search_path to 'public' as $function$
begin
  if new.use_as is distinct from old.use_as and new.transfer_header is not null then
    update journal_lines set tax_tags = (tax_tags - 't1') || case new.use_as when 'sale' then '{"t1":"general"}'::jsonb when 'member' then '{"t1":"member"}'::jsonb else '{"t1":"common"}'::jsonb end
      where header_id = new.transfer_header and account_code = '140';
  end if;
  return new;
end $function$;
create trigger trg_sell_use after update of use_as on sell_claims for each row execute function sell_use_sync();
revoke all on function _vat_split(uuid), _dz_inv(uuid, date, date), douzone_sales_missing(uuid, date, date), sell_use_sync() from public, anon;
grant execute on function _vat_split(uuid), _dz_inv(uuid, date, date), douzone_sales_missing(uuid, date, date) to authenticated;

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
CREATE OR REPLACE FUNCTION public._dz_inv(p_union uuid, p_from date, p_to date)
 RETURNS TABLE(id uuid, why text, nd numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select i.id,
    case when i.matched_line is null then case i.status when 'nopartner' then '거래처가 등록되지 않았습니다' else '장부에 없습니다' end
         when not _hdr_live(m.header_id) then '짝지은 전표가 취소됐습니다'
         when x.v <> 0 and x.v <> x.iv then '장부 세액(' || to_char(x.v, 'FM999,999,999,999,990') || '원)과 다릅니다' end,
    case when i.direction <> 'buy' or i.kind <> 'tax' or i.vat = 0 or m.header_id is null then 0
         when x.v <> 0 then (select coalesce(sum(s.vat) filter (where s.bk = 'nondeduct'), 0) / sum(s.vat) from _vat_split(m.header_id) s)
         when exists (select 1 from journal_lines z where z.header_id = m.header_id and z.tax_tags->>'t3' like 'nd\_%') then 1 else 0 end
  from tax_invoices i left join journal_lines m on m.id = i.matched_line
  left join lateral (select (select coalesce(sum(case when i.direction = 'buy' then z.debit - z.credit else z.credit - z.debit end), 0) from journal_lines z where z.header_id = m.header_id and z.account_code = case when i.direction = 'buy' then '135' else '255' end) v,
      (select coalesce(sum(y.vat), 0) from tax_invoices y join journal_lines ym on ym.id = y.matched_line where ym.header_id = m.header_id and y.direction = i.direction) iv) x on m.id is not null
  where i.union_id = p_union and can_read(p_union) and i.issue_date between p_from and p_to
$function$
;
select pg_temp.fx('_vat_settle_rows(uuid)', $o$ join p join c on c.header_id = h.id where coalesce(c.tax_tags->>'t3', h.vtags->>'t3') = 'comm$o$, $n$ join p cross join lateral _vat_split(h.id) c where c.bk = 'comm$n$);
select pg_temp.fx('_vat_settle_rows(uuid)', $o$    group by h.id, h.jdate, h.reverses having sum(l.debit - l.credit) filter (where l.account_code = '135') <> 0),
  c as (
    select distinct on (h.id) h.id header_id, l.account_code, l.tax_tags
    from h join journal_lines l on l.header_id = coalesce(h.reverses, h.id)  -- 취소전표는 원래 전표의 원가 계정과 꼬리표를 따른다
    where l.account_code <> '135' and l.account_code not between '101' and '107' and l.account_code not in ('253', '262', '254', '255')
    order by h.id, (l.debit > 0) desc, greatest(l.debit, l.credit) desc)
  select h.id, c.account_code, h.vat,$o$, $n$    group by h.id, h.jdate, h.reverses having sum(l.debit - l.credit) filter (where l.account_code = '135') <> 0)
  select h.id, c.account_code, c.vat,$n$);
CREATE OR REPLACE FUNCTION public._vat_split(p_header uuid)
 RETURNS TABLE(account_code text, partner_id uuid, bk text, cost numeric, vat numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with h as (select h.id, coalesce(h.reverses, h.id) src, case when h.reverses is null then 1 else -1 end sg,
      (select sum(l.debit - l.credit) from journal_lines l where l.header_id = h.id and l.account_code = '135') vat,
      (select l.tax_tags->>'t3' from journal_lines l where l.header_id = h.id and l.account_code = '135' and l.tax_tags ? 't3' limit 1) vt,
      (select l.partner_id from journal_lines l where l.header_id = h.id and l.account_code = '135' and l.partner_id is not null limit 1) vp
    from journal_headers h where h.id = p_header),
  l0 as (select l.account_code, l.partner_id, l.debit, l.credit, coalesce(l.tax_tags->>'t3', h.vt) t3
    from h join journal_lines l on l.header_id = h.src  -- 취소전표는 원래 전표의 원가 계정과 꼬리표를 따른다
    where l.account_code <> '135' and not _is_cash(l.account_code) and l.account_code not in ('253', '262', '254', '255') and l.debit + l.credit <> 0),
  l1 as (select l0.*, case when debit > 0 then debit else credit end w,
      case when t3 = 'deduct' then 'deduct' when t3 in ('nd_land', 'nd_exempt', 'nd_ent') then 'nondeduct' when t3 = 'common' then 'common' else 'review' end b
    from l0 where debit > 0 or not exists (select 1 from l0 z where z.debit > 0)),
  -- 매입세액과 상관없는 줄(t3 = na)은 다른 원가 줄이 있으면 세액을 나눠 받지 않는다
  l2 as (select * from l1 where t3 is distinct from 'na' or not exists (select 1 from l1 z where z.t3 is distinct from 'na')),
  g as (select account_code, b, (array_agg(partner_id order by w desc) filter (where partner_id is not null))[1] pid, sum(debit) d, sum(w) w from l2 group by 1, 2),
  c as (select g.*, sum(w) over (order by w desc, account_code, b) c1, sum(w) over () t from g)
  select c.account_code, coalesce(c.pid, h.vp), c.b, c.d * h.sg, round(h.vat * c.c1 / c.t) - round(h.vat * (c.c1 - c.w) / c.t) from c, h where h.vat <> 0
  union all
  select null, h.vp, 'review', 0, h.vat from h where h.vat <> 0 and not exists (select 1 from c)
$function$
;
select pg_temp.fx('closing_draft(uuid,date,text)', $o$e in ('170', '17$o$, $n$e in ('140', '170', '17$n$);
select pg_temp.fx('douzone_sales_export(uuid,date,date)', $o$    coalesce(i.item, ''), i.supply, i.vat, i.total, p.code, i.name, i.biz_no, case when i.kind in ('card', 'cash') then '' else '전자' end, case when i.src = 'wehago' then '' else i.approval_no end
  from tax_invoices i left join partners p on p.id = i.partner_id
  where i.union_id = p_union and can_read(p_union) and i.issue_date between p_from and p_to$o$, $n$    coalesce(i.item, ''), x.s, x.v, case when d.nd in (0, 1) then i.total else x.s + x.v end, p.code, i.name, i.biz_no, case when i.kind in ('card', 'cash') then '' else '전자' end, case when i.src = 'wehago' then '' else i.approval_no end
  from _dz_inv(p_union, p_from, p_to) d join tax_invoices i on i.id = d.id left join partners p on p.id = i.partner_id
  -- 공제와 불공제가 섞인 계산서는 두 줄(51·54)로 나눈다
  cross join lateral (select '51' t, i.supply - round(i.supply * d.nd) s, i.vat - round(i.vat * d.nd) v where d.nd < 1
    union all select '54', round(i.supply * d.nd), round(i.vat * d.nd) where d.nd > 0) x
  where d.why is null$n$);
select pg_temp.fx('douzone_sales_export(uuid,date,date)', $o$   when i.direction = 'buy' and i.kind = 'tax' and i.vat <> 0 and exists (select 1 from journal_lines m join journal_lines x on x.header_id = m.header_id where m.id = i.matched_line and x.tax_tags->>'t3' like 'nd\_%') then '5$o$, $n$   when x.t = '54' then '5$n$);
CREATE OR REPLACE FUNCTION public.douzone_sales_missing(p_union uuid, p_from date, p_to date)
 RETURNS TABLE(issue_date date, direction text, name text, item text, supply numeric, vat numeric, total numeric, approval_no text, why text)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select i.issue_date, i.direction, i.name, coalesce(i.item, ''), i.supply, i.vat, i.total, case when i.src = 'wehago' then '' else i.approval_no end, d.why
  from _dz_inv(p_union, p_from, p_to) d join tax_invoices i on i.id = d.id where d.why is not null order by 1, 3
$function$
;
select pg_temp.fx('fs_cost(uuid,date,date)', $o$c in ('170', '17$o$, $n$c in ('140', '170', '17$n$);
select pg_temp.fx('fs_cost(uuid,date,date)', $o$nt_code = '150' or l.ac$o$, $n$nt_code in ('140', '150') or l.ac$n$);
select pg_temp.fx('fs_map(text,text,text)', $o$    when p_code in ('170', '178', '199') then 1201 when p_code between '160' and '199' then 1202
    when p_code in ('150', '140') then 1203 when p_code in ('212', '213') then 1402 when p_kind = 'asset' then 1403$o$, $n$    when p_code in ('140', '170', '178', '199') then 1201 when p_code between '160' and '199' then 1202
    when p_code = '150' then 1203 when p_code in ('212', '213') then 1402 when p_kind = 'asset' then 1403$n$);
select pg_temp.fx('progress_calc_j(uuid,date,numeric,numeric)', $o$et' and s.code between '160' and '197') x;$o$, $n$et' and (s.code between '160' and '197' or s.code = '140')) x;$n$);
select pg_temp.fx('progress_calc_j(uuid,date,numeric,numeric)', $o$e in ('170', '178') ld, s.code in ('170', '$o$, $n$e in ('140', '170', '178') ld, s.code in ('140', '170', '$n$);
select pg_temp.fx('progress_confirm(uuid,date,numeric,numeric,text)', $o$  if memo is not null then raise exception '선수금을 수익으로 돌리거나 사업비를 원가로 돌린 전표가 이미 있습니다(%). 같은 수익이 두 번 잡히므로 그 전표를 취소한 뒤 확정합니다.', memo; end if;$o$, $n$  if memo is not null then raise exception '선수금을 수익으로 돌리거나 사업비를 원가로 돌린 전표가 이미 있습니다(%). 같은 수익이 두 번 잡히므로 그 전표를 취소한 뒤 확정합니다.', memo; end if;
  if exists (select 1 from sell_claims sc join journal_lines l on l.header_id = sc.transfer_header and l.account_code = '140' where sc.union_id = p_union and sc.use_as is null and sc.transfer_on <= progress_confirm.p_to and _hdr_live(sc.transfer_header)) then
    raise exception '매도청구로 산 집 가운데 용도를 고르지 않은 것이 있습니다. 매도청구 대장에서 일반분양인지 조합원 몫인지 고른 뒤 확정합니다.'; end if;$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$ else ' × 일반분양 비율' end; amount := round(v_period * v_pgp / 100); note := case when v_profit then '영리법인: 조합원분도 과세 사업' else '조합원분은 비수익사업' end; re$o$, $n$ else ' 중 일반분양 몫' end; amount := v_period; note := case when v_profit then '영리법인: 조합원분도 과세 사업' else '구분경리 비율로 나눈 금액입니다. 조합원분은 비수익사업' || case when v_opu <> 0 then '. 비율이 없는 금액은 설정값 ' || v_gp || '%로 나눴습니다' else '' end end; re$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$en (j1->>'unalloc')::numeric <> 0 then '. 안분 비율이 없어 공통 원가 ' || to_char((j1->>'unal$o$, $n$en (j1->'pool'->>'unalloc')::numeric <> 0 then '. 안분 비율이 없어 공통 원가 ' || to_char((j1->'pool'->>'unal$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$  ord := 6; item := '당기 손금: 누적 발생원가 × 일반분양 비율 × 분양된 비율 − 앞 해까지의 누계'; amount := v_cost_cur; note := '일반분양 비율 ' || v_gp || '%, 분양된 비율 ' || round((j1->>'sold')::numeric * 100, 2) || '%(앞 해 ' || round((j0->>'sold')::numeric * 100, 2) || '%)'; return next;$o$, $n$  ord := 6; item := '당기 손금: 일반분양 원가(결산 장부 인식액)'; amount := v_cost_cur; note := '쓴 공사비 등의 일반분양 몫 + 토지(권리가액) 일반분양 몫 × 진행률, 분양된 비율 ' || round((j1->>'sold')::numeric * 100, 2) || '%(앞 해 ' || round((j0->>'sold')::numeric * 100, 2) || '%)'
    || case when u1 <> 0 then '. 구분경리 비율이 없는 ' || to_char(u1, 'FM999,999,999,999,999') || '원은 설정값 ' || v_gp || '%로 어림했습니다' else '' end; return next;
  if rr <> 0 or rc <> 0 then
    ord := 6; item := '당기 익금: 임대주택 매각수입'; amount := rr; note := '결산 장부 인식액(수익사업)'; return next;
    ord := 6; item := '당기 손금: 임대주택 매각원가'; amount := rc; note := '결산 장부 인식액(수익사업)'; return next;
  end if;$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$t_cur + v_mrev - v_mcost - round(v_period * v_pgp / 100) + case $o$, $n$t_cur + rr - rc + v_mrev - v_mcost - v_period + case $n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$    j1 := j1->'pool'; j0 := j0->'pool';
    v_mcost := round((j1->>'m_nl')::numeric + (j1->>'s_nl')::numeric + ((j1->>'m_l1')::numeric + (j1->>'m_l2')::numeric + (j1->>'s_l1')::numeric + (j1->>'s_l2')::numeric) * v_rate)
      - round((j0->>'m_nl')::numeric + (j0->>'s_nl')::numeric + ((j0->>'m_l1')::numeric + (j0->>'m_l2')::numeric + (j0->>'s_l1')::numeric + (j0->>'s_l2')::numeric) * v_prate);$o$, $n$    v_mcost := round((j1->'pool'->>'m_nl')::numeric + (j1->'pool'->>'s_nl')::numeric + ((j1->'pool'->>'m_l1')::numeric + (j1->'pool'->>'m_l2')::numeric + (j1->'pool'->>'s_l1')::numeric + (j1->'pool'->>'s_l2')::numeric) * v_rate)
      - round((j0->'pool'->>'m_nl')::numeric + (j0->'pool'->>'s_nl')::numeric + ((j0->'pool'->>'m_l1')::numeric + (j0->'pool'->>'m_l2')::numeric + (j0->'pool'->>'s_l1')::numeric + (j0->'pool'->>'s_l2')::numeric) * v_prate);$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$  v_pgp := case when v_profit then 100 else v_gp end;$o$, $n$  v_period := case when v_profit then v_period else v_opg + round(v_opu * v_gp / 100) end;$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$  v_cost_cur := round(v_cum * v_gp / 100 * s1) - round(v_prev * v_gp / 100 * s0);$o$, $n$  -- 원가는 결산 장부에 인식한 일반분양 원가를 쓴다. 토지(종전자산은 권리가액)도 일반분양 몫을 진행률만큼 넣는다
  u1 := (j1->'pool'->>'unalloc')::numeric; u0 := (j0->'pool'->>'unalloc')::numeric;
  v_cost_cur := (j1->'cum'->>'cost_g')::numeric - (j0->'cum'->>'cost_g')::numeric + round(u1 * v_gp / 100 * s1) - round(u0 * v_gp / 100 * s0);
  rr := coalesce((j1->'cum'->>'rev_r_b')::numeric + (j1->'cum'->>'rev_r_l')::numeric, 0) - coalesce((j0->'cum'->>'rev_r_b')::numeric + (j0->'cum'->>'rev_r_l')::numeric, 0);
  rc := coalesce((j1->'cum'->>'cost_r')::numeric, 0) - coalesce((j0->'cum'->>'cost_r')::numeric, 0);
  select coalesce(sum(g.general), 0), coalesce(sum(g.unalloc), 0) into v_opg, v_opu from seg_split(p_union, make_date(p_year, 1, 1), make_date(p_year, 12, 31), make_date(p_year, 12, 31), false) g
    join accounts a on a.union_id = p_union and a.code = g.code where g.kind = 'expense' and a.grp in ('운영비', '영업외·법인세') and g.code <> '998';$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$; v_int numeric;$o$, $n$; v_int numeric; v_opg numeric; v_opu numeric; u1 numeric; u0 numeric; rr numeric; rc numeric;$n$);
select pg_temp.fx('seg_class_default(text,text)', $o$et' and p_code between '160' and '199' then 's$o$, $n$et' and (p_code between '160' and '199' or p_code = '140') then 's$n$);
select pg_temp.fx('sell_checks(uuid,date,date)', $o$    msg := r.owner || ': 전표가 취소됐는데 매도청구 대장의 상태는 그대로입니다. 상태를 고칩니다.'; return next;
  end loop;$o$, $n$    msg := r.owner || ': 전표가 취소됐는데 매도청구 대장의 상태는 그대로입니다. 상태를 고칩니다.'; return next;
  end loop;
  for r in select c.* from sell_claims c where c.union_id = p_union and c.use_as is null and c.transfer_header is not null and _sell_live(c.transfer_header) and exists (select 1 from journal_lines l where l.header_id = c.transfer_header and l.account_code = '140') loop
    lv := 'yellow'; cd := 'SELL_USE'; rf := r.id::text; jd := r.transfer_on; acc := '매도청구 대장 · ' || r.owner; pn := r.owner; amt := r.price;
    msg := r.owner || ': 산 집을 일반분양할지 조합원 몫으로 쓸지 고르지 않았습니다. 고른 용도에 따라 분양원가로 갑니다. 취득세처럼 따로 넣은 140 줄은 꼬리표에서 같은 구분을 고릅니다.'; return next;
  end loop;$n$);
select pg_temp.fx('sell_transfer(uuid,date)', $o$tax_tags, r.m fr$o$, $n$tax_tags || case when a.code = '140' then jsonb_build_object('t1', case c.use_as when 'sale' then 'general' when 'member' then 'member' else 'common' end) else '{}'::jsonb end, r.m fr$n$);
CREATE OR REPLACE FUNCTION public.sell_use_sync()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if new.use_as is distinct from old.use_as and new.transfer_header is not null then
    update journal_lines set tax_tags = (tax_tags - 't1') || case new.use_as when 'sale' then '{"t1":"general"}'::jsonb when 'member' then '{"t1":"member"}'::jsonb else '{"t1":"common"}'::jsonb end
      where header_id = new.transfer_header and account_code = '140';
  end if;
  return new;
end $function$
;
select pg_temp.fx('stage_offset_draft(uuid,date)', $o$      where l.union_id = s.union_id and l.account_code between '160' and '199' and jh.jdate between s.start_on and p_d$o$, $n$      where l.union_id = s.union_id and (l.account_code between '160' and '199' or l.account_code = '140') and jh.jdate between s.start_on and p_d$n$);
select pg_temp.fx('stage_offset_draft(uuid,date)', $o$_id and l.account_code between '160' and '199' and jh.$o$, $n$_id and (l.account_code between '160' and '199' or l.account_code = '140') and jh.$n$);
select pg_temp.fx('stage_offset_draft(uuid,date)', $o$e in ('170', '178', '199')), 0), coalesce(sum(l.debit - l.credit) filter (where l.account_code not in ('170', '$o$, $n$e in ('140', '170', '178', '199')), 0), coalesce(sum(l.debit - l.credit) filter (where l.account_code not in ('140', '170', '$n$);
select pg_temp.fx('vat_alloc_post(uuid,date,date)', $o$ select p_union,$o$, $n$ select distinct p_union,$n$);
select pg_temp.fx('vat_allocation(uuid,date,date)', $o$    select h.*, coalesce(_vat_alloc_pct(h.id), vat_pct_at(p_union, h.jdate)) pct, c.account_code, c.cost, coalesce(c.partner_id, h.vpartner) partner_id,
      case when c.account_code is null then 'review'
           when coalesce(c.tax_tags->>'t3', h.vtags->>'t3') = 'deduct' then 'deduct'
           when coalesce(c.tax_tags->>'t3', h.vtags->>'t3') in ('nd_land', 'nd_exempt', 'nd_ent') then 'nondeduct'
           when coalesce(c.tax_tags->>'t3', h.vtags->>'t3') = 'common' then 'common' else 'review' end bk
    from h left join c on c.header_id = h.id)$o$, $n$    select h.id, h.jdate, h.memo, x.vat, coalesce(_vat_alloc_pct(h.id), vat_pct_at(p_union, h.jdate)) pct, x.account_code, x.cost, x.partner_id, x.bk
    from h cross join lateral _vat_split(h.id) x)$n$);
select pg_temp.fx('vat_allocation(uuid,date,date)', $o$  c as (
    select distinct on (h.id) h.id header_id, l.account_code, case when l.debit > 0 then l.debit else 0 end * case when h.reverses is null then 1 else -1 end cost, l.tax_tags, l.partner_id
    from h join journal_lines l on l.header_id = coalesce(h.reverses, h.id)  -- 취소전표는 원래 전표의 원가 계정과 꼬리표를 따른다
    where l.account_code <> '135' and not _is_cash(l.account_code) and l.account_code not in ('253', '262', '254', '255')
    order by h.id, (l.debit > 0) desc, greatest(l.debit, l.credit) desc),$o$, $n$$n$);
select pg_temp.fx('vat_area_checks(uuid,date,date)', $o$(select sum(l.debit - l.credit) vat from journal_lines l where l.header_id = o.id and l.account_code = '135') q$o$, $n$(select coalesce(sum(s.vat), 0) vat from _vat_split(o.id) s where s.bk = 'common') q$n$);
select pg_temp.fx('vat_settle_post(uuid,date)', $o$ select p.union_$o$, $n$ select distinct p.union_$n$);
