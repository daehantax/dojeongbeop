-- v53 전 주기 검토 4차 고치기 (2026-12-30)
set local check_function_bodies = off;
-- 1) RC-02 일반분양 연체료를 회차마다 낸 날을 반영해 계산  2) TP-04 환급 접수 뒤 더 낸 돈
-- 3) TX-01 대체전표에 실제로 쓴 과세 비율을 남긴다  4) TX-05 원천세를 받는 사람별로 나눠 보여 준다
alter table sale_contracts add column if not exists penalty_paid numeric not null default 0 check (penalty_paid >= 0);
comment on column sale_contracts.penalty_paid is '이미 받은 연체료 누계. 계산한 연체료에서 뺀다.';
alter table refunds add column if not exists paid_calc numeric;
comment on column refunds.paid_calc is '접수할 때 대장으로 계산한 낸 돈. 확정할 때 다시 계산한 금액과 다르면 막는다.';
create table if not exists vat_alloc_items (
  union_id uuid not null references unions(id) on delete cascade,
  alloc_header uuid not null references journal_headers(id) on delete cascade,
  header_id uuid not null references journal_headers(id) on delete cascade,
  pct numeric not null,
  primary key (alloc_header, header_id));
comment on table vat_alloc_items is '불공제분 대체전표에 들어간 공통매입세액 전표와 그때 실제로 쓴 과세 비율.';
create index if not exists vat_alloc_items_header on vat_alloc_items(header_id);
alter table vat_alloc_items enable row level security;
drop policy if exists vat_alloc_items_read on vat_alloc_items;
create policy vat_alloc_items_read on vat_alloc_items for select using (can_read(union_id));
revoke all on vat_alloc_items from anon, public, authenticated;
grant select on vat_alloc_items to authenticated;

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := pg_get_functiondef(f::regprocedure); c int := (length(d) - length(replace(d, o, ''))) / length(o);
begin
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
select pg_temp.fx('_ledger_undo_block(uuid)', $o$      return pl.asof || ' 면적 표의 추가 정산 전표가 있습니다. 추가 정산 전표부터 되돌립니다.'; end if;
  end if;$o$, $n$      return pl.asof || ' 면적 표의 추가 정산 전표가 있습니다. 추가 정산 전표부터 되돌립니다.'; end if;
  end if;
  if exists (select 1 from vat_alloc_items a join vat_settle_items i on i.header_id = a.header_id where a.alloc_header = p_header and _vat_live(i.settle_header)) then
    return '이 대체전표에 든 매입세액을 면적 표로 이미 정산했습니다. 정산 전표부터 되돌린 다음 대체전표를 지우거나 취소합니다.'; end if;$n$);
CREATE OR REPLACE FUNCTION public._vat_alloc_pct(p_header uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select i.pct from vat_alloc_items i where i.header_id = p_header and _vat_live(i.alloc_header) limit 1
$function$
;
select pg_temp.fx('_vat_settle_rows(uuid)', $o$mit 1), vat_pct_$o$, $n$mit 1), _vat_alloc_pct(h.id), vat_pct_$n$);
select pg_temp.fx('housing_checks(uuid,date,date)', $o$    msg := r.name || ': 청약 철회 의사가 ' || r.requested_on || '에 도달했습니다. 7일 안에 예치기관에 반환을 요청해야 하는데 아직 확정하지 않았습니다(주택법 제11조의6 제4항).'; return next;$o$, $n$    msg := r.name || ': 청약 철회 의사가 ' || r.requested_on || '에 도달했습니다. 7일 안에 예치기관에 반환을 요청해야 하는데 아직 확정하지 않았습니다(주택법 제11조의6 제4항).'; return next;
  end loop;
  for r in select f.*, j.name, join_paid(j.id) now_paid from refunds f join join_contracts j on j.id = f.join_id where f.union_id = p_union and f.state <> 'cancelled' and f.paid_calc is not null and join_paid(j.id) <> f.paid_calc loop
    lv := 'red'; cd := 'REFUND_PAID_DIFF'; rf := r.id::text; jd := coalesce(r.confirm_on, r.requested_on); acc := '탈퇴·환급 대장 · ' || r.name; pn := r.name; amt := r.now_paid - r.paid_calc;
    msg := r.name || ': 환급을 접수한 뒤 낸 돈이 ' || to_char(r.paid_calc, 'FM999,999,999,999,999') || '원에서 ' || to_char(r.now_paid, 'FM999,999,999,999,999') || '원으로 바뀌었습니다. '
      || case when r.state = 'req' then '탈퇴·환급 대장에서 [낸 돈 다시 계산]을 누릅니다.' else '이미 확정한 건입니다. 확정을 되돌리고 다시 확정하거나 차액을 따로 정리합니다.' end; return next;$n$);
