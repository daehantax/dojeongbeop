-- v56 전 주기 검토 7차 고치기: 장부·결산 "중" (2026-12-31)
set local check_function_bodies = off;
-- 1) BK-08 결재된 전표의 출처·적요 막기, BK-09 취소전표는 원전표와 같은 금액만 결재
-- 2) BK-10·BK-11 단계가 바뀌는 날을 걸친 기간의 원장·자금수지·손익·분기 보고  3) BK-12 사업원가명세서(미분양 대체·취소전표)
-- 4) BK-13 단계 인계 차이 점검, BK-14 착공·분양 전 거짓 알림, BK-15 인계 뒤 묵은 예수금  5) 인계 보정 전표에 구분 꼬리표

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
select pg_temp.fx('account_ledger(uuid,text,date,date)', $o$  rows as (select h.jdate, coalesce(l.memo, h.memo) memo, p.name partner, l.debit, l.credit, h.id header_id, h.created_at, l.line_no from journal_lines l join journal_headers h on h.id = l.header_id and h.status in ('approved', show_draft()) left join partners p on p.id = l.partner_id where l.union_id = p_union and l.account_code = p_code and h.jdate between p_from and p_to)$o$, $n$  -- 기간 안에서 단계가 바뀌면 앞 단계 잔액을 닫는 줄을 넣고, 이어서 기초 인수 전표가 새 단계의 잔액을 다시 연다
  cut as (select st.start_on d, coalesce((select sum(l.debit - l.credit) from journal_lines l join journal_headers h on h.id = l.header_id and h.status in ('approved', show_draft())
                                          where l.union_id = p_union and l.account_code = p_code and h.jdate < st.start_on and h.jdate >= stage_start(p_union, st.start_on - 1)), 0) v
          from stages st where st.union_id = p_union and st.start_on > p_from and st.start_on <= p_to),
  rows as (select d jdate, '앞 단계 잔액 마감(다음 단계로 넘김)' memo, null::text partner, greatest(-v, 0) debit, greatest(v, 0) credit, null::uuid header_id, '-infinity'::timestamptz created_at, 0 line_no from cut where v <> 0
           union all select h.jdate, coalesce(l.memo, h.memo) memo, p.name partner, l.debit, l.credit, h.id header_id, h.created_at, l.line_no from journal_lines l join journal_headers h on h.id = l.header_id and h.status in ('approved', show_draft()) left join partners p on p.id = l.partner_id where l.union_id = p_union and l.account_code = p_code and h.jdate between p_from and p_to)$n$);
select pg_temp.fx('audit_checks(uuid,date,date)', $o$ <= p_to and xh.jdate >= stage_start(p_union, p_to)) wb whe$o$, $n$ <= p_to) wb whe$n$);
select pg_temp.fx('audit_checks(uuid,date,date)', $o$x.debit), 0) - coalesce(sum(x.credit) filter (where xh.jdate > p_to - 60), 0) ol$o$, $n$x.debit) filter (where xh.jdate >= stage_start(p_union, p_to)), 0) - coalesce(sum(x.credit) filter (where xh.jdate > p_to - 60 and xh.source not like 'opening%'), 0) ol$n$);
select pg_temp.fx('audit_checks(uuid,date,date)', $o$      and h.jdate < (select min(s.start_on) from stages s where s.union_id = p_union)$o$, $n$      and h.jdate < (select min(s.start_on) from stages s where s.union_id = p_union)
    union all
    select 'red', 'STAGE_GAP', g.seq::text, max(st.start_on), null::uuid, g.label || ' 기초 금액', null, sum(abs(g.diff)),
           '기초 금액을 넘겨온 뒤 앞 단계 장부가 바뀌어 ' || count(*) || '개 계정의 금액이 다릅니다. 관리 > 단계·기수에서 [보정 전표 만들기]를 누릅니다.'
    from stage_gap(p_union) g join stages st on st.id = g.stage_id where st.start_on <= p_to group by g.seq, g.label$n$);
