-- v50 전 주기 검토 1차 고치기 (2026-12-30)
set local check_function_bodies = off;
-- 1) RC-01 기간이 겹친 입금 파일  2) TX-02 겹치는 부가세 대체  3) BK-05 확정 취소 조건
-- 4) TP-07·TP-13 리모델링 공통분 배부  5) TP-01·TP-02 주택조합 입주 정리  6) TP-05 환급 취소 때 미납 회차 되살리기
alter table refunds add column if not exists dropped_bills jsonb not null default '[]'::jsonb;
comment on column refunds.dropped_bills is '환급 확정 때 지운 미납 회차. 환급을 취소하면 되살리고, 확정일 앞 기말 계산에 쓴다.';

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := pg_get_functiondef(f::regprocedure); c int := (length(d) - length(replace(d, o, ''))) / length(o);
begin
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
select pg_temp.fx('import_deposits(uuid,jsonb)', $o$  for r in select * from jsonb_array_elements(p_rows) loop
    insert into deposits(union_id, paid_on, amount, depositor, virtual_account_no, memo, dedupe_key)
    values (p_union, (r->>'date')::date, (r->>'amount')::numeric, r->>'name', nullif(r->>'va',''), r->>'memo', md5(concat_ws('|', r->>'date', r->>'amount', r->>'name', r->>'va', r->>'memo', r->>'seq')))
    on conflict (union_id, dedupe_key) do nothing;
    if found then n := n + 1; end if;$o$, $n$  -- 파일 안의 줄 번호를 쓰지 않는다. 날짜·금액·입금자·가상계좌·메모가 같은 입금이 파일에 있는 수만큼만 채운다.
  -- 기간이 겹친 파일을 올려도 이미 들어온 입금은 건너뛰고, 같은 날 같은 금액을 두 번 낸 입금은 두 건으로 남는다.
  for g in select (x->>'date')::date dt, round((x->>'amount')::numeric) am, coalesce(x->>'name', '') nm, nullif(x->>'va', '') va, coalesce(x->>'memo', '') me, count(*)::int cnt
           from jsonb_array_elements(p_rows) x group by 1, 2, 3, 4, 5 order by 1 loop
    select count(*) into have from deposits d where d.union_id = p_union and d.paid_on = g.dt and d.amount = g.am and coalesce(d.depositor, '') = g.nm
      and d.virtual_account_no is not distinct from g.va and coalesce(d.memo, '') = g.me;
    for k in have + 1 .. g.cnt loop
      insert into deposits(union_id, paid_on, amount, depositor, virtual_account_no, memo, dedupe_key)
      values (p_union, g.dt, g.am, g.nm, g.va, g.me, md5(concat_ws('|', 'n', g.dt, g.am, g.nm, coalesce(g.va, ''), g.me, k)))
      on conflict (union_id, dedupe_key) do nothing;
      if found then n := n + 1; end if;
    end loop;$n$);
select pg_temp.fx('import_deposits(uuid,jsonb)', $o$declare r jsonb; n int := 0;$o$, $n$declare g record; n int := 0; have int;$n$);
select pg_temp.fx('progress_calc_j(uuid,date,numeric,numeric)', $o$    select coalesce(sum(l.credit - l.debit), 0) into v_hm from journal_lines l join journal_headers h on h.id = l.header_id and h.status in ('approved', show_draft())
      where l.union_id = p_union and l.account_code = '259' and h.jdate <= p_to and h.jdate >= stage_start(p_union, p_to)
        and not exists (select 1 from progress_periods pp where pp.header_id = h.id);
    select coalesce(sum(lb.amount - (select coalesce(sum(al.amount), 0) from allocations al where al.bill_id = lb.id and al.kind = 'principal')), 0) into v_hu
      from levy_bills lb join units un on un.id = lb.unit_id and un.active where lb.union_id = p_union;$o$, $n$    -- 낸 돈: 지금 단계의 259 잔액에서 인식 전표를 빼고, 앞 단계에서 인식하며 지운 금액을 다시 더한다(넘겨온 기초 금액은 지운 뒤의 잔액이라서).
    select coalesce(sum(l.credit - l.debit) filter (where not x.pg and h.jdate >= stage_start(p_union, p_to)), 0)
         - coalesce(sum(l.credit - l.debit) filter (where x.pg and h.jdate < stage_start(p_union, p_to)), 0) into v_hm
      from journal_lines l join journal_headers h on h.id = l.header_id and h.status in ('approved', show_draft())
      cross join lateral (select exists (select 1 from progress_periods pp where pp.header_id = h.id) pg) x
      where l.union_id = p_union and l.account_code = '259' and h.jdate <= p_to;
    -- 미납: 기말일 기준이다. 기말일 뒤에 들어온 입금과 기말일 뒤에 확정한 환급은 아직 없던 일로 본다.
    select coalesce(sum(lb.amount - (select coalesce(sum(al.amount), 0) from allocations al join deposits dp on dp.id = al.deposit_id where al.bill_id = lb.id and al.kind = 'principal' and dp.paid_on <= p_to)), 0) into v_hu
      from levy_bills lb join units un on un.id = lb.unit_id
      cross join lateral (select bool_or(f.confirm_on <= p_to) gone, bool_or(f.confirm_on > p_to) later from refunds f join join_contracts jc on jc.id = f.join_id
                          where jc.unit_id = lb.unit_id and f.state <> 'cancelled' and f.confirm_on is not null) rf
      where lb.union_id = p_union and not coalesce(rf.gone, false)
        and (un.active or coalesce(rf.later, false) or exists (select 1 from allocations al join deposits dp on dp.id = al.deposit_id where al.bill_id = lb.id and dp.paid_on > p_to));
    v_hu := v_hu + coalesce((select sum((b->>'amount')::numeric) from refunds f cross join lateral jsonb_array_elements(f.dropped_bills) b
                             where f.union_id = p_union and f.state <> 'cancelled' and f.confirm_on > p_to), 0);$n$);
