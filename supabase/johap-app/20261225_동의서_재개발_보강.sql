-- 동의서 점검 보강: 재개발에서 많이 다투는 쟁점
-- 근거: 도정법 제35조·제36조, 시행령 제33조, 법제처 19-0367, 대법원 2022두51901
begin;

alter table public.consent_owners
  add column if not exists owner_type text not null default 'normal',
  add column if not exists is_rep boolean not null default false,
  add column if not exists prev_owner text,
  add column if not exists changed_on date;
alter table public.consent_owners drop constraint if exists consent_owners_type_check;
alter table public.consent_owners add constraint consent_owners_type_check
  check (owner_type in ('normal', 'surface', 'public', 'missing', 'split', 'unlicensed'));
comment on column public.consent_owners.owner_type is 'normal 일반, surface 지상권자, public 국공유지 재산관리청, missing 소재불명, split 지분 쪼개기, unlicensed 무허가건축물만 소유';
comment on column public.consent_owners.is_rep is '공유자·지상권자 전원이 뽑은 대표자';

alter table public.consents
  add column if not exists method text not null default 'paper',
  add column if not exists esign_ok boolean not null default false,
  add column if not exists form_ok boolean,
  add column if not exists requested_on date,
  add column if not exists objected_on date;
alter table public.consents drop constraint if exists consents_method_check;
alter table public.consents add constraint consents_method_check check (method in ('paper', 'esign'));
comment on column public.consents.form_ok is '법정 서식 필수 항목: null 미점검, true 채워짐, false 빈칸(동의로 세지 않음)';

alter table public.unions
  add column if not exists consent_changed_on date,
  add column if not exists consent_filed_on date;

create or replace function public.set_consent_dates(p_union uuid, p_changed date, p_filed date)
returns void language plpgsql security definer set search_path to 'public' as $function$
begin
  if not can_write(p_union) then raise exception '권한이 없습니다.'; end if;
  update unions set consent_changed_on = p_changed, consent_filed_on = p_filed where id = p_union;
end $function$;
revoke all on function public.set_consent_dates(uuid, date, date) from public, anon;
grant execute on function public.set_consent_dates(uuid, date, date) to authenticated;

-- 동의서 한 장의 판정: base 동의 요건, wd_ok 철회 유효, deemed 국공유지 동의 간주, y 최종
create or replace function public.consent_eval(p_union uuid, p_kind text)
returns table(owner_id uuid, base boolean, wd_ok boolean, wd_why text, deemed boolean, y boolean)
language sql stable set search_path to 'public' as $function$
  with u as (
    select un.*, (now() at time zone 'Asia/Seoul')::date as today,
      (select min(m.held_on) from meetings m where m.union_id = un.id and m.kind = 'founding') as founding
    from unions un where un.id = p_union and can_read(p_union)),
  a as (
    select o.id, o.owner_type, c.signed_on, c.withdrawn_on,
      coalesce(c.signed_on is not null and c.form_ok is distinct from false and case
        when o.owner_type = 'public' then c.objected_on is null
        when c.method = 'esign' then c.esign_ok
        else c.sign_ok and c.thumb_ok and c.id_copy end, false) as base,
      coalesce(o.owner_type = 'public' and c.requested_on is not null and c.objected_on is null and u.today > c.requested_on + 30, false) as deemed,
      case when c.withdrawn_on is null then null
        when u.project_type = 'garo' or c.signed_on is null then null
        when p_kind = 'est' and u.consent_filed_on is not null and c.withdrawn_on >= u.consent_filed_on then '인가 신청 뒤 철회'
        when p_kind = 'est' and u.consent_changed_on is not null and c.signed_on < u.consent_changed_on and c.withdrawn_on >= u.consent_changed_on then null
        when p_kind = 'est' and u.founding is not null and c.withdrawn_on > u.founding then '창립총회 뒤 철회'
        when p_kind = 'est' and c.withdrawn_on > c.signed_on + 30 then '동의일부터 30일 지난 철회'
      end as why
    from u join consent_owners o on o.union_id = u.id
    left join consents c on c.owner_id = o.id and c.kind = p_kind)
  select id, base, withdrawn_on is not null and why is null, why, deemed and withdrawn_on is null,
    (base and (withdrawn_on is null or why is not null)) or (deemed and withdrawn_on is null)
  from a $function$;

