-- v55 전 주기 검토 6차 고치기: 세무 "중"·"하" (2026-12-31)
set local check_function_bodies = off;
-- 1) TX-10·TX-11·TX-12·TP-11 원천세 목록  2) TX-09 부가세 환급·납부 전표는 안분 대상에서 뺀다
-- 3) TX-13·TX-14·TX-15 세금계산서 짝짓기와 전표  4) TX-19 지급명세서 기한 둘  5) TX-20 면적 표를 지우면 직접 넣은 비율로  6) TX-22 거래처 없는 이자

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
select pg_temp.fx('audit_checks(uuid,date,date)', $o$    from ln where ln.debit > 0 and ln.account_code in ('181', '193', '931') and ln.pkind is not null and ln.pkind not in ('bank', 'card', 'public')$o$, $n$    from ln where ln.debit > 0 and ln.account_code in ('181', '193', '931') and ln.pkind is not null and ln.pkind not in ('bank', 'card', 'public') and _hdr_live(ln.header_id)
      and not exists (select 1 from journal_lines x where x.header_id = ln.header_id and x.account_code = '254')
    union all
    select 'yellow', 'WH_INTEREST_WHO', ln.id::text, ln.jdate, ln.header_id, ln.account_code || ' ' || ln.aname, null, ln.debit,
           '이자를 누구에게 줬는지 거래처가 없습니다. 금융기관이면 거래처를 붙이고, 개인·업체에게 빌린 돈의 이자면 27.5%를 뗐는지 확인합니다.'
    from ln where ln.debit > 0 and ln.account_code in ('193', '931') and ln.pkind is null and _hdr_live(ln.header_id)
      and exists (select 1 from journal_lines x where x.header_id = ln.header_id and x.credit > 0 and x.account_code between '101' and '107')$n$);
select pg_temp.fx('audit_checks(uuid,date,date)', $o$    from ln where ln.debit > 0 and ln.pkind = 'person' and (ln.account_code between '182' and '188' or ln.account_code in ('831', '835') or coalesce(ln.pwh, 'none') <> 'none')$o$, $n$    from ln where ln.debit > 0 and ln.pkind = 'person' and (ln.account_code between '182' and '188' or ln.account_code in ('831', '835') or coalesce(ln.pwh, 'none') <> 'none')
      and _hdr_live(ln.header_id) and not (ln.debit <= 125000 and coalesce(nullif(nullif(ln.tax_tags->>'t7', 'none'), 'review'), case ln.pwh when 'other8.8' then 'other88' end) = 'other88')  -- 과세최저한$n$);
select pg_temp.fx('comp_pay(uuid,date,text)', $o$de end, a.tax_tags, r.m fr$o$, $n$de end, case when r.d > 0 and c.wht > 0 then a.tax_tags || jsonb_build_object('t7', case when c.kind = 'member_move' then 'div154' when c.kind not in ('tenant_move', 'moving', 'settle', 'business', 'cash', 'raise') then 'other22' else 'review' end) else a.tax_tags end, r.m fr$n$);
select pg_temp.fx('import_invoices(uuid,text,text,jsonb)', $o$  if not can_write(p_union) then raise exception '권한 없음'; end if;$o$, $n$  if not can_write(p_union) then raise exception '권한 없음'; end if;
  select count(*), string_agg(x->>'no', ', ') filter (where i <= 5) into bn, bad from (
    select x, row_number() over () i from jsonb_array_elements(p_rows) x
    where nullif(x->>'total', '') is not null and (x->>'total')::numeric <> coalesce((x->>'supply')::numeric, 0) + coalesce((x->>'vat')::numeric, 0)) q;
  if bn > 0 then raise exception '공급가액과 세액을 더한 금액이 합계금액과 다른 계산서가 %건 있어 올리지 않았습니다. 승인번호: %. 파일에서 금액 칸을 확인하고 다시 올립니다.', bn, bad; end if;$n$);
