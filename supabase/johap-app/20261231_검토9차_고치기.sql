-- v59 전 주기 검토 9차 고치기: 작은 것 (2026-12-31)
set local check_function_bodies = off;
-- 1) TX-21 더존 전표 번호를 결재할 때 정하고 그대로 둔다  2) TX-23 해약 환급의 수정세금계산서, 법인세 화면 이자수익, 건물 취득세 기한, 변경 단계 면적 표  3) RC-07 부과 지우기
alter table public.journal_headers add column dz_no integer;
comment on column public.journal_headers.dz_no is '더존 전표 번호의 차례(날짜마다 1부터). 결재할 때 정해지고 바뀌지 않는다.';
alter table public.journal_headers disable trigger user;
update public.journal_headers h set dz_no = x.n from (select id, dense_rank() over (partition by union_id, jdate order by created_at, id) n from public.journal_headers where status = 'approved') x where x.id = h.id;
alter table public.journal_headers enable trigger user;
create index journal_headers_dz on public.journal_headers(union_id, jdate, dz_no);

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
select pg_temp.fx('douzone_export(uuid,date,date)', $o$ct h.*, dense_rank() over (partition by h.jdate order by h.created_at, h.id)::int seq$o$, $n$ct h.*, h.dz_no seq$n$);
select pg_temp.fx('guard_header()', $o$      raise exception '취소전표의 계정·거래처·금액이 원래 전표와 다릅니다. 취소전표 초안을 지우고 다시 만듭니다. 일부만 바로잡을 때는 전부 취소한 뒤 맞는 금액으로 새 전표를 넣습니다.'; end if;
  end if;$o$, $n$      raise exception '취소전표의 계정·거래처·금액이 원래 전표와 다릅니다. 취소전표 초안을 지우고 다시 만듭니다. 일부만 바로잡을 때는 전부 취소한 뒤 맞는 금액으로 새 전표를 넣습니다.'; end if;
  end if;
  -- 더존 전표 번호는 결재할 때 그날의 다음 차례로 정한다. 뒤에 결재된 전표가 앞 번호를 밀어내지 않는다
  if tg_op <> 'DELETE' then
    if new.status = 'approved' and (tg_op = 'INSERT' or old.status <> 'approved') then
      perform pg_advisory_xact_lock(hashtext('dz' || new.union_id::text || new.jdate::text));
      select coalesce(max(h.dz_no), 0) + 1 into new.dz_no from journal_headers h where h.union_id = new.union_id and h.jdate = new.jdate and h.id <> new.id;
    else new.dz_no := case when tg_op = 'UPDATE' then old.dz_no end; end if;
  end if;$n$);
select pg_temp.fx('invoices_to_issue(uuid,date,date)', $o$taxable > 0 or x$o$, $n$taxable <> 0 or x$n$);
select pg_temp.fx('invoices_to_issue(uuid,date,date)', $o$ when x.taxable $o$, $n$ when x.v < 0 then '계약이 해제된 날을 작성일로 음수 수정세금계산서를 발급합니다(부가세법 시행령 제70조).' when x.taxable $n$);
select pg_temp.fx('invoices_to_issue(uuid,date,date)', $o$  select x.jdate, x.header_id, x.pname, x.pbiz, x.aname, x.credit,
    case x.k when 'tax' then '과세(상가 등)' else '안분(85㎡ 초과 건물분)' end,$o$, $n$  select x.jdate, x.header_id, x.pname, x.pbiz, x.aname, x.v,
    case when x.v < 0 then '수정(해약 환급) · ' else '' end || case x.k when 'tax' then '과세(상가 등)' else '안분(85㎡ 초과 건물분)' end,$n$);
select pg_temp.fx('invoices_to_issue(uuid,date,date)', $o$  x as (select l.*, case k when 'tax' then l.credit
                          else round(l.credit * tparam(p_union, 'apt_over85_pct', 0) / 100 * tparam(p_union, 'apt_bldg_pct', 0) / 100) end taxable$o$, $n$  x as (select l.*, case k when 'tax' then l.v
                          else round(l.v * tparam(p_union, 'apt_over85_pct', 0) / 100 * tparam(p_union, 'apt_bldg_pct', 0) / 100) end taxable$n$);
select pg_temp.fx('invoices_to_issue(uuid,date,date)', $o$    where l.union_id = p_union and can_read(p_union) and h.jdate between p_from and p_to and l.credit > 0$o$, $n$    where l.union_id = p_union and can_read(p_union) and h.jdate between p_from and p_to and (l.credit > 0
        -- 해약해서 돌려준 분양대금은 수정세금계산서(음수) 대상이다
        or l.debit > 0 and l.account_code in ('263', '268') and exists (select 1 from journal_lines z where z.header_id = h.id and z.credit > 0 and (z.account_code between '101' and '107' or z.account_code in ('139', '253'))))$n$);
select pg_temp.fx('invoices_to_issue(uuid,date,date)', $o$             exists (select 1 from sale_receipts sr join sale_contracts sc on sc.id = sr.contract_id where sr.union_id = p_union and sr.paid_on = h.jdate and sr.amount = l.credit and sc.seg in ('general_store', 'reserve'))
             and not exists (select 1 from sale_receipts sr join sale_contracts sc on sc.id = sr.contract_id where sr.union_id = p_union and sr.paid_on = h.jdate and sr.amount = l.credit and sc.seg not in ('general_store', 'reserve')))) or l.tax_tags->>'t3' = 'out_tax' then 'tax'$o$, $n$             exists (select 1 from sale_receipts sr join sale_contracts sc on sc.id = sr.contract_id where sr.union_id = p_union and sr.paid_on = h.jdate and sr.amount = l.credit - l.debit and sc.seg in ('general_store', 'reserve'))
             and not exists (select 1 from sale_receipts sr join sale_contracts sc on sc.id = sr.contract_id where sr.union_id = p_union and sr.paid_on = h.jdate and sr.amount = l.credit - l.debit and sc.seg not in ('general_store', 'reserve')))) or l.tax_tags->>'t3' = 'out_tax' then 'tax'$n$);