-- 사람 단위로 묶기. 세지 않는 사람은 person 이 null, 면적은 전체에 남긴다.
create or replace function public.consent_people(p_union uuid, p_kind text)
returns table(person text, dong text, welfare boolean, cx boolean, area numeric, yes boolean)
language sql stable set search_path to 'public' as $function$
  with b as (
    select coalesce(o.co_group, o.owner_key, o.id::text) person, o.co_group is not null grp, o.dong, o.is_welfare, o.in_complex, o.land_area, e.y,
      o.owner_type not in ('missing', 'split', 'unlicensed') as counted,
      o.owner_type not in ('missing', 'unlicensed') as signer,
      o.is_rep and o.owner_type not in ('missing', 'unlicensed') as rep
    from consent_owners o join consent_eval(p_union, p_kind) e on e.owner_id = o.id
    where o.union_id = p_union and can_read(p_union)),
  g as (
    select b.*, bool_or(counted) over w as pc, count(*) filter (where rep) over w as reps,
      bool_or(y) filter (where rep) over w as rep_y, bool_and(y) filter (where signer) over w as all_y, bool_or(y) over w as any_y
    from b window w as (partition by person))
  select case when pc then person end, dong, is_welfare, in_complex, land_area,
    pc and coalesce(case when not grp then any_y when reps = 1 then rep_y else all_y end, false)
  from g $function$;

create or replace function public.consent_issues(p_union uuid, p_kind text)
returns table(owner_id uuid, dong text, ho text, owner_name text, issue text, level text)
language sql stable set search_path to 'public' as $function$
  with t as (select project_type, (now() at time zone 'Asia/Seoul')::date today from unions where id = p_union),
  o as (
    select x.*, count(*) over (partition by x.owner_name) same_name, count(*) over (partition by x.owner_name, x.owner_key) same_key,
      case when x.co_group is not null then count(*) filter (where x.is_rep) over (partition by x.co_group) end reps
    from consent_owners x where x.union_id = p_union)
  select o.id, o.dong, o.ho, o.owner_name, x.issue, x.lv
  from o cross join t join consent_eval(p_union, p_kind) e on e.owner_id = o.id
  left join consents c on c.owner_id = o.id and c.kind = p_kind
  cross join lateral (values
    (case when c.withdrawn_on is not null and e.wd_ok then '철회함(' || c.withdrawn_on || ')' end, 'grey'),
    (case when e.wd_why is not null then e.wd_why || '(' || c.withdrawn_on || '): 철회 효력이 없어 동의로 셈' end, 'yellow'),
    (case when o.owner_type <> 'public' and c.method = 'paper' and not e.wd_ok and not c.sign_ok then '자필 서명 없음' end, 'red'),
    (case when o.owner_type <> 'public' and c.method = 'paper' and not e.wd_ok and not c.thumb_ok then '지장 날인 없음' end, 'red'),
    (case when o.owner_type <> 'public' and c.method = 'paper' and not e.wd_ok and not c.id_copy then '신분증 사본 없음' end, 'red'),
    (case when o.owner_type <> 'public' and c.method = 'esign' and not e.wd_ok and not c.esign_ok then '전자서명 확인 없음(본인확인·시장군수 사전 확인)' end, 'red'),
    (case when c.method = 'esign' and c.signed_on < date '2025-12-04' then '전자서명 동의 시행일(2025.12.4.) 전 날짜' end, 'yellow'),
    (case when not e.wd_ok and c.form_ok = false then '동의서 필수 항목 빈칸(설계개요·사업비·분담기준·소유권 귀속·정관)' end, 'red'),
    (case when o.owner_type <> 'public' and c.owner_id is not null and c.signed_on is null and c.withdrawn_on is null then '동의 날짜 없음' end, 'red'),
    (case when o.owner_type = 'public' and c.objected_on is not null then '재산관리청 반대 회신(' || c.objected_on || ')' end, 'red'),
    (case when o.owner_type = 'public' and c.requested_on is null and c.signed_on is null then '재산관리청에 동의 요청한 날 없음' end, 'yellow'),
    (case when o.owner_type = 'public' and c.objected_on is null and c.signed_on is null and t.today <= c.requested_on + 30 then '재산관리청 회신 기다림(' || (c.requested_on + 30) || '까지)' end, 'yellow'),
    (case when e.deemed and c.signed_on is null then '30일 안에 회신 없음: 동의한 것으로 봄' end, 'grey'),
    (case when o.owner_type = 'missing' then '소재불명: 사람 수에서 뺌. 등기부·대장에 주민번호가 없고 주소가 달라 찾을 수 없는 경우만 해당' end, 'grey'),
    (case when o.owner_type = 'split' then '지분 쪼개기: 전체 수와 동의 수에서 뺌' end, 'grey'),
    (case when o.owner_type = 'unlicensed' then '무허가건축물만 소유: 사람 수에서 뺌(조합 정관·조례 확인)' end, 'grey'),
    (case when o.owner_type = 'surface' and o.co_group is null then '지상권자: 토지소유자와 같은 공유 묶음을 넣어야 함' end, 'red'),
    (case when o.is_rep and o.co_group is null then '대표자인데 공유 묶음이 없음' end, 'yellow'),
    (case when o.is_rep and o.reps > 1 then '한 묶음에 대표자가 둘 이상: 전원 동의로 계산함' end, 'red'),
    (case when o.prev_owner is not null then '앞 소유자 ' || o.prev_owner || '에게서 취득(' || coalesce(o.changed_on::text, '날짜 없음') || ')' || case when e.y then ': 동의를 이어받음' else '' end end, 'grey'),
    (case when o.same_name > 1 and o.owner_key is null and o.co_group is null then '같은 이름이 ' || o.same_name || '건: 같은 사람이면 "같은 사람 표시"를 넣음' end, 'yellow'),
    (case when o.land_area = 0 and o.in_complex and o.owner_type not in ('surface', 'unlicensed') and c.owner_id is not null
      then '토지면적(지분) 없음' || case when t.project_type = 'redevelop' then ' (건축물만 가진 사람이면 정상)' else '' end end, 'yellow')) x(issue, lv)
  where can_read(p_union) and x.issue is not null
  order by case x.lv when 'red' then 1 when 'yellow' then 2 else 3 end, o.dong, o.ho $function$;