select pg_temp.fx('refund_confirm(uuid,date)', $o$    raise exception '조합원분을 입주 때 이미 정리했습니다. 세무 > 수익·원가 인식에서 입주일 뒤 기간의 확정을 취소한 다음 환급을 확정하고, 다시 확정합니다.'; end if;$o$, $n$    raise exception '조합원분을 입주 때 이미 정리했습니다. 세무 > 수익·원가 인식에서 입주일 뒤 기간의 확정을 취소한 다음 환급을 확정하고, 다시 확정합니다.'; end if;
  if f.paid_calc is not null and join_paid(j.id) <> f.paid_calc then
    raise exception '%: 접수한 뒤 낸 돈이 %원에서 %원으로 바뀌었습니다. [낸 돈 다시 계산]을 누르고 환급금을 확인한 다음 확정합니다.', j.name, to_char(f.paid_calc, 'FM999,999,999,999,999'), to_char(join_paid(j.id), 'FM999,999,999,999,999'); end if;$n$);
select pg_temp.fx('refund_open(uuid,text,date,numeric,text,date,numeric,text)', $o$  insert into refunds(union_id, join_id, kind, requested_on, paid_in, deduct, deduct_basis, amount, due_on, trusted, note)
  values (j.union_id, j.id, p_kind, p_requested, pin, ded, nullif(trim(p_basis), ''), pin - ded, due, j.trust_on is not null, p_note) returning id into rid;$o$, $n$  insert into refunds(union_id, join_id, kind, requested_on, paid_in, deduct, deduct_basis, amount, due_on, trusted, note, paid_calc)
  values (j.union_id, j.id, p_kind, p_requested, pin, ded, nullif(trim(p_basis), ''), pin - ded, due, j.trust_on is not null, p_note, join_paid(j.id)) returning id into rid;$n$);
CREATE OR REPLACE FUNCTION public.refund_refresh(p_id uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare f refunds; now_paid numeric; pin numeric;
begin
  select * into f from refunds where id = p_id;
  if f.id is null or not can_write(f.union_id) then raise exception '권한이 없습니다.'; end if;
  if f.state <> 'req' then raise exception '확정하기 전의 건만 다시 계산합니다.'; end if;
  now_paid := join_paid(f.join_id); pin := f.paid_in + now_paid - coalesce(f.paid_calc, f.paid_in);
  if pin < f.deduct then raise exception '공제액(%)이 낸 돈(%)보다 큽니다. 이 건을 취소하고 다시 접수합니다.', f.deduct, pin; end if;
  update refunds set paid_in = pin, amount = pin - deduct, paid_calc = now_paid where id = p_id;
  return pin;
end $function$
;
CREATE OR REPLACE FUNCTION public.sale_bill_penalty(p_union uuid, p_to date)
 RETURNS TABLE(contract_id uuid, bill_id uuid, penalty numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with b as (
    select sb.id, sb.contract_id, sb.due_date, sb.amount, c.penalty_rate, least(p_to, coalesce(case when c.status = 'cancelled' then c.cancelled_on end, p_to)) e,
           sum(sb.amount) over (partition by sb.contract_id order by sb.due_date, sb.seq, sb.id) - sb.amount prior
    from sale_bills sb join sale_contracts c on c.id = sb.contract_id
    where sb.union_id = p_union and can_read(p_union) and c.seg not in ('member', 'member_store') and c.penalty_rate > 0),
  r as (select sr.contract_id, sr.paid_on, sum(sum(sr.amount)) over (partition by sr.contract_id order by sr.paid_on) cum
        from sale_receipts sr where sr.union_id = p_union and sr.paid_on <= p_to group by 1, 2),
  d as (
    select b.*, b.due_date dt from b where b.due_date < b.e
    union all
    select b.*, r.paid_on from b join r on r.contract_id = b.contract_id and r.paid_on > b.due_date and r.paid_on < b.e),
  s as (
    select d.*, lead(d.dt, 1, d.e) over (partition by d.id order by d.dt) nx,
           coalesce((select r.cum from r where r.contract_id = d.contract_id and r.paid_on <= d.dt order by r.paid_on desc limit 1), 0) paid
    from d)
  select s.contract_id, s.id, round(sum((s.amount - least(s.amount, greatest(0, s.paid - s.prior))) * s.penalty_rate * (s.nx - s.dt) / 365)) from s group by 1, 2
$function$
;
select pg_temp.fx('sale_detail(uuid,date)', $o$    select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'seq', q.seq, 'kind', q.kind, 'due_date', q.due_date, 'amount', q.amount, 'payer', q.payer, 'paid', q.paid_amt, 'penalty', 0) order by q.due_date, q.seq), '[]') into bills
    from (select b.*, least(b.amount, greatest(0, coalesce((select sum(sr.amount) from sale_receipts sr where sr.contract_id = c.id and sr.paid_on <= p_to), 0) - (b.cum - b.amount))) paid_amt$o$, $n$    select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'seq', q.seq, 'kind', q.kind, 'due_date', q.due_date, 'amount', q.amount, 'payer', q.payer, 'paid', q.paid_amt, 'penalty', q.pen) order by q.due_date, q.seq), '[]') into bills
    from (select b.*, least(b.amount, greatest(0, coalesce((select sum(sr.amount) from sale_receipts sr where sr.contract_id = c.id and sr.paid_on <= p_to), 0) - (b.cum - b.amount))) paid_amt,
                 coalesce((select sp.penalty from sale_bill_penalty(c.union_id, p_to) sp where sp.bill_id = b.id), 0) pen$n$);
