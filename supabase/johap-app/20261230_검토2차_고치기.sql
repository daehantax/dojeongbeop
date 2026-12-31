-- v51 전 주기 검토 2차 고치기 (2026-12-30)
set local check_function_bodies = off;
-- 1) TP-03·TP-06·TP-10 전표를 지우거나 취소하면 대장도 되돌린다  2) RC-03·RC-04 이주비 대출이 닫힌 날까지만 이자
-- 3) TX-03 대체전표에서 취소·음수 매입세액을 뺀다  4) TX-04 정산 뒤 결재된 전표의 추가 정산
alter table land_payments add column if not exists seq bigint generated always as identity;
alter table land_payments add column if not exists prev jsonb;
alter table land_payments add column if not exists undone boolean not null default false;
comment on column land_payments.prev is '이 지급 전의 필지 상태. 전표를 지우거나 취소하면 이 값으로 되돌린다.';
comment on column land_payments.undone is '전표가 지워지거나 취소돼 대장에서 뺀 지급.';
alter table refund_payments add column if not exists undone boolean not null default false;
comment on column refund_payments.undone is '전표가 지워지거나 취소돼 지급 누계에서 뺀 지급.';
create table if not exists vat_settle_items (
  union_id uuid not null references unions(id) on delete cascade,
  plan_id uuid not null references vat_area_plans(id) on delete cascade,
  settle_header uuid not null references journal_headers(id) on delete cascade,
  header_id uuid not null references journal_headers(id) on delete cascade,
  pct numeric not null,
  primary key (settle_header, header_id));
