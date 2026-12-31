-- 급여·소득 대장, 더존·위하고 파일 올리기, 검토 6~7차(세무·장부) 고치기를 한 번에 적용하는 파일입니다.
-- 하나라도 어긋나면 아무것도 바뀌지 않습니다. 두 번 실행하면 "이미 적용되어 있습니다"라고 나오고 멈춥니다.
begin;
do $chk$ begin
  if to_regclass('public.payees') is not null then raise exception '이미 적용되어 있습니다. 다시 실행하지 않아도 됩니다.'; end if;
  if to_regclass('public.vat_settle_items') is null then raise exception '검토 2~5차 파일을 먼저 적용해야 합니다.'; end if;
end $chk$;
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

-- v57 급여·사업소득·기타소득 대장과 더존·위하고 양식 올리기 (2026-12-31)
set local check_function_bodies = off;
-- 1) 급여·소득 대상자(사원·사업소득자·기타소득자) 2) 급여·소득 지급 자료와 전표 3) 원천세 목록이 지급 자료의 세액을 씀 4) 위하고 세금계산서·카드·현금영수증
create table public.payees (
  id uuid primary key default gen_random_uuid(), union_id uuid not null references public.unions(id) on delete cascade,
  kind text not null check (kind in ('wage', 'biz', 'etc')), code text, name text not null, foreigner boolean not null default false, resident boolean not null default true,
  rrn_front text, dept text, grade text, duty text, join_on date, leave_on date, phone text, email text, addr text, bank text, bank_no text, bank_holder text,
  np_base numeric, hi_base numeric, ei_base numeric, income_kind text, account_code text, partner_id uuid references public.partners(id) on delete set null,
  created_at timestamptz not null default now(), unique (union_id, kind, code));
create index payees_union on public.payees(union_id, kind);
create table public.payee_secrets (payee_id uuid primary key references public.payees(id) on delete cascade, union_id uuid not null, rrn_enc bytea not null, rrn_hash text not null);
create index payee_secrets_hash on public.payee_secrets(union_id, rrn_hash);
create table public.pay_runs (
  id uuid primary key default gen_random_uuid(), union_id uuid not null references public.unions(id) on delete cascade, kind text not null check (kind in ('wage', 'biz', 'etc')),
  ym text not null check (ym ~ '^\d{4}-(0[1-9]|1[0-2])$'), pay_date date not null, header_id uuid references public.journal_headers(id) on delete cascade, created_at timestamptz not null default now());
create index pay_runs_union on public.pay_runs(union_id, kind, ym);
create index pay_runs_header on public.pay_runs(header_id);
create table public.pay_items (
  id uuid primary key default gen_random_uuid(), run_id uuid not null references public.pay_runs(id) on delete cascade, union_id uuid not null references public.unions(id) on delete cascade,
  payee_id uuid references public.payees(id) on delete set null, name text not null, income_kind text, account_code text not null,
  gross numeric not null, expense numeric not null default 0, rate numeric, itax numeric not null default 0, ltax numeric not null default 0, tax_due numeric,
  pays jsonb not null default '{}', deds jsonb not null default '{}', ded_total numeric not null default 0, net numeric not null, check (net = gross - ded_total));
create index pay_items_run on public.pay_items(run_id);
create index pay_items_payee on public.pay_items(payee_id);
alter table public.payees enable row level security; alter table public.payee_secrets enable row level security;
alter table public.pay_runs enable row level security; alter table public.pay_items enable row level security;
create policy payees_read on public.payees for select using (can_read(union_id));
create policy pay_runs_read on public.pay_runs for select using (can_read(union_id));
create policy pay_items_read on public.pay_items for select using (can_read(union_id));
-- 넣기·고치기는 아래 함수로만 한다. 주민등록번호 표는 아무도 바로 읽지 못한다
revoke all on public.payees, public.payee_secrets, public.pay_runs, public.pay_items from anon, authenticated;
grant select on public.payees, public.pay_runs, public.pay_items to authenticated;

