-- 전 주기 검토 8~13차 고치기를 한 번에 적용하는 파일입니다(추천안 13가지, 유형별 고치기, 취득세 비율, 권한 하나).
-- 하나라도 어긋나면 아무것도 바뀌지 않습니다. 두 번 실행하면 "이미 적용되어 있습니다"라고 나오고 멈춥니다.
begin;
do $chk$ begin
  if to_regprocedure('public._vat_split(uuid)') is not null then raise exception '이미 적용되어 있습니다. 다시 실행하지 않아도 됩니다.'; end if;
  if to_regclass('public.payees') is null then raise exception '급여소득_검토6-7차_한번에.sql을 먼저 적용해야 합니다.'; end if;
end $chk$;

-- ===== v58 =====
-- v58 전 주기 검토 8차 고치기: 유형별 "중"·"하" (2026-12-31)
set local check_function_bodies = off;
-- 1) TP-12 리모델링 기성 요약의 공통분  2) TP-14 보상 대장 되돌리기와 공탁 정리  3) TP-15 매도청구 확인  4) TP-16 주택조합·리모델링 법정 기한
-- 5) TP-18 취소된 전표가 든 인출 요청서  6) TP-19 기한 없는 환급  7) TP-20·21 유형·입주일  8) TP-22·23·24 날짜·부호·중복과 작은 것
alter table public.compensations add column prev_state text, add column settle_on date, add column settle_header uuid references public.journal_headers(id) on delete set null;
comment on column public.compensations.prev_state is '지급·공탁 전표를 만들기 전 상태. 전표를 지우거나 취소하면 이 상태로 돌아간다.';
comment on column public.compensations.settle_on is '수용개시일에 공탁금(141)을 청산금 미지급금(269)과 정리한 날.';
create index compensations_header on public.compensations(header_id); create index compensations_settle on public.compensations(settle_header);
alter table public.sell_claims add constraint sell_claims_order_check check ((claimed_on is null or urged_on is null or claimed_on >= urged_on) and (suit_on is null or claimed_on is null or suit_on >= claimed_on)) not valid;

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
select pg_temp.fx('_ledger_undo(uuid)', $o$  update join_contracts set state = 'apply', deposit_on = null, deposit_header = null where deposit_header = p_header and state = 'deposit';$o$, $n$  update join_contracts set state = 'apply', deposit_on = null, deposit_header = null where deposit_header = p_header and state = 'deposit';
  -- 보상: 공탁 정리를 되돌리면 공탁 상태로, 지급·공탁을 되돌리면 그 앞 상태로
  update compensations set state = 'deposited', settle_on = null, settle_header = null where settle_header = p_header;
  update compensations c set state = case when c.state in ('paid', 'deposited') then coalesce(c.prev_state, case when exists (select 1 from journal_lines x where x.header_id = p_header and x.account_code = '141') then 'deposited' else 'agreed' end) else c.state end,
      paid_on = null, header_id = null where c.header_id = p_header;
  update sell_claims c set state = case when c.state <> 'done' then c.state when _hdr_live(c.deposit_header) then 'deposit' when c.suit_on is not null then 'suit' when c.claimed_on is not null then 'claim' else 'urge' end,
      transfer_on = null, transfer_header = null where c.transfer_header = p_header;
  update sell_claims c set state = case when c.state <> 'deposit' then c.state when c.suit_on is not null then 'suit' when c.claimed_on is not null then 'claim' else 'urge' end,
      deposit_on = null, deposit_amount = 0, deposit_header = null where c.deposit_header = p_header;$n$);
select pg_temp.fx('_ledger_undo_block(uuid)', $o$  if j.name is not null then return j.name || ': 신탁계좌로 넘긴 뒤 환급·승계 처리가 이어졌습니다. 뒤의 처리부터 되돌린 다음 이전 전표를 지우거나 취소합니다.'; end if;$o$, $n$  if j.name is not null then return j.name || ': 신탁계좌로 넘긴 뒤 환급·승계 처리가 이어졌습니다. 뒤의 처리부터 되돌린 다음 이전 전표를 지우거나 취소합니다.'; end if;
  select c.name into j from compensations c where c.header_id = p_header and _hdr_live(c.settle_header) limit 1;
  if j.name is not null then return j.name || ': 공탁 정리 전표가 있습니다. 정리 전표부터 되돌립니다.'; end if;
  select c.owner as name into j from sell_claims c where c.deposit_header = p_header and _hdr_live(c.transfer_header) limit 1;
  if j.name is not null then return j.name || ': 공탁한 뒤 소유권 이전 전표를 만들었습니다. 이전 전표부터 되돌립니다.'; end if;$n$);
select pg_temp.fx('_sell_live(uuid)', $o$  select p_header is not null and exists (select 1 from journal_headers jh where jh.id = p_header and jh.status <> 'cancelled')
     and not exists (select 1 from journal_headers rv where rv.reverses = p_header and rv.status <> 'cancelled')$o$, $n$  select _hdr_live(p_header)$n$);
select pg_temp.fx('comp_checks(uuid,date,date)', $o$    msg := r.name || ': 현금청산 협의 기간이 ' || r.talk_end_on || '에 끝났고 60일이 지났습니다. 수용재결 신청(재건축은 매도청구 소송)이 늦으면 지연가산금이 붙습니다(도정법 제73조).'; return next;
  end loop;$o$, $n$    msg := r.name || ': 현금청산 협의 기간이 ' || r.talk_end_on || '에 끝났고 60일이 지났습니다. 수용재결 신청(재건축은 매도청구 소송)이 늦으면 지연가산금이 붙습니다(도정법 제73조).'; return next;
  end loop;
  for r in select c.* from compensations c where c.union_id = p_union and c.state = 'deposited' and c.paid_on + 30 < p_day and _hdr_live(c.header_id) loop
    lv := 'yellow'; cd := 'COMP_DEPOSIT'; rf := r.id::text; jd := r.paid_on; acc := '보상 대장 · ' || r.name; pn := r.name; amt := r.amount;
    msg := r.name || ': ' || r.paid_on || '에 공탁하고 30일이 지났습니다. 수용개시일이 지났으면 보상 대장에서 [공탁 정리]를 눌러 공탁금(141)과 청산금 미지급금(269)을 정리합니다.'; return next;
  end loop;$n$);
select pg_temp.fx('comp_pay(uuid,date,text)', $o$p_date, state = 'paid' where i$o$, $n$p_date, prev_state = c.state, state = case when acc = '141' then 'deposited' else 'paid' end where i$n$);
select pg_temp.fx('comp_pay(uuid,date,text)', $o$c.state = 'talk' then ra$o$, $n$c.state in ('talk', 'applied') then ra$n$);
select pg_temp.fx('comp_pay(uuid,date,text)', $o$  if c.header_id is not null and exists (select 1 from journal_headers jh where jh.id = c.header_id and jh.status <> 'cancelled')
     and not exists (select 1 from journal_headers rv where rv.reverses = c.header_id and rv.status <> 'cancelled') then raise exception '이미 지급 전표가 있습니다.'; end if;$o$, $n$  if _hdr_live(c.header_id) then raise exception '%', case when c.state = 'deposited' then '이미 공탁 전표가 있습니다. 수용개시일에 [공탁 정리]를 누릅니다.' else '이미 지급 전표가 있습니다. 취소전표를 만들었으면 결재를 받은 뒤 다시 지급합니다.' end; end if;$n$);
CREATE OR REPLACE FUNCTION public.comp_settle(p_id uuid, p_date date)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c compensations; h uuid; who text;
begin
  select * into c from compensations where id = p_id;
  if c.id is null or not can_write(c.union_id) then raise exception '권한이 없습니다.'; end if;
  if c.state <> 'deposited' or not _hdr_live(c.header_id) then raise exception '공탁 전표를 만든 건만 정리합니다.'; end if;
  if (select status from journal_headers where id = c.header_id) <> 'approved' then raise exception '공탁 전표를 먼저 결재합니다.'; end if;
  if p_date is null then raise exception '수용개시일을 넣습니다.'; end if;
  if p_date < c.paid_on then raise exception '공탁일(%)보다 앞선 날짜입니다.', c.paid_on; end if;
  who := c.name || coalesce(' · ' || nullif(concat_ws('-', c.dong, c.ho), ''), '');
  h := _draft(c.union_id, p_date, '공탁금 정리(수용개시) · ' || who, jsonb_build_array(jsonb_build_object('a', '269', 'd', c.amount, 'm', '청산금 미지급금 정리 ' || who), jsonb_build_object('a', '141', 'c', c.amount, 'm', '공탁금 정리 ' || who)));
  update compensations set settle_header = h, settle_on = p_date, state = 'paid' where id = p_id;
  return h;
end $function$
;
select pg_temp.fx('fs_cost(uuid,date,date)', $o$  union all select 120, 'Ⅰ.건설용지', '(2) 당기용지매입액', coalesce(sum(inc) filter (where land), 0) from v$o$, $n$  union all select 120, 'Ⅰ.건설용지', '(2) 당기용지매입액', coalesce(sum(inc) filter (where land), 0) - (select amt from fr) from v
  union all select 125, 'Ⅰ.건설용지', '(2-1) 무상양수(폐지 정비기반시설)', amt from fr where amt <> 0$n$);
select pg_temp.fx('fs_cost(uuid,date,date)', $o$        from l where ac <> '150' group by ac, name),$o$, $n$        from l where ac <> '150' group by ac, name),
  fr as (select coalesce(sum(debit - credit), 0) amt from l where free and jdate >= p_from and not opening),$n$);