comment on table vat_settle_items is '공통매입세액 정산에 들어간 전표와 그때 과세 비율. 여기 없는 전표는 아직 정산하지 않은 것으로 본다.';
create index if not exists vat_settle_items_header on vat_settle_items(header_id);
create index if not exists vat_settle_items_plan on vat_settle_items(plan_id);
alter table vat_settle_items enable row level security;
drop policy if exists vat_settle_items_read on vat_settle_items;
create policy vat_settle_items_read on vat_settle_items for select using (can_read(union_id));
revoke all on vat_settle_items from anon, public, authenticated;
grant select on vat_settle_items to authenticated;

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := pg_get_functiondef(f::regprocedure); c int := (length(d) - length(replace(d, o, ''))) / length(o);
begin
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
select pg_temp.fx('_hdr_live(uuid)', $o$r and rv.status <> 'cancelled')$o$, $n$r and rv.status = 'approved')$n$);
CREATE OR REPLACE FUNCTION public._ledger_undo(p_header uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p land_payments; r refund_payments; s move_settlements;
begin
  select * into p from land_payments where header_id = p_header and not undone limit 1;
  if p.id is not null then
    update land_parcels l set paid = (p.prev->>'paid')::numeric,
        state = case when l.state = case p.kind when 'balance' then 'owned' when 'forfeit' then 'none' when 'return' then 'none' else 'contract' end then p.prev->>'state' else l.state end,
        contract_on = case when p.kind in ('forfeit', 'return') then (p.prev->>'contract_on')::date else l.contract_on end,
        balance_due = case when p.kind in ('forfeit', 'return') then (p.prev->>'balance_due')::date else l.balance_due end,
        reg_on = case when p.kind = 'balance' then (p.prev->>'reg_on')::date else l.reg_on end
      where l.id = p.parcel_id and p.prev is not null;
    update land_payments set undone = true where id = p.id;
  end if;
  for r in select * from refund_payments where header_id = p_header and not undone loop
    update refunds set paid_total = paid_total - r.amount, interest_total = interest_total - r.interest, wht_total = wht_total - r.wht,
        state = case when state = 'paid' then 'confirmed' else state end where id = r.refund_id;
    update refund_payments set undone = true where id = r.id;
  end loop;
  -- 신탁 이전을 되돌려도 만들어 둔 조합원·물건은 남겨 두고, 다시 넘길 때 그대로 쓴다
  update join_contracts set state = 'deposit', trust_on = null, trust_header = null where trust_header = p_header and state = 'member';
  update join_contracts set state = 'apply', deposit_on = null, deposit_header = null where deposit_header = p_header and state = 'deposit';
  update move_interest set accrual_header = null where accrual_header = p_header;
  for s in select * from move_settlements where header_id = p_header loop
    delete from move_settlements where id = s.id;
    perform _move_reopen(s.union_id, s.unit_id, s.sdate);
  end loop;
end $function$
;
CREATE OR REPLACE FUNCTION public._ledger_undo_block(p_header uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p record; j record; pl record;
begin
  select lp.*, l.lot, l.state pstate, l.contract_on pcon, l.paid ppaid into p from land_payments lp join land_parcels l on l.id = lp.parcel_id where lp.header_id = p_header and not lp.undone limit 1;
  if p.id is not null then
    if exists (select 1 from land_payments q where q.parcel_id = p.parcel_id and q.seq > p.seq and not q.undone) then
      return p.lot || ': 이 지급 뒤에 넣은 지급이나 해약이 있습니다. 토지 확보 대장에서 뒤의 전표부터 지우거나 취소합니다.'; end if;
    if p.kind in ('forfeit', 'return') and (p.pcon is not null or p.ppaid > 0) then
      return p.lot || ': 해약한 뒤 새 계약일을 넣었습니다. 새 계약 내용을 먼저 지우고 해약 전표를 되돌립니다.'; end if;
  end if;
  select c.name into j from join_contracts c where c.deposit_header = p_header and (c.state <> 'deposit' or exists (select 1 from refunds f where f.join_id = c.id and f.state <> 'cancelled')) order by c.no limit 1;
  if j.name is not null then return j.name || ': 예치한 뒤 신탁 이전이나 환급 처리가 이어졌습니다. 뒤의 처리부터 되돌린 다음 예치 전표를 지우거나 취소합니다.'; end if;
  select c.name into j from join_contracts c where c.trust_header = p_header and (c.state <> 'member' or exists (select 1 from refunds f where f.join_id = c.id and f.state <> 'cancelled')) order by c.no limit 1;
  if j.name is not null then return j.name || ': 신탁계좌로 넘긴 뒤 환급·승계 처리가 이어졌습니다. 뒤의 처리부터 되돌린 다음 이전 전표를 지우거나 취소합니다.'; end if;
  select x.* into pl from vat_area_plans x where x.settle_header = p_header or exists (select 1 from vat_settle_items i where i.settle_header = p_header and i.plan_id = x.id) limit 1;
  if pl.id is not null then
    if exists (select 1 from vat_area_plans x where x.union_id = pl.union_id and x.asof > pl.asof and _vat_live(x.settle_header)) then
      return pl.asof || ' 면적 표 뒤에 정산한 표가 있습니다. 뒤의 정산 전표부터 되돌립니다.'; end if;
    if pl.settle_header = p_header and exists (select 1 from vat_settle_items i where i.plan_id = pl.id and i.settle_header <> p_header and _vat_live(i.settle_header)) then
      return pl.asof || ' 면적 표의 추가 정산 전표가 있습니다. 추가 정산 전표부터 되돌립니다.'; end if;
  end if;
  return null;
end $function$
;
CREATE OR REPLACE FUNCTION public._move_close(p_loan uuid, p_date date)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare b record; m0 date := date_trunc('month', p_date)::date; nm text; c numeric;
begin
  update move_loans set closed_on = p_date where id = p_loan;
  select coalesce(sum(x.amount), 0) into c from move_interest_calc(p_loan, m0) x;
  select i.month, i.amount, i.accrual_header, i.calc_amount into b from move_interest i where i.loan_id = p_loan and i.amount <> 0
    and ((i.month > m0 and (i.accrual_header is not null or i.amount <> i.calc_amount)) or (i.month = m0 and i.accrual_header is not null and i.amount <> c))
    order by i.month limit 1;
  if b.month is not null then
    select u.dong || '동 ' || u.ho || '호' into nm from move_loans ml join units u on u.id = ml.unit_id where ml.id = p_loan;
    if b.accrual_header is not null then raise exception '% %년 %월 이자는 이미 미수이자 전표로 잡았습니다. 대출이 %에 끝나므로 그 전표를 지우거나 취소한 뒤 다시 합니다.', nm, extract(year from b.month), extract(month from b.month), p_date; end if;
    raise exception '% %년 %월 이자(%)를 손으로 고쳐 두었습니다. 대출이 %에 끝나므로 이자 내역에서 그 달 금액을 0으로 고친 뒤 다시 합니다.', nm, extract(year from b.month), extract(month from b.month), b.amount, p_date;
  end if;
  delete from move_interest i where i.loan_id = p_loan and i.month > m0 and i.accrual_header is null;
  perform _move_interest_one(p_loan, m0);
end $function$
;
CREATE OR REPLACE FUNCTION public._move_interest_one(p_loan uuid, p_month date)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare c record; l record; m0 date := date_trunc('month', p_month)::date;
begin
  select ml.id, ml.union_id, s.withholding into l from move_loans ml join move_sources s on s.id = ml.source_id where ml.id = p_loan;
  select * into c from move_interest_calc(p_loan, m0);
  if c.days is null then
    delete from move_interest i where i.loan_id = p_loan and i.month = m0 and i.accrual_header is null and (i.amount = i.calc_amount or i.amount = 0);
    return 0;
  end if;
  insert into move_interest(union_id, loan_id, month, from_on, to_on, days, rate, calc_amount, amount, withholding)
  values (l.union_id, p_loan, m0, c.from_on, c.to_on, c.days, c.rate, c.amount, c.amount, case when l.withholding then move_wht(c.amount) else 0 end)
  on conflict (loan_id, month) do update set from_on = excluded.from_on, to_on = excluded.to_on, days = excluded.days, rate = excluded.rate,
    amount = case when move_interest.amount = move_interest.calc_amount and move_interest.accrual_header is null then excluded.calc_amount else move_interest.amount end,
    withholding = case when move_interest.amount = move_interest.calc_amount and move_interest.accrual_header is null then excluded.withholding else move_interest.withholding end,
    calc_amount = excluded.calc_amount;
  return 1;
end $function$
;
CREATE OR REPLACE FUNCTION public._move_reopen(p_union uuid, p_unit uuid, p_date date)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare l record;
begin
  for l in update move_loans set closed_on = null where union_id = p_union and unit_id = p_unit and closed_on = p_date returning id loop
    perform _move_interest_one(l.id, p_date);
  end loop;
end $function$
;
select pg_temp.fx('_vat_live(uuid)', $o$r and rv.status <> 'cancelled')$o$, $n$r and rv.status = 'approved')$n$);
CREATE OR REPLACE FUNCTION public._vat_settle_rows(p_plan uuid)
 RETURNS TABLE(header_id uuid, account_code text, vat numeric, applied_pct numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with p as (select * from vat_area_plans where id = p_plan and can_read(union_id)),
  h as (
    select h.id, h.jdate, h.reverses, sum(l.debit - l.credit) filter (where l.account_code = '135') vat,
           (array_agg(l.tax_tags) filter (where l.account_code = '135' and l.tax_tags ? 't3'))[1] vtags
    from p join journal_headers h on h.union_id = p.union_id and h.jdate < p.asof join journal_lines l on l.header_id = h.id
    where h.status = 'approved' and h.source not like 'opening%' and h.source <> 'vatalloc'
      and not exists (select 1 from journal_headers o where o.id = h.reverses and o.source = 'vatalloc')
    group by h.id, h.jdate, h.reverses having sum(l.debit - l.credit) filter (where l.account_code = '135') <> 0),
  c as (
    select distinct on (h.id) h.id header_id, l.account_code, l.tax_tags
    from h join journal_lines l on l.header_id = coalesce(h.reverses, h.id)  -- 취소전표는 원래 전표의 원가 계정과 꼬리표를 따른다
    where l.account_code <> '135' and l.account_code not between '101' and '107' and l.account_code not in ('253', '262', '254', '255')
    order by h.id, (l.debit > 0) desc, greatest(l.debit, l.credit) desc)
  select h.id, c.account_code, h.vat,
         coalesce((select i.pct from vat_settle_items i join vat_area_plans x on x.id = i.plan_id where i.header_id = h.id and _vat_live(i.settle_header) order by x.asof desc limit 1), vat_pct_at(p.union_id, h.jdate))
  from h cross join p join c on c.header_id = h.id where coalesce(c.tax_tags->>'t3', h.vtags->>'t3') = 'common'
$function$
;
select pg_temp.fx('join_to_trust(uuid,date,uuid[])', $o$  if n = 0 then raise exception '넘길 사람이 없습니다. 예치한 날부터 30일이 지났고 철회·환급 건이 없는 사람만 넘깁니다.'; end if;$o$, $n$  if n = 0 then raise exception '넘길 사람이 없습니다. 예치한 날부터 30일이 지났고 철회·환급 건이 없는 사람만 넘깁니다.'; end if;
  if exists (select 1 from join_contracts j join journal_headers rv on rv.reverses = j.deposit_header and rv.status = 'draft' where j.union_id = p_union and j.state = 'deposit' and p_date > j.deposit_on + 30 and (p_ids is null or j.id = any(p_ids))) then
    raise exception '예치 전표의 취소전표가 아직 결재 전인 사람이 있습니다. 취소전표를 결재하거나 지운 뒤 넘깁니다.'; end if;$n$);
select pg_temp.fx('land_pay(uuid,date,text,numeric,text)', $o$eader_id) values (p_id, l.union_id, p_date, p_kind, amt, h);$o$, $n$eader_id, prev) values (p_id, l.union_id, p_date, p_kind, amt, h, pj);$n$);
select pg_temp.fx('land_pay(uuid,date,text,numeric,text)', $o$  if not exists (select 1 from accounts a where a.union_id = l.union_id and a.code = p_bank and (a.code between '101' and '107' or a.code = '139')) then raise exception '계좌는 통장(101~107)이나 139 신탁계좌 가운데 고릅니다.'; end if;$o$, $n$  if not exists (select 1 from accounts a where a.union_id = l.union_id and a.code = p_bank and (a.code between '101' and '107' or a.code = '139')) then raise exception '계좌는 통장(101~107)이나 139 신탁계좌 가운데 고릅니다.'; end if;
  if exists (select 1 from land_payments lp join journal_headers rv on rv.reverses = lp.header_id and rv.status = 'draft' where lp.parcel_id = p_id and not lp.undone) then
    raise exception '이 필지 지급 전표의 취소전표가 아직 결재 전입니다. 취소전표를 결재하거나 지운 뒤 넣습니다.'; end if;
  pj := jsonb_build_object('paid', l.paid, 'state', l.state, 'contract_on', l.contract_on, 'balance_due', l.balance_due, 'reg_on', l.reg_on);$n$);