select pg_temp.fx('sale_ledger(uuid,date)', $o$ x.mpen when x.overdue_amt > 0 and x.first_overdue is not null then round(x.overdue_amt * x.penalty_rate * (p_to - x.first_overdue) / 365) else 0 end,$o$, $n$ x.mpen else greatest(coalesce((select sp.pen from sp where sp.contract_id = x.id), 0) - x.penalty_paid, 0) end,$n$);
select pg_temp.fx('sale_ledger(uuid,date)', $o$        from ba group by 1),$o$, $n$        from ba group by 1),
  sp as (select q.contract_id, sum(q.penalty) pen from sale_bill_penalty(p_union, p_to) q group by 1),$n$);
select pg_temp.fx('vat_alloc_post(uuid,date,date)', $o$    select v, p_union, n + 1, '135', greatest(-sum(debit - credit), 0), greatest(sum(debit - credit), 0), tag_default('135'), '불공제 매입세액' from journal_lines where header_id = v having sum(debit - credit) <> 0;$o$, $n$    select v, p_union, n + 1, '135', greatest(-sum(debit - credit), 0), greatest(sum(debit - credit), 0), tag_default('135'), '불공제 매입세액' from journal_lines where header_id = v having sum(debit - credit) <> 0;
  -- 나중에 면적 표가 바뀌어도 이 전표에 실제로 쓴 비율을 알 수 있게 남긴다
  insert into vat_alloc_items(union_id, alloc_header, header_id, pct)
    select p_union, v, x.header_id, vat_pct_at(p_union, x.jdate) from vat_allocation(p_union, p_from, p_to) x where x.bucket = 'common';$n$);
select pg_temp.fx('vat_allocation(uuid,date,date)', $o$    case r.bk when 'deduct' then r.vat when 'common' then round(r.vat * vat_pct_at(p_union, r.jdate) / 100) else 0 end,
    case r.bk when 'nondeduct' then r.vat when 'common' then r.vat - round(r.vat * vat_pct_at(p_union, r.jdate) / 100) else 0 end,$o$, $n$    case r.bk when 'deduct' then r.vat when 'common' then round(r.vat * r.pct / 100) else 0 end,
    case r.bk when 'nondeduct' then r.vat when 'common' then r.vat - round(r.vat * r.pct / 100) else 0 end,$n$);
