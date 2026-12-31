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