select pg_temp.fx('land_pay(uuid,date,text,numeric,text)', $o$declare l land_p$o$, $n$declare pj jsonb; l land_p$n$);
select pg_temp.fx('move_carry(uuid,uuid,date)', $o$      update move_loans set closed_on = p_date, note = concat_ws(' · ', note, '조합원 변동으로 승계') where id = l.id;$o$, $n$      perform _move_close(l.id, p_date);
      update move_loans set note = concat_ws(' · ', note, '조합원 변동으로 승계') where id = l.id;$n$);
select pg_temp.fx('move_checks(uuid,date,date)', $o$    msg := to_char(pm, 'YYYY"년" FMMM"월"') || ' 이자 내역이 없는 대출이 ' || n || '건 있습니다. 이주비 원장에서 [이자 계산]을 누릅니다.'; return next;
  end if;$o$, $n$    msg := to_char(pm, 'YYYY"년" FMMM"월"') || ' 이자 내역이 없는 대출이 ' || n || '건 있습니다. 이주비 원장에서 [이자 계산]을 누릅니다.'; return next;
  end if;
  for r in select ml.id, ml.closed_on, u.dong || '동 ' || u.ho || '호' nm, sum(i.amount) amt from move_interest i join move_loans ml on ml.id = i.loan_id join units u on u.id = ml.unit_id
           where i.union_id = p_union and i.month >= ml.closed_on and i.amount <> 0 group by ml.id, ml.closed_on, u.dong, u.ho loop
    lv := 'yellow'; cd := 'MOVE_INT_AFTER'; rf := r.id::text; acc := '이주비 원장 · ' || r.nm; amt := r.amt;
    msg := r.nm || ': 대출이 ' || r.closed_on || '에 끝났는데 뒤 달 이자가 남아 있습니다. 이주비 원장에서 [이자 계산]을 다시 누르고, 그래도 남으면 그 달 금액을 0으로 고칩니다.'; return next;
  end loop;$n$);
