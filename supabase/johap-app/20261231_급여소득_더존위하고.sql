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