-- 소유자 변경: 추진위 구성·조합설립 동의는 산 사람이 이어받는다(시행령 제33조 제1항 제3호)
create or replace function public.consent_owner_change(p_owner uuid, p_name text, p_key text, p_on date)
returns void language plpgsql set search_path to 'public' as $function$
declare o consent_owners; k text; src consents;
begin
  select * into o from consent_owners where id = p_owner;
  if o.id is null or not can_write(o.union_id) then raise exception '권한이 없습니다.'; end if;
  if coalesce(trim(p_name), '') = '' or p_on is null then raise exception '새 소유자 이름과 등기일을 넣습니다.'; end if;
  -- 여러 물건을 가진 사람이 다른 줄에만 동의서를 냈으면 그 동의를 이 물건으로 옮겨 적는다
  if o.co_group is null and o.owner_key is not null then
    foreach k in array array['committee', 'est'] loop
      if not coalesce((select e.y from consent_eval(o.union_id, k) e where e.owner_id = o.id), false) then
        select c.* into src from consents c join consent_owners x on x.id = c.owner_id join consent_eval(o.union_id, k) e on e.owner_id = x.id
          where x.union_id = o.union_id and x.owner_key = o.owner_key and x.co_group is null and c.kind = k and e.y and c.signed_on <= p_on order by c.signed_on limit 1;
        if found then
          delete from consents where owner_id = o.id and kind = k;
          src.owner_id := o.id; src.updated_at := now();
          insert into consents select src.*;
        end if;
      end if;
    end loop;
  end if;
  update consent_owners set prev_owner = o.owner_name, owner_name = trim(p_name), owner_key = nullif(trim(coalesce(p_key, '')), ''), changed_on = p_on where id = o.id;
end $function$;
revoke all on function public.consent_owner_change(uuid, text, text, date) from public, anon;
grant execute on function public.consent_owner_change(uuid, text, text, date) to authenticated;
revoke all on function public.consent_eval(uuid, text) from public, anon;
grant execute on function public.consent_eval(uuid, text) to authenticated;

