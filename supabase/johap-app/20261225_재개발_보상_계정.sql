-- 재개발: 수용보상금 공탁금 계정, 보상 대장 구분 3개(이주정착금·조합원 이사비·보상금 증액)
begin;
create or replace function public.seed_accounts_redevelop(p_union uuid)
returns void language plpgsql security definer set search_path to 'public' as $function$
begin
  insert into accounts(union_id, code, name, kind, budget_code, tax_tags, grp, sort)
  select p_union, '141', '수용보상금 공탁금', 'asset', '사업비-각종보상비-손실보상비', tag_default('170'), '채권·대여금', 16
  where not exists (select 1 from accounts a where a.union_id = p_union and a.code = '141');
end $function$;
revoke all on function public.seed_accounts_redevelop(uuid) from public, anon, authenticated;

alter table public.compensations drop constraint compensations_kind_check;
alter table public.compensations add constraint compensations_kind_check
  check (kind in ('tenant_move', 'moving', 'settle', 'member_move', 'business', 'eviction', 'cash', 'raise', 'late'));

-- set_project_type·init_union·refresh_chart: garo 줄 다음에 재개발 줄을 더함
do $patch$
declare d text; n text; x record;
begin
  for x in select * from (values ('public.set_project_type(uuid,text)', 'p_v'), ('public.init_union(uuid,text,boolean,date,text)', 'p_type'), ('public.refresh_chart(uuid)', 'v_type')) t(f, v) loop
    d := pg_get_functiondef(x.f::regprocedure);
    n := replace(d, format('if %s = ''garo'' then perform seed_accounts_garo(p_union); end if;', x.v),
      format(E'if %1$s = ''garo'' then perform seed_accounts_garo(p_union); end if;\n  if %1$s = ''redevelop'' then perform seed_accounts_redevelop(p_union); end if;', x.v));
    if n = d then raise exception '% 정의가 예상과 다름', x.f; end if;
    execute n;
  end loop;
end $patch$;

CREATE OR REPLACE FUNCTION public.comp_pay(p_id uuid, p_date date, p_bank text DEFAULT '103'::text)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare c compensations; h uuid; acc text; lbl text; n int := 0; r record;
begin
  select * into c from compensations where id = p_id;
  if c.id is null or not can_write(c.union_id) then raise exception '권한이 없습니다.'; end if;
  if c.header_id is not null and exists (select 1 from journal_headers jh where jh.id = c.header_id and jh.status <> 'cancelled')
     and not exists (select 1 from journal_headers rv where rv.reverses = c.header_id and rv.status <> 'cancelled') then raise exception '이미 지급 전표가 있습니다.'; end if;
  if p_date is null then raise exception '지급일을 넣습니다.'; end if;
  if is_locked(c.union_id, p_date) then raise exception '% 이(가) 든 달이 이미 마감됐습니다.', p_date; end if;
  if c.amount <= 0 then raise exception '산정액을 먼저 넣습니다.'; end if;
  if c.kind = 'member_move' and c.wht <= 0 then raise exception '조합원 이사비는 배당소득이라 원천세(15.4%%)를 넣어야 합니다.'; end if;
  if c.kind = 'cash' and c.state = 'talk' then raise exception '현금청산은 협의가 끝났거나 재결이 난 뒤에 지급합니다. 상태를 먼저 바꿉니다.'; end if;
  acc := case when c.kind in ('cash', 'raise') and c.state = 'deposited' then '141' when c.kind in ('tenant_move', 'moving', 'settle') then '180' when c.kind = 'member_move' then '375' when c.kind in ('business', 'eviction') then '179' when c.kind in ('cash', 'raise') then '269' else '196' end;
  lbl := case c.kind when 'tenant_move' then '주거이전비' when 'moving' then '법정 이사비' when 'settle' then '이주정착금' when 'member_move' then '조합원 이사비(배당)' when 'raise' then '보상금 증액' when 'business' then '영업손실보상' when 'eviction' then '명도 합의금' when 'cash' then '현금청산금' else '지연이자·가산금' end || case when acc = '141' then ' 공탁' else '' end;
  if not exists (select 1 from accounts a where a.union_id = c.union_id and a.code = p_bank and a.code between '101' and '107') then raise exception '지급 통장 계정(101~107)을 고릅니다.'; end if;
  insert into journal_headers(union_id, jdate, memo, source) values (c.union_id, p_date, lbl || ' 지급 · ' || c.name || coalesce(' · ' || nullif(concat_ws('-', c.dong, c.ho), ''), '') || ' 초안', 'manual') returning id into h;
  for r in select * from (values (acc, c.amount, 0::numeric, lbl || ' ' || c.name), ('254', 0, c.wht, lbl || ' 원천세'), (p_bank, 0, c.amount - c.wht, lbl || ' 지급')) v(a, d, k, m) where d + k > 0 loop
    n := n + 1;
    insert into journal_lines(header_id, union_id, line_no, account_code, debit, credit, budget_code, tax_tags, memo)
    select h, c.union_id, n, a.code, r.d, r.k, case when r.d > 0 then a.budget_code end, a.tax_tags, r.m from accounts a where a.union_id = c.union_id and a.code = r.a;
    if not found then raise exception '계정 %이(가) 없습니다. 설정·등록에서 계정과목을 확인합니다.', r.a; end if;
  end loop;
  update compensations set header_id = h, paid_on = p_date, state = 'paid' where id = p_id;
  return h;
end $function$;

commit;