select pg_temp.fx('progress_undo(uuid,date)', $o$    if st = 'approved' and not exists (select 1 from journal_headers x where x.reverses = p.header_id and x.status <> 'cancelled') then
      raise exception '전표가 이미 결재됐습니다. 전표 화면에서 취소전표를 만든 뒤 확정을 취소합니다.'; end if;$o$, $n$    if st = 'approved' then
      select x.jdate, x.status into rd, rs from journal_headers x where x.reverses = p.header_id and x.status <> 'cancelled' order by (x.status = 'approved') desc limit 1;
      if rs is null then raise exception '전표가 이미 결재됐습니다. 전표 화면에서 취소전표를 만들어 결재한 뒤 확정을 취소합니다.'; end if;
      if rs <> 'approved' then raise exception '취소전표가 아직 결재 전입니다. 취소전표를 결재한 뒤 확정을 취소합니다.'; end if;
      if rd <> p.p_to then raise exception '취소전표 날짜(%)가 기말일(%)과 다릅니다. 이대로 다시 확정하면 두 해의 수익이 틀립니다. 재무책임자가 장부를 먼저 바로잡습니다.', rd, p.p_to; end if;
    end if;$n$);
select pg_temp.fx('progress_undo(uuid,date)', $o$st text;$o$, $n$st text; rd date; rs text;$n$);
select pg_temp.fx('refund_cancel(uuid)', $o$    update join_contracts j set state = case when j.trust_on is null then 'deposit' else 'member' end where j.id = f.join_id;$o$, $n$    update join_contracts j set state = case when j.trust_on is null then 'deposit' else 'member' end where j.id = f.join_id;
    insert into levy_bills(id, levy_id, union_id, unit_id, seq, due_date, amount)
      select b.id, b.levy_id, b.union_id, b.unit_id, b.seq, b.due_date, b.amount from jsonb_populate_recordset(null::levy_bills, f.dropped_bills) b
      where exists (select 1 from levies lv where lv.id = b.levy_id) on conflict do nothing;
    update refunds set dropped_bills = '[]'::jsonb where id = p_id;$n$);
select pg_temp.fx('refund_confirm(uuid,date)', $o$  if j.unit_id is not null then$o$, $n$  if j.unit_id is not null then
    update refunds set dropped_bills = (select coalesce(jsonb_agg(to_jsonb(b) order by b.seq), '[]'::jsonb) from levy_bills b where b.unit_id = j.unit_id and not exists (select 1 from allocations a where a.bill_id = b.id)) where id = p_id;$n$);