select pg_temp.fx('fs_cost(uuid,date,date)', $o$ning, l.debit, l$o$, $n$ning, l.account_code = '170' and exists (select 1 from journal_lines x where x.header_id = h.id and x.account_code = '907') free, l.debit, l$n$);
select pg_temp.fx('giseong_summary(uuid)', $o$ '장부 공사비(169·177) 누계', b.amt$o$, $n$ '장부 공사비 누계(169·177, 리모델링 160·161·162)', b.amt$n$);
select pg_temp.fx('giseong_summary(uuid)', $o$nd l.account_code in ('169', '177', '160', '161'))$o$, $n$nd l.account_code in ('169', '177', '160', '161', '162'))$n$);
select pg_temp.fx('giseong_summary(uuid)', $o$', '161')),$o$, $n$', '161', '162')),$n$);
select pg_temp.fx('housing_checks(uuid,date,date)', $o$    msg := r.name || ': 환급 기한 ' || r.due_on || '이 지났고 ' || to_char(r.amount - r.paid_total, 'FM999,999,999,999,999') || '원이 남았습니다. 늦게 주면 지연손해금이 붙고 원천징수(기타소득)를 합니다.' || case when r.state = 'held' then ' 보류 사유: ' || r.hold_reason else '' end; return next;
  end loop;$o$, $n$    msg := r.name || ': 환급 기한 ' || r.due_on || '이 지났고 ' || to_char(r.amount - r.paid_total, 'FM999,999,999,999,999') || '원이 남았습니다. 늦게 주면 지연손해금이 붙고 원천징수(기타소득)를 합니다.' || case when r.state = 'held' then ' 보류 사유: ' || r.hold_reason else '' end; return next;
  end loop;
  for r in select f.*, j.name from refunds f join join_contracts j on j.id = f.join_id where f.union_id = p_union and f.state in ('confirmed', 'held') and f.due_on is null and f.confirm_on + 30 < p_day loop
    lv := 'yellow'; cd := 'REFUND_NODUE'; rf := r.id::text; jd := r.confirm_on; acc := '탈퇴·환급 대장 · ' || r.name; pn := r.name; amt := r.amount - r.paid_total;
    msg := r.name || ': 환급을 확정한 지 30일이 지났는데 지급 기한이 비어 있고 ' || to_char(r.amount - r.paid_total, 'FM999,999,999,999,999') || '원이 남았습니다. 조합규약의 환급 기한을 대장에 넣습니다.'; return next;
  end loop;
  -- 예치 중에 탈퇴하면서 공제한 돈은 예치기관(138)에 남으므로 신탁계좌나 통장으로 옮기는 전표가 필요하다
  select coalesce(sum(l.debit - l.credit), 0) - (select coalesce(sum(j.fee), 0) from join_contracts j where j.union_id = p_union and j.state = 'deposit')
         - (select coalesce(sum(f.amount - f.paid_total), 0) from refunds f where f.union_id = p_union and not f.trusted and f.state in ('confirmed', 'held')) ex,
         (select coalesce(sum(f.deduct), 0) from refunds f where f.union_id = p_union and not f.trusted and f.state = 'paid') ded into r
    from journal_lines l join journal_headers h on h.id = l.header_id and h.status <> 'cancelled' where l.union_id = p_union and l.account_code = '138' and h.jdate <= p_day and h.jdate >= stage_start(p_union, p_day);
  if r.ex > 0 and r.ded > 0 then
    lv := 'yellow'; cd := 'JOIN_DEDUCT'; rf := '138'; jd := p_day; acc := '138 가입비등 예치금'; pn := null; amt := least(r.ex, r.ded);
    msg := '탈퇴할 때 공제한 ' || to_char(least(r.ex, r.ded), 'FM999,999,999,999,999') || '원이 예치기관(138)에 남아 있습니다. 예치기관에서 받으면 "139 신탁계좌 / 138" 전표를 넣습니다.'; return next;
  end if;
  for r in select t.*, (select string_agg(coalesce(i.memo, ''), ', ') from trust_request_items i where i.request_id = t.id and not _hdr_live(i.header_id)) dead,
                  (select sum(i.amount) from trust_request_items i where i.request_id = t.id and not _hdr_live(i.header_id)) total from trust_requests t where t.union_id = p_union and t.state <> 'rejected' loop
    if r.dead is null then continue; end if;
    lv := 'yellow'; cd := 'TRUST_CANCELLED'; rf := r.id::text; jd := r.requested_on; acc := '인출 요청서 ' || r.no || '호'; pn := null; amt := r.total;
    msg := '인출 요청서 ' || r.no || '호에 취소된 전표가 있습니다: ' || r.dead || '. ' || case when r.state = 'paid' then '이미 지급 완료로 된 요청서입니다. 돈이 신탁계좌로 돌아왔는지 확인합니다.' else '요청서를 반려하고 남은 전표로 다시 만듭니다.' end; return next;
  end loop;$n$);
select pg_temp.fx('join_deposit(uuid,date,uuid[])', $o$  if n = 0 then raise exception '예치할 사람이 없습니다. 상태가 "신청"이고 가입비등 금액이 있는 사람만 예치합니다.'; end if;$o$, $n$  if n = 0 then raise exception '예치할 사람이 없습니다. 상태가 "신청"이고 가입비등 금액이 있는 사람만 예치합니다.'; end if;
  if exists (select 1 from join_contracts where union_id = p_union and id = any(p_ids) and state = 'apply' and fee > 0 and applied_on > p_date) then raise exception '신청일보다 앞선 예치일입니다: %.',
    (select string_agg(name, ', ') from join_contracts where union_id = p_union and id = any(p_ids) and state = 'apply' and fee > 0 and applied_on > p_date); end if;$n$);
select pg_temp.fx('join_import(uuid,jsonb)', $o$    if nullif(trim(r->>'no'), '') is not null and exists (select 1 from join_contracts j where j.union_id = p_union and j.no = trim(r->>'no')) then skip := skip || trim(r->>'no'); continue; end if;$o$, $n$    if nullif(trim(r->>'no'), '') is not null and exists (select 1 from join_contracts j where j.union_id = p_union and j.no = trim(r->>'no')) then skip := skip || trim(r->>'no'); continue; end if;
    if exists (select 1 from unnest(array[r->>'area', r->>'fee', r->>'share_total']) v where v ~ '^\s*[-−(△▲]') then raise exception '%: 음수로 적힌 금액이나 면적이 있습니다. 고친 뒤 다시 올립니다.', trim(r->>'name'); end if;$n$);
select pg_temp.fx('join_succeed(uuid,text,text,date,text,text)', $o$  if nullif(trim(p_to_name), '') is null or p_date is null then raise exception '새 조합원 이름과 날짜를 넣습니다.'; end if;$o$, $n$  if nullif(trim(p_to_name), '') is null or p_date is null then raise exception '새 조합원 이름과 날짜를 넣습니다.'; end if;
  if p_date < greatest(j.applied_on, j.trust_on, j.succeed_on) then raise exception '이 계약의 가입일·신탁 이전일(%)보다 앞선 날짜입니다.', greatest(j.applied_on, j.trust_on, j.succeed_on); end if;$n$);
select pg_temp.fx('land_pay(uuid,date,text,numeric,text)', $o$    update land_parcels set paid = paid + amt, state = 'contract' where id = p_id;$o$, $n$    update land_parcels set paid = paid + amt, state = 'contract' where id = p_id;
  elsif p_kind = 'balance' and l.paid > l.price then
    -- 매매대금을 깎아 이미 준 돈이 더 많으면 돌려받고 끝낸다
    if amt <> l.paid - l.price then raise exception '이미 준 돈이 매매대금보다 많습니다. 매도인에게서 돌려받은 금액 %을 넣습니다.', l.paid - l.price; end if;
    h := _draft(l.union_id, p_date, '토지 감액 정산·소유권 이전 · ' || who, jsonb_build_array(jsonb_build_object('a', '170', 'd', l.price, 'm', '토지 취득 ' || who), jsonb_build_object('a', p_bank, 'd', amt, 'm', '감액분 돌려받음 ' || who), jsonb_build_object('a', '142', 'c', l.paid, 'm', '계약금·중도금 대체 ' || who)));
    update land_parcels set paid = l.price, state = 'owned', reg_on = p_date where id = p_id;$n$);
select pg_temp.fx('land_pay(uuid,date,text,numeric,text)', $o$    if p_date < l.contract_on then raise exception '계약일(%)보다 앞선 날짜입니다.', l.contract_on; end if;$o$, $n$    if p_date < l.contract_on then raise exception '계약일(%)보다 앞선 날짜입니다.', l.contract_on; end if;
    if p_date < (select max(q.paid_on) from land_payments q where q.parcel_id = p_id and not q.undone and q.paid_on >= l.contract_on) then raise exception '먼저 넣은 지급일보다 앞선 날짜입니다.'; end if;
    if p_kind = 'mid' and l.paid = 0 then raise exception '계약금을 먼저 넣습니다.'; end if;$n$);
select pg_temp.fx('land_pay(uuid,date,text,numeric,text)', $o$mt <= 0 then rai$o$, $n$mt <= 0 and not (p_kind = 'balance' and l.paid >= l.price) then rai$n$);
select pg_temp.fx('legal_deadlines(uuid,date)', $o$    detail := '이전고시 다음 날에 취득한 것으로 봅니다. 그날부터 60일 이내에 신고합니다. 신고는 세무 사무소 프로그램에서 합니다.';
    return next;
  end if;$o$, $n$    detail := '이전고시 다음 날에 취득한 것으로 봅니다. 그날부터 60일 이내에 신고합니다. 신고는 세무 사무소 프로그램에서 합니다.';
    return next;
  end if;
  end if;$n$);
