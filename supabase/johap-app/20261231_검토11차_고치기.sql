set local check_function_bodies = off;
-- 11차 고치기(v61): 결산·보고서(BK-16 수익 인식 하나만, BK-18 예산은 나간 돈 기준, TP-09 신탁계좌, BK-19 사업 끝내기)
create or replace function public._is_cash(c text) returns boolean language sql immutable as $function$ select c between '101' and '107' or c = '139' $function$;

-- 예산 대비 집행: 실제로 나간 돈(부가가치세 포함). 표준 예산·회계규정의 예산결산대비표 기준이다
create or replace function public.budget_vs_cash(p_union uuid, p_year integer, p_from date, p_to date)
 returns table(budget_code text, budget numeric, actual numeric, remain numeric, rate numeric)
 language sql stable set search_path to 'public' as $function$
  with act as (select code bc, sum(amount) amt from cash_exec(p_union, p_from, p_to) where kind in ('income', 'project', 'operating') group by 1),
  bud as (select b.bc, b.amount from budget_final(p_union, p_year) b)
  select coalesce(b.bc, a.bc), coalesce(b.amount, 0), coalesce(a.amt, 0), coalesce(b.amount, 0) - coalesce(a.amt, 0),
         case when coalesce(b.amount, 0) = 0 then null else round(coalesce(a.amt, 0) * 100.0 / b.amount, 1) end
  from bud b full join act a on a.bc = b.bc where can_read(p_union) order by 1 $function$;

-- 청산을 끝내기 전에 사업비 계정(160~197)과 차감 계정(198·199)을 맞지우는 마감 전표 초안
create or replace function public.stage_offset_draft(p_stage uuid, p_date date) returns uuid
 language plpgsql security definer set search_path to 'public' as $function$
declare s stages; h uuid; r record; n int := 0; a numeric; b numeric;
begin
  select * into s from stages where id = p_stage;
  if s.id is null or my_role(s.union_id) is distinct from 'tax' then raise exception '마감 전표는 재무책임자만 만듭니다.'; end if;
  if s.kind <> 'liquidation' or exists (select 1 from stages x where x.union_id = s.union_id and x.seq > s.seq) then raise exception '마지막 청산 단계에서만 만듭니다.'; end if;
  if p_date is null or p_date < s.start_on then raise exception '날짜는 단계 시작일(%) 이후로 넣습니다.', s.start_on; end if;
  if exists (select 1 from journal_headers jh where jh.union_id = s.union_id and jh.status = 'draft') then raise exception '결재 안 된 전표가 있습니다. 먼저 결재하거나 지웁니다.'; end if;
  select coalesce(sum(l.debit - l.credit) filter (where l.account_code in ('170', '178', '199')), 0), coalesce(sum(l.debit - l.credit) filter (where l.account_code not in ('170', '178', '199')), 0) into a, b
    from journal_lines l join journal_headers jh on jh.id = l.header_id and jh.status = 'approved'
    where l.union_id = s.union_id and l.account_code between '160' and '199' and jh.jdate between s.start_on and p_date;
  if a <> 0 or b <> 0 then raise exception '아직 분양원가로 돌리지 않은 사업비가 있어 맞지울 수 없습니다(토지 %원, 공사비 등 %원). 기말 수익·원가 인식을 먼저 마칩니다.', to_char(a, 'FM999,999,999,999,990'), to_char(b, 'FM999,999,999,999,990'); end if;
  insert into journal_headers(union_id, jdate, kind, memo, source) values (s.union_id, p_date, 'closing', '사업비 누계와 분양원가 대체 계정 맞지우기(청산 마감)', 'manual') returning id into h;
  for r in select l.account_code ac, nullif(l.tax_tags->>'t1', '') t1, sum(l.debit - l.credit) v
      from journal_lines l join journal_headers jh on jh.id = l.header_id and jh.status = 'approved'
      where l.union_id = s.union_id and l.account_code between '160' and '199' and jh.jdate between s.start_on and p_date
      group by 1, 2 having sum(l.debit - l.credit) <> 0 order by 1, 2 loop
    n := n + 1;
    insert into journal_lines(header_id, union_id, line_no, account_code, debit, credit, tax_tags, memo)
      values (h, s.union_id, n, r.ac, greatest(-r.v, 0), greatest(r.v, 0), case when r.t1 is null then '{}'::jsonb else jsonb_build_object('t1', r.t1) end, '청산 마감');
  end loop;
  if n = 0 then raise exception '맞지울 사업비 잔액이 없습니다.'; end if;
  return h;