-- 동의율 계산: 조합설립 변경 처리만 바꿈
create or replace function public.consent_status(p_union uuid, p_kind text)
 returns table(ord integer, scope text, total numeric, agreed numeric, ratio numeric, need_pct numeric, need_more numeric, ok boolean, note text)
 language plpgsql
 stable
 set search_path to 'public'
as $function$
declare v_type text; r record; v_p numeric; v_l numeric; v_o numeric;
begin
  if not can_read(p_union) then return; end if;
  select project_type into v_type from unions where id = p_union;

  if p_kind = 'committee' then
    ord := 1; scope := '토지등소유자 (과반수)';
    select count(distinct person), count(distinct person) filter (where yes) into total, agreed from consent_people(p_union, p_kind);
    need_pct := 50; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
    ok := total > 0 and agreed * 2 > total; need_more := greatest(floor(total / 2) + 1 - agreed, 0);
    note := '추진위원회 구성: 토지등소유자 과반수(도정법 제31조)'; return next; return;
  end if;

  -- 재건축·재개발의 조합설립 변경은 동의서가 아니라 총회에서 조합원 3분의 2 이상 찬성으로 정한다(도정법 제35조 제5항)
  if p_kind = 'est_change' and v_type is distinct from 'garo' then return; end if;

  if v_type = 'garo' then
    select coalesce(max(value) filter (where key = 'garo_consent_pct'), 75), coalesce(max(value) filter (where key = 'garo_land_pct'), 66.67),
           coalesce(max(value) filter (where key = 'garo_other_land_pct'), 50)
      into v_p, v_l, v_o from tax_params where union_id = p_union;
    ord := 1; scope := '토지등소유자 (' || (case when v_p = trunc(v_p) then trunc(v_p)::text else regexp_replace(v_p::text, '0+$', '') end) || '%)';
    select count(distinct person), count(distinct person) filter (where yes) into total, agreed from consent_people(p_union, p_kind);
    need_pct := v_p; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
    ok := total > 0 and agreed * 100 >= total * v_p; need_more := greatest(ceil(total * v_p / 100) - agreed, 0);
    note := '가로주택 조합설립(소규모주택정비법 제23조 제1항). 2026.2.27. 이후 인가 신청분 4분의 3, 그 전 신청분 10분의 8(설정에서 바꿈)'; return next;
    ord := 2; scope := '토지면적 (' || (case when v_l = trunc(v_l) then trunc(v_l)::text else regexp_replace(v_l::text, '0+$', '') end) || '%)';
    select coalesce(sum(area), 0), coalesce(sum(area) filter (where yes), 0) into total, agreed from consent_people(p_union, p_kind);
    need_pct := v_l; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
    ok := total > 0 and (case when v_l = 66.67 then agreed * 3 >= total * 2 else agreed * 100 >= total * v_l end); need_more := greatest(case when v_l = 66.67 then total * 2 / 3 else total * v_l / 100 end - agreed, 0); note := '㎡(66.67은 3분의 2로 계산)'; return next;
    ord := 3;
    for r in select dong, count(distinct person) t, count(distinct person) filter (where yes) a
             from consent_people(p_union, p_kind) where coalesce(dong, '') !~ '^(단독)?$' and not coalesce(welfare, false)
             group by dong order by dong loop
      scope := r.dong || ' 동 구분소유자 과반수'; total := r.t; agreed := r.a; need_pct := 50;
      ratio := case when r.t > 0 then round(r.a * 100.0 / r.t, 2) end;
      ok := r.a * 2 > r.t; need_more := greatest(floor(r.t / 2) + 1 - r.a, 0); note := '공동주택 동별 요건'; return next; ord := ord + 1;
    end loop;
    if exists (select 1 from consent_people(p_union, p_kind) where coalesce(dong, '') ~ '^(단독)?$' or coalesce(welfare, false)) then
      scope := '공동주택 외 건축물 토지면적 (' || (case when v_o = trunc(v_o) then trunc(v_o)::text else regexp_replace(v_o::text, '0+$', '') end) || '%)';
      select coalesce(sum(area), 0), coalesce(sum(area) filter (where yes), 0) into total, agreed
        from consent_people(p_union, p_kind) where coalesce(dong, '') ~ '^(단독)?$' or coalesce(welfare, false);
      need_pct := v_o; ratio := round(agreed * 100.0 / nullif(total, 0), 2);
      ok := total > 0 and agreed * 100 >= total * v_o; need_more := greatest(total * v_o / 100 - agreed, 0);
      note := '동이 비었거나 "단독"·상가로 적은 물건. 계산 방법 확인 필요(가로주택 3장)'; return next;
    end if;
    return;
  end if;

  if v_type = 'redevelop' then
    ord := 1; scope := '토지등소유자 (4분의 3)';
    select count(distinct person), count(distinct person) filter (where yes) into total, agreed from consent_people(p_union, p_kind);
    need_pct := 75; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
    ok := total > 0 and agreed * 4 >= total * 3; need_more := greatest(ceil(total * 0.75) - agreed, 0);
    note := '재개발 조합설립(도정법 제35조 제2항)'; return next;
    ord := 2; scope := '토지면적 (2분의 1)';
    select coalesce(sum(area), 0), coalesce(sum(area) filter (where yes), 0) into total, agreed from consent_people(p_union, p_kind);
    need_pct := 50; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
    ok := agreed * 2 >= total and total > 0; need_more := greatest(total * 0.5 - agreed, 0); note := '㎡'; return next;
    return;
  end if;

  ord := 1; scope := '주택단지 전체 구분소유자 (100분의 70)';
  select count(distinct person), count(distinct person) filter (where yes) into total, agreed from consent_people(p_union, p_kind) where cx;
  need_pct := 70; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
  ok := total > 0 and agreed * 10 >= total * 7; need_more := greatest(ceil(total * 0.7) - agreed, 0);
  note := '도정법 제35조 제3항(2025. 5. 1. 시행, 종전 4분의 3)'; return next;
  ord := 2; scope := '주택단지 토지면적 (100분의 70)';
  select coalesce(sum(area), 0), coalesce(sum(area) filter (where yes), 0) into total, agreed from consent_people(p_union, p_kind) where cx;
  need_pct := 70; ratio := case when total > 0 then round(agreed * 100.0 / total, 2) end;
  ok := agreed * 10 >= total * 7 and total > 0; need_more := greatest(total * 0.7 - agreed, 0); note := '㎡'; return next;
  ord := 3;
  for r in select dong, bool_or(welfare) w, count(distinct person) t, count(distinct person) filter (where yes) a
           from consent_people(p_union, p_kind) where cx group by dong order by dong loop
    scope := r.dong || (case when r.w then ' (복리시설 전체 1개 동)' else ' 동' end) || ' 과반수';
    total := r.t; agreed := r.a; need_pct := 50; ratio := case when r.t > 0 then round(r.a * 100.0 / r.t, 2) end;
    if r.t <= 5 then ok := true; need_more := 0; note := '구분소유자 5명 이하 동은 동별 요건 제외';
    else ok := r.a * 2 > r.t; need_more := greatest(floor(r.t / 2) + 1 - r.a, 0);
      note := case when r.w then '대통령령으로 정하는 복리시설은 3분의 1 이상(해당 여부 확인 필요)' else '' end; end if;
    return next; ord := ord + 1;
  end loop;
  if exists (select 1 from consent_people(p_union, p_kind) where not cx) then
    scope := '주택단지 밖 소유자 (4분의 3)';
    select count(distinct person), count(distinct person) filter (where yes) into total, agreed from consent_people(p_union, p_kind) where not cx;
    need_pct := 75; ratio := round(agreed * 100.0 / nullif(total, 0), 2); ok := total > 0 and agreed * 4 >= total * 3; need_more := greatest(ceil(total * 0.75) - agreed, 0);
    note := '도정법 제35조 제4항'; return next; ord := ord + 1;
    scope := '주택단지 밖 토지면적 (3분의 2)';
    select coalesce(sum(area), 0), coalesce(sum(area) filter (where yes), 0) into total, agreed from consent_people(p_union, p_kind) where not cx;
    need_pct := 66.67; ratio := round(agreed * 100.0 / nullif(total, 0), 2); ok := agreed * 3 >= total * 2 and total > 0; need_more := greatest(total * 2 / 3 - agreed, 0);
    note := '㎡'; return next;
  end if;
end $function$;

commit;