select pg_temp.fx('legal_deadlines(uuid,date)', $o$  select approved_on into v_impl from budget_plans where union_id = p_union and kind = '사업시행계획인가' and approved_on is not null order by seq limit 1;
$o$, $n$  select approved_on into v_impl from budget_plans where union_id = p_union and kind = '사업시행계획인가' and approved_on is not null order by seq limit 1;

  v_h := u.project_type in ('housing', 'remodel');
  if v_h then
    -- 주택조합(지역·직장·리모델링)은 주택법을 따른다
    cat := '회계감사'; basis := '주택법 제14조의3, 시행령 제26조 제1항'; ref := 'x';
    code := 'AUDIT_EST'; item := '설립인가 뒤 회계감사'; due := ((u.est_date + interval '3 months')::date + 30); status := case when due is null then 'info' else 'due' end;
    detail := case when due is null then '조합설립인가일을 넣으면 기한을 계산합니다.' else '설립인가(' || u.est_date || ')부터 3개월이 지난 날부터 30일 안에 외부감사인의 감사를 받습니다.' end; return next;
    if v_impl is null then select approved_on into v_impl from budget_plans where union_id = p_union and kind ~ '사업계획|행위허가' and approved_on is not null order by seq limit 1; end if;
    code := 'AUDIT_PLAN'; item := case when u.project_type = 'remodel' then '사업계획승인(또는 행위허가) 뒤 회계감사' else '사업계획승인 뒤 회계감사' end; due := ((v_impl + interval '3 months')::date + 30); status := case when due is null then 'info' else 'due' end;
    detail := case when due is null then '사업비 계획에 승인 차수의 인가일을 넣으면 기한을 계산합니다.' else '승인(' || v_impl || ')부터 3개월이 지난 날부터 30일 안에 외부감사인의 감사를 받습니다.' end; return next;
    code := 'AUDIT_USE'; item := '사용검사(임시 사용승인) 신청 뒤 회계감사'; due := u.completion_date + 30; status := case when due is null then 'info' else 'due' end;
    detail := case when due is null then '사용검사 신청일을 넣으면 기한을 계산합니다.' else '신청일(' || u.completion_date || ')부터 30일 안에 감사를 받습니다. 감사인은 끝난 날부터 15일 안에 시장·군수·구청장에게 결과를 알립니다.' end; return next;
    if v_impl is null and u.est_date is not null then
      cat := '총회'; code := 'NOPLAN'; basis := '주택법 제14조의2 제1항'; item := '사업계획승인을 못 받으면 해산 여부 총회'; due := (u.est_date + interval '3 years')::date; status := 'due';
      detail := '설립인가를 받은 날부터 3년이 되는 날까지 사업계획승인을 받지 못하면 총회에서 해산 여부를 정합니다.'; return next;
    end if;
    cat := '실적보고'; code := 'REPORT_Q'; v_q := date_trunc('quarter', p_today)::date - 1; ref := to_char(v_q, 'YYYY-"Q"Q'); basis := '주택법 제12조 제1항, 시행규칙 제11조 제2항';
    item := to_char(v_q, 'YYYY"년" Q"분기"') || ' 실적보고서 작성'; due := v_q + 30; status := case when v_q < coalesce((select min(start_on) from stages where union_id = p_union), v_q) then 'na' else 'due' end; detail := '분기 끝난 날부터 30일 안에 만들고, 만든 뒤 15일 안에 인터넷 등으로 공개합니다.'; return next;
    code := 'ANNUAL'; ref := (v_y - 1)::text; basis := '주택법 제12조 제4항, 시행규칙 제11조 제6항'; item := (v_y - 1) || '년 자금운용 계획·집행 실적 등 제출'; due := make_date(v_y, 3, 1) - 1; status := case when make_date(v_y, 1, 1) <= coalesce((select min(start_on) from stages where union_id = p_union), make_date(v_y - 1, 1, 1)) then 'na' else 'due' end;
    detail := '매년 2월 말까지 시장·군수·구청장에게 냅니다. 등록사업자·업무대행자·임원 변경 서류와 12월 31일 기준 토지 확보 현황도 함께 냅니다.'; return next;
    cat := '정보공개'; code := 'MONTHLY'; ref := to_char(date_trunc('month', p_today) - interval '1 month', 'YYYY-MM'); basis := '주택법 제12조 제2항, 시행령 제25조';
    item := ref || ' 월별 자금 입출금 명세서 공개'; due := (date_trunc('month', p_today) + interval '14 day')::date; status := 'due';
    detail := '서류를 만들거나 바꾼 뒤 15일 안에 공개합니다. 기한은 다음 달 첫날에 만든 것으로 보고 계산했습니다.'; return next;
    cat := '예산·결산'; code := 'SETTLE'; ref := (v_y - 1)::text; basis := '조합규약'; item := (v_y - 1) || '년 결산보고'; due := null;
    status := case when exists (select 1 from journal_headers jh where jh.union_id = p_union and jh.status <> 'cancelled' and extract(year from jh.jdate) = v_y - 1) then 'info' else 'na' end; detail := '의결 기관과 기한은 조합규약에서 확인합니다.'; return next;
    code := 'BUDGET'; ref := (v_y + 1)::text; item := (v_y + 1) || '년 예산안 의결'; status := case when exists (select 1 from budgets where union_id = p_union and fiscal_year = v_y + 1 and resolution_no is not null) then 'done' else 'info' end;
    return next;
  else$n$);
select pg_temp.fx('legal_deadlines(uuid,date)', $o$declare u record$o$, $n$declare v_h boolean; v_q date; u record$n$);
select pg_temp.fx('progress_calc_j(uuid,date,numeric,numeric)', $o$    where l.union_id = p_union and l.account_code = '170' and h.jdate <= p_to and h.jdate >= stage_start(p_union, p_to);$o$, $n$    where l.union_id = p_union and l.account_code = '170' and h.jdate <= p_to and h.jdate >= stage_start(p_union, p_to);
  -- 무상양수(907)와 현금청산(269)으로 들어온 토지는 남은 조합원의 권리가액이 아니다
  v_r170 := greatest(v_r170 - coalesce((select sum(l.debit - l.credit) from journal_lines l join journal_headers h on h.id = l.header_id and h.status in ('approved', show_draft())
    where l.union_id = p_union and l.account_code = '170' and h.jdate <= p_to and h.source not like 'opening%' and exists (select 1 from journal_lines x where x.header_id = h.id and x.account_code in ('907', '269'))), 0), 0);$n$);
select pg_temp.fx('refund_confirm(uuid,date)', $o$  if f.state <> 'req' then raise exception '이미 확정했거나 취소한 건입니다.'; end if;$o$, $n$  if f.state <> 'req' then raise exception '이미 확정했거나 취소한 건입니다.'; end if;
  if p_date < f.requested_on then raise exception '의사가 도달한 날(%)보다 앞선 확정일입니다.', f.requested_on; end if;$n$);
CREATE OR REPLACE FUNCTION public.refund_due(p_id uuid, p_due date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare f refunds;
begin
  select * into f from refunds where id = p_id;
  if f.id is null or not can_write(f.union_id) then raise exception '권한이 없습니다.'; end if;
  if f.state in ('paid', 'cancelled') then raise exception '지급이 끝났거나 취소한 건은 기한을 바꾸지 않습니다.'; end if;
  if p_due is not null and p_due < f.requested_on then raise exception '의사가 도달한 날(%)보다 앞선 기한입니다.', f.requested_on; end if;
  update refunds set due_on = p_due where id = p_id;
end $function$
;
select pg_temp.fx('remodel_levy_make(uuid,text,text,jsonb,jsonb,numeric)', $o$lls', nb);$o$, $n$lls', nb, 'neg', (select count(*) from jsonb_array_elements(p_rows) r where (r->>'amount')::numeric < 0));$n$);
select pg_temp.fx('remodel_levy_make(uuid,text,text,jsonb,jsonb,numeric)', $o$  if n = 0 then raise exception '부과할 금액이 없습니다.'; end if;$o$, $n$  if n = 0 then raise exception '부과할 금액이 없습니다.'; end if;
  select string_agg(concat_ws('-', u.dong, u.ho), ', ') into v_bad from jsonb_array_elements(p_rows) r join units u on u.id = (r->>'unit_id')::uuid where (r->>'amount')::numeric > 0 and u.state = 'cash';
  if v_bad is not null then raise exception '현금청산 세대에는 부과하지 않습니다: %', v_bad; end if;
  select string_agg(concat_ws('-', u.dong, u.ho), ', ') into v_bad from jsonb_array_elements(p_rows) r join units u on u.id = (r->>'unit_id')::uuid
    where (r->>'amount')::numeric > 0 and exists (select 1 from levies v join levy_bills b on b.levy_id = v.id and b.unit_id = u.id where v.union_id = p_union and trim(v.basis) = trim(p_basis) group by v.id having sum(b.amount) = round((r->>'amount')::numeric));
  if v_bad is not null then raise exception '같은 근거로 같은 금액을 이미 부과했습니다: %. 새 부과라면 근거(총회 의결)를 다르게 적습니다.', left(v_bad, 200); end if;$n$);
select pg_temp.fx('remodel_levy_make(uuid,text,text,jsonb,jsonb,numeric)', $o$  if (select count(distinct (b->>'seq')::int) from jsonb_array_elements(p_bills) b) <> nb then raise exception '회차 번호가 겹칩니다.'; end if;$o$, $n$  if (select count(distinct (b->>'seq')::int) from jsonb_array_elements(p_bills) b) <> nb then raise exception '회차 번호가 겹칩니다.'; end if;
  if exists (select 1 from (select (b->>'due')::date d, lag((b->>'due')::date) over (order by (b->>'seq')::int) p from jsonb_array_elements(p_bills) b) x where x.d < x.p) then raise exception '뒤 회차의 납기가 앞 회차보다 빠릅니다.'; end if;$n$);