alter table public.tax_invoices add column src text not null default 'hometax', add column account_hint text;
alter table public.tax_invoices drop constraint tax_invoices_kind_check, add constraint tax_invoices_kind_check check (kind in ('tax', 'exempt', 'card', 'cash'));
alter table public.draft_rows add column src text;
drop function public.invoice_to_journal(uuid, text);

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
CREATE OR REPLACE FUNCTION public._name_key(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select lower(regexp_replace(translate(coalesce(p, ''), '（）　', '() '), '(주식회사|유한회사|\(주\)|\(유\)|㈜|\s)', '', 'g')) $function$
;
CREATE OR REPLACE FUNCTION public._rrn_hash(p_union uuid, p_rrn text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select encode(hmac(p_union::text || ':' || regexp_replace(p_rrn, '\D', '', 'g'), rrn_key(), 'sha256'), 'hex') $function$
;
select pg_temp.fx('audit_checks(uuid,date,date)', $o$      and _hdr_live(ln.header_id) and not (ln.debit <= 125000 and coalesce(nullif(nullif(ln.tax_tags->>'t7', 'none'), 'review'), case ln.pwh when 'other8.8' then 'other88' end) = 'other88')  -- 과세최저한
      and not exists (select 1 from journal_lines x where x.header_id = ln.header_id and x.account_code = '254')$o$, $n$      and _hdr_live(ln.header_id) and not (ln.debit <= 125000 and coalesce(nullif(nullif(ln.tax_tags->>'t7', 'none'), 'review'), case ln.pwh when 'other8.8' then 'other88' end) = 'other88')  -- 과세최저한
      and not exists (select 1 from journal_lines x where x.header_id = ln.header_id and x.account_code = '254')
    union all
    select 'yellow', 'PAY_EDITED', pr.id::text, h.jdate, h.id, pr.ym || ' 귀속 ' || case pr.kind when 'wage' then '급여' when 'biz' then '사업소득' else '기타소득' end, null, z.led - z.pay,
           '급여·소득 대장의 공제액과 전표의 예수금(254)이 다릅니다. 전표를 손으로 고쳤으면 초안을 지우고 자료를 고쳐 다시 올립니다.'
    from pay_runs pr join journal_headers h on h.id = pr.header_id and h.status <> 'cancelled'
    cross join lateral (select (select coalesce(sum(l.credit - l.debit), 0) from journal_lines l where l.header_id = h.id and l.account_code = '254') led, (select coalesce(sum(i.ded_total), 0) from pay_items i where i.run_id = pr.id) pay) z
    where pr.union_id = p_union and can_read(p_union) and h.jdate between p_from and p_to and z.led <> z.pay and _hdr_live(h.id)$n$);
select pg_temp.fx('audit_checks(uuid,date,date)', $o$    and _hdr_liv$o$, $n$    and not ln.tax_tags ? 'pi' and _hdr_liv$n$);
select pg_temp.fx('classify_card(uuid)', $o$에 쓴 계정' else '가맹$o$, $n$에 쓴 계정' when d.account_code is not null then '파일에 적힌 계정' else '가맹$n$);
select pg_temp.fx('classify_card(uuid)', $o$ 0) > 0 then 're$o$, $n$ 0) > 0 and d.src is distinct from 'wehago' then 're$n$);
select pg_temp.fx('classify_card(uuid)', $o$    acct := rl.account_code;$o$, $n$    -- 전에 확인한 가맹점 규칙이 없으면 파일에 적힌 계정(위하고 차변계정)을 먼저 쓴다
    acct := case when rl.learned then rl.account_code else coalesce(d.account_code, rl.account_code) end;$n$);
select pg_temp.fx('douzone_sales_export(uuid,date,date)', $o$biz_no, '전자', i.approval_no$o$, $n$biz_no, case when i.kind in ('card', 'cash') then '' else '전자' end, case when i.src = 'wehago' then '' else i.approval_no end$n$);
select pg_temp.fx('douzone_sales_export(uuid,date,date)', $o$    case when i.direction = 'buy' and i.kind = 'tax' then '51' when i.direction = 'buy' then '53'$o$, $n$    case when i.kind = 'card' then case when i.vat = 0 then '18' else '17' end when i.kind = 'cash' then case when i.vat = 0 then '23' else '22' end
         when i.direction = 'buy' and i.kind = 'tax' and i.vat <> 0 and exists (select 1 from journal_lines m join journal_lines x on x.header_id = m.header_id where m.id = i.matched_line and x.tax_tags->>'t3' like 'nd\_%') then '54'
         when i.direction = 'buy' and i.kind = 'tax' then '51' when i.direction = 'buy' then '53'$n$);
CREATE OR REPLACE FUNCTION public.etc_expense(p_code text, p_gross numeric)
 RETURNS numeric
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select trunc(case when p_code in ('72', '73', '75', '76', '79') then p_gross * 0.6 when p_code in ('71', '74') then p_gross * 0.8
    when p_code = '64' then least(p_gross, 100000000) * 0.9 + greatest(p_gross - 100000000, 0) * 0.8 else 0 end) $function$
;
select pg_temp.fx('import_card_rows(uuid,jsonb)', $o$            (r->>'supply')::numeric, (r->>'vat')::numeric, r->>'deduct',$o$, $n$            (r->>'supply')::numeric, (r->>'vat')::numeric, r->>'deduct', nullif(r->>'src', ''),
            (select a.code from accounts a where a.union_id = b.union_id and a.code = r->>'account'),$n$);
select pg_temp.fx('import_card_rows(uuid,jsonb)', $o$t_hint, dedupe_k$o$, $n$t_hint, src, account_code, dedupe_k$n$);
select pg_temp.fx('import_card_rows(uuid,jsonb)', $o$  for r in select * from jsonb_array_elements(p_rows) loop$o$, $n$  for r in select * from jsonb_array_elements(p_rows) loop
    -- 같은 사용분을 홈택스·카드사 파일과 위하고 파일로 두 번 올리면 먼저 올린 쪽만 남긴다
    if r ? 'seq' and (select count(*) from draft_rows d where d.union_id = b.union_id and d.source = 'card' and (d.src is not distinct from 'wehago') <> (r->>'src' is not distinct from 'wehago')
         and d.tx_date = (r->>'date')::date and coalesce(d.biz_no, '') = coalesce(r->>'biz_no', '') and d.amount_out - d.amount_in = (r->>'amount')::numeric) >= (r->>'seq')::int then continue; end if;$n$);
select pg_temp.fx('import_invoices(uuid,text,text,jsonb)', $o$    insert into tax_invoices(union_id, direction, kind, issue_date, approval_no, biz_no, name, item, supply, vat, total)
    values (p_union, p_dir, p_kind, (r->>'date')::date, r->>'no', regexp_replace(coalesce(r->>'biz_no',''), '\D', '', 'g'), r->>'name', r->>'item',$o$, $n$    v_src := coalesce(nullif(r->>'src', ''), 'hometax'); v_biz := regexp_replace(coalesce(r->>'biz_no',''), '\D', '', 'g'); xid := null;
    -- 같은 계산서를 홈택스 파일과 위하고 파일로 두 번 올려도 한 건만 남긴다(위하고 세금계산서 파일에는 승인번호가 없다)
    if v_src = 'wehago' then
      if (select count(*) from tax_invoices t where t.union_id = p_union and t.direction = p_dir and t.kind = p_kind and t.src <> 'wehago' and t.issue_date = (r->>'date')::date and t.supply = coalesce((r->>'supply')::numeric, 0) and t.vat = coalesce((r->>'vat')::numeric, 0)
            and (_name_key(t.name) = _name_key(r->>'name') or (v_biz <> '' and t.biz_no = v_biz))) >= coalesce((r->>'seq')::int, 1) then continue; end if;
    elsif not exists (select 1 from tax_invoices t where t.union_id = p_union and t.approval_no = r->>'no') then
      select t.id into xid from tax_invoices t where t.union_id = p_union and t.direction = p_dir and t.kind = p_kind and t.src = 'wehago' and t.issue_date = (r->>'date')::date and t.supply = coalesce((r->>'supply')::numeric, 0) and t.vat = coalesce((r->>'vat')::numeric, 0)
        and (_name_key(t.name) = _name_key(r->>'name') or (v_biz <> '' and t.biz_no = v_biz)) order by t.approval_no limit 1;
      if xid is not null then update tax_invoices set approval_no = r->>'no', biz_no = coalesce(nullif(v_biz, ''), biz_no), src = v_src where id = xid; continue; end if;
    end if;
    insert into tax_invoices(union_id, src, account_hint, direction, kind, issue_date, approval_no, biz_no, name, item, supply, vat, total)
    values (p_union, v_src, (select a.code from accounts a where a.union_id = p_union and a.code = r->>'account'), p_dir, p_kind, (r->>'date')::date, r->>'no', v_biz, r->>'name', r->>'item',$n$);
select pg_temp.fx('import_invoices(uuid,text,text,jsonb)', $o$    where nullif(x->>'total', '') is not null and (x->>'total')::numeric <> coalesce((x->>'supply')::numeric, 0) + coalesce((x->>'vat')::numeric, 0)) q;$o$, $n$    where nullif(x->>'total', '') is not null and (x->>'total')::numeric <> coalesce((x->>'supply')::numeric, 0) + coalesce((x->>'vat')::numeric, 0)) q;
  if p_kind in ('card', 'cash') and p_dir <> 'sell' then raise exception '카드·현금영수증은 매출만 여기에 올립니다. 카드 매입은 카드 확인 화면에 올립니다.'; end if;$n$);
select pg_temp.fx('import_invoices(uuid,text,text,jsonb)', $o$ bn int;$o$, $n$ bn int; v_src text; v_biz text; xid uuid;$n$);
CREATE OR REPLACE FUNCTION public.import_payees(p_union uuid, p_kind text, p_rows jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare r jsonb; n int := 0;
begin
  for r in select * from jsonb_array_elements(p_rows) loop perform payee_save(p_union, p_kind, r); n := n + 1; end loop;
  return n;
end $function$
;
CREATE OR REPLACE FUNCTION public.invoice_to_journal(p_invoice uuid, p_account text, p_t3 text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare i tax_invoices; h uuid; t jsonb; l uuid; v numeric;
begin
  select * into i from tax_invoices where id = p_invoice;
  if i.total <> i.supply + i.vat then raise exception '이 계산서는 공급가액(%)과 세액(%)을 더한 금액이 합계(%)와 다릅니다. 원본을 확인하고 다시 올립니다.', i.supply, i.vat, i.total; end if;
  if not can_write(i.union_id) then raise exception '권한 없음'; end if;
  if i.matched_line is not null then raise exception '이미 장부와 짝지어진 계산서입니다.'; end if;
  if i.direction = 'sell' and i.vat <> 0 and p_account in ('259', '403') then raise exception '조합원 아파트분은 부가세 과세 대상이 아니라 세액이 있는 매출로 넣지 않습니다. 상가면 268·404, 일반분양이면 263·401·402를 고릅니다.'; end if;
  if i.partner_id is null and i.kind not in ('card', 'cash') then raise exception '거래처를 먼저 등록하세요(사업자번호 %).', i.biz_no; end if;
  t := tag_default(p_account);
  if p_t3 is not null then
    if i.direction <> 'buy' or p_t3 not in ('deduct', 'common', 'nd_land', 'nd_exempt', 'nd_ent') then raise exception '매입세액 구분을 확인합니다.'; end if;
    t := t || jsonb_build_object('t3', p_t3);
    if p_t3 = 'deduct' and t->>'t1' = 'member' then raise exception '조합원분 지출의 매입세액은 공제 대상이 아닙니다. 불공제나 공통을 고릅니다.'; end if;
  end if;
  v := case when i.kind = 'tax' and t->>'t3' in ('deduct', 'common', 'review') then i.vat else 0 end;
  insert into journal_headers(union_id, jdate, memo, source)
  values (i.union_id, i.issue_date, concat_ws(' · ', case when i.kind = 'card' then '카드매출' when i.kind = 'cash' then '현금영수증 매출' when i.total < 0 then '수정세금계산서(감액)' when i.kind = 'exempt' then '계산서' else '세금계산서' end, i.name, i.item), 'invoice') returning id into h;
  if i.direction = 'buy' then
    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, credit, budget_code, tax_tags, memo)
    values (h, i.union_id, 1, p_account, i.partner_id, greatest(i.total - v, 0), greatest(v - i.total, 0), (select budget_code from accounts where union_id = i.union_id and code = p_account), t, i.item);
    if v <> 0 then insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, credit, tax_tags, memo)
      values (h, i.union_id, 2, '135', i.partner_id, greatest(v, 0), greatest(-v, 0), t, '매입세액 ' || i.name); end if;
    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, debit, memo)
    values (h, i.union_id, 3, '253', i.partner_id, greatest(i.total, 0), greatest(-i.total, 0), i.name) returning id into l;
  else
    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, credit, memo)
    values (h, i.union_id, 1, '108', i.partner_id, greatest(i.total, 0), greatest(-i.total, 0), i.name) returning id into l;
    insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, debit, budget_code, tax_tags, memo)
    values (h, i.union_id, 2, p_account, i.partner_id, greatest(i.total - i.vat, 0), greatest(i.vat - i.total, 0), (select budget_code from accounts where union_id = i.union_id and code = p_account), t, i.item);
    if i.vat <> 0 then insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, debit, memo)
      values (h, i.union_id, 3, '255', i.partner_id, greatest(i.vat, 0), greatest(-i.vat, 0), '매출세액 ' || i.name); end if;
  end if;
  update tax_invoices set matched_line = l, status = 'booked' where id = p_invoice;
  return h;