end $function$;
revoke all on function _is_cash(text), budget_vs_cash(uuid, integer, date, date), stage_offset_draft(uuid, date) from public, anon;
grant execute on function _is_cash(text), budget_vs_cash(uuid, integer, date, date), stage_offset_draft(uuid, date) to authenticated;

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
CREATE OR REPLACE FUNCTION public._is_cash(c text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$ select c between '101' and '107' or c = '139' $function$
;
select pg_temp.fx('ap_unpaid(uuid,date)', $o$se when jl.account_code between '101' and '107' then 'c$o$, $n$se when _is_cash(jl.account_code) then 'c$n$);
select pg_temp.fx('audit_checks(uuid,date,date)', $o$> 0 and x.account_code between '101' and '107')$o$, $n$> 0 and _is_cash(x.account_code))$n$);
select pg_temp.fx('audit_checks(uuid,date,date)', $o$                else '예산을 ' || to_char(b.actual - b.budget, 'FM999,999,999,999,999') || '원 넘었습니다. 추경·전용 의결 번호를 넣어야 마감됩니다.' end msg
    from budget_vs_actual(p_union, extract(year from p_to)::int, date_trunc('year', p_to)::date, p_to) b
    where b.budget_code not like '%수입%' and b.actual > b.budget and b.actual > 0
      and exists (select 1 from budgets bb where bb.union_id = p_union and bb.fiscal_year = extract(year from p_to)::int)$o$, $n$                else '나간 돈(부가가치세 포함)이 예산을 ' || to_char(b.actual - b.budget, 'FM999,999,999,999,999') || '원 넘었습니다. 추경·전용 의결 번호를 넣어야 마감됩니다.' end msg
    from bc b where b.actual > b.budget and b.actual > 0
    union all
    select 'yellow', 'BUDGET_DUE', b.budget_code || '|' || extract(year from p_to)::int, null::date, null::uuid, b.budget_code, null::text, b.actual + u.amount - b.budget,
           '아직 안 준 돈(미지급금)까지 지급하면 예산을 ' || to_char(b.actual + u.amount - b.budget, 'FM999,999,999,999,999') || '원 넘습니다. 지급하기 전에 추경이나 전용을 준비합니다.'
    from bc b join (select code, sum(amount) amount from ap_unpaid(p_union, p_to) group by 1) u on u.code = b.budget_code where b.actual <= b.budget and b.actual + u.amount > b.budget$n$);