select pg_temp.fx('remodel_levy_make(uuid,text,text,jsonb,jsonb,numeric)', $o$seq int;$o$, $n$seq int; v_bad text;$n$);
select pg_temp.fx('remodel_set_areas(uuid,jsonb)', $o$  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop$o$, $n$  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
    if exists (select 1 from unnest(array[r->>'before', r->>'after', r->>'before_value', r->>'after_value']) v where v ~ '^\s*[-−(△▲]') then raise exception '%: 음수로 적힌 금액이나 면적이 있습니다. 고친 뒤 다시 올립니다.', concat_ws('-', r->>'dong', r->>'ho'); end if;$n$);
select pg_temp.fx('sell_deposit(uuid,date,numeric,text)', $o$ank and a.code between '101' and '107') then raise exception '지급 통장 계정(101~107)을 고릅니다.';$o$, $n$ank and (a.code between '101' and '107' or a.code = '139')) then raise exception '지급 통장 계정(101~107)이나 139 신탁계좌를 고릅니다.';$n$);
select pg_temp.fx('sell_deposit(uuid,date,numeric,text)', $o$  if p_date is null or coalesce(p_amount, 0) <= 0 then raise exception '날짜와 금액을 넣습니다.'; end if;$o$, $n$  if p_date is null or coalesce(p_amount, 0) <= 0 then raise exception '날짜와 금액을 넣습니다.'; end if;
  if coalesce(c.price, 0) <= 0 then raise exception '시가(매매대금)를 먼저 넣습니다.'; end if;
  if round(p_amount) > c.price then raise exception '공탁 금액(%)이 시가(%)보다 큽니다.', round(p_amount), c.price; end if;
  if p_date < c.claimed_on then raise exception '매도청구일(%)보다 앞선 날짜입니다.', c.claimed_on; end if;$n$);
select pg_temp.fx('sell_transfer(uuid,date)', $o$  if p_date is null then raise exception '소유권 이전일을 넣습니다.'; end if;$o$, $n$  if p_date is null then raise exception '소유권 이전일을 넣습니다.'; end if;
  if p_date < greatest(c.urged_on, c.claimed_on, case when _sell_live(c.deposit_header) then c.deposit_on end) then raise exception '촉구일·청구일·공탁일보다 앞선 날짜입니다.'; end if;$n$);
select pg_temp.fx('sell_transfer(uuid,date)', $o$  if _sell_live(c.transfer_header) then raise exception '이미 소유권 이전 전표가 있습니다.'; end if;$o$, $n$  if _sell_live(c.transfer_header) then raise exception '이미 소유권 이전 전표가 있습니다.'; end if;
  if c.state in ('joined', 'dropped') then raise exception '참가했거나 청구를 그만둔 건입니다. 이어 가려면 [되돌리기]를 먼저 누릅니다.'; end if;$n$);
select pg_temp.fx('set_movein_date(uuid,date)', $o$  if o is not distinct from p_date then return; end if;$o$, $n$  if o is not distinct from p_date then return; end if;
  if p_date < (select min(st.start_on) from stages st where st.union_id = p_union) then raise exception '입주일이 사업을 시작한 날보다 앞섭니다.'; end if;
  if p_date > current_date + 365 * 20 then raise exception '입주일의 연도를 확인합니다(%).', p_date; end if;$n$);
select pg_temp.fx('set_project_type(uuid,text)', $o$  if p_v = 'redevelop' then perform seed_accounts_redevelop(p_union); end if;$o$, $n$  if p_v = 'redevelop' then perform seed_accounts_redevelop(p_union); end if;
  if p_v = 'housing' then perform seed_accounts_housing(p_union); end if;$n$);
select pg_temp.fx('trust_set(uuid,text,date,text)', $o$  if p_date is not null and p_date < t.requested_on then raise exception '요청일(%)보다 앞선 날짜입니다.', t.requested_on; end if;$o$, $n$  if p_date is not null and p_date < t.requested_on then raise exception '요청일(%)보다 앞선 날짜입니다.', t.requested_on; end if;
  if p_state in ('approved', 'paid') and exists (select 1 from trust_request_items i where i.request_id = t.id and not _hdr_live(i.header_id)) then
    raise exception '%호에 취소된 전표가 들어 있습니다: %. 이 요청서를 반려하고 남은 전표로 새 요청서를 만듭니다.', t.no, (select string_agg(coalesce(i.memo, ''), ', ') from trust_request_items i where i.request_id = t.id and not _hdr_live(i.header_id)); end if;$n$);
revoke all on function public.comp_settle(uuid, date), public.refund_due(uuid, date) from public, anon;
grant execute on function public.comp_settle(uuid, date), public.refund_due(uuid, date) to authenticated;

-- ===== v59 =====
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

-- ===== v60 =====
set local check_function_bodies = off;
-- 10차 고치기(v60): 전표·마감 규칙(BK-17·20·21·22)과 사업 유형 확인(TP-17)
-- 사업 유형을 바꿀 수 없는 까닭. 바꿔도 되면 null
create or replace function public._type_lock(p_union uuid) returns text
 language plpgsql stable security definer set search_path to 'public' as $function$
declare s text;
begin
  if exists (select 1 from journal_headers where union_id = p_union) then
    return '전표가 생긴 뒤에는 사업 유형을 바꿀 수 없습니다. 유형마다 계정과 수익 인식 방법이 달라 장부가 어긋납니다.'; end if;
  select string_agg(n, ', ') into s from (
    select '보상 대장' n where exists (select 1 from compensations where union_id = p_union)
    union all select '매도청구 대장' where exists (select 1 from sell_claims where union_id = p_union)
    union all select '가입 계약 대장' where exists (select 1 from join_contracts where union_id = p_union)
    union all select '토지 확보 대장' where exists (select 1 from land_parcels where union_id = p_union)
    union all select '수납대장 계약' where exists (select 1 from sale_contracts where union_id = p_union)
    union all select '부담금 부과' where exists (select 1 from levies where union_id = p_union)) q;
  if s is not null then return s || '에 넣은 자료가 있어 사업 유형을 바꿀 수 없습니다. 그 자료를 먼저 지웁니다.'; end if;
  return null;
end $function$;

-- 전용 대장은 그 대장을 쓰는 유형에서만 새로 넣는다
create or replace function public.guard_feature() returns trigger
 language plpgsql security definer set search_path to 'public' as $function$
declare f text; t text;
begin
  select coalesce(project_type, 'rebuild') into t from unions where id = new.union_id;
  f := case tg_argv[0] when 'comp' then 'redevelop' when 'sell' then 'remodel,housing' else 'housing' end;
  if not (t = any (string_to_array(f, ','))) then
    raise exception '%은(는) %에서만 씁니다. 사업 유형을 확인합니다.', tg_argv[1],
      case tg_argv[0] when 'comp' then '재개발' when 'sell' then '리모델링과 지역·직장주택조합' else '지역·직장주택조합' end; end if;
  return new;
end $function$;