select pg_temp.fx('move_interest_run(uuid,date,date)', $o$    for l in select ml.id, s.withholding from move_loans ml join move_sources s on s.id = ml.source_id where ml.union_id = p_union loop
      select * into c from move_interest_calc(l.id, mth);
      if c.days is null then continue; end if;
      insert into move_interest(union_id, loan_id, month, from_on, to_on, days, rate, calc_amount, amount, withholding)
      values (p_union, l.id, mth, c.from_on, c.to_on, c.days, c.rate, c.amount, c.amount, case when l.withholding then move_wht(c.amount) else 0 end)
      on conflict (loan_id, month) do update set from_on = excluded.from_on, to_on = excluded.to_on, days = excluded.days, rate = excluded.rate,
        amount = case when move_interest.amount = move_interest.calc_amount and move_interest.accrual_header is null then excluded.calc_amount else move_interest.amount end,
        withholding = case when move_interest.amount = move_interest.calc_amount and move_interest.accrual_header is null then excluded.withholding else move_interest.withholding end,
        calc_amount = excluded.calc_amount;
      n := n + 1;$o$, $n$    for l in select ml.id from move_loans ml where ml.union_id = p_union loop
      n := n + _move_interest_one(l.id, mth);$n$);
select pg_temp.fx('move_interest_run(uuid,date,date)', $o$record; c record; n int :=$o$, $n$record; n int :=$n$);
select pg_temp.fx('move_settle(uuid,uuid,date,text,numeric,text,text)', $o$  update move_loans set closed_on = p_date where unit_id = p_unit and closed_on is null and loan_on <= p_date;$o$, $n$$n$);
select pg_temp.fx('move_settle(uuid,uuid,date,text,numeric,text,text)', $o$  if u.dong is null then raise exception '물건을 찾을 수 없습니다.'; end if;$o$, $n$  if u.dong is null then raise exception '물건을 찾을 수 없습니다.'; end if;
  -- 먼저 대출을 닫아 이자를 상계일 전날까지로 맞춘 뒤 잔액을 센다
  for l in select ml.id from move_loans ml where ml.unit_id = p_unit and ml.closed_on is null and ml.loan_on <= p_date loop perform _move_close(l.id, p_date); end loop;$n$);