select pg_temp.fx('invoices_to_issue(uuid,date,date)', $o$ct l.*, h.jdate,$o$, $n$ct l.*, l.credit - l.debit v, h.jdate,$n$);
select pg_temp.fx('legal_deadlines(uuid,date)', $o$  detail := '지급한 달의 다음 달 10일까지입니다. 급여, 용역비(3.3%), 대여금 이자(27.5%), 청산금 배당분이 대상입니다.'; return next;$o$, $n$  detail := '지급한 달의 다음 달 10일까지입니다. 급여, 용역비(3.3%), 대여금 이자(27.5%), 청산금 배당분이 대상입니다.'; return next;
  if u.completion_date is not null then
    code := 'ACQ_BLDG'; basis := '지방세법 제20조'; item := '일반분양분 건물 취득세 신고·납부'; due := u.completion_date + 60;
    detail := '사용승인서를 받은 날부터 60일 이내입니다. 여기서는 준공 기준일(' || u.completion_date || ')로 계산했습니다. 받은 날이 다르면 그날부터 셉니다. 금액은 세무 > 취득세에서 봅니다.'; return next;
  end if;$n$);
CREATE OR REPLACE FUNCTION public.levy_delete(p_levy uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v levies; n int; t numeric; d date;
begin
  select * into v from levies where id = p_levy;
  if v.id is null or not can_write(v.union_id) then raise exception '권한이 없습니다.'; end if;
  if nullif(trim(p_reason), '') is null then raise exception '지우는 까닭을 적습니다.'; end if;
  if exists (select 1 from allocations a join levy_bills b on b.id = a.bill_id where b.levy_id = v.id) then raise exception '이 부과로 받은 돈이 있어 지울 수 없습니다. 입금 확인을 먼저 되돌립니다.'; end if;
  select count(*), coalesce(sum(amount), 0), min(due_date) into n, t, d from levy_bills where levy_id = v.id;
  if n > 0 and exists (select 1 from progress_periods pp where pp.union_id = v.union_id and pp.p_to >= d) then raise exception '이 부과의 납기가 든 기말을 이미 확정했습니다. 세무 > 수익·원가 인식에서 그 기간의 확정을 먼저 취소합니다.'; end if;
  insert into change_history(union_id, tbl, row_id, op, old_row) values (v.union_id, 'levies', v.id::text, 'DELETE', to_jsonb(v) || jsonb_build_object('reason', trim(p_reason), 'bills', (select jsonb_agg(to_jsonb(b)) from levy_bills b where b.levy_id = v.id)));
  delete from levies where id = v.id;
  return jsonb_build_object('n', n, 'total', t);
end $function$
;
select pg_temp.fx('progress_tax(uuid,integer)', $o$  ord := 9; item := '당기 손금: 운영비 등 기간비용' || case when v_profit then ' 전액' else ' × 일반분양 비율' end; amount := round(v_period * v_pgp / 100); note := case when v_profit then '영리법인: 조합원분도 과세 사업' else '조합원분은 비수익사업' end; return next;$o$, $n$  ord := 9; item := '당기 손금: 운영비 등 기간비용' || case when v_profit then ' 전액' else ' × 일반분양 비율' end; amount := round(v_period * v_pgp / 100); note := case when v_profit then '영리법인: 조합원분도 과세 사업' else '조합원분은 비수익사업' end; return next;
  if v_int <> 0 then
    ord := 9; item := case when v_profit then '당기 익금: 이자수익(901)' else '참고: 이자수익(901, 과세표준에 넣지 않음)' end; amount := v_int;
    note := case when v_profit then '영리법인은 모두 익금입니다. 뗀 법인세는 기납부세액으로 뺍니다' else '비영리법인이 원천징수된 이자를 신고하지 않기로 하면 원천징수로 끝납니다(법인세법 제62조). 함께 신고하면 과세표준에 더하고 뗀 세액을 뺍니다' end; return next;
  end if;$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$ - round(v_period * v_pgp / 100);$o$, $n$ - round(v_period * v_pgp / 100) + case when v_profit then v_int else 0 end;$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$  where l.union_id = p_union and a.kind = 'expense' and extract(year from h.jdate) = p_year and a.grp in ('운영비', '영업외·법인세') and l.account_code <> '998';$o$, $n$  where l.union_id = p_union and a.kind = 'expense' and extract(year from h.jdate) = p_year and a.grp in ('운영비', '영업외·법인세') and l.account_code <> '998';
  select coalesce(sum(l.credit - l.debit), 0) into v_int from journal_lines l join journal_headers h on h.id = l.header_id and h.status in ('approved', show_draft()) and h.source not like 'opening%'
    where l.union_id = p_union and l.account_code = '901' and extract(year from h.jdate) = p_year;$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$; v_pgp numeric;$o$, $n$; v_pgp numeric; v_int numeric;$n$);
select pg_temp.fx('vat_area_checks(uuid,date,date)', $o$en '확정' else '관리$o$, $n$en '확정' when 'change' then '변경' else '관리$n$);
select pg_temp.fx('vat_area_checks(uuid,date,date)', $o$mgmt', 'final') $o$, $n$mgmt', 'change', 'final') $n$);
revoke all on function public.levy_delete(uuid, text) from public, anon;
grant execute on function public.levy_delete(uuid, text) to authenticated;