create trigger trg_feature before insert on compensations for each row execute function guard_feature('comp', '보상 대장');
create trigger trg_feature before insert on sell_claims for each row execute function guard_feature('sell', '매도청구 대장');
create trigger trg_feature before insert on join_contracts for each row execute function guard_feature('join', '가입 계약 대장');
create trigger trg_feature before insert on land_parcels for each row execute function guard_feature('land', '토지 확보 대장');
create trigger trg_feature before insert on trust_requests for each row execute function guard_feature('trust', '인출 요청서');
revoke all on function _type_lock(uuid), guard_feature() from public, anon, authenticated;

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
CREATE OR REPLACE FUNCTION public._type_lock(p_union uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s text;
begin
  if exists (select 1 from journal_headers where union_id = p_union) then
    return '전표가 생긴 뒤에는 사업 유형을 바꿀 수 없습니다. 유형마다 계정과 수익 인식 방법이 달라 장부가 어긋납니다.'; end if;
  select string_agg(n, ', ') into s from (
    select '보상 대장' n where exists (select 1 from compensations where union_id = p_union)
    union all select '매도청구 대장' where exists (select 1 from sell_claims where union_id = p_union)
    union all select '가입 계약 대장' where exists (select 1 from join_contracts where union_id = p_union)
    union all select '토지 확보 대장' where exists (select 1 from land_parcels where union_id = p_union)
    union all select '수납대장 계약' where exists (select 1 from sale_contracts where union_id = p_union)
    union all select '부담금 부과' where exists (select 1 from levies where union_id = p_union)) q;
  if s is not null then return s || '에 넣은 자료가 있어 사업 유형을 바꿀 수 없습니다. 그 자료를 먼저 지웁니다.'; end if;
  return null;
end $function$
;
CREATE OR REPLACE FUNCTION public.guard_feature()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare f text; t text;
begin
  select coalesce(project_type, 'rebuild') into t from unions where id = new.union_id;
  f := case tg_argv[0] when 'comp' then 'redevelop' when 'sell' then 'remodel,housing' else 'housing' end;
  if not (t = any (string_to_array(f, ','))) then
    raise exception '%은(는) %에서만 씁니다. 사업 유형을 확인합니다.', tg_argv[1],
      case tg_argv[0] when 'comp' then '재개발' when 'sell' then '리모델링과 지역·직장주택조합' else '지역·직장주택조합' end; end if;
  return new;
end $function$
;
select pg_temp.fx('guard_header()', $o$    if new.jdate < f then raise exception '첫 단계 시작일(%)보다 앞선 날짜(%)입니다. 날짜를 확인합니다. 그 전에 쓴 돈이면 첫 단계를 더 앞선 단계로 다시 넣거나 기초 금액으로 넣습니다.', f, new.jdate; end if;$o$, $n$    if new.jdate < f then raise exception '첫 단계 시작일(%)보다 앞선 날짜(%)입니다. 날짜를 확인합니다. 그 전에 쓴 돈이면 첫 단계를 더 앞선 단계로 다시 넣거나 기초 금액으로 넣습니다.', f, new.jdate; end if;
  end if;
  if tg_op <> 'DELETE' and new.reverses is not null and new.status <> 'cancelled' and (tg_op = 'INSERT' or new.jdate <> old.jdate or (new.status = 'approved' and old.status <> 'approved')) then
    select o.jdate into od from journal_headers o where o.id = new.reverses;
    if new.jdate < od then raise exception '취소전표 날짜(%)가 원래 전표 날짜(%)보다 앞섭니다. 원래 날짜나 그 뒤로 넣습니다.', new.jdate, od; end if;
    if exists (select 1 from stages s where s.union_id = new.union_id and s.closed and od between s.start_on and s.end_on and new.jdate > s.end_on) then
      raise exception '원래 전표가 닫힌 단계의 전표입니다. 다음 단계 날짜로 취소하면 다음 단계의 손익이 됩니다. 단계·기수에서 앞 단계를 다시 열어 그 단계 날짜로 취소하고, [보정 전표 만들기]로 다음 단계에 반영합니다.'; end if;$n$);
select pg_temp.fx('guard_header()', $o$    raise exception '전표의 출처는 고칠 수 없습니다. 초안을 지우고 다시 넣습니다.'; end if;$o$, $n$    raise exception '전표의 출처는 고칠 수 없습니다. 초안을 지우고 다시 넣습니다.'; end if;
  if tg_op = 'UPDATE' and old.status = 'cancelled' and new.status = 'approved' then
    raise exception '반려된 전표입니다. 초안으로 되돌려 고친 뒤 결재합니다.'; end if;$n$);
select pg_temp.fx('guard_header()', $o$ f date;$o$, $n$ f date; od date;$n$);
select pg_temp.fx('guard_line()', $o$      raise exception '결재된 전표의 꼬리표는 재무책임자만 고칠 수 있습니다.'; end if;$o$, $n$      raise exception '결재된 전표의 꼬리표는 재무책임자만 고칠 수 있습니다.'; end if;
    -- 마감한 달의 보고서가 바뀌지 않게 꼬리표와 예산과목도 마감을 풀고 고친다
    if (new.tax_tags, new.budget_code) is distinct from (old.tax_tags, old.budget_code) and is_locked(h.union_id, h.jdate) then
      raise exception '마감된 달(%)의 꼬리표와 예산과목은 고칠 수 없습니다. 재무책임자가 마감을 푼 뒤 고칩니다.', to_char(h.jdate, 'YYYY-MM'); end if;$n$);
select pg_temp.fx('init_union(uuid,text,boolean,date,text)', $o$  if my_role(p_union) is distinct from 'tax' then raise exception '재무책임자만 할 수 있습니다.'; end if;$o$, $n$  if my_role(p_union) is distinct from 'tax' then raise exception '재무책임자만 할 수 있습니다.'; end if;
  if p_type is not null and (select coalesce(project_type, 'rebuild') from unions where id = p_union) is distinct from p_type and _type_lock(p_union) is not null then raise exception '%', _type_lock(p_union); end if;$n$);
select pg_temp.fx('lock_month(uuid,date)', $o$  if my_role(p_union) is distinct from 'tax' then raise exception '마감은 재무책임자만 합니다.'; end if;$o$, $n$  if my_role(p_union) is distinct from 'tax' then raise exception '마감은 재무책임자만 합니다.'; end if;
  if s > current_date then raise exception '아직 오지 않은 달은 마감할 수 없습니다.'; end if;
  if e < (select min(st.start_on) from stages st where st.union_id = p_union) then raise exception '첫 단계를 시작하기 전의 달입니다.'; end if;
  -- 앞 달을 열어 둔 채 마감하면 마감한 달의 이월 잔액이 바뀔 수 있다
  select string_agg(m, ', ' order by m), count(*) into ms, n from (select distinct to_char(h.jdate, 'YYYY-MM') m from journal_headers h
    where h.union_id = p_union and h.status <> 'cancelled' and h.jdate < s and not is_locked(p_union, h.jdate)) q;
  if n > 0 then raise exception '앞선 달이 아직 열려 있습니다: %. 앞 달부터 차례로 마감합니다.', case when n > 6 then split_part(ms, ', ', 1) || '부터 ' || n || '개 달' else ms end; end if;$n$);
select pg_temp.fx('lock_month(uuid,date)', $o$ n int; s date :$o$, $n$ n int; ms text; s date :$n$);
select pg_temp.fx('remodel_cost_alloc_draft(uuid,date,numeric,numeric)', $o$  if not can_write(p_union) then raise exception '권한이 없습니다.'; end if;$o$, $n$  if not can_write(p_union) then raise exception '권한이 없습니다.'; end if;
  if not coalesce((select project_type = 'remodel' from unions where id = p_union), false) then raise exception '공사원가 배부은(는) 리모델링에서만 씁니다.'; end if;$n$);
select pg_temp.fx('remodel_levy_make(uuid,text,text,jsonb,jsonb,numeric)', $o$  if not can_write(p_union) then raise exception '권한이 없습니다.'; end if;$o$, $n$  if not can_write(p_union) then raise exception '권한이 없습니다.'; end if;
  if not coalesce((select project_type = 'remodel' from unions where id = p_union), false) then raise exception '리모델링 분담금 부과은(는) 리모델링에서만 씁니다.'; end if;$n$);
select pg_temp.fx('remodel_set_areas(uuid,jsonb)', $o$  if not can_write(p_union) then raise exception '권한이 없습니다.'; end if;$o$, $n$  if not can_write(p_union) then raise exception '권한이 없습니다.'; end if;
  if not coalesce((select project_type = 'remodel' from unions where id = p_union), false) then raise exception '전후 면적은(는) 리모델링에서만 씁니다.'; end if;$n$);
select pg_temp.fx('set_account_t4(uuid,text,text,boolean)', $o$  if p_apply then$o$, $n$  if p_apply then
    select count(*) into n from journal_lines l join journal_headers h on h.id = l.header_id
      where l.union_id = p_union and l.account_code = p_code and l.tax_tags->>'t4' is not distinct from old and l.tax_tags->>'t4' is distinct from p_t4 and is_locked(p_union, h.jdate);
    if n > 0 then raise exception '마감된 달에 이 계정 전표가 %줄 있습니다. 마감을 풀고 바꾸거나, "이미 넣은 전표 줄에도 반영"을 끄고 앞으로 넣을 전표에만 적용합니다.', n; end if;$n$);
select pg_temp.fx('set_project_type(uuid,text)', $o$  if (select project_type from unions where id = p_union) is distinct from p_v and exists (select 1 from journal_headers h where h.union_id = p_union) then
    raise exception '전표가 생긴 뒤에는 사업 유형을 바꿀 수 없습니다. 유형마다 계정과 수익 인식 방법이 달라 장부가 어긋납니다.'; end if;$o$, $n$  if (select coalesce(project_type, 'rebuild') from unions where id = p_union) is distinct from p_v and _type_lock(p_union) is not null then raise exception '%', _type_lock(p_union); end if;$n$);

-- ===== v61 =====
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

-- ===== v62 =====
set local check_function_bodies = off;
-- 12차 고치기(v62): 세금에 영향이 있는 것(TX-16 법인세 원가, TX-17 더존 매입매출, TX-18 섞인 전표, TP-08 매도청구 주택)
-- 전표 한 건의 매입세액(135)을 원가 줄의 금액 비율로 나눈다. 구분(공제·불공제·공통)과 계정마다 한 줄. 끝수는 뒤 줄에서 맞춘다
create or replace function public._vat_split(p_header uuid)
 returns table(account_code text, partner_id uuid, bk text, cost numeric, vat numeric)
 language sql stable set search_path to 'public' as $function$
  with h as (select h.id, coalesce(h.reverses, h.id) src, case when h.reverses is null then 1 else -1 end sg,
      (select sum(l.debit - l.credit) from journal_lines l where l.header_id = h.id and l.account_code = '135') vat,
      (select l.tax_tags->>'t3' from journal_lines l where l.header_id = h.id and l.account_code = '135' and l.tax_tags ? 't3' limit 1) vt,
      (select l.partner_id from journal_lines l where l.header_id = h.id and l.account_code = '135' and l.partner_id is not null limit 1) vp
    from journal_headers h where h.id = p_header),
  l0 as (select l.account_code, l.partner_id, l.debit, l.credit, coalesce(l.tax_tags->>'t3', h.vt) t3
    from h join journal_lines l on l.header_id = h.src  -- 취소전표는 원래 전표의 원가 계정과 꼬리표를 따른다
    where l.account_code <> '135' and not _is_cash(l.account_code) and l.account_code not in ('253', '262', '254', '255') and l.debit + l.credit <> 0),
  l1 as (select l0.*, case when debit > 0 then debit else credit end w,
      case when t3 = 'deduct' then 'deduct' when t3 in ('nd_land', 'nd_exempt', 'nd_ent') then 'nondeduct' when t3 = 'common' then 'common' else 'review' end b
    from l0 where debit > 0 or not exists (select 1 from l0 z where z.debit > 0)),
  -- 매입세액과 상관없는 줄(t3 = na)은 다른 원가 줄이 있으면 세액을 나눠 받지 않는다
  l2 as (select * from l1 where t3 is distinct from 'na' or not exists (select 1 from l1 z where z.t3 is distinct from 'na')),
  g as (select account_code, b, (array_agg(partner_id order by w desc) filter (where partner_id is not null))[1] pid, sum(debit) d, sum(w) w from l2 group by 1, 2),
  c as (select g.*, sum(w) over (order by w desc, account_code, b) c1, sum(w) over () t from g)
  select c.account_code, coalesce(c.pid, h.vp), c.b, c.d * h.sg, round(h.vat * c.c1 / c.t) - round(h.vat * (c.c1 - c.w) / c.t) from c, h where h.vat <> 0
  union all
  select null, h.vp, 'review', 0, h.vat from h where h.vat <> 0 and not exists (select 1 from c)
$function$;

-- 계산서마다 장부와 맞는지와 불공제 몫. why 가 비어 있으면 맞은 것
create or replace function public._dz_inv(p_union uuid, p_from date, p_to date)
 returns table(id uuid, why text, nd numeric)
 language sql stable set search_path to 'public' as $function$
  select i.id,
    case when i.matched_line is null then case i.status when 'nopartner' then '거래처가 등록되지 않았습니다' else '장부에 없습니다' end
         when not _hdr_live(m.header_id) then '짝지은 전표가 취소됐습니다'
         when x.v <> 0 and x.v <> x.iv then '장부 세액(' || to_char(x.v, 'FM999,999,999,999,990') || '원)과 다릅니다' end,
    case when i.direction <> 'buy' or i.kind <> 'tax' or i.vat = 0 or m.header_id is null then 0
         when x.v <> 0 then (select coalesce(sum(s.vat) filter (where s.bk = 'nondeduct'), 0) / sum(s.vat) from _vat_split(m.header_id) s)
         when exists (select 1 from journal_lines z where z.header_id = m.header_id and z.tax_tags->>'t3' like 'nd\_%') then 1 else 0 end
  from tax_invoices i left join journal_lines m on m.id = i.matched_line
  left join lateral (select (select coalesce(sum(case when i.direction = 'buy' then z.debit - z.credit else z.credit - z.debit end), 0) from journal_lines z where z.header_id = m.header_id and z.account_code = case when i.direction = 'buy' then '135' else '255' end) v,
      (select coalesce(sum(y.vat), 0) from tax_invoices y join journal_lines ym on ym.id = y.matched_line where ym.header_id = m.header_id and y.direction = i.direction) iv) x on m.id is not null
  where i.union_id = p_union and can_read(p_union) and i.issue_date between p_from and p_to
$function$;

-- 더존 매입매출 내보내기에서 빠진 계산서
create or replace function public.douzone_sales_missing(p_union uuid, p_from date, p_to date)
 returns table(issue_date date, direction text, name text, item text, supply numeric, vat numeric, total numeric, approval_no text, why text)
 language sql stable set search_path to 'public' as $function$
  select i.issue_date, i.direction, i.name, coalesce(i.item, ''), i.supply, i.vat, i.total, case when i.src = 'wehago' then '' else i.approval_no end, d.why
  from _dz_inv(p_union, p_from, p_to) d join tax_invoices i on i.id = d.id where d.why is not null order by 1, 3
$function$;

-- 매도청구로 산 집의 용도를 바꾸면 이전 전표의 140 줄도 같은 구분으로 바꾼다
create or replace function public.sell_use_sync() returns trigger
 language plpgsql set search_path to 'public' as $function$
begin
  if new.use_as is distinct from old.use_as and new.transfer_header is not null then
    update journal_lines set tax_tags = (tax_tags - 't1') || case new.use_as when 'sale' then '{"t1":"general"}'::jsonb when 'member' then '{"t1":"member"}'::jsonb else '{"t1":"common"}'::jsonb end
      where header_id = new.transfer_header and account_code = '140';
  end if;
  return new;
end $function$;
create trigger trg_sell_use after update of use_as on sell_claims for each row execute function sell_use_sync();
revoke all on function _vat_split(uuid), _dz_inv(uuid, date, date), douzone_sales_missing(uuid, date, date), sell_use_sync() from public, anon;
grant execute on function _vat_split(uuid), _dz_inv(uuid, date, date), douzone_sales_missing(uuid, date, date) to authenticated;

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
CREATE OR REPLACE FUNCTION public._dz_inv(p_union uuid, p_from date, p_to date)
 RETURNS TABLE(id uuid, why text, nd numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select i.id,
    case when i.matched_line is null then case i.status when 'nopartner' then '거래처가 등록되지 않았습니다' else '장부에 없습니다' end
         when not _hdr_live(m.header_id) then '짝지은 전표가 취소됐습니다'
         when x.v <> 0 and x.v <> x.iv then '장부 세액(' || to_char(x.v, 'FM999,999,999,999,990') || '원)과 다릅니다' end,
    case when i.direction <> 'buy' or i.kind <> 'tax' or i.vat = 0 or m.header_id is null then 0
         when x.v <> 0 then (select coalesce(sum(s.vat) filter (where s.bk = 'nondeduct'), 0) / sum(s.vat) from _vat_split(m.header_id) s)
         when exists (select 1 from journal_lines z where z.header_id = m.header_id and z.tax_tags->>'t3' like 'nd\_%') then 1 else 0 end
  from tax_invoices i left join journal_lines m on m.id = i.matched_line
  left join lateral (select (select coalesce(sum(case when i.direction = 'buy' then z.debit - z.credit else z.credit - z.debit end), 0) from journal_lines z where z.header_id = m.header_id and z.account_code = case when i.direction = 'buy' then '135' else '255' end) v,
      (select coalesce(sum(y.vat), 0) from tax_invoices y join journal_lines ym on ym.id = y.matched_line where ym.header_id = m.header_id and y.direction = i.direction) iv) x on m.id is not null
  where i.union_id = p_union and can_read(p_union) and i.issue_date between p_from and p_to
$function$
;
select pg_temp.fx('_vat_settle_rows(uuid)', $o$ join p join c on c.header_id = h.id where coalesce(c.tax_tags->>'t3', h.vtags->>'t3') = 'comm$o$, $n$ join p cross join lateral _vat_split(h.id) c where c.bk = 'comm$n$);
select pg_temp.fx('_vat_settle_rows(uuid)', $o$    group by h.id, h.jdate, h.reverses having sum(l.debit - l.credit) filter (where l.account_code = '135') <> 0),
  c as (
    select distinct on (h.id) h.id header_id, l.account_code, l.tax_tags
    from h join journal_lines l on l.header_id = coalesce(h.reverses, h.id)  -- 취소전표는 원래 전표의 원가 계정과 꼬리표를 따른다
    where l.account_code <> '135' and l.account_code not between '101' and '107' and l.account_code not in ('253', '262', '254', '255')
    order by h.id, (l.debit > 0) desc, greatest(l.debit, l.credit) desc)
  select h.id, c.account_code, h.vat,$o$, $n$    group by h.id, h.jdate, h.reverses having sum(l.debit - l.credit) filter (where l.account_code = '135') <> 0)
  select h.id, c.account_code, c.vat,$n$);