select pg_temp.fx('import_invoices(uuid,text,text,jsonb)', $o$nt := 0;$o$, $n$nt := 0; bad text; bn int;$n$);
select pg_temp.fx('invoice_to_journal(uuid,text)', $o$    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, memo)
    values (h, i.union_id, 1, '108', i.partner_id, i.total, i.name) returning id into l;
    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, budget_code, tax_tags, memo)
    values (h, i.union_id, 2, p_account, i.partner_id, i.total - i.vat, (select budget_code from accounts where union_id = i.union_id and code = p_account), t, i.item);
    if i.vat > 0 then insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, memo)
      values (h, i.union_id, 3, '255', i.partner_id, i.vat, '매출세액 ' || i.name); end if;$o$, $n$    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, credit, memo)
    values (h, i.union_id, 1, '108', i.partner_id, greatest(i.total, 0), greatest(-i.total, 0), i.name) returning id into l;
    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, debit, budget_code, tax_tags, memo)
    values (h, i.union_id, 2, p_account, i.partner_id, greatest(i.total - i.vat, 0), greatest(i.vat - i.total, 0), (select budget_code from accounts where union_id = i.union_id and code = p_account), t, i.item);
    if i.vat <> 0 then insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, debit, memo)
      values (h, i.union_id, 3, '255', i.partner_id, greatest(i.vat, 0), greatest(-i.vat, 0), '매출세액 ' || i.name); end if;$n$);
select pg_temp.fx('invoice_to_journal(uuid,text)', $o$    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, budget_code, tax_tags, memo)
    values (h, i.union_id, 1, p_account, i.partner_id, i.total - v, (select budget_code from accounts where union_id = i.union_id and code = p_account), t, i.item);
    if v > 0 then insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, tax_tags, memo)
      values (h, i.union_id, 2, '135', i.partner_id, v, t, '매입세액 ' || i.name); end if;
    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, memo)
    values (h, i.union_id, 3, '253', i.partner_id, i.total, i.name) returning id into l;$o$, $n$    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, credit, budget_code, tax_tags, memo)
    values (h, i.union_id, 1, p_account, i.partner_id, greatest(i.total - v, 0), greatest(v - i.total, 0), (select budget_code from accounts where union_id = i.union_id and code = p_account), t, i.item);
    if v <> 0 then insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, credit, tax_tags, memo)
      values (h, i.union_id, 2, '135', i.partner_id, greatest(v, 0), greatest(-v, 0), t, '매입세액 ' || i.name); end if;
    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, debit, memo)
    values (h, i.union_id, 3, '253', i.partner_id, greatest(i.total, 0), greatest(-i.total, 0), i.name) returning id into l;$n$);
select pg_temp.fx('invoice_to_journal(uuid,text)', $o$(' · ', '세금계산서', i.name$o$, $n$(' · ', case when i.total < 0 then '수정세금계산서(감액)' else '세금계산서' end, i.name$n$);
select pg_temp.fx('invoice_to_journal(uuid,text)', $o$  select * into i from tax_invoices where id = p_invoice;$o$, $n$  select * into i from tax_invoices where id = p_invoice;
  if i.total <> i.supply + i.vat then raise exception '이 계산서는 공급가액(%)과 세액(%)을 더한 금액이 합계(%)와 다릅니다. 원본을 확인하고 다시 올립니다.', i.supply, i.vat, i.total; end if;$n$);
select pg_temp.fx('legal_deadlines(uuid,date)', $o$  code := 'TAX_STMT'; basis := '소득세법 제164조'; item := '지급명세서 제출'; due := case when p_today <= make_date(v_y, 3, 10) then make_date(v_y, 3, 10) else make_date(v_y + 1, 3, 10) end;
  detail := '근로·퇴직·사업소득은 다음 해 3월 10일, 이자·배당·기타소득은 다음 해 2월 말일까지입니다. 간이지급명세서는 따로 냅니다.'; return next;$o$, $n$  code := 'TAX_STMT2'; basis := '소득세법 제164조'; item := '지급명세서 제출(이자·배당·기타소득)'; due := make_date(v_y, 3, 1) - 1; if due < p_today then due := make_date(v_y + 1, 3, 1) - 1; end if;
  detail := '이자·배당·기타소득은 다음 해 2월 말일까지입니다. 대여금 이자, 자문료·수당, 조합원 이사비(배당) 등이 들어갑니다.'; return next;
  code := 'TAX_STMT'; item := '지급명세서 제출(근로·퇴직·사업소득)'; due := case when p_today <= make_date(v_y, 3, 10) then make_date(v_y, 3, 10) else make_date(v_y + 1, 3, 10) end;
  detail := '근로·퇴직·사업소득은 다음 해 3월 10일까지입니다. 간이지급명세서는 따로 냅니다.'; return next;$n$);
select pg_temp.fx('lines_without_invoice(uuid,date,date)', $o$                    and i.issue_date between h.jdate - 45 and h.jdate + 75 and i.total in (jl.debit))$o$, $n$                    and i.issue_date between h.jdate - 45 and h.jdate + 75 and jl.debit in (i.total, i.supply))
    and not exists (select 1 from tax_invoices i where i.matched_line = jl.id)
    and h.reverses is null and _hdr_live(h.id)$n$);
