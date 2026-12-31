-- 전 주기 검토 2차~5차 고치기를 한 번에 적용하는 파일입니다. 하나라도 어긋나면 아무것도 바뀌지 않습니다.
begin;
do $chk$ begin
  if to_regclass('public.vat_settle_items') is not null then raise exception '이미 적용되어 있습니다. 다시 실행하지 않아도 됩니다.'; end if;
end $chk$;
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
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');  -- 윈도우에서 복사하면 줄 끝에 붙는 글자를 뺀다
  c := (length(d) - length(replace(d, o, ''))) / length(o);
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
-- v52 전 주기 검토 3차 고치기 (2026-12-30)
set local check_function_bodies = off;
-- 1) BK-03 단계 인계 때 사업비·차감 계정의 구분 꼬리표를 함께 넘긴다
-- 2) BK-04 분양원가 대체 초안은 사업비 계정을 직접 줄이지 않고 차감 계정(198·199)을 쓴다
-- 3) BK-06 미분양 대체에서 토지 성격 사업비(철거비 등)는 건설용지가 아니라 미완성건물 쪽에서 뺀다

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');  -- 윈도우에서 복사하면 줄 끝에 붙는 글자를 뺀다
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
select pg_temp.fx('closing_draft(uuid,date,text)', $o$        union all select 10, b.code, -b.total, null, null from segment_bs(p_union, p_date) b where b.cls = 'split' and b.section = '1.자산' and b.total <> 0 and b.code not in ('198', '199')
        union all select 20, b.code, -b.general, 'general', '분양원가 대체액 정리(일반분양분)' from segment_bs(p_union, p_date) b where b.code in ('198', '199') and b.section = '1.자산' and b.general <> 0
        union all select 21, b.code, -b.member, 'member', '분양원가 대체액 정리(조합원분)' from segment_bs(p_union, p_date) b where b.code in ('198', '199') and b.section = '1.자산' and b.member <> 0
        union all select 22, b.code, -b.member_store, 'member_store', '분양원가 대체액 정리(조합원 상가분)' from segment_bs(p_union, p_date) b where b.code in ('198', '199') and b.section = '1.자산' and b.member_store <> 0$o$, $n$        -- 사업비 계정(160~197)은 쓴 돈의 누계라 그대로 두고, 차감 계정으로 뺀다. 건설용지(170·178)는 199, 나머지는 198.
        union all select 20, c.a, -(c.g - case c.a when '199' then v_r9 else v_r - v_r9 end), 'general', '분양원가 대체(일반분양분)' from c where c.g - case c.a when '199' then v_r9 else v_r - v_r9 end <> 0
        union all select 21, c.a, -case c.a when '199' then v_r9 else v_r - v_r9 end, 'rental', '분양원가 대체(임대주택 몫)' from c where case c.a when '199' then v_r9 else v_r - v_r9 end <> 0
        union all select 22, c.a, -c.m, 'member', '분양원가 대체(조합원분)' from c where c.m <> 0
        union all select 23, c.a, -c.ms, 'member_store', '분양원가 대체(조합원 상가분)' from c where c.ms <> 0$n$);
select pg_temp.fx('closing_draft(uuid,date,text)', $o$    for r in select * from ($o$, $n$    for r in with c as (select x.a, coalesce(sum(b.general), 0) g, coalesce(sum(b.member), 0) m, coalesce(sum(b.member_store), 0) ms from (values ('198'), ('199')) x(a)
        left join segment_bs(p_union, p_date) b on b.cls = 'split' and b.section = '1.자산' and (b.code in ('170', '178', '199')) = (x.a = '199') group by x.a)
      select * from ($n$);
select pg_temp.fx('closing_draft(uuid,date,text)', $o$    select round((rt->>'r_nl')::numeric + (rt->>'r_l1')::numeric + (rt->>'r_l2')::numeric + coalesce(sum(l.debit - l.credit), 0)) into v_r$o$, $n$    select round((rt->>'r_nl')::numeric + (rt->>'r_l1')::numeric + (rt->>'r_l2')::numeric + coalesce(sum(l.debit - l.credit), 0)),
           round((rt->>'r_l1')::numeric + coalesce(sum(l.debit - l.credit) filter (where l.account_code = '199'), 0)) into v_r, v_r9$n$);
select pg_temp.fx('closing_draft(uuid,date,text)', $o$ '1.자산' and total > 0) th$o$, $n$ '1.자산' having sum(total) > 0) th$n$);
select pg_temp.fx('closing_draft(uuid,date,text)', $o$_r numeric := 0;$o$, $n$_r numeric := 0; v_r9 numeric := 0;$n$);
select pg_temp.fx('stage_carry(uuid)', $o$    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, credit, memo)
      values (h, s.union_id, n, r.account_code, r.partner_id, greatest(r.b, 0), greatest(-r.b, 0),
              '기초 인수' || coalesce(' · ' || (select name from partners where id = r.partner_id), ''));$o$, $n$    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, credit, tax_tags, memo)
      values (h, s.union_id, n, r.account_code, r.partner_id, greatest(r.b, 0), greatest(-r.b, 0), case when r.t1 is null then '{}'::jsonb else jsonb_build_object('t1', r.t1) end,
              '기초 인수' || coalesce(' · ' || (select name from partners where id = r.partner_id), '') || case r.t1 when 'general' then ' · 일반분양분' when 'store' then ' · 일반분양 상가분' when 'rental' then ' · 임대주택분' when 'member' then ' · 조합원분' when 'member_store' then ' · 조합원 상가분' else '' end);$n$);