select pg_temp.fx('audit_checks(uuid,date,date)', $o$  with ln as ($o$, $n$  with bc as materialized (select b.* from budget_vs_cash(p_union, extract(year from p_to)::int, date_trunc('year', p_to)::date, p_to) b
    where budget_kind_of(b.budget_code) in ('project', 'operating') and exists (select 1 from budgets bb where bb.union_id = p_union and bb.fiscal_year = extract(year from p_to)::int)),
  ln as ($n$);
select pg_temp.fx('budget_checks(uuid,date)', $o$_to and jl.account_code between '101' and '107' and jl.$o$, $n$_to and _is_cash(jl.account_code) and jl.$n$);
CREATE OR REPLACE FUNCTION public.budget_vs_cash(p_union uuid, p_year integer, p_from date, p_to date)
 RETURNS TABLE(budget_code text, budget numeric, actual numeric, remain numeric, rate numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with act as (select code bc, sum(amount) amt from cash_exec(p_union, p_from, p_to) where kind in ('income', 'project', 'operating') group by 1),
  bud as (select b.bc, b.amount from budget_final(p_union, p_year) b)
  select coalesce(b.bc, a.bc), coalesce(b.amount, 0), coalesce(a.amt, 0), coalesce(b.amount, 0) - coalesce(a.amt, 0),
         case when coalesce(b.amount, 0) = 0 then null else round(coalesce(a.amt, 0) * 100.0 / b.amount, 1) end
  from bud b full join act a on a.bc = b.bc where can_read(p_union) order by 1 $function$
;
select pg_temp.fx('cash_at(uuid,date)', $o$ion and l.account_code between '101' and '107'$o$, $n$ion and _is_cash(l.account_code)$n$);
select pg_temp.fx('cash_exec_raw(uuid,date,date)', $o$        from journal_lines jl join h on h.id = jl.header_id join accounts a on a.union_id = jl.union_id and a.code = jl.account_code),$o$, $n$        from journal_lines jl join h on h.id = jl.header_id join accounts a on a.union_id = jl.union_id and a.code = jl.account_code
        where true and not (jl.account_code in ('138', '270') and exists (select 1 from journal_lines z where z.header_id = jl.header_id and z.account_code = case jl.account_code when '138' then '270' else '138' end))),$n$);
select pg_temp.fx('cash_exec_raw(uuid,date,date)', $o$se when jl.account_code between '101' and '107' then 'c$o$, $n$se when _is_cash(jl.account_code) then 'c$n$);
select pg_temp.fx('cash_flow(uuid,date,date)', $o$  union all select '9.기말 자금', null, '차기이월', close_amt from bal$o$, $n$  union all select '9.기말 자금', null, '차기이월', close_amt from bal
  union all select '9.참고(자금에 넣지 않음)', '138', '예치금(철회 기간이 지나야 쓰는 돈)', v from (select sum(l.debit - l.credit) v from journal_lines l join journal_headers h on h.id = l.header_id and h.status in ('approved', show_draft())
    where l.union_id = p_union and l.account_code = '138' and h.jdate between stage_start(p_union, p_to) and p_to) q where v <> 0$n$);
select pg_temp.fx('cash_flow(uuid,date,date)', $o$_to and l.account_code between '101' and '107')$o$, $n$_to and _is_cash(l.account_code))$n$);
select pg_temp.fx('cash_flow(uuid,date,date)', $o$  where l.account_code not between '101' and '107' group b$o$, $n$  where not _is_cash(l.account_code) and not (l.account_code in ('138', '270') and exists (select 1 from journal_lines z where z.header_id = l.header_id and z.account_code = case l.account_code when '138' then '270' else '138' end)) group b$n$);
select pg_temp.fx('cash_flow(uuid,date,date)', $o$g%' and l.account_code between '101' and '107'),$o$, $n$g%' and _is_cash(l.account_code)),$n$);
select pg_temp.fx('cashbook(uuid,date,date,text)', $o$hid and x.account_code not between '101' and '107'),$o$, $n$hid and not _is_cash(x.account_code)),$n$);
select pg_temp.fx('cashbook(uuid,date,date,text)', $o$1' else l.account_code between '102' and '107' end),$o$, $n$1' else (l.account_code between '102' and '107' or l.account_code = '139') end),$n$);
select pg_temp.fx('closing_draft(uuid,date,text)', $o$  if not can_write(p_union) then raise exception '권한 없음'; end if;$o$, $n$  if not can_write(p_union) then raise exception '권한 없음'; end if;
  if exists (select 1 from progress_periods pp where pp.union_id = p_union and pp.p_to >= date_trunc('year', p_date)) then
    raise exception '이 해는 "기말 수익·원가 인식 확정"을 이미 했습니다. 같은 수익이 두 번 잡히므로 이 초안은 만들지 않습니다. 확정을 취소하면 만들 수 있습니다.'; end if;$n$);