select pg_temp.fx('match_invoices(uuid)', $o$rder by abs(h.jd$o$, $n$rder by (jl.account_code in ('253', '262', '108')), abs(h.jd$n$);
select pg_temp.fx('match_invoices(uuid)', $o$         and (case when i.direction = 'buy' then jl.debit else jl.credit end) in (i.total, i.supply)$o$, $n$         and (case when i.direction = 'buy' then jl.debit - jl.credit else jl.credit - jl.debit end) in (i.total, i.supply)
         and h.reverses is null and _hdr_live(h.id)
         and (i.total >= 0 or jl.account_code not in ('253', '262', '108'))$n$);
select pg_temp.fx('refund_pay(uuid,date,numeric,numeric,numeric,text)', $o$    jsonb_build_object('a', bank, 'c', amt + itr - wht, 'm', lbl || ' ' || j.name), jsonb_build_object('a', '254', 'c', wht, 'm', '지연손해금 원천세(기타소득) ' || j.name)));$o$, $n$    jsonb_build_object('a', bank, 'c', amt + itr - wht, 'm', lbl || ' ' || j.name), jsonb_build_object('a', '254', 'c', wht, 'm', '지연손해금 원천세(기타소득) ' || j.name)));
  if itr > 0 then update journal_lines set tax_tags = tax_tags || '{"t7":"other22"}' where header_id = h and account_code = '931'; end if;$n$);
select pg_temp.fx('split_vat_for(uuid)', $o$    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, budget_code, tax_tags, memo)
    values (h, i.union_id, 1, l.account_code, i.partner_id, i.vat, l.budget_code, l.tax_tags, '세액을 수입에서 뺌');
    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, tax_tags, memo)
    values (h, i.union_id, 2, '255', i.partner_id, i.vat, l.tax_tags, '매출세액 ' || coalesce(i.name, ''));$o$, $n$    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, credit, budget_code, tax_tags, memo)
    values (h, i.union_id, 1, l.account_code, i.partner_id, greatest(i.vat, 0), greatest(-i.vat, 0), l.budget_code, l.tax_tags, '세액을 수입에서 뺌');
    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, debit, tax_tags, memo)
    values (h, i.union_id, 2, '255', i.partner_id, greatest(i.vat, 0), greatest(-i.vat, 0), l.tax_tags, '매출세액 ' || coalesce(i.name, ''));$n$);
select pg_temp.fx('split_vat_for(uuid)', $o$    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, tax_tags, memo)
    values (h, i.union_id, 1, '135', i.partner_id, i.vat, l.tax_tags, '매입세액 ' || coalesce(i.name, ''));
    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, budget_code, tax_tags, memo)
    values (h, i.union_id, 2, l.account_code, i.partner_id, i.vat, l.budget_code, l.tax_tags, '세액을 원가에서 뺌');$o$, $n$    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, credit, tax_tags, memo)
    values (h, i.union_id, 1, '135', i.partner_id, greatest(i.vat, 0), greatest(-i.vat, 0), l.tax_tags, '매입세액 ' || coalesce(i.name, ''));
    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, debit, budget_code, tax_tags, memo)
    values (h, i.union_id, 2, l.account_code, i.partner_id, greatest(i.vat, 0), greatest(-i.vat, 0), l.budget_code, l.tax_tags, '세액을 원가에서 뺌');$n$);
select pg_temp.fx('split_vat_for(uuid)', $o$  if i.direction = 'buy' and (l.debit <> i.total or coalesce(l.tax_tags->>'t3', '') not in ('deduct','common','review')) then return null; end if;
  if i.direction = 'sell' and l.credit <> i.total then return null; end if;$o$, $n$  if i.direction = 'buy' and (l.debit - l.credit <> i.total or coalesce(l.tax_tags->>'t3', '') not in ('deduct','common','review')) then return null; end if;
  if i.direction = 'sell' and l.credit - l.debit <> i.total then return null; end if;$n$);
select pg_temp.fx('split_vat_for(uuid)', $o$r i.vat <= 0 then$o$, $n$r i.vat = 0 then$n$);
select pg_temp.fx('vat_allocation(uuid,date,date)', $o$    group by h.id, h.jdate, h.memo, h.reverses having sum(l.debit - l.credit) filter (where l.account_code = '135') <> 0),$o$, $n$    group by h.id, h.jdate, h.memo, h.reverses having sum(l.debit - l.credit) filter (where l.account_code = '135') <> 0
      -- 부가세를 돌려받거나 매출세액과 상계한 전표(135 를 줄이고 비용 줄이 없는 것)는 매입세액이 아니다
      and not (sum(l.debit - l.credit) filter (where l.account_code = '135') * case when h.reverses is null then 1 else -1 end < 0
               and count(*) filter (where l.account_code between '160' and '199' or l.account_code between '801' and '899') = 0)),$n$);