select pg_temp.fx('stage_carry(uuid)', $o$rtner_id having sum(l.debit - l.credit) <> 0 order by l.account_code loop$o$, $n$rtner_id, t.t1 having sum(l.debit - l.credit) <> 0 order by l.account_code, t.t1 nulls first loop$n$);
select pg_temp.fx('stage_carry(uuid)', $o$           join accounts a on a.union_id = l.union_id and a.code = l.account_code$o$, $n$           join accounts a on a.union_id = l.union_id and a.code = l.account_code
           cross join lateral (select case when a.kind = 'asset' and coalesce(a.seg_class, seg_class_default(a.code, a.kind)) = 'split'
             and coalesce(nullif(l.tax_tags->>'t1', ''), nullif(a.tax_tags->>'t1', ''), 'common') <> coalesce(nullif(a.tax_tags->>'t1', ''), 'common')
             then nullif(l.tax_tags->>'t1', '') end t1) t$n$);
select pg_temp.fx('stage_carry(uuid)', $o$  for r in select l.account_code, l.partner_id, sum(l.debit - l.credit) b$o$, $n$  -- 구분경리에서 나누는 계정(사업비, 198·199)은 구분 꼬리표마다 한 줄씩 넘긴다. 합쳐서 넘기면 일반분양분과 조합원분이 섞인다.
  for r in select l.account_code, l.partner_id, t.t1, sum(l.debit - l.credit) b$n$);
select pg_temp.fx('unsold_draft(uuid,date)', $o$:numeric; gl := (j->'pool'->>'g_l1')::numeric + (j->'pool'->>'g_l2')::numeric;$o$, $n$:numeric + (j->'pool'->>'g_l2')::numeric; gl := (j->'pool'->>'g_l1')::numeric;  -- 기말 인식 전표와 같은 기준: 199 는 170·178 만$n$);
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
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');  -- 윈도우에서 복사하면 줄 끝에 붙는 글자를 뺀다
  c := (length(d) - length(replace(d, o, ''))) / length(o);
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
-- v54 전 주기 검토 5차 고치기 (2026-12-30)
set local check_function_bodies = off;
-- 1) TX-06 세금계산서 발급 대상에서 대체·취소 전표를 뺀다  2) TX-07·TX-08 법인세 화면을 결산 장부와 같은 계약·진행률 누계로 계산
-- 3) BK-01 결재된 전표의 줄을 다른 전표로 옮기지 못하게 하고 차대 점검을 둔다  4) BK-02 첫 단계보다 앞선 전표를 막는다  5) BK-07 조합원 상가 분양수입(404)의 구분

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');  -- 윈도우에서 복사하면 줄 끝에 붙는 글자를 뺀다
  c := (length(d) - length(replace(d, o, ''))) / length(o);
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
-- 새로 만든 함수에 남은 윈도우 줄바꿈 글자를 지운다
do $cr$ declare r record; begin
  for r in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and position(chr(13) in p.prosrc) > 0 loop
    execute replace(pg_get_functiondef(r.oid), chr(13), '');
  end loop;
end $cr$;
select '적용 끝: 함수 '||count(*)||'개(289개면 정상)' as 결과 from pg_proc where pronamespace='public'::regnamespace and prokind='f';
commit;