select pg_temp.fx('cash_exec_raw(uuid,date,date)', $o$    union all select bc, 0, amt from paid where amt > 0) x$o$, $n$    union all select bc, 0, amt from paid where amt > 0
    -- 기간 안에 앞 단계가 있으면 앞 단계 끝 날까지 같은 방법으로 셈해 더한다
    union all select pr.code, pr.inflow, pr.outflow from ss cross join lateral cash_exec_raw(p_union, p_from, ss.d - 1) pr where ss.d > p_from) x$n$);
select pg_temp.fx('cash_flow(uuid,date,date)', $o$_to and h.jdate >= stage_start(p_union, p_to) and l.accoun$o$, $n$_to and l.accoun$n$);
select pg_temp.fx('cash_flow(uuid,date,date)', $o$    select coalesce(sum(l.debit - l.credit) filter (where h.jdate < p_from or h.source like 'opening%'),0) open_amt,
           coalesce(sum(l.debit - l.credit),0) close_amt$o$, $n$    -- 기초 = 기말 - 기간 안의 증감. 기간 안에서 단계가 바뀌어도 기초 + 수입 - 지출 = 기말이 맞는다
    select coalesce(sum(l.debit - l.credit) filter (where h.jdate >= stage_start(p_union, p_to)),0)
             - coalesce(sum(l.debit - l.credit) filter (where h.jdate >= p_from and h.source not like 'opening%'),0) open_amt,
           coalesce(sum(l.debit - l.credit) filter (where h.jdate >= stage_start(p_union, p_to)),0) close_amt$n$);
select pg_temp.fx('cashbook(uuid,date,date,text)', $o$ credit), 0) v from l where jdate < p_from or opening),$o$, $n$ credit) filter (where st), 0) - coalesce(sum(debit - credit) filter (where jdate >= p_from and not opening), 0) v from l),$n$);
select pg_temp.fx('cashbook(uuid,date,date,text)', $o$_to and h.jdate >= stage_start(p_union, p_to)$o$, $n$_to and (h.jdate >= stage_start(p_union, p_to) or h.jdate >= p_from)$n$);
select pg_temp.fx('cashbook(uuid,date,date,text)', $o$pening%' opening$o$, $n$pening%' opening, h.jdate >= stage_start(p_union, p_to) st$n$);
select pg_temp.fx('fs_cash(uuid,date,date)', $o$_to and h.jdate >= stage_start(p_union, p_to) and l.accoun$o$, $n$_to and l.accoun$n$);
select pg_temp.fx('fs_cash(uuid,date,date)', $o$  bal as (select coalesce(sum(l.debit - l.credit) filter (where h.jdate < p_from or h.source like 'opening%'), 0) o, coalesce(sum(l.debit - l.credit), 0) e$o$, $n$  bal as (select coalesce(sum(l.debit - l.credit) filter (where h.jdate >= stage_start(p_union, p_to)), 0)
                   - coalesce(sum(l.debit - l.credit) filter (where h.jdate >= p_from and h.source not like 'opening%'), 0) o,
                 coalesce(sum(l.debit - l.credit) filter (where h.jdate >= stage_start(p_union, p_to)), 0) e$n$);
select pg_temp.fx('fs_cost(uuid,date,date)', $o$  union all select 600, 'Ⅵ.타계정에서대체', '앞 단계 승계 사업비 등', coalesce(sum(inc) filter (where carried), 0) from v$o$, $n$  union all select 600, 'Ⅵ.타계정에서대체', '앞 단계 승계 사업비 등', coalesce(sum(inc) filter (where carried), 0) from v
  union all select 610, 'Ⅵ.타계정에서대체', '완성주택(미분양)으로 옮긴 금액', -(net + sold) from un where net + sold <> 0
  union all select 620, 'Ⅵ.타계정에서대체', '완성주택(미분양) 중 팔린 몫', sold from un where sold <> 0$n$);
select pg_temp.fx('fs_cost(uuid,date,date)', $o$        from l group by ac, name)$o$, $n$        from l where ac <> '150' group by ac, name),
  un as (select coalesce(sum(credit) filter (where to_cost > 0), 0) - coalesce(sum(debit) filter (where to_cost < 0), 0) sold,
                coalesce(sum(debit - credit), 0) net from l where ac = '150' and jdate >= p_from and not opening)$n$);