select pg_temp.fx('vat_allocation(uuid,date,date)', $o$t h.*, c.account$o$, $n$t h.*, coalesce(_vat_alloc_pct(h.id), vat_pct_at(p_union, h.jdate)) pct, c.account$n$);
select pg_temp.fx('vat_area_checks(uuid,date,date)', $o$    return;
  end if;$o$, $n$    return;
  end if;
  for r in select i.alloc_header id, h.jdate, h.memo, sum(abs(round(q.vat * i.pct / 100) - round(q.vat * vat_pct_at(p_union, o.jdate) / 100))) d
           from vat_alloc_items i join journal_headers h on h.id = i.alloc_header join journal_headers o on o.id = i.header_id
           cross join lateral (select sum(l.debit - l.credit) vat from journal_lines l where l.header_id = o.id and l.account_code = '135') q
           where i.union_id = p_union and h.jdate <= p_day and _vat_live(i.alloc_header) and i.pct <> vat_pct_at(p_union, o.jdate)
             and exists (select 1 from vat_area_plans x where x.union_id = p_union and x.asof <= o.jdate)
             and not exists (select 1 from vat_settle_items si where si.header_id = o.id and _vat_live(si.settle_header))
           group by i.alloc_header, h.jdate, h.memo loop
    if r.d > 0 then
      lv := 'yellow'; cd := 'VAT_AREA_RETRO'; rf := r.id::text; jd := r.jdate; hid := r.id; acc := '부가세 예정사용면적 표'; amt := r.d;
      msg := r.memo || ': 대체한 뒤에 그 기간의 면적 표를 넣거나 고쳐 과세 비율이 달라졌습니다. 신고 전이면 대체전표를 취소하고 다시 만듭니다. 그대로 두면 확정 면적으로 정산할 때 차액을 맞춥니다.'; return next; hid := null;
    end if;
  end loop;$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$ x.jdate $functi$o$, $n$ x.jdate, x.header_id, x.line_no $functi$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$ w on w.header_id = x.header_id$o$, $n$ w on w.id = x.id$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$    from l where k in ('wage', 'biz33', 'other88', 'interest', 'review'))$o$, $n$    from l where k in ('wage', 'biz33', 'other88', 'interest', 'review')),
  -- 뗀 금액은 받는 사람별로 나눈다. 254 줄에 거래처가 있으면 그 사람 몫, 없으면 나머지 사람들에게 계산 세액만큼씩 나눈다.
  c as (select l.header_id, l.partner_id, sum(l.credit - l.debit) amt from journal_lines l
        where l.union_id = p_union and l.account_code = '254' and l.header_id in (select header_id from x) group by 1, 2),
  e as (select x.*, trunc(x.debit * x.rt / 100, -1) + trunc(trunc(x.debit * x.rt / 100, -1) / 10, -1) tax,
               case when exists (select 1 from c where c.header_id = x.header_id and c.partner_id = x.partner_id) then x.partner_id end pool from x),
  p as (select q.header_id, q.pool, (select coalesce(sum(c.amt), 0) from c where c.header_id = q.header_id
                 and case when q.pool is not null then c.partner_id = q.pool else c.partner_id is null or not exists (select 1 from e z where z.header_id = c.header_id and z.pool = c.partner_id) end) amt
        from (select distinct header_id, pool from e) q),
  g as (select e.*, p.amt, sum(e.tax) over s tx, sum(e.debit) filter (where e.tax is null) over s nd, sum(e.debit) over s ad,
               sum(e.tax) over (s order by e.id) ctx, sum(e.debit) filter (where e.tax is null) over (s order by e.id) cnd, sum(e.debit) over (s order by e.id) cad
        from e join p on p.header_id = e.header_id and p.pool is not distinct from e.pool window s as (partition by e.header_id, e.pool)),
  w as (select g.id, case
          when g.nd is null and coalesce(g.tx, 0) = 0 then round(g.amt * g.cad / g.ad) - round(g.amt * (g.cad - g.debit) / g.ad)
          when g.tax is not null and coalesce(g.tx, 0) = 0 then 0
          when g.tax is not null then round(k.known * g.ctx / g.tx) - round(k.known * (g.ctx - g.tax) / g.tx)
          else round((g.amt - k.known) * g.cnd / g.nd) - round((g.amt - k.known) * (g.cnd - g.debit) / g.nd) end amt
        from g cross join lateral (select case when g.nd is null then g.amt else least(coalesce(g.tx, 0), g.amt) end known) k)$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$  w as (select l.header_id, sum(l.credit - l.debit) amt from journal_lines l where l.union_id = p_union and l.account_code = '254' group by 1),$o$, $n$$n$);
revoke execute on function public.sale_bill_penalty(uuid, date), public.refund_refresh(uuid), public._vat_alloc_pct(uuid) from public, anon;