select pg_temp.fx('move_settle_undo(uuid)', $o$  delete from move_settlements where id = p_id;$o$, $n$  delete from move_settlements where id = p_id;
  perform _move_reopen(s.union_id, s.unit_id, s.sdate);$n$);
select pg_temp.fx('move_settle_undo(uuid)', $o$  update move_loans set closed_on = null where unit_id = s.unit_id and closed_on = s.sdate;$o$, $n$$n$);
select pg_temp.fx('move_settle_undo(uuid)', $o$proved' then raise exception '상계 전표가 이미 결재됐습니다. 전표 화면에서 취소전표를 만든 뒤 지웁니다.'; en$o$, $n$proved' and not exists (select 1 from journal_headers q where q.reverses = s.header_id and q.status = 'approved') then raise exception '상계 전표가 이미 결재됐습니다. 전표 화면에서 취소전표를 만들어 결재하면 상계도 함께 취소됩니다.'; en$n$);
select pg_temp.fx('refund_list(uuid)', $o$d = f.id), f.not$o$, $n$d = f.id and not p.undone), f.not$n$);
select pg_temp.fx('refund_pay(uuid,date,numeric,numeric,numeric,text)', $o$  if f.state <> 'confirmed' then raise exception '확정한 환급 건만 지급합니다.'; end if;$o$, $n$  if f.state <> 'confirmed' then raise exception '확정한 환급 건만 지급합니다.'; end if;
  if exists (select 1 from refund_payments p join journal_headers rv on rv.reverses = p.header_id and rv.status = 'draft' where p.refund_id = f.id and not p.undone) then
    raise exception '이 건 지급 전표의 취소전표가 아직 결재 전입니다. 취소전표를 결재하거나 지운 뒤 지급합니다.'; end if;$n$);