select pg_temp.fx('fs_cost(uuid,date,date)', $o$sce(sum(debit - case when to_cost then 0 else credit end) filter (where jdate >= p_from and not opening), 0) in$o$, $n$sce(sum(case when to_cost < 0 then 0 else debit end - case when to_cost > 0 then 0 else credit end) filter (where jdate >= p_from and not opening and ac not in ('198', '199')), 0) in$n$);
select pg_temp.fx('fs_cost(uuid,date,date)', $o$    where l.union_id = p_union and can_read(p_union) and l.account_code between '160' and '199' and h.jdate <= p_to and h.jdate >= stage_start(p_union, p_to)),$o$, $n$    where l.union_id = p_union and can_read(p_union) and (l.account_code = '150' or l.account_code between '160' and '199') and h.jdate <= p_to and h.jdate >= stage_start(p_union, p_to)),
  -- 198·199는 발생한 비용이 아니라 원가로 돌린 금액이고, 150은 다 짓고 안 팔린 집으로 옮겨 둔 금액이다$n$);
select pg_temp.fx('fs_cost(uuid,date,date)', $o$           exists (select 1 from journal_lines x where x.header_id = h.id and x.account_code between '451' and '459' and x.debit > 0) to_cost$o$, $n$           -- 분양원가로 돌린 전표는 1, 그 취소전표는 -1
           coalesce((select sign(sum(x.debit - x.credit)) from journal_lines x where x.header_id = h.id and x.account_code between '451' and '459'), 0) to_cost$n$);
select pg_temp.fx('guard_header()', $o$    if d <> c then raise exception '차변 합계(%)와 대변 합계(%)가 같지 않아 결재할 수 없습니다.', d, c; end if;$o$, $n$    if d <> c then raise exception '차변 합계(%)와 대변 합계(%)가 같지 않아 결재할 수 없습니다.', d, c; end if;
    if new.reverses is not null and exists (
      select 1 from journal_lines l where l.header_id in (new.id, new.reverses)
      group by l.account_code, l.partner_id having sum(l.debit) filter (where l.header_id = new.id) is distinct from sum(l.credit) filter (where l.header_id = new.reverses)
        or sum(l.credit) filter (where l.header_id = new.id) is distinct from sum(l.debit) filter (where l.header_id = new.reverses)) then
      raise exception '취소전표의 계정·거래처·금액이 원래 전표와 다릅니다. 취소전표 초안을 지우고 다시 만듭니다. 일부만 바로잡을 때는 전부 취소한 뒤 맞는 금액으로 새 전표를 넣습니다.'; end if;$n$);
select pg_temp.fx('guard_header()', $o$      raise exception '결재된 전표는 고칠 수 없습니다. 취소 전표를 만드세요.'; end if;
  end if;$o$, $n$      raise exception '결재된 전표는 고칠 수 없습니다. 취소 전표를 만드세요.'; end if;
  end if;
  if tg_op = 'UPDATE' and old.status <> 'approved' and (new.source, new.reverses) is distinct from (old.source, old.reverses) then
    raise exception '전표의 출처는 고칠 수 없습니다. 초안을 지우고 다시 넣습니다.'; end if;$n$);
select pg_temp.fx('guard_header()', $o$      raise exception '결재된 전표는 고칠 수 없습니다. 취소 전표를 만드세요.'; end if;$o$, $n$      raise exception '결재된 전표는 고칠 수 없습니다. 취소 전표를 만드세요.'; end if;
    if (new.source, new.memo, new.reverses) is distinct from (old.source, old.memo, old.reverses) then
      raise exception '결재된 전표의 적요와 출처는 고칠 수 없습니다. 취소 전표를 만드세요.'; end if;$n$);