select pg_temp.fx('remodel_cost_alloc(uuid,date,numeric,numeric)', $o$<= p_day;$o$, $n$<= p_day and h.jdate >= stage_start(p_union, p_day);$n$);
select pg_temp.fx('remodel_cost_alloc_draft(uuid,date,numeric,numeric)', $o$  if is_locked(p_union, p_day) then raise exception '% 이(가) 든 달이 이미 마감됐습니다. 그 달 마감을 풀고 넣습니다.', p_day; end if;$o$, $n$  if is_locked(p_union, p_day) then raise exception '% 이(가) 든 달이 이미 마감됐습니다. 그 달 마감을 풀고 넣습니다.', p_day; end if;
  -- 이미 배부한 전표(162 대변과 160·161 차변이 함께 있는 전표)를 찾는다. 취소전표는 결재돼야 취소된 것으로 본다.
  select x.jdate, exists (select 1 from journal_headers v where v.reverses = x.id and v.status = 'draft') rv into pv
  from journal_headers x where x.union_id = p_union and x.status <> 'cancelled' and x.reverses is null and x.source <> 'opening'
    and exists (select 1 from journal_lines l where l.header_id = x.id and l.account_code = '162' and l.credit > 0)
    and exists (select 1 from journal_lines l where l.header_id = x.id and l.account_code in ('160', '161') and l.debit > 0)
    and not exists (select 1 from journal_headers v where v.reverses = x.id and v.status = 'approved')
    and (x.jdate > p_day or exists (select 1 from journal_headers v where v.reverses = x.id and v.status = 'draft'))
  order by x.jdate desc limit 1;
  if found then
    if pv.rv then raise exception '% 공통분 배부 전표의 취소전표가 아직 결재 전입니다. 취소전표를 결재한 뒤 배부합니다.', pv.jdate; end if;
    raise exception '기준일보다 뒤인 %에 이미 공통분을 배부했습니다. 앞 날짜로 다시 하면 두 번 배부됩니다. 기준일을 그 뒤로 고르거나, 그 배부 전표를 지우거나 취소한 뒤 다시 합니다.', pv.jdate; end if;$n$);
select pg_temp.fx('remodel_cost_alloc_draft(uuid,date,numeric,numeric)', $o$ record;$o$, $n$ record; pv record;$n$);
select pg_temp.fx('reverse_header(uuid,date)', $o$  if exists (select 1 from journal_headers where reverses = p_header and status <> 'cancelled') then raise exception '이미 취소 전표가 있습니다.'; end if;$o$, $n$  if exists (select 1 from journal_headers where reverses = p_header and status <> 'cancelled') then raise exception '이미 취소 전표가 있습니다.'; end if;
  if p_date is distinct from o.jdate and exists (select 1 from progress_periods pp where pp.header_id = p_header) then
    raise exception '기말 수익·원가 인식 전표의 취소전표는 기말일(%)로 만듭니다. 다른 날짜로 만들면 다시 확정할 때 수익이 두 번 잡힙니다.', o.jdate; end if;$n$);
select pg_temp.fx('vat_alloc_post(uuid,date,date)', $o$  if exists (select 1 from journal_headers where union_id = p_union and source = 'vatalloc' and memo = tag and status <> 'cancelled') then
    raise exception '이 기간 대체 전표가 이미 있습니다. 다시 만들려면 기존 전표를 지우거나 취소합니다.'; end if;$o$, $n$  -- 기간이 하루라도 겹치는 대체전표가 살아 있으면 막는다. 취소전표는 결재돼야 취소된 것으로 본다.
  select x.id, x.a, x.b, x.rv into pv from (
    select h.id, substring(h.memo from '(\d{4}-\d{2}-\d{2})~')::date a, substring(h.memo from '~(\d{4}-\d{2}-\d{2})')::date b,
           exists (select 1 from journal_headers q where q.reverses = h.id and q.status = 'draft') rv
    from journal_headers h
    where h.union_id = p_union and h.source = 'vatalloc' and h.reverses is null and h.status <> 'cancelled' and h.memo ~ '^부가세 불공제분 원가 대체 \d{4}-\d{2}-\d{2}~\d{4}-\d{2}-\d{2}'
      and not exists (select 1 from journal_headers q where q.reverses = h.id and q.status = 'approved')) x
    where x.a <= p_to and x.b >= p_from order by x.a limit 1;
  if pv.id is not null then
    if pv.rv then raise exception '%~% 대체 전표의 취소전표가 아직 결재 전입니다. 취소전표를 결재한 뒤 다시 만듭니다.', pv.a, pv.b; end if;
    raise exception '%~% 기간은 이미 대체했습니다. 기간이 겹치면 같은 금액이 두 번 원가로 갑니다. 겹치지 않는 기간을 고르거나, 앞 대체 전표를 지우거나 취소한 뒤 다시 만듭니다.', pv.a, pv.b; end if;$n$);
select pg_temp.fx('vat_alloc_post(uuid,date,date)', $o$record; tag text$o$, $n$record; pv record; tag text$n$);
select pg_temp.fx('vat_allocation(uuid,date,date)', $o$      and h.jdate between p_from and p_to$o$, $n$      and h.jdate between p_from and p_to
      and not exists (select 1 from journal_headers o where o.id = h.reverses and o.source = 'vatalloc')  -- 대체·정산 전표의 취소전표는 매입세액이 아니다$n$);