select pg_temp.fx('vat_area_delete(uuid)', $o$    update tax_params t set value = (select _vat_pct(x) from vat_area_plans x where x.union_id = p.union_id order by x.asof desc limit 1), updated_at = now() where t.union_id = p.union_id and t.key = 'vat_taxable_pct';$o$, $n$    update tax_params t set value = (select _vat_pct(x) from vat_area_plans x where x.union_id = p.union_id order by x.asof desc limit 1), updated_at = now() where t.union_id = p.union_id and t.key = 'vat_taxable_pct';
  else
    delete from tax_params where union_id = p.union_id and key = 'vat_taxable_pct';
    update tax_params set key = 'vat_taxable_pct', updated_at = now() where union_id = p.union_id and key = 'vat_taxable_pct_own';$n$);
select pg_temp.fx('vat_area_save(uuid,date,text,jsonb,text,text,uuid)', $o$  if exists (select 1 from vat_area_plans x where x.union_id = p_union and x.asof > p_asof and _vat_live(x.settle_header)) then raise exception '% 뒤에 이미 정산한 표가 있습니다. 정산한 날짜보다 앞에는 새 표를 넣지 못합니다.', p_asof; end if;$o$, $n$  if exists (select 1 from vat_area_plans x where x.union_id = p_union and x.asof > p_asof and _vat_live(x.settle_header)) then raise exception '% 뒤에 이미 정산한 표가 있습니다. 정산한 날짜보다 앞에는 새 표를 넣지 못합니다.', p_asof; end if;
  -- 첫 표를 넣을 때 직접 넣어 둔 과세 비율을 따로 적어 둔다. 표를 모두 지우면 이 값으로 되돌린다
  if not exists (select 1 from vat_area_plans x where x.union_id = p_union) then
    delete from tax_params where union_id = p_union and key = 'vat_taxable_pct_own';
    insert into tax_params(union_id, key, value, note) select p_union, 'vat_taxable_pct_own', value, note from tax_params where union_id = p_union and key = 'vat_taxable_pct';
  end if;$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$ 0.3%). 원천세액 1,000원 미만은 징수하지 않습니다.' end$o$, $n$ 0.3%). 계속·반복해서 하는 인적용역은 세액이 1,000원 미만이어도 뗍니다(소득세법 제86조, 시행령 제149조의3).' end$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$    case x.k when 'wage' then '간이세액표로 계산합니다. 원천세액(예수금)만 보여 줍니다.'
             when 'other88' then '필요경비 60% 의제 후 20%(지방 2%). 건별 지급액 125,000원 이하는 과세최저한입니다.'$o$, $n$    case when x.sg < 0 then '앞 달에 지급한 것을 이달에 취소했습니다. 앞 달 신고를 고칠지 이번 신고에서 조정할지 재무책임자가 정합니다. ' else '' end || case x.k when 'wage' then '간이세액표로 계산합니다. 원천세액(예수금)만 보여 줍니다.'
             when 'other88' then '필요경비 60% 의제 후 20%(지방 2%). 건별 지급액 125,000원 이하는 과세최저한이라 떼지 않습니다(소득세법 제84조).'
             when 'other22' then '필요경비를 빼지 않는 기타소득입니다. 20%(지방 2%).'
             when 'div154' then '배당소득 14%(지방 1.4%)입니다.'$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$  select x.jdate, x.header_id, x.pname,
    case x.k when 'wage' then '근로소득' when 'biz33' then '사업소득' when 'other88' then '기타소득' when 'interest' then '이자소득(비영업대금)' else '검토' end,
    a.name, x.debit, x.rt,
    case when x.rt is null then null else trunc(x.debit * x.rt / 100, -1) end,
    case when x.rt is null then null else trunc(trunc(x.debit * x.rt / 100, -1) / 10, -1) end,
    coalesce(w.amt, 0),
    case when x.rt is null then null else coalesce(w.amt, 0) - trunc(x.debit * x.rt / 100, -1) - trunc(trunc(x.debit * x.rt / 100, -1) / 10, -1) end,$o$, $n$  select x.jdate, x.header_id, coalesce(x.pname, x.memo),
    case x.k when 'wage' then '근로소득' when 'biz33' then '사업소득' when 'other88' then '기타소득' when 'other22' then '기타소득(필요경비 없음)' when 'div154' then '배당소득' when 'interest' then '이자소득(비영업대금)' else '검토' end,
    a.name, x.sg * x.debit, x.rt,
    case when x.rt is null then null else x.sg * trunc(x.debit * x.rt / 100, -1) end,
    case when x.rt is null then null else x.sg * trunc(trunc(x.debit * x.rt / 100, -1) / 10, -1) end,
    x.sg * coalesce(w.amt, 0),
    case when x.rt is null then null else x.sg * (coalesce(w.amt, 0) - trunc(x.debit * x.rt / 100, -1) - trunc(trunc(x.debit * x.rt / 100, -1) / 10, -1)) end,$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$id, sum(l.credit - l.debit) amt from journal_lines l$o$, $n$id, sum((l.credit - l.debit) * h.sg) amt from journal_lines l join h on h.id = l.header_id$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$    select l.*, case k when 'biz33' then 3 when 'other88' then 8 when 'interest' then 25 end rt
    from l where k in ('wage', 'biz33', 'other88', 'interest', 'review')),$o$, $n$    select l.*, case when k = 'other88' and debit <= 125000 then 0 when k = 'biz33' then 3 when k = 'other88' then 8 when k = 'other22' then 20 when k = 'interest' then 25 when k = 'div154' then 14 end rt
    from l where k in ('wage', 'biz33', 'other88', 'other22', 'interest', 'div154', 'review')),$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$  with l as (
    select l.*, h.jdate, p.name pname, p.withholding pw,
      coalesce(nullif(l.tax_tags->>'t7', 'none'),
               case p.withholding when 'biz3.3' then 'biz33' when 'other8.8' then 'other88' when 'interest27.5' then 'interest' end) k
    from journal_lines l join journal_headers h on h.id = l.header_id and h.status in ('approved', show_draft()) and h.source not like 'opening%'
    left join partners p on p.id = l.partner_id
    where l.union_id = p_union and can_read(p_union) and h.jdate >= date_trunc('month', p_month) and h.jdate < date_trunc('month', p_month) + interval '1 month'
      and l.debit > 0 and l.account_code not between '101' and '107' and l.account_code not in ('135', '254')),