select pg_temp.fx('income_statement(uuid,date,date)', $o$  group by a.kind, a.code, a.name order by 1, 2 $function$$o$, $n$  group by a.kind, a.code, a.name
  union all
  -- 기간 안에서 단계가 바뀌면 앞 단계 손익은 사업원가(197)나 잉여금(375)으로 넘어가 이 단계 손익에 남지 않는다
  select '2.비용', null, '앞 단계 손익 마감(다음 단계로 넘김)', sum(l.credit - l.debit)
  from journal_lines l join journal_headers h on h.id = l.header_id and h.status in ('approved', show_draft()) and h.kind <> 'closing'
  join accounts a on a.union_id = l.union_id and a.code = l.account_code
  where l.union_id = p_union and h.jdate between p_from and p_to and h.jdate < stage_start(p_union, p_to) and a.kind in ('revenue','expense')
  having sum(l.credit - l.debit) <> 0
  order by 1, 2 $function$$n$);
select pg_temp.fx('partner_ledger(uuid,uuid,date,date,text)', $o$  where l.union_id = p_union and l.partner_id = p_partner and h.jdate between p_from and p_to and (p_code is null or l.account_code = p_code) $function$$o$, $n$  where l.union_id = p_union and l.partner_id = p_partner and h.jdate between p_from and p_to
    and not (h.source like 'opening%' and p_from < stage_start(p_union, h.jdate) and stage_start(p_union, stage_start(p_union, h.jdate) - 1) > '-infinity'::date)  -- 기간 안의 단계 인수 전표는 앞 단계 거래와 겹친다
    and (p_code is null or l.account_code = p_code) $function$$n$);
select pg_temp.fx('progress_checks(uuid,date,date)', $o$      msg := f.label || '(' || f.p_to || '까지) 기말 수익·원가 인식 전표가 없습니다. 분양선수금 잔액이 있고 공사원가가 발생했습니다. 세무 > 수익·원가 인식에서 재무책임자가 확정합니다(세칙 제15조③).';
      return next;$o$, $n$      msg := f.label || '(' || f.p_to || '까지) 기말 수익·원가 인식 전표가 없습니다. 분양선수금 잔액이 있고 공사원가가 발생했습니다. 세무 > 수익·원가 인식에서 재무책임자가 확정합니다(세칙 제15조③).';
      return next;
      end if;$n$);
select pg_temp.fx('progress_checks(uuid,date,date)', $o$                         where l.union_id = p_union and l.tax_tags->>'t4' = 'in' and h.jdate <= f.p_to and l.debit > 0) then$o$, $n$                         where l.union_id = p_union and l.tax_tags->>'t4' = 'in' and h.jdate <= f.p_to and l.debit > 0) then
      -- 분양계약도, 받은 일반분양 대금도, 납기가 온 분담금도 없으면 확정할 것이 없어 알리지 않는다. 계산이 안 되면 알린다
      begin j := progress_calc_j(p_union, f.p_to); exception when others then j := null; end;
      if j is null or (j->>'gen_apt')::numeric + (j->>'gen_store')::numeric + coalesce((j->'rental'->>'price')::numeric, 0) + (j->>'due_cum')::numeric + (j->'recv_prev'->>'m')::numeric > 0
         or (j->'bal'->>'263')::numeric > 0 then$n$);
select pg_temp.fx('progress_checks(uuid,date,date)', $o$numeric;$o$, $n$numeric; j jsonb;$n$);
select pg_temp.fx('quarter_report(uuid,integer,integer)', $o$- debit), 0), nu$o$, $n$- debit) filter (where st), 0), nu$n$);
select pg_temp.fx('quarter_report(uuid,integer,integer)', $o$ (where jdate < d.qf or opening$o$, $n$ (where st), 0) - coalesce(sum(credit - debit) filter (where jdate >= d.qf and not opening$n$);
select pg_temp.fx('quarter_report(uuid,integer,integer)', $o$07' and can_read$o$, $n$07' and st and can_read$n$);
select pg_temp.fx('quarter_report(uuid,integer,integer)', $o$.qt and h.jdate >= stage_start(p_union, d.qt)$o$, $n$.qt and (h.jdate >= stage_start(p_union, d.qt) or h.jdate >= d.qf)$n$);
select pg_temp.fx('quarter_report(uuid,integer,integer)', $o$l.credit$o$, $n$l.credit, h.jdate >= stage_start(p_union, d.qt) st$n$);
select pg_temp.fx('stage_carry_adjust(uuid)', $o$              greatest(r.diff, 0), greatest(-r.diff, 0), '기초 인수 보정' || coalesce(' · ' || r.partner, ''));$o$, $n$              greatest(t.v, 0), greatest(-t.v, 0), case when t.t1 is null then '{}'::jsonb else jsonb_build_object('t1', t.t1) end, '기초 인수 보정' || coalesce(' · ' || r.partner, ''));
    end loop;$n$);