select pg_temp.fx('contract_list(uuid)', $o$()) and l.account_code between '101' and '107'), 0),$o$, $n$()) and _is_cash(l.account_code)), 0),$n$);
select pg_temp.fx('ent_list(uuid,date,date)', $o$2') and x.account_code not between '101' and '107'), 0),$o$, $n$2') and not _is_cash(x.account_code)), 0),$n$);
select pg_temp.fx('fs_cash(uuid,date,date)', $o$_to and l.account_code between '101' and '107')$o$, $n$_to and _is_cash(l.account_code))$n$);
select pg_temp.fx('fs_map(text,text,text)', $o$d '107' then 110$o$, $n$d '107' or p_code = '139' then 110$n$);
select pg_temp.fx('fund_actual(uuid,integer)', $o$  where l.account_code not between '101' and '107' group b$o$, $n$  where not _is_cash(l.account_code) and not (l.account_code in ('138', '270') and exists (select 1 from journal_lines z where z.header_id = l.header_id and z.account_code = case l.account_code when '138' then '270' else '138' end)) group b$n$);
select pg_temp.fx('fund_actual(uuid,integer)', $o$    and l.account_code between '101' and '107'),$o$, $n$    and _is_cash(l.account_code)),$n$);
select pg_temp.fx('fund_checks(uuid,date,date)', $o$.id and c.account_code between '101' and '107' and c.c$o$, $n$.id and _is_cash(c.account_code) and c.c$n$);
select pg_temp.fx('fund_years(uuid)', $o$ion and l.account_code between '101' and '107' and h.s$o$, $n$ion and _is_cash(l.account_code) and h.s$n$);
select pg_temp.fx('pay_method_of(uuid)', $o$.id and c.account_code between '102' and '107') then '$o$, $n$.id and (c.account_code between '102' and '107' or c.account_code = '139')) then '$n$);
select pg_temp.fx('progress_confirm(uuid,date,numeric,numeric,text)', $o$  if exists (select 1 from progress_periods where union_id = p_union and progress_periods.p_to > progress_confirm.p_to) then raise exception '뒤 기간을 이미 확정했습니다. 뒤 기간부터 취소합니다.'; end if;$o$, $n$  if exists (select 1 from progress_periods where union_id = p_union and progress_periods.p_to > progress_confirm.p_to) then raise exception '뒤 기간을 이미 확정했습니다. 뒤 기간부터 취소합니다.'; end if;
  select string_agg(q.jdate || ' ' || coalesce(q.memo, ''), ', ') into memo from (select jh.jdate, jh.memo from journal_headers jh where jh.union_id = p_union and jh.jdate <= progress_confirm.p_to and jh.source = 'manual' and _hdr_live(jh.id)
      and not exists (select 1 from progress_periods pp where pp.header_id = jh.id)
      and (exists (select 1 from journal_lines x where x.header_id = jh.id and x.debit > 0 and x.account_code in ('259', '263', '268')) and exists (select 1 from journal_lines x where x.header_id = jh.id and x.credit > 0 and x.account_code in ('401', '402', '403', '404', '405', '407'))
        or exists (select 1 from journal_lines x where x.header_id = jh.id and x.debit > 0 and x.account_code between '451' and '459') and exists (select 1 from journal_lines x where x.header_id = jh.id and x.credit > 0 and x.account_code in ('198', '199'))) order by 1 limit 3) q;
  if memo is not null then raise exception '선수금을 수익으로 돌리거나 사업비를 원가로 돌린 전표가 이미 있습니다(%). 같은 수익이 두 번 잡히므로 그 전표를 취소한 뒤 확정합니다.', memo; end if;$n$);
select pg_temp.fx('quarter_report(uuid,integer,integer)', $o$n where ac between '101' and '107' and st $o$, $n$n where _is_cash(ac) and st $n$);
select pg_temp.fx('quarter_report(uuid,integer,integer)', $o$   and (l.account_code between '101' and '107' or l.ac$o$, $n$   and (_is_cash(l.account_code) or l.ac$n$);
select pg_temp.fx('report_checks(uuid,date)', $o$.qt and l.account_code between '101' and '107')$o$, $n$.qt and _is_cash(l.account_code))$n$);
select pg_temp.fx('roster_checks(uuid,date,date)', $o$> 0 and x.account_code between '102' and '107'$o$, $n$> 0 and (x.account_code between '102' and '107' or x.account_code = '139')$n$);
select pg_temp.fx('sale_recon(uuid,date)', $o$.id and x.account_code between '101' and '107' and x.c$o$, $n$.id and _is_cash(x.account_code) and x.c$n$);
select pg_temp.fx('sale_recon(uuid,date)', $o$.id and x.account_code between '101' and '107' and x.d$o$, $n$.id and _is_cash(x.account_code) and x.d$n$);
select pg_temp.fx('split_vat_for(uuid)', $o$6','107') then r$o$, $n$6','107','139') then r$n$);
select pg_temp.fx('stage_finish(uuid,date)', $o$  if exists (select 1 from journal_headers where union_id = s.union_id and status <> 'cancelled' and jdate > p_end) then raise exception '끝나는 날(%) 뒤 날짜의 전표가 있습니다.', p_end; end if;$o$, $n$  if exists (select 1 from journal_headers where union_id = s.union_id and status <> 'cancelled' and jdate > p_end) then raise exception '끝나는 날(%) 뒤 날짜의 전표가 있습니다.', p_end; end if;
  select string_agg(q.code || ' ' || q.name || ' ' || to_char(q.amount, 'FM999,999,999,999,990') || '원', ', ') into ms from (select b.* from balance_sheet(s.union_id, p_end) b where b.amount <> 0 and (_is_cash(b.code) or b.code = '138' or b.section = '2.부채') order by b.code limit 6) q;
  if ms is not null then raise exception '통장이나 부채에 잔액이 남아 있어 끝낼 수 없습니다: %. 남은 돈을 나눠 주고 갚을 돈을 정리한 뒤 끝냅니다.', ms; end if;$n$);