CREATE OR REPLACE FUNCTION public._vat_split(p_header uuid)
 RETURNS TABLE(account_code text, partner_id uuid, bk text, cost numeric, vat numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with h as (select h.id, coalesce(h.reverses, h.id) src, case when h.reverses is null then 1 else -1 end sg,
      (select sum(l.debit - l.credit) from journal_lines l where l.header_id = h.id and l.account_code = '135') vat,
      (select l.tax_tags->>'t3' from journal_lines l where l.header_id = h.id and l.account_code = '135' and l.tax_tags ? 't3' limit 1) vt,
      (select l.partner_id from journal_lines l where l.header_id = h.id and l.account_code = '135' and l.partner_id is not null limit 1) vp
    from journal_headers h where h.id = p_header),
  l0 as (select l.account_code, l.partner_id, l.debit, l.credit, coalesce(l.tax_tags->>'t3', h.vt) t3
    from h join journal_lines l on l.header_id = h.src  -- 취소전표는 원래 전표의 원가 계정과 꼬리표를 따른다
    where l.account_code <> '135' and not _is_cash(l.account_code) and l.account_code not in ('253', '262', '254', '255') and l.debit + l.credit <> 0),
  l1 as (select l0.*, case when debit > 0 then debit else credit end w,
      case when t3 = 'deduct' then 'deduct' when t3 in ('nd_land', 'nd_exempt', 'nd_ent') then 'nondeduct' when t3 = 'common' then 'common' else 'review' end b
    from l0 where debit > 0 or not exists (select 1 from l0 z where z.debit > 0)),
  -- 매입세액과 상관없는 줄(t3 = na)은 다른 원가 줄이 있으면 세액을 나눠 받지 않는다
  l2 as (select * from l1 where t3 is distinct from 'na' or not exists (select 1 from l1 z where z.t3 is distinct from 'na')),
  g as (select account_code, b, (array_agg(partner_id order by w desc) filter (where partner_id is not null))[1] pid, sum(debit) d, sum(w) w from l2 group by 1, 2),
  c as (select g.*, sum(w) over (order by w desc, account_code, b) c1, sum(w) over () t from g)
  select c.account_code, coalesce(c.pid, h.vp), c.b, c.d * h.sg, round(h.vat * c.c1 / c.t) - round(h.vat * (c.c1 - c.w) / c.t) from c, h where h.vat <> 0
  union all
  select null, h.vp, 'review', 0, h.vat from h where h.vat <> 0 and not exists (select 1 from c)
$function$
;
select pg_temp.fx('closing_draft(uuid,date,text)', $o$e in ('170', '17$o$, $n$e in ('140', '170', '17$n$);
select pg_temp.fx('douzone_sales_export(uuid,date,date)', $o$    coalesce(i.item, ''), i.supply, i.vat, i.total, p.code, i.name, i.biz_no, case when i.kind in ('card', 'cash') then '' else '전자' end, case when i.src = 'wehago' then '' else i.approval_no end
  from tax_invoices i left join partners p on p.id = i.partner_id
  where i.union_id = p_union and can_read(p_union) and i.issue_date between p_from and p_to$o$, $n$    coalesce(i.item, ''), x.s, x.v, case when d.nd in (0, 1) then i.total else x.s + x.v end, p.code, i.name, i.biz_no, case when i.kind in ('card', 'cash') then '' else '전자' end, case when i.src = 'wehago' then '' else i.approval_no end
  from _dz_inv(p_union, p_from, p_to) d join tax_invoices i on i.id = d.id left join partners p on p.id = i.partner_id
  -- 공제와 불공제가 섞인 계산서는 두 줄(51·54)로 나눈다
  cross join lateral (select '51' t, i.supply - round(i.supply * d.nd) s, i.vat - round(i.vat * d.nd) v where d.nd < 1
    union all select '54', round(i.supply * d.nd), round(i.vat * d.nd) where d.nd > 0) x
  where d.why is null$n$);
select pg_temp.fx('douzone_sales_export(uuid,date,date)', $o$   when i.direction = 'buy' and i.kind = 'tax' and i.vat <> 0 and exists (select 1 from journal_lines m join journal_lines x on x.header_id = m.header_id where m.id = i.matched_line and x.tax_tags->>'t3' like 'nd\_%') then '5$o$, $n$   when x.t = '54' then '5$n$);
CREATE OR REPLACE FUNCTION public.douzone_sales_missing(p_union uuid, p_from date, p_to date)
 RETURNS TABLE(issue_date date, direction text, name text, item text, supply numeric, vat numeric, total numeric, approval_no text, why text)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select i.issue_date, i.direction, i.name, coalesce(i.item, ''), i.supply, i.vat, i.total, case when i.src = 'wehago' then '' else i.approval_no end, d.why
  from _dz_inv(p_union, p_from, p_to) d join tax_invoices i on i.id = d.id where d.why is not null order by 1, 3
$function$
;
select pg_temp.fx('fs_cost(uuid,date,date)', $o$c in ('170', '17$o$, $n$c in ('140', '170', '17$n$);
select pg_temp.fx('fs_cost(uuid,date,date)', $o$nt_code = '150' or l.ac$o$, $n$nt_code in ('140', '150') or l.ac$n$);
select pg_temp.fx('fs_map(text,text,text)', $o$    when p_code in ('170', '178', '199') then 1201 when p_code between '160' and '199' then 1202
    when p_code in ('150', '140') then 1203 when p_code in ('212', '213') then 1402 when p_kind = 'asset' then 1403$o$, $n$    when p_code in ('140', '170', '178', '199') then 1201 when p_code between '160' and '199' then 1202
    when p_code = '150' then 1203 when p_code in ('212', '213') then 1402 when p_kind = 'asset' then 1403$n$);
select pg_temp.fx('progress_calc_j(uuid,date,numeric,numeric)', $o$et' and s.code between '160' and '197') x;$o$, $n$et' and (s.code between '160' and '197' or s.code = '140')) x;$n$);
select pg_temp.fx('progress_calc_j(uuid,date,numeric,numeric)', $o$e in ('170', '178') ld, s.code in ('170', '$o$, $n$e in ('140', '170', '178') ld, s.code in ('140', '170', '$n$);
select pg_temp.fx('progress_confirm(uuid,date,numeric,numeric,text)', $o$  if memo is not null then raise exception '선수금을 수익으로 돌리거나 사업비를 원가로 돌린 전표가 이미 있습니다(%). 같은 수익이 두 번 잡히므로 그 전표를 취소한 뒤 확정합니다.', memo; end if;$o$, $n$  if memo is not null then raise exception '선수금을 수익으로 돌리거나 사업비를 원가로 돌린 전표가 이미 있습니다(%). 같은 수익이 두 번 잡히므로 그 전표를 취소한 뒤 확정합니다.', memo; end if;
  if exists (select 1 from sell_claims sc join journal_lines l on l.header_id = sc.transfer_header and l.account_code = '140' where sc.union_id = p_union and sc.use_as is null and sc.transfer_on <= progress_confirm.p_to and _hdr_live(sc.transfer_header)) then
    raise exception '매도청구로 산 집 가운데 용도를 고르지 않은 것이 있습니다. 매도청구 대장에서 일반분양인지 조합원 몫인지 고른 뒤 확정합니다.'; end if;$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$ else ' × 일반분양 비율' end; amount := round(v_period * v_pgp / 100); note := case when v_profit then '영리법인: 조합원분도 과세 사업' else '조합원분은 비수익사업' end; re$o$, $n$ else ' 중 일반분양 몫' end; amount := v_period; note := case when v_profit then '영리법인: 조합원분도 과세 사업' else '구분경리 비율로 나눈 금액입니다. 조합원분은 비수익사업' || case when v_opu <> 0 then '. 비율이 없는 금액은 설정값 ' || v_gp || '%로 나눴습니다' else '' end end; re$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$en (j1->>'unalloc')::numeric <> 0 then '. 안분 비율이 없어 공통 원가 ' || to_char((j1->>'unal$o$, $n$en (j1->'pool'->>'unalloc')::numeric <> 0 then '. 안분 비율이 없어 공통 원가 ' || to_char((j1->'pool'->>'unal$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$  ord := 6; item := '당기 손금: 누적 발생원가 × 일반분양 비율 × 분양된 비율 − 앞 해까지의 누계'; amount := v_cost_cur; note := '일반분양 비율 ' || v_gp || '%, 분양된 비율 ' || round((j1->>'sold')::numeric * 100, 2) || '%(앞 해 ' || round((j0->>'sold')::numeric * 100, 2) || '%)'; return next;$o$, $n$  ord := 6; item := '당기 손금: 일반분양 원가(결산 장부 인식액)'; amount := v_cost_cur; note := '쓴 공사비 등의 일반분양 몫 + 토지(권리가액) 일반분양 몫 × 진행률, 분양된 비율 ' || round((j1->>'sold')::numeric * 100, 2) || '%(앞 해 ' || round((j0->>'sold')::numeric * 100, 2) || '%)'
    || case when u1 <> 0 then '. 구분경리 비율이 없는 ' || to_char(u1, 'FM999,999,999,999,999') || '원은 설정값 ' || v_gp || '%로 어림했습니다' else '' end; return next;
  if rr <> 0 or rc <> 0 then
    ord := 6; item := '당기 익금: 임대주택 매각수입'; amount := rr; note := '결산 장부 인식액(수익사업)'; return next;
    ord := 6; item := '당기 손금: 임대주택 매각원가'; amount := rc; note := '결산 장부 인식액(수익사업)'; return next;
  end if;$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$t_cur + v_mrev - v_mcost - round(v_period * v_pgp / 100) + case $o$, $n$t_cur + rr - rc + v_mrev - v_mcost - v_period + case $n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$    j1 := j1->'pool'; j0 := j0->'pool';
    v_mcost := round((j1->>'m_nl')::numeric + (j1->>'s_nl')::numeric + ((j1->>'m_l1')::numeric + (j1->>'m_l2')::numeric + (j1->>'s_l1')::numeric + (j1->>'s_l2')::numeric) * v_rate)
      - round((j0->>'m_nl')::numeric + (j0->>'s_nl')::numeric + ((j0->>'m_l1')::numeric + (j0->>'m_l2')::numeric + (j0->>'s_l1')::numeric + (j0->>'s_l2')::numeric) * v_prate);$o$, $n$    v_mcost := round((j1->'pool'->>'m_nl')::numeric + (j1->'pool'->>'s_nl')::numeric + ((j1->'pool'->>'m_l1')::numeric + (j1->'pool'->>'m_l2')::numeric + (j1->'pool'->>'s_l1')::numeric + (j1->'pool'->>'s_l2')::numeric) * v_rate)
      - round((j0->'pool'->>'m_nl')::numeric + (j0->'pool'->>'s_nl')::numeric + ((j0->'pool'->>'m_l1')::numeric + (j0->'pool'->>'m_l2')::numeric + (j0->'pool'->>'s_l1')::numeric + (j0->'pool'->>'s_l2')::numeric) * v_prate);$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$  v_pgp := case when v_profit then 100 else v_gp end;$o$, $n$  v_period := case when v_profit then v_period else v_opg + round(v_opu * v_gp / 100) end;$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$  v_cost_cur := round(v_cum * v_gp / 100 * s1) - round(v_prev * v_gp / 100 * s0);$o$, $n$  -- 원가는 결산 장부에 인식한 일반분양 원가를 쓴다. 토지(종전자산은 권리가액)도 일반분양 몫을 진행률만큼 넣는다
  u1 := (j1->'pool'->>'unalloc')::numeric; u0 := (j0->'pool'->>'unalloc')::numeric;
  v_cost_cur := (j1->'cum'->>'cost_g')::numeric - (j0->'cum'->>'cost_g')::numeric + round(u1 * v_gp / 100 * s1) - round(u0 * v_gp / 100 * s0);
  rr := coalesce((j1->'cum'->>'rev_r_b')::numeric + (j1->'cum'->>'rev_r_l')::numeric, 0) - coalesce((j0->'cum'->>'rev_r_b')::numeric + (j0->'cum'->>'rev_r_l')::numeric, 0);
  rc := coalesce((j1->'cum'->>'cost_r')::numeric, 0) - coalesce((j0->'cum'->>'cost_r')::numeric, 0);
  select coalesce(sum(g.general), 0), coalesce(sum(g.unalloc), 0) into v_opg, v_opu from seg_split(p_union, make_date(p_year, 1, 1), make_date(p_year, 12, 31), make_date(p_year, 12, 31), false) g
    join accounts a on a.union_id = p_union and a.code = g.code where g.kind = 'expense' and a.grp in ('운영비', '영업외·법인세') and g.code <> '998';$n$);
select pg_temp.fx('progress_tax(uuid,integer)', $o$; v_int numeric;$o$, $n$; v_int numeric; v_opg numeric; v_opu numeric; u1 numeric; u0 numeric; rr numeric; rc numeric;$n$);
select pg_temp.fx('seg_class_default(text,text)', $o$et' and p_code between '160' and '199' then 's$o$, $n$et' and (p_code between '160' and '199' or p_code = '140') then 's$n$);
select pg_temp.fx('sell_checks(uuid,date,date)', $o$    msg := r.owner || ': 전표가 취소됐는데 매도청구 대장의 상태는 그대로입니다. 상태를 고칩니다.'; return next;
  end loop;$o$, $n$    msg := r.owner || ': 전표가 취소됐는데 매도청구 대장의 상태는 그대로입니다. 상태를 고칩니다.'; return next;
  end loop;
  for r in select c.* from sell_claims c where c.union_id = p_union and c.use_as is null and c.transfer_header is not null and _sell_live(c.transfer_header) and exists (select 1 from journal_lines l where l.header_id = c.transfer_header and l.account_code = '140') loop
    lv := 'yellow'; cd := 'SELL_USE'; rf := r.id::text; jd := r.transfer_on; acc := '매도청구 대장 · ' || r.owner; pn := r.owner; amt := r.price;
    msg := r.owner || ': 산 집을 일반분양할지 조합원 몫으로 쓸지 고르지 않았습니다. 고른 용도에 따라 분양원가로 갑니다. 취득세처럼 따로 넣은 140 줄은 꼬리표에서 같은 구분을 고릅니다.'; return next;
  end loop;$n$);
select pg_temp.fx('sell_transfer(uuid,date)', $o$tax_tags, r.m fr$o$, $n$tax_tags || case when a.code = '140' then jsonb_build_object('t1', case c.use_as when 'sale' then 'general' when 'member' then 'member' else 'common' end) else '{}'::jsonb end, r.m fr$n$);
CREATE OR REPLACE FUNCTION public.sell_use_sync()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if new.use_as is distinct from old.use_as and new.transfer_header is not null then
    update journal_lines set tax_tags = (tax_tags - 't1') || case new.use_as when 'sale' then '{"t1":"general"}'::jsonb when 'member' then '{"t1":"member"}'::jsonb else '{"t1":"common"}'::jsonb end
      where header_id = new.transfer_header and account_code = '140';
  end if;
  return new;
end $function$
;
select pg_temp.fx('stage_offset_draft(uuid,date)', $o$      where l.union_id = s.union_id and l.account_code between '160' and '199' and jh.jdate between s.start_on and p_d$o$, $n$      where l.union_id = s.union_id and (l.account_code between '160' and '199' or l.account_code = '140') and jh.jdate between s.start_on and p_d$n$);
select pg_temp.fx('stage_offset_draft(uuid,date)', $o$_id and l.account_code between '160' and '199' and jh.$o$, $n$_id and (l.account_code between '160' and '199' or l.account_code = '140') and jh.$n$);
select pg_temp.fx('stage_offset_draft(uuid,date)', $o$e in ('170', '178', '199')), 0), coalesce(sum(l.debit - l.credit) filter (where l.account_code not in ('170', '$o$, $n$e in ('140', '170', '178', '199')), 0), coalesce(sum(l.debit - l.credit) filter (where l.account_code not in ('140', '170', '$n$);
select pg_temp.fx('vat_alloc_post(uuid,date,date)', $o$ select p_union,$o$, $n$ select distinct p_union,$n$);
select pg_temp.fx('vat_allocation(uuid,date,date)', $o$    select h.*, coalesce(_vat_alloc_pct(h.id), vat_pct_at(p_union, h.jdate)) pct, c.account_code, c.cost, coalesce(c.partner_id, h.vpartner) partner_id,
      case when c.account_code is null then 'review'
           when coalesce(c.tax_tags->>'t3', h.vtags->>'t3') = 'deduct' then 'deduct'
           when coalesce(c.tax_tags->>'t3', h.vtags->>'t3') in ('nd_land', 'nd_exempt', 'nd_ent') then 'nondeduct'
           when coalesce(c.tax_tags->>'t3', h.vtags->>'t3') = 'common' then 'common' else 'review' end bk
    from h left join c on c.header_id = h.id)$o$, $n$    select h.id, h.jdate, h.memo, x.vat, coalesce(_vat_alloc_pct(h.id), vat_pct_at(p_union, h.jdate)) pct, x.account_code, x.cost, x.partner_id, x.bk
    from h cross join lateral _vat_split(h.id) x)$n$);
select pg_temp.fx('vat_allocation(uuid,date,date)', $o$  c as (
    select distinct on (h.id) h.id header_id, l.account_code, case when l.debit > 0 then l.debit else 0 end * case when h.reverses is null then 1 else -1 end cost, l.tax_tags, l.partner_id
    from h join journal_lines l on l.header_id = coalesce(h.reverses, h.id)  -- 취소전표는 원래 전표의 원가 계정과 꼬리표를 따른다
    where l.account_code <> '135' and not _is_cash(l.account_code) and l.account_code not in ('253', '262', '254', '255')
    order by h.id, (l.debit > 0) desc, greatest(l.debit, l.credit) desc),$o$, $n$$n$);
select pg_temp.fx('vat_area_checks(uuid,date,date)', $o$(select sum(l.debit - l.credit) vat from journal_lines l where l.header_id = o.id and l.account_code = '135') q$o$, $n$(select coalesce(sum(s.vat), 0) vat from _vat_split(o.id) s where s.bk = 'common') q$n$);
select pg_temp.fx('vat_settle_post(uuid,date)', $o$ select p.union_$o$, $n$ select distinct p.union_$n$);

-- ===== v63 =====
set local check_function_bodies = off;
-- v63 취득세 화면이 구분경리 면적 비율을 쓴다(없으면 가액 비율, 그것도 없으면 세무 설정값)
-- 감사 역할은 예산과목 표를 다시 채울 수 없다(보기만)

-- 아래는 함수의 바뀐 줄만 갈아 끼웁니다. 옛 줄이 정확히 한 번 있을 때만 바꾸고, 아니면 전체를 멈춥니다.
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;
select pg_temp.fx('acquisition_tax(uuid)', $o$note := '조합원분 건축물은 조합원이 원시취득(지방세법 제7조 제8항)'; return$o$, $n$note := v_src || '. ' || case v_type when 'redevelop' then '조합원분 건축물은 소유자가 원시취득(지방세법 제7조 제16항)' when 'garo' then '조합원분 건축물의 취득자는 관할 구청에 확인이 필요합니다' else '조합원분 건축물은 조합원이 취득(지방세법 제7조 제8항)' end; return$n$);
select pg_temp.fx('acquisition_tax(uuid)', $o$  v_gp := tparam(p_union, 'general_pct', 0); v_rate := tparam(p_union, 'acq_rate_pct', 3.16);$o$, $n$  select completion_date, project_type into v_done, v_type from unions where id = p_union;
  -- 취득하는 것은 건물 면적이므로 면적 비율을 먼저 쓴다. 준공일이 있으면 그날 쓰던 비율
  select * into sr from seg_ratio(p_union, coalesce(v_done, current_date));
  if sr.ga + sr.ma + sr.sa > 0 then
    v_gp := round(sr.ga * 100 / (sr.ga + sr.ma + sr.sa), 2); v_src := '구분경리 면적 비율(' || sr.start_on || '부터)';
  elsif sr.gm + sr.mm + sr.sm > 0 then
    v_gp := round(sr.gm * 100 / (sr.gm + sr.mm + sr.sm), 2); v_src := '구분경리 가액 비율(' || sr.start_on || '부터). 면적을 넣으면 면적 비율을 씁니다';
  else
    v_gp := tparam(p_union, 'general_pct', 0); v_src := '구분경리 비율이 없어 세무 설정값을 썼습니다';
  end if;
  v_rate := tparam(p_union, 'acq_rate_pct', 3.16);$n$);
select pg_temp.fx('acquisition_tax(uuid)', $o$ue date;$o$, $n$ue date; v_done date; v_type text; v_src text; sr record;$n$);
select pg_temp.fx('seed_budget_items(uuid)', $o$ull and my_role(p_union) is null then ra$o$, $n$ull and coalesce(my_role(p_union), '') not in ('tax', 'staff', 'chair') then ra$n$);

-- 새로 만든 함수에 남은 윈도우 줄바꿈 글자를 지운다
do $cr$ declare r record; begin
  for r in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and position(chr(13) in p.prosrc) > 0 loop
    execute replace(pg_get_functiondef(r.oid), chr(13), '');
  end loop;
end $cr$;
notify pgrst, 'reload schema';
select '적용 끝: 함수 '||count(*)||'개(309개면 정상)' as 결과 from pg_proc where pronamespace='public'::regnamespace and prokind='f';
commit;