CREATE OR REPLACE FUNCTION public.trg_ledger_undo()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare msg text;
begin
  if tg_op = 'DELETE' then
    -- 조합을 통째로 지울 때는 대장도 함께 지워지므로 건드리지 않는다
    if old.status <> 'cancelled' and exists (select 1 from unions where id = old.union_id) then
      msg := _ledger_undo_block(old.id); if msg is not null then raise exception '%', msg; end if;
      perform _ledger_undo(old.id);
    end if;
    return old;
  end if;
  if new.reverses is not null then
    if tg_op = 'INSERT' and exists (select 1 from journal_headers o where o.id = new.reverses and o.reverses is not null) then
      raise exception '취소전표는 다시 취소하지 않습니다. 원래 거래를 새 전표로 다시 넣습니다.'; end if;
    if tg_op = 'INSERT' or (new.status = 'approved' and old.status <> 'approved') then
      msg := _ledger_undo_block(new.reverses); if msg is not null then raise exception '%', msg; end if;
    end if;
    if new.status = 'approved' and (tg_op = 'INSERT' or old.status <> 'approved') then perform _ledger_undo(new.reverses); end if;
  elsif tg_op = 'UPDATE' and new.status = 'cancelled' and old.status = 'draft' then
    msg := _ledger_undo_block(new.id); if msg is not null then raise exception '%', msg; end if;
    perform _ledger_undo(new.id);
  end if;
  return null;
end $function$
;
select pg_temp.fx('vat_alloc_post(uuid,date,date)', $o$  insert into journal_lines(header_id, union_id, line_no, account_code, credit, tax_tags, memo)
    select v, p_union, n + 1, '135', sum(debit), tag_default('135'), '불공제 매입세액' from journal_lines where header_id = v;$o$, $n$  insert into journal_lines(header_id, union_id, line_no, account_code, debit, credit, tax_tags, memo)
    select v, p_union, n + 1, '135', greatest(-sum(debit - credit), 0), greatest(sum(debit - credit), 0), tag_default('135'), '불공제 매입세액' from journal_lines where header_id = v having sum(debit - credit) <> 0;$n$);
select pg_temp.fx('vat_alloc_post(uuid,date,date)', $o$    insert into journal_lines(header_id, union_id, line_no, account_code, debit, tax_tags, memo)
      values (v, p_union, n, r.account, r.amt, tag_default(r.account), '불공제 매입세액');$o$, $n$    insert into journal_lines(header_id, union_id, line_no, account_code, debit, credit, tax_tags, memo)
      values (v, p_union, n, r.account, greatest(r.amt, 0), greatest(-r.amt, 0), tag_default(r.account), '불공제 매입세액');$n$);