end $function$
;
select pg_temp.fx('match_invoices(uuid)', $o$is null then 'no$o$, $n$is null and i.kind not in ('card', 'cash') then 'no$n$);
select pg_temp.fx('match_invoices(uuid)', $o$    select id into p from partners where union_id = p_union and biz_no = i.biz_no limit 1;$o$, $n$    p := null;
    select id into p from partners where union_id = p_union and biz_no = i.biz_no and i.biz_no <> '' limit 1;
    -- 사업자번호가 없는 파일(위하고)은 이름이 같은 거래처가 하나뿐일 때만 잇는다
    if p is null and coalesce(i.biz_no, '') = '' and _name_key(i.name) <> '' then
      select (array_agg(id))[1] into p from partners where union_id = p_union and _name_key(name) = _name_key(i.name) having count(*) = 1; end if;$n$);
CREATE OR REPLACE FUNCTION public.pay_import(p_union uuid, p_kind text, p_rows jsonb, p_credit text DEFAULT '253'::text)
 RETURNS TABLE(pay_date date, header_id uuid, people integer, gross numeric, tax numeric, net numeric, warn text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare g record; r record; e payees; h uuid; run uuid; it uuid; acc accounts; ln int; k text; key text; v numeric; bonus numeric; basep numeric; badd text[]; w text[]; v_exp numeric; v_rate numeric; v_due numeric; v_dl numeric; v_it numeric; v_lt numeric; v_g numeric; v_ded numeric; v_code text; v_name text; pid uuid;
  t_tax numeric; t_np numeric; t_hi numeric; t_ei numeric; t_ot numeric; sg numeric; sn numeric; cnt int; lbl text; t7 text; v_pays jsonb; v_deds jsonb; bc text;
begin
  if not can_write(p_union) then raise exception '권한이 없습니다.'; end if;
  if p_kind is null or p_kind not in ('wage', 'biz', 'etc') then raise exception '구분을 고릅니다(급여·사업소득·기타소득).'; end if;
  if not exists (select 1 from accounts where union_id = p_union and code = p_credit and (code = '253' or code between '101' and '107')) then raise exception '지급 계정은 253 미지급금이나 통장 계정(101~107)으로 고릅니다.'; end if;
  if jsonb_array_length(p_rows) = 0 then raise exception '넣을 줄이 없습니다.'; end if;
  lbl := case p_kind when 'wage' then '급여' when 'biz' then '사업소득' else '기타소득' end;
  for g in select (x->>'pay_date')::date d, x->>'ym' ym, jsonb_agg(x order by o) rs from jsonb_array_elements(p_rows) with ordinality q(x, o) group by 1, 2 order by 1, 2 loop
    if g.d is null or coalesce(g.ym, '') !~ '^\d{4}-(0[1-9]|1[0-2])$' then raise exception '귀속년월과 지급년월일이 없는 줄이 있습니다.'; end if;
    if is_locked(p_union, g.d) then raise exception '지급일 %이(가) 든 달은 마감됐습니다. 마감을 풀고 다시 올립니다.', g.d; end if;
    if p_kind = 'wage' and exists (select 1 from pay_runs x where x.union_id = p_union and x.kind = 'wage' and x.ym = g.ym and x.pay_date = g.d and _hdr_live(x.header_id)) then
      raise exception '% 귀속, % 지급 급여는 이미 넣었습니다. 고치려면 전표 초안을 지우거나 취소전표를 결재한 뒤 다시 올립니다.', g.ym, g.d; end if;
    insert into journal_headers(union_id, jdate, memo, source) values (p_union, g.d, g.ym || ' 귀속 ' || lbl, 'pay') returning id into h;
    insert into pay_runs(union_id, kind, ym, pay_date, header_id) values (p_union, p_kind, g.ym, g.d, h) returning id into run;
    ln := 0; w := '{}'; t_tax := 0; t_np := 0; t_hi := 0; t_ei := 0; t_ot := 0; sg := 0; sn := 0; cnt := 0;
    for r in select x, o from jsonb_array_elements(g.rs) with ordinality q(x, o) loop
      v_name := nullif(trim(r.x->>'name'), ''); v_code := nullif(trim(r.x->>'code'), '');
      if v_name is null and not (v_code is not null and exists (select 1 from payees p where p.union_id = p_union and p.kind = p_kind and p.code = v_code)) then raise exception '이름이 없는 줄이 있습니다(코드 %). 이름을 넣거나 사원 등록을 먼저 합니다.', coalesce(v_code, '없음'); end if;
      pid := payee_save(p_union, p_kind, r.x - 'account'); select * into e from payees where id = pid;
      v_g := coalesce((r.x->>'gross')::numeric, 0); v_exp := 0; v_rate := null; v_due := null; v_pays := coalesce(r.x->'pays', '{}'); v_deds := coalesce(r.x->'deds', '{}'); bonus := 0;
      if v_g <= 0 then raise exception '%: 지급액이 0보다 커야 합니다.', e.name; end if;
      if p_kind = 'wage' then
        select coalesce(sum(value::numeric), 0), coalesce(sum(value::numeric) filter (where j.key ~ '상여'), 0) into v, bonus from jsonb_each_text(v_pays) j;
        if v <> v_g then raise exception '%: 수당을 더한 금액(%)이 지급액계(%)와 다릅니다.', e.name, v, v_g; end if;
        select coalesce(sum(value::numeric), 0), coalesce(sum(value::numeric) filter (where j.key ~ '소득세' and j.key !~ '지방|주민'), 0), coalesce(sum(value::numeric) filter (where j.key ~ '지방소득세|주민세'), 0) into v_ded, v_it, v_lt from jsonb_each_text(v_deds) j;
        if r.x ? 'ded_total' and v_ded <> (r.x->>'ded_total')::numeric then raise exception '%: 공제를 더한 금액(%)이 공제액계(%)와 다릅니다.', e.name, v_ded, r.x->>'ded_total'; end if;
        if r.x ? 'net' and v_g - v_ded <> (r.x->>'net')::numeric then raise exception '%: 지급액에서 공제를 뺀 금액(%)이 차인지급액(%)과 다릅니다.', e.name, v_g - v_ded, r.x->>'net'; end if;
        for key, v in select j.key, j.value::numeric from jsonb_each_text(v_deds) j loop
          if key ~ '소득세|주민세' then t_tax := t_tax + v; elsif key ~ '국민연금' then t_np := t_np + v; elsif key ~ '건강|요양' then t_hi := t_hi + v; elsif key ~ '고용' then t_ei := t_ei + v; else t_ot := t_ot + v; end if;
        end loop;
        v_code := coalesce(nullif(r.x->>'account', ''), e.account_code, case when coalesce(e.grade, '') || coalesce(e.duty, '') ~ '조합장|위원장|상근|이사|감사|임원' then '801' else '802' end);
        t7 := 'wage';
      else
        if p_kind = 'biz' then v_rate := coalesce((r.x->>'rate')::numeric, case when coalesce(r.x->>'income_kind', e.income_kind, '') ~ '봉사료' then 5 else 3 end); t7 := 'biz33';
        else
          key := left(coalesce(r.x->>'income_kind', e.income_kind, ''), 2);
          v_exp := coalesce((r.x->>'expense')::numeric, etc_expense(key, v_g)); v_rate := coalesce((r.x->>'rate')::numeric, 20); t7 := case when v_exp > 0 then 'other88' else 'other22' end;
          if v_exp < 0 or v_exp > v_g then raise exception '%: 필요경비가 지급총액보다 큽니다.', e.name; end if;
          if v_exp > etc_expense(key, v_g) and r.x ? 'expense' then w := w || (e.name || ': 필요경비가 법정 비율보다 큽니다. 실제 쓴 경비의 증빙을 확인합니다'); end if;
        end if;
        if v_rate < 0 or v_rate > 50 then raise exception '%: 세율 %을(를) 확인합니다.', e.name, v_rate; end if;
        v_due := case when key = '68' and p_kind = 'etc' then 0 when p_kind = 'etc' and v_g - v_exp <= 50000 then 0 else trunc((v_g - v_exp) * v_rate / 100, -1) end; v_dl := trunc(v_due / 10, -1);
        -- 파일의 세액이 10원 미만 차이면 원 단위를 버린 금액을 쓰고, 더 다르면 파일 금액을 쓰고 알린다
        v_it := coalesce((r.x->>'itax')::numeric, v_due); v_lt := coalesce((r.x->>'ltax')::numeric, v_dl);
        if abs(v_it - v_due) < 10 then v_it := v_due; end if; if abs(v_lt - v_dl) < 10 then v_lt := v_dl; end if;
        if v_it <> v_due or v_lt <> v_dl then w := w || (e.name || ': 파일 세액 ' || (v_it + v_lt) || '원, 계산 세액 ' || (v_due + v_dl) || '원'); end if;
        v_due := v_due + v_dl; v_ded := v_it + v_lt; t_tax := t_tax + v_ded;
        if exists (select 1 from pay_items i join pay_runs x on x.id = i.run_id where i.payee_id = pid and x.kind = p_kind and x.ym = g.ym and x.pay_date = g.d and i.gross = v_g and x.id <> run and _hdr_live(x.header_id)) then
          raise exception '%: % 지급 %원은 이미 넣었습니다. 그 줄을 빼고 다시 올립니다.', e.name, g.d, v_g; end if;
        v_code := coalesce(nullif(r.x->>'account', ''), e.account_code);
        if v_code is null then raise exception '%: 비용 계정을 고릅니다.', e.name; end if;
      end if;
      if v_ded > v_g then raise exception '%: 공제가 지급액보다 큽니다.', e.name; end if;
      select * into acc from accounts where union_id = p_union and code = v_code;
      if acc.code is null or v_code between '101' and '107' or v_code in ('135', '253', '254', '255') then raise exception '%: 비용 계정 %을(를) 확인합니다.', e.name, v_code; end if;
      if e.account_code is null then update payees set account_code = v_code where id = pid; end if;
      insert into pay_items(run_id, union_id, payee_id, name, income_kind, account_code, gross, expense, rate, itax, ltax, tax_due, pays, deds, ded_total, net)
        values (run, p_union, pid, e.name, coalesce(r.x->>'income_kind', e.income_kind), v_code, v_g, v_exp, v_rate, v_it, v_lt, v_due, v_pays, v_deds, v_ded, v_g - v_ded) returning id into it;
      for v_code, v in select * from (values (acc.code, v_g - bonus), ('803', bonus)) z(a, b) where b <> 0 loop
        select * into acc from accounts where union_id = p_union and code = v_code; ln := ln + 1;
        insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, debit, credit, budget_code, tax_tags, memo)
          values (h, p_union, ln, v_code, e.partner_id, greatest(v, 0), greatest(-v, 0), acc.budget_code, acc.tax_tags || jsonb_build_object('t7', t7, 'pi', it), g.ym || ' ' || case when v_code = '803' and p_kind = 'wage' then '상여' else lbl end || ' ' || e.name);
      end loop;
      sg := sg + v_g; sn := sn + v_g - v_ded; cnt := cnt + 1;
    end loop;
    select budget_code into bc from accounts where union_id = p_union and code = '254';
    for key, v in select * from (values ('원천세(소득세·지방소득세)', t_tax), ('국민연금', t_np), ('건강보험·장기요양', t_hi), ('고용보험', t_ei), ('그 밖의 공제', t_ot)) z(a, b) where b <> 0 loop
      ln := ln + 1; insert into journal_lines(header_id, union_id, line_no, account_code, debit, credit, budget_code, memo) values (h, p_union, ln, '254', greatest(-v, 0), greatest(v, 0), bc, g.ym || ' ' || lbl || ' ' || key);
    end loop;
    -- 미지급금은 사람마다 한 줄씩 둔다. 통장에서 나갈 때 그 사람 앞으로 253을 갚으면 짝이 맞는다
    if p_credit = '253' then
      for r in select y.partner_id p, i.name, sum(i.net) a from pay_items i join payees y on y.id = i.payee_id where i.run_id = run group by 1, 2 having sum(i.net) <> 0 order by 2 loop
        ln := ln + 1; insert into journal_lines(header_id, union_id, line_no, account_code, partner_id, credit, memo) values (h, p_union, ln, '253', r.p, r.a, g.ym || ' ' || lbl || ' 차인지급액 ' || r.name);
      end loop;
    elsif sn <> 0 then
      ln := ln + 1; insert into journal_lines(header_id, union_id, line_no, account_code, credit, memo) values (h, p_union, ln, p_credit, sn, g.ym || ' ' || lbl || ' 차인지급액 ' || cnt || '건');
    end if;
    pay_date := g.d; header_id := h; people := cnt; gross := sg; tax := t_tax; net := sn; warn := nullif(array_to_string(w, ' / '), ''); return next;
  end loop;