select pg_temp.fx('stage_finish(uuid,date)', $o$ stages;$o$, $n$ stages; ms text;$n$);
CREATE OR REPLACE FUNCTION public.stage_offset_draft(p_stage uuid, p_date date)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s stages; h uuid; r record; n int := 0; a numeric; b numeric;
begin
  select * into s from stages where id = p_stage;
  if s.id is null or my_role(s.union_id) is distinct from 'tax' then raise exception '마감 전표는 재무책임자만 만듭니다.'; end if;
  if s.kind <> 'liquidation' or exists (select 1 from stages x where x.union_id = s.union_id and x.seq > s.seq) then raise exception '마지막 청산 단계에서만 만듭니다.'; end if;
  if p_date is null or p_date < s.start_on then raise exception '날짜는 단계 시작일(%) 이후로 넣습니다.', s.start_on; end if;
  if exists (select 1 from journal_headers jh where jh.union_id = s.union_id and jh.status = 'draft') then raise exception '결재 안 된 전표가 있습니다. 먼저 결재하거나 지웁니다.'; end if;
  select coalesce(sum(l.debit - l.credit) filter (where l.account_code in ('170', '178', '199')), 0), coalesce(sum(l.debit - l.credit) filter (where l.account_code not in ('170', '178', '199')), 0) into a, b
    from journal_lines l join journal_headers jh on jh.id = l.header_id and jh.status = 'approved'
    where l.union_id = s.union_id and l.account_code between '160' and '199' and jh.jdate between s.start_on and p_date;
  if a <> 0 or b <> 0 then raise exception '아직 분양원가로 돌리지 않은 사업비가 있어 맞지울 수 없습니다(토지 %원, 공사비 등 %원). 기말 수익·원가 인식을 먼저 마칩니다.', to_char(a, 'FM999,999,999,999,990'), to_char(b, 'FM999,999,999,999,990'); end if;
  insert into journal_headers(union_id, jdate, kind, memo, source) values (s.union_id, p_date, 'closing', '사업비 누계와 분양원가 대체 계정 맞지우기(청산 마감)', 'manual') returning id into h;
  for r in select l.account_code ac, nullif(l.tax_tags->>'t1', '') t1, sum(l.debit - l.credit) v
      from journal_lines l join journal_headers jh on jh.id = l.header_id and jh.status = 'approved'
      where l.union_id = s.union_id and l.account_code between '160' and '199' and jh.jdate between s.start_on and p_date
      group by 1, 2 having sum(l.debit - l.credit) <> 0 order by 1, 2 loop
    n := n + 1;
    insert into journal_lines(header_id, union_id, line_no, account_code, debit, credit, tax_tags, memo)
      values (h, s.union_id, n, r.ac, greatest(-r.v, 0), greatest(r.v, 0), case when r.t1 is null then '{}'::jsonb else jsonb_build_object('t1', r.t1) end, '청산 마감');
  end loop;
  if n = 0 then raise exception '맞지울 사업비 잔액이 없습니다.'; end if;
  return h;
end $function$
;
select pg_temp.fx('vat_allocation(uuid,date,date)', $o$35' and l.account_code not between '101' and '107' and l.a$o$, $n$35' and not _is_cash(l.account_code) and l.a$n$);
