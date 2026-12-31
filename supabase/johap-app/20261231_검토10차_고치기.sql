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