end $function$
;
CREATE OR REPLACE FUNCTION public.payee_delete(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare e payees;
begin
  select * into e from payees where id = p_id;
  if e.id is null or not can_write(e.union_id) then raise exception '권한이 없습니다.'; end if;
  if exists (select 1 from pay_items where payee_id = p_id) then raise exception '%님은 지급한 자료가 있어 지울 수 없습니다. 그만두었으면 퇴사일을 넣습니다.', e.name; end if;
  delete from payees where id = p_id;
end $function$
;
CREATE OR REPLACE FUNCTION public.payee_rrns(p_union uuid, p_reason text)
 RETURNS TABLE(payee_id uuid, rrn text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  if my_role(p_union) is distinct from 'tax' then raise exception '주민등록번호는 재무책임자만 볼 수 있습니다.'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception '열람 사유를 입력하세요'; end if;
  perform log_access(p_union, 'payee_secrets', 'all', 'decrypt', p_reason);
  return query select s.payee_id, pgp_sym_decrypt(s.rrn_enc, rrn_key()) from payee_secrets s where s.union_id = p_union;
end $function$
;
CREATE OR REPLACE FUNCTION public.payee_save(p_union uuid, p_kind text, p_row jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare e payees; v_rrn text := regexp_replace(coalesce(p_row->>'rrn', ''), '\D', '', 'g'); v_name text := nullif(trim(p_row->>'name'), ''); v_code text := nullif(trim(p_row->>'code'), ''); v_acc text := nullif(p_row->>'account', ''); pt uuid; n int; h text; pcode text;
begin
  if not can_write(p_union) then raise exception '권한이 없습니다.'; end if;
  if p_kind is null or p_kind not in ('wage', 'biz', 'etc') then raise exception '구분을 고릅니다(급여·사업소득·기타소득).'; end if;
  if v_rrn <> '' and v_rrn !~ '^\d{13}$' then raise exception '%: 주민(외국인)등록번호는 숫자 13자리로 넣습니다.', coalesce(v_name, v_code); end if;
  if v_acc is not null and not exists (select 1 from accounts where union_id = p_union and code = v_acc) then raise exception '없는 계정코드 %입니다.', v_acc; end if;
  if v_rrn <> '' then h := _rrn_hash(p_union, v_rrn); end if;
  if nullif(p_row->>'id', '') is not null then
    select * into e from payees where id = (p_row->>'id')::uuid and union_id = p_union and kind = p_kind;
    if e.id is null then raise exception '대상자를 찾지 못했습니다.'; end if;
  else
    if h is not null then select p.* into e from payees p join payee_secrets s on s.payee_id = p.id where p.union_id = p_union and p.kind = p_kind and s.rrn_hash = h limit 1; end if;
    if e.id is null and v_code is not null then select * into e from payees where union_id = p_union and kind = p_kind and code = v_code; 
      if e.id is not null and v_name is not null and e.name <> v_name then raise exception '코드 %은(는) 이미 %님이 쓰고 있습니다. %님의 코드를 바꿉니다.', v_code, e.name, v_name; end if; end if;
    if e.id is null and v_code is null and v_name is not null then
      select count(*) into n from payees p where p.union_id = p_union and p.kind = p_kind and p.name = v_name and (h is null or not exists (select 1 from payee_secrets s where s.payee_id = p.id));
      if n > 1 and h is null then raise exception '%: 이름이 같은 사람이 % 명입니다. 코드나 주민등록번호를 넣어 구분합니다.', v_name, n; end if;
      if n = 1 then select * into e from payees p where p.union_id = p_union and p.kind = p_kind and p.name = v_name and (h is null or not exists (select 1 from payee_secrets s where s.payee_id = p.id)); end if;
    end if;
  end if;
  if h is not null and exists (select 1 from payee_secrets s join payees p on p.id = s.payee_id where p.union_id = p_union and p.kind = p_kind and s.rrn_hash = h and p.id is distinct from e.id) then raise exception '%: 같은 주민등록번호로 이미 등록한 사람이 있습니다.', v_name; end if;
  if e.id is null then
    if v_name is null then raise exception '이름을 넣습니다.'; end if;
    -- 거래처는 같은 이름의 개인이 하나뿐이고 다른 대상자가 쓰지 않을 때만 이어 쓴다. 급여와 소득 대장의 같은 사람은 주민등록번호로 찾는다
    if h is not null then select p.partner_id into pt from payees p join payee_secrets s on s.payee_id = p.id where p.union_id = p_union and s.rrn_hash = h and p.partner_id is not null limit 1; end if;
    if pt is null then
      select (array_agg(p.id))[1], count(*) into pt, n from partners p where p.union_id = p_union and p.kind = 'person' and p.name = v_name and not exists (select 1 from payees y where y.partner_id = p.id);
      if n <> 1 then pt := null; end if;
    end if;
    if pt is null then
      select lpad((greatest(100, coalesce(max(code::int), 100)) + 1)::text, 5, '0') into pcode from partners where union_id = p_union and code ~ '^\d{5}$' and code::int between 100 and 97999;
      insert into partners(union_id, code, kind, name, withholding, is_staff, default_account) values (p_union, pcode, 'person', v_name, case p_kind when 'biz' then 'biz3.3' else 'none' end, p_kind = 'wage', case when p_kind <> 'wage' then v_acc end) returning id into pt;
    end if;
    if v_code is null then select lpad((coalesce(max(code::int), 0) + 1)::text, 4, '0') into v_code from payees where union_id = p_union and kind = p_kind and code ~ '^\d{1,6}$'; end if;
    insert into payees(union_id, kind, code, name, partner_id) values (p_union, p_kind, v_code, v_name, pt) returning * into e;
  end if;
  update payees set code = coalesce(v_code, code), name = coalesce(v_name, name), foreigner = coalesce((p_row->>'foreigner')::boolean, foreigner), resident = coalesce((p_row->>'resident')::boolean, resident),
    dept = coalesce(nullif(p_row->>'dept', ''), dept), grade = coalesce(nullif(p_row->>'grade', ''), grade), duty = coalesce(nullif(p_row->>'duty', ''), duty),
    join_on = coalesce(nullif(p_row->>'join_on', '')::date, join_on), leave_on = case when p_row ? 'leave_on' then nullif(p_row->>'leave_on', '')::date else leave_on end,
    phone = coalesce(nullif(p_row->>'phone', ''), phone), email = coalesce(nullif(p_row->>'email', ''), email), addr = coalesce(nullif(p_row->>'addr', ''), addr),
    bank = coalesce(nullif(p_row->>'bank', ''), bank), bank_no = coalesce(nullif(p_row->>'bank_no', ''), bank_no), bank_holder = coalesce(nullif(p_row->>'bank_holder', ''), bank_holder),
    np_base = coalesce(nullif(p_row->>'np_base', '')::numeric, np_base), hi_base = coalesce(nullif(p_row->>'hi_base', '')::numeric, hi_base), ei_base = coalesce(nullif(p_row->>'ei_base', '')::numeric, ei_base),
    income_kind = coalesce(nullif(p_row->>'income_kind', ''), income_kind), account_code = coalesce(v_acc, account_code), rrn_front = case when h is not null then left(v_rrn, 6) else rrn_front end
  where id = e.id;
  if h is not null then
    insert into payee_secrets(payee_id, union_id, rrn_enc, rrn_hash) values (e.id, p_union, pgp_sym_encrypt(v_rrn, rrn_key()), h)
      on conflict (payee_id) do update set rrn_enc = excluded.rrn_enc, rrn_hash = excluded.rrn_hash;
    perform log_access(p_union, 'payee_secrets', e.id::text, 'write', '주민번호 등록');
  end if;
  return e.id;
end $function$
;
select pg_temp.fx('withholding_list(uuid,date)', $o$d = x.id$o$, $n$d = x.id left join z on z.lid = x.id$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$e' then '간이세액표로 계산합니다. 원천세액(예수금)만 보여 줍니다.'$o$, $n$e' then case when z.lid is null then '간이세액표로 계산합니다. 원천세액(예수금)만 보여 줍니다.' else '올린 급여 자료의 소득세와 지방소득세입니다. 4대보험은 넣지 않았습니다.' end$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$    a.name, x.sg * x.debit, x.rt,
    case when x.rt is null then null else x.sg * trunc(x.debit * x.rt / 100, -1) end,
    case when x.rt is null then null else x.sg * trunc(trunc(x.debit * x.rt / 100, -1) / 10, -1) end,
    x.sg * coalesce(w.amt, 0),
    case when x.rt is null then null else x.sg * (coalesce(w.amt, 0) - trunc(x.debit * x.rt / 100, -1) - trunc(trunc(x.debit * x.rt / 100, -1) / 10, -1)) end,$o$, $n$    a.name, x.sg * x.debit, case when z.lid is null then x.rt when z.rk = 'wage' then null when z.tax_due = 0 then 0 else round(z.rate * (z.gross - z.expense) / z.gross, 2) end,
    case when z.lid is not null then z.m * z.itax when x.rt is null then null else x.sg * trunc(x.debit * x.rt / 100, -1) end,
    case when z.lid is not null then z.m * z.ltax when x.rt is null then null else x.sg * trunc(trunc(x.debit * x.rt / 100, -1) / 10, -1) end,
    case when z.lid is not null then z.m * (z.itax + z.ltax) else x.sg * coalesce(w.amt, 0) end,
    case when z.rk = 'wage' then null when z.lid is not null then z.m * (z.itax + z.ltax - z.tax_due) when x.rt is null then null else x.sg * (coalesce(w.amt, 0) - trunc(x.debit * x.rt / 100, -1) - trunc(trunc(x.debit * x.rt / 100, -1) / 10, -1)) end,$n$);
select pg_temp.fx('withholding_list(uuid,date)', $o$        from g cross join lateral (select case when g.nd is null then g.amt else least(coalesce(g.tx, 0), g.amt) end known) k)$o$, $n$        from g cross join lateral (select case when g.nd is null then g.amt else least(coalesce(g.tx, 0), g.amt) end known) k)
  -- 급여·소득 자료(pi)로 만든 줄은 그 자료의 세액을 쓴다. 급여와 상여처럼 두 줄이면 큰 줄에 한 번만 적는다
  , z as (select x.id lid, x.sg * case when row_number() over (partition by x.header_id, pi.id order by x.debit desc, x.id) = 1 then 1 else 0 end m, pi.*, r.kind rk
          from x join pay_items pi on pi.id::text = x.tax_tags->>'pi' and pi.union_id = p_union join pay_runs r on r.id = pi.run_id)$n$);
revoke all on function public._rrn_hash(uuid, text) from public, anon, authenticated;
-- 새 함수는 로그인한 사람만 부른다
revoke all on function public._name_key(text), public.payee_save(uuid, text, jsonb), public.import_payees(uuid, text, jsonb), public.payee_delete(uuid), public.payee_rrns(uuid, text),
  public.etc_expense(text, numeric), public.pay_import(uuid, text, jsonb, text), public.invoice_to_journal(uuid, text, text) from public, anon;
grant execute on function public._name_key(text), public.payee_save(uuid, text, jsonb), public.import_payees(uuid, text, jsonb), public.payee_delete(uuid), public.payee_rrns(uuid, text),
  public.etc_expense(text, numeric), public.pay_import(uuid, text, jsonb, text), public.invoice_to_journal(uuid, text, text) to authenticated;


-- 새로 만든 함수에 남은 윈도우 줄바꿈 글자를 지운다
do $cr$ declare r record; begin
  for r in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and position(chr(13) in p.prosrc) > 0 loop
    execute replace(pg_get_functiondef(r.oid), chr(13), '');
  end loop;
end $cr$;
notify pgrst, 'reload schema';
select '적용 끝: 함수 '||count(*)||'개(297개면 정상)' as 결과 from pg_proc where pronamespace='public'::regnamespace and prokind='f';
commit;