select pg_temp.fx('stage_carry_adjust(uuid)', $o$credit, memo)$o$, $n$credit, tax_tags, memo)$n$);
select pg_temp.fx('stage_carry_adjust(uuid)', $o$  for r in select * from stage_gap(s.union_id) g where g.stage_id = s.id loop$o$, $n$  for r in select * from stage_gap(s.union_id) g where g.stage_id = s.id loop
    -- 구분경리에서 나누는 계정은 어느 구분의 금액이 바뀌었는지 찾아 꼬리표를 단다. 구분별 차이의 합이 전체 차이와 다르면(기초 금액을 손으로 고친 경우) 한 줄로 넣는다
    select jsonb_agg(jsonb_build_object('t', z.t1, 'v', z.v)) into split from (
      select q.t1, sum(q.v) v from (
        select case when coalesce(nullif(l.tax_tags->>'t1', ''), nullif(a.tax_tags->>'t1', ''), 'common') <> coalesce(nullif(a.tax_tags->>'t1', ''), 'common') then nullif(l.tax_tags->>'t1', '') end t1,
               (l.debit - l.credit) * case when jh.jdate >= s.start_on then -1 else 1 end v
        from journal_lines l join journal_headers jh on jh.id = l.header_id join accounts a on a.union_id = l.union_id and a.code = l.account_code join stages pv on pv.union_id = s.union_id and pv.seq = s.seq - 1
        where l.union_id = s.union_id and l.account_code = r.account_code and l.partner_id is not distinct from r.partner_id and a.kind = 'asset' and coalesce(a.seg_class, seg_class_default(a.code, a.kind)) = 'split'
          and ((jh.status = 'approved' and jh.jdate between pv.start_on and pv.end_on) or (jh.status <> 'cancelled' and jh.source like 'opening%' and jh.jdate = s.start_on))) q
      group by q.t1 having sum(q.v) <> 0) z;
    if split is null or (select sum((e->>'v')::numeric) from jsonb_array_elements(split) e) <> r.diff then split := jsonb_build_array(jsonb_build_object('t', null, 'v', r.diff)); end if;
    for t in select e->>'t' t1, (e->>'v')::numeric v from jsonb_array_elements(split) e order by 1 nulls first loop$n$);
select pg_temp.fx('stage_carry_adjust(uuid)', $o$ record;$o$, $n$ record; t record; split jsonb;$n$);
select pg_temp.fx('stage_close(uuid,boolean)', $o$    if exists (select 1 from journal_headers where union_id = s.union_id and status = 'draft' and jdate between s.start_on and s.end_on) then raise exception '결재 안 된 전표가 있습니다.'; end if;$o$, $n$    if exists (select 1 from journal_headers where union_id = s.union_id and status = 'draft' and jdate between s.start_on and s.end_on) then raise exception '결재 안 된 전표가 있습니다.'; end if;
    if exists (select 1 from stage_gap(s.union_id) g where g.seq in (s.seq, s.seq + 1)) then
      raise exception '기초 금액을 넘겨온 뒤 앞 단계 장부가 바뀌어 두 단계의 금액이 다릅니다. 단계·기수에서 [보정 전표 만들기]를 먼저 하고 닫습니다.'; end if;$n$);
