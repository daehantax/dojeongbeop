-- v52 전 주기 검토 3차 고치기 (2026-12-30)
set local check_function_bodies = off;
-- 1) BK-03 단계 인계 때 사업비·차감 계정의 구분 꼬리표를 함께 넘긴다
-- 2) BK-04 분양원가 대체 초안은 사업비 계정을 직접 줄이지 않고 차감 계정(198·199)을 쓴다
-- 3) BK-06 미분양 대체에서 토지 성격 사업비(철거비 등)는 건설용지가 아니라 미완성건물 쪽에서 뺀다

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := pg_get_functiondef(f::regprocedure); c int := (length(d) - length(replace(d, o, ''))) / length(o);
begin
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