$o$, $n$  with h as (
    -- 같은 달에 취소한 지급은 둘 다 빼고, 다른 달에 취소했으면 취소한 달에 음수로 보여 준다
    select h.*, case when h.reverses is null then 1 else -1 end sg from journal_headers h
    where h.union_id = p_union and can_read(p_union) and h.status in ('approved', show_draft()) and h.source not like 'opening%'
      and h.jdate >= date_trunc('month', p_month) and h.jdate < date_trunc('month', p_month) + interval '1 month'
      and not exists (select 1 from journal_headers r where r.reverses = h.id and r.status = 'approved' and date_trunc('month', r.jdate) = date_trunc('month', h.jdate))
      and not exists (select 1 from journal_headers q where q.id = h.reverses and date_trunc('month', q.jdate) = date_trunc('month', h.jdate))),
  l0 as (
    select l.id, l.union_id, l.header_id, l.line_no, l.account_code, l.partner_id, l.tax_tags, l.memo, l.credit, h.sg, h.jdate, p.name pname, p.kind pkind,
      case h.sg when 1 then l.debit else l.credit end debit,
      case p.withholding when 'biz3.3' then 'biz33' when 'other8.8' then 'other88' when 'interest27.5' then 'interest' end pk,
      nullif(l.tax_tags->>'t7', 'none') t7
    from journal_lines l join h on h.id = l.header_id left join partners p on p.id = l.partner_id
    where l.account_code not between '101' and '107' and l.account_code not in ('135', '254') and case h.sg when 1 then l.debit else l.credit end > 0),
  -- 꼬리표가 "검토"면 거래처의 원천징수 설정을 따르고, 금융기관·공공기관에 준 것은 대상이 아니다
  l1 as (select l0.*, case when t7 = 'review' then coalesce(pk, case when pkind in ('bank', 'card', 'public') then null else 'review' end) else coalesce(t7, pk) end k1 from l0),
  -- 예수금(254)을 뗐는데 대상 줄을 못 찾은 전표는 금액이 가장 큰 줄을 "검토"로 보여 준다
  l as (select l1.*, coalesce(k1, case when bool_or(k1 is not null) over (partition by header_id) then null
          when row_number() over (partition by header_id order by debit desc, id) = 1
               and (select sum((x.credit - x.debit) * l1.sg) from journal_lines x where x.header_id = l1.header_id and x.account_code = '254') > 0 then 'review' end) k from l1),$n$);