select pg_temp.fx('vat_alloc_post(uuid,date,date)', $o$, p_to) where nondeductible > 0 group by acco$o$, $n$, p_to) group by account having sum(nondeductible) <> 0 order by acco$n$);
select pg_temp.fx('vat_allocation(uuid,date,date)', $o$rder by l.header_id, (l.d$o$, $n$rder by h.id, (l.d$n$);
select pg_temp.fx('vat_allocation(uuid,date,date)', $o$    select distinct on (l.header_id) l.header_id, l.account_code, case when l.debit > 0 then l.debit else 0 end cost, l.tax_tags, l.partner_id
    from journal_lines l join h on h.id = l.header_id$o$, $n$    select distinct on (h.id) h.id header_id, l.account_code, case when l.debit > 0 then l.debit else 0 end * case when h.reverses is null then 1 else -1 end cost, l.tax_tags, l.partner_id
    from h join journal_lines l on l.header_id = coalesce(h.reverses, h.id)  -- 취소전표는 원래 전표의 원가 계정과 꼬리표를 따른다$n$);
select pg_temp.fx('vat_allocation(uuid,date,date)', $o$, h.memo having $o$, $n$, h.memo, h.reverses having $n$);
select pg_temp.fx('vat_allocation(uuid,date,date)', $o$h.memo, sum(l.de$o$, $n$h.memo, h.reverses, sum(l.de$n$);
select pg_temp.fx('vat_area_checks(uuid,date,date)', $o$      lv := 'yellow'; cd := 'VAT_AREA_SETTLE'; rf := r.id::text; jd := r.asof; acc := '부가세 예정사용면적 표'; amt := r.d;$o$, $n$      lv := 'yellow'; cd := 'VAT_AREA_SETTLE'; rf := r.id::text; jd := r.asof; acc := '부가세 예정사용면적 표'; amt := r.d;
      if r.again then msg := r.asof || ' 면적 표로 정산한 뒤에 그보다 앞 날짜의 공통매입세액 전표가 새로 결재됐습니다. 세무 > 부가세의 면적 표에서 [추가 정산]을 눌러 차액을 맞춥니다.'; return next; continue; end if;$n$);
select pg_temp.fx('vat_area_checks(uuid,date,date)', $o$  for r in select p.id, p.asof, p.stage, (select coalesce(sum(abs(s.diff)), 0) from vat_settle_preview(p.id) s) d from vat_area_plans p
           where p.union_id = p_union and p.stage in ('mgmt', 'final') and p.asof <= p_day and not _vat_live(p.settle_header)$o$, $n$  for r in select p.id, p.asof, p.stage, _vat_live(p.settle_header) again, (select coalesce(sum(abs(s.diff)), 0) from vat_settle_preview(p.id) s) d from vat_area_plans p
           where p.union_id = p_union and (p.stage in ('mgmt', 'final') or _vat_live(p.settle_header)) and p.asof <= p_day$n$);
select pg_temp.fx('vat_settle_post(uuid,date)', $o$  update vat_area_plans set settle_header = v, settle_on = p_date where id = p_plan;$o$, $n$  -- 이번 정산에 들어간 전표를 적어 둔다. 뒤에 결재된 앞 날짜 전표는 여기 없으므로 추가 정산 대상이 된다.
  insert into vat_settle_items(union_id, plan_id, settle_header, header_id, pct)
    select p.union_id, p.id, v, x.header_id, _vat_pct(p) from _vat_settle_rows(p_plan) x
    where not exists (select 1 from vat_settle_items i where i.plan_id = p.id and i.header_id = x.header_id and _vat_live(i.settle_header));
  if not again then update vat_area_plans set settle_header = v, settle_on = p_date where id = p_plan; end if;$n$);
select pg_temp.fx('vat_settle_post(uuid,date)', $o$  if not exists (select 1 from vat_settle_preview(p_plan) where diff <> 0) then raise exception '정산할 차액이 없습니다. 이 표의 시작일 전에 생긴 공통매입세액이 없거나 비율이 같습니다.'; end if;
  tag := '공통매입세액 정산 · 면적 표 ' || p.asof || ' · 과세 비율 ' || trim(to_char(_vat_pct(p), 'FM990.0999')) || '%';$o$, $n$  if not exists (select 1 from vat_settle_preview(p_plan) where diff <> 0) then
    if again then raise exception '이미 정산했고, 그 뒤 새로 결재된 앞 날짜 전표도 없습니다.'; end if;
    raise exception '정산할 차액이 없습니다. 이 표의 시작일 전에 생긴 공통매입세액이 없거나 비율이 같습니다.'; end if;
  tag := '공통매입세액 ' || case when again then '추가 ' else '' end || '정산 · 면적 표 ' || p.asof || ' · 과세 비율 ' || trim(to_char(_vat_pct(p), 'FM990.0999')) || '%';$n$);
select pg_temp.fx('vat_settle_post(uuid,date)', $o$  if _vat_live(p.settle_header) then raise exception '이미 정산 전표가 있습니다.'; end if;$o$, $n$  again := _vat_live(p.settle_header);
  if exists (select 1 from journal_headers rv where rv.status = 'draft' and (rv.reverses = p.settle_header or rv.reverses in (select i.settle_header from vat_settle_items i where i.plan_id = p.id))) then
    raise exception '정산 전표의 취소전표가 아직 결재 전입니다. 취소전표를 결재하거나 지운 뒤 정산합니다.'; end if;$n$);
select pg_temp.fx('vat_settle_post(uuid,date)', $o$ag text;$o$, $n$ag text; again boolean;$n$);
select pg_temp.fx('vat_settle_preview(uuid)', $o$  with p as (select * from vat_area_plans where id = p_plan and can_read(union_id)),
  h as (
    select h.id, h.jdate, sum(l.debit - l.credit) filter (where l.account_code = '135') vat,
           (array_agg(l.tax_tags) filter (where l.account_code = '135' and l.tax_tags ? 't3'))[1] vtags
    from p join journal_headers h on h.union_id = p.union_id and h.jdate < p.asof join journal_lines l on l.header_id = h.id
    where h.status = 'approved' and h.source not like 'opening%' and h.source <> 'vatalloc' and h.reverses is null
      and not exists (select 1 from journal_headers rv where rv.reverses = h.id and rv.status <> 'cancelled')
    group by h.id, h.jdate having sum(l.debit - l.credit) filter (where l.account_code = '135') <> 0),
  c as (
    select distinct on (l.header_id) l.header_id, l.account_code, l.tax_tags
    from journal_lines l join h on h.id = l.header_id
    where l.account_code <> '135' and l.account_code not between '101' and '107' and l.account_code not in ('253', '262', '254', '255')
    order by l.header_id, (l.debit > 0) desc, greatest(l.debit, l.credit) desc),
  r as (select h.jdate, h.vat, c.account_code from h join c on c.header_id = h.id where coalesce(c.tax_tags->>'t3', h.vtags->>'t3') = 'common')
  select r.account_code, a.name, sum(r.vat), sum(round(r.vat * vat_applied_pct(p.union_id, r.jdate) / 100)), sum(round(r.vat * _vat_pct(p) / 100)),
         sum(round(r.vat * _vat_pct(p) / 100)) - sum(round(r.vat * vat_applied_pct(p.union_id, r.jdate) / 100))
  from r cross join p left join accounts a on a.union_id = p.union_id and a.code = r.account_code$o$, $n$  select r.account_code, a.name, sum(r.vat), sum(round(r.vat * r.applied_pct / 100)), sum(round(r.vat * _vat_pct(p) / 100)),
         sum(round(r.vat * _vat_pct(p) / 100)) - sum(round(r.vat * r.applied_pct / 100))
  from vat_area_plans p cross join lateral _vat_settle_rows(p.id) r left join accounts a on a.union_id = p.union_id and a.code = r.account_code
  where p.id = p_plan and can_read(p.union_id)$n$);
drop function public.vat_applied_pct(uuid, date);
revoke execute on function public._ledger_undo_block(uuid), public._ledger_undo(uuid), public.trg_ledger_undo() from public, anon, authenticated;
revoke execute on function public._move_interest_one(uuid, date), public._move_close(uuid, date), public._move_reopen(uuid, uuid, date), public._vat_settle_rows(uuid) from public, anon;
drop trigger if exists trg_ledger_undo_del on journal_headers;
create trigger trg_ledger_undo_del before delete on journal_headers for each row execute function trg_ledger_undo();
drop trigger if exists trg_ledger_undo_upd on journal_headers;
create trigger trg_ledger_undo_upd after insert or update of status on journal_headers for each row execute function trg_ledger_undo();
