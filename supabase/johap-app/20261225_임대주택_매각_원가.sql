-- 임대주택 매각: 원가를 면적 비율로 떼어내고, 매각금액을 건축물·부속토지로 나눈다. 모든 사업 유형 공통.
-- 원가 비율: 직접 넣은 비율 → 면적 비율(임대 면적 ÷ 일반분양 면적). 꼬리표가 "임대"인 줄은 전액 임대, "일반분양·상가"인 줄은 임대에 나누지 않음.
-- 매각금액: 체크한 기준(계약서 → 감정평가액 → 기준시가) → 없으면 장부가액 비율. 용적률 완화분(재건축 기본값)은 땅값이 없어 전액 건축물.
begin;

create table if not exists public.rental_settings (
  union_id uuid primary key references public.unions(id) on delete cascade,
  area_rental numeric check (area_rental >= 0),
  land_general numeric check (land_general >= 0),
  land_rental numeric check (land_rental >= 0),
  bldg_pct numeric check (bldg_pct between 0 and 100),
  land_pct numeric check (land_pct between 0 and 100),
  land_donated boolean, -- null: 재건축은 땅값 없음(제55조 제2항 기부채납), 그 밖은 땅값 있음
  use_contract boolean not null default false,
  use_appraisal boolean not null default false,
  appr_bldg numeric check (appr_bldg >= 0),
  appr_land numeric check (appr_land >= 0),
  use_official boolean not null default false,
  off_bldg numeric check (off_bldg >= 0),
  off_land numeric check (off_land >= 0),
  note text,
  updated_at timestamptz not null default now()
);
alter table public.rental_settings enable row level security;
drop policy if exists rental_settings_read on public.rental_settings;
create policy rental_settings_read on public.rental_settings for select to authenticated using (can_read(union_id));
drop policy if exists rental_settings_w on public.rental_settings;
create policy rental_settings_w on public.rental_settings for all to authenticated using (my_role(union_id) = 'tax') with check (my_role(union_id) = 'tax');
revoke all on public.rental_settings from anon;
grant select, insert, update, delete on public.rental_settings to authenticated;

create or replace function public.rental_calc(p_union uuid, p_to date)
returns jsonb language plpgsql stable set search_path to 'public' as $function$
declare s rental_settings; ag numeric; n int; nall int; r numeric; rl numeric; sold numeric; pb numeric; pl numeric; sb text; sl text;
  r_nl numeric; r_l1 numeric; r_l2 numeric; bb numeric; bl numeric; ls numeric; basis text; err text;
begin
  if not can_read(p_union) then return null; end if;
  select * into s from rental_settings where union_id = p_union;
  select max(ga) into ag from seg_ratio(p_union, p_to);
  select count(*) filter (where ok), count(*), coalesce(sum(price - vat) filter (where ok), 0), coalesce(sum(price_land) filter (where ok), 0),
         case when bool_and(coalesce(area, 0) > 0) then coalesce(sum(area) filter (where ok), 0) / nullif(sum(area), 0) else count(*) filter (where ok)::numeric / nullif(count(*), 0) end
    into n, nall, r, rl, sold
  from (select sc.*, sc.buyer is not null and coalesce(sc.contract_on, p_to) <= p_to and (sc.status = 'normal' or (sc.status = 'cancelled' and sc.cancelled_on > p_to)) ok
        from sale_contracts sc where sc.union_id = p_union and sc.seg = 'rental' and (sc.status <> 'cancelled' or sc.cancelled_on > p_to)) x;
  sold := coalesce(sold, 0);
  if s.bldg_pct is not null then pb := s.bldg_pct / 100; sb := '직접 넣은 비율';
  elsif s.area_rental is not null and ag > 0 then pb := s.area_rental / ag; sb := '면적 비율(임대 ' || s.area_rental || '㎡ ÷ 일반분양 ' || ag || '㎡)'; end if;
  if s.land_pct is not null then pl := s.land_pct / 100; sl := '직접 넣은 비율';
  elsif s.land_rental is not null and s.land_general > 0 then pl := s.land_rental / s.land_general; sl := '대지지분 비율(임대 ' || s.land_rental || '㎡ ÷ 일반분양 ' || s.land_general || '㎡)';
  elsif pb is not null then pl := pb; sl := '건축물 비율과 같게'; end if;
  if pb > 1 or pl > 1 then err := '임대주택 면적이 일반분양 면적보다 큽니다. 일반분양 면적에는 임대주택도 더해 넣습니다.'; pb := least(pb, 1); pl := least(pl, 1);
  elsif pb is null and nall > 0 then err := '임대주택 매각 계약이 있는데 임대주택 면적(또는 비율)이 없습니다. 결산서 > 구분경리 > 임대주택 매각에서 넣습니다.'; end if;
  with d as (
    select l.account_code code, sum(l.debit - l.credit) filter (where t.t1 in ('general', 'store')) dg, sum(l.debit - l.credit) filter (where t.t1 = 'rental') dr
    from journal_lines l join journal_headers h on h.id = l.header_id and h.status in ('approved', show_draft())
    join accounts a on a.union_id = l.union_id and a.code = l.account_code
    cross join lateral (select coalesce(nullif(l.tax_tags->>'t1', ''), nullif(a.tax_tags->>'t1', ''), 'common') t1) t
    where l.union_id = p_union and h.jdate between stage_start(p_union, p_to) and p_to and l.account_code between '160' and '197' group by 1),
  x as (
    select coalesce(a.tax_tags->>'t2', '') = 'land' or g.code in ('170', '178') ld, g.code in ('170', '178') bs, g.general gen,
      case when g.cls = 'general' then g.general when g.cls = 'split' then coalesce(d.dg, 0) else 0 end dg, case when g.cls = 'split' then coalesce(d.dr, 0) else 0 end dr
    from seg_split(p_union, stage_start(p_union, p_to), p_to, p_to, false) g join accounts a on a.union_id = p_union and a.code = g.code left join d on d.code = g.code
    where g.kind = 'asset' and g.code between '160' and '197')
  select coalesce(round(sum(dr + (gen - dg - dr) * coalesce(pb, 0)) filter (where not ld)), 0), coalesce(round(sum(dr + (gen - dg - dr) * coalesce(pl, 0)) filter (where ld and bs)), 0),
         coalesce(round(sum(dr + (gen - dg - dr) * coalesce(pl, 0)) filter (where ld and not bs)), 0) into r_nl, r_l1, r_l2 from x;
  if s.use_contract and rl > 0 and rl <= r then bl := rl; bb := r - rl; basis := '계약서에 나뉜 금액';
  elsif coalesce(s.land_donated, (select project_type = 'rebuild' from unions where id = p_union)) then bb := 1; bl := 0; basis := '땅값 없음(부속토지 기부채납), 전액 건축물';
  elsif s.use_appraisal and coalesce(s.appr_bldg, 0) + coalesce(s.appr_land, 0) > 0 then bb := coalesce(s.appr_bldg, 0); bl := coalesce(s.appr_land, 0); basis := '감정평가액 비율';
  elsif s.use_official and coalesce(s.off_bldg, 0) + coalesce(s.off_land, 0) > 0 then bb := coalesce(s.off_bldg, 0); bl := coalesce(s.off_land, 0); basis := '기준시가 비율';
  else bb := greatest(r_nl, 0); bl := greatest(r_l1 + r_l2, 0); basis := '장부가액 비율(임대주택 몫 원가)'; end if;
  ls := case when bb + bl > 0 then bl / (bb + bl) else 0 end;
  return jsonb_build_object('n', n, 'n_all', nall, 'price', r, 'price_b', r - round(r * ls), 'price_l', round(r * ls), 'land_share', ls, 'basis', basis, 'sold', sold,
    'pb', pb, 'pl', pl, 'pb_src', sb, 'pl_src', sl, 'area_general', ag, 'r_nl', r_nl, 'r_l1', r_l1, 'r_l2', r_l2, 'err', err, 'on', nall > 0 or coalesce(pb, 0) > 0 or coalesce(pl, 0) > 0 or r_nl + r_l1 + r_l2 <> 0);
end $function$;
revoke all on function public.rental_calc(uuid, date) from public, anon;
grant execute on function public.rental_calc(uuid, date) to authenticated;

create or replace function pg_temp.patch(f text, a text, b text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(f::regprocedure);
begin
  if (length(d) - length(replace(d, a, ''))) <> length(a) then raise exception '% 정의가 예상과 다름: %', f, left(a, 80); end if;
  execute replace(d, a, b);
end $$;

-- 계정
select pg_temp.patch('public.tag_default(text)', $a$    when p_code in ('402','406','453') then$a$, $b$    when p_code in ('407','454') then '{"t1":"rental","t2":"none","t3":"na"}'
    when p_code in ('402','406','453') then$b$);
select pg_temp.patch('public.seed_accounts_more(uuid)', $a$    ('453', '일반분양원가(상가)', 'expense', '', '분양원가', 77)$a$, $b$    ('453', '일반분양원가(상가)', 'expense', '', '분양원가', 77),
    ('407', '임대주택 매각수입(부속토지)', 'revenue', '분양금수입-일반분양금수입-임대및보금자리아파트', '수익', 73),
    ('454', '임대주택 매각원가', 'expense', '', '분양원가', 78)$b$);
select pg_temp.patch('public.seed_accounts_more(uuid)', $a$'406','451','452','453');$a$, $b$'406','451','452','453','407','454');
  update accounts set name = '임대주택 매각수입(건축물)' where union_id = p_union and code = '405'
    and not exists (select 1 from journal_lines l where l.union_id = p_union and l.account_code = '405');$b$);
select pg_temp.patch('public.fs_map(text,text,text)', $a$('401', '405', '406') then 4102$a$, $b$('401', '405', '406', '407') then 4102$b$);
insert into accounts(union_id, code, name, kind, budget_code, tax_tags, grp, sort)
select u.id, v.c, v.n, v.k, nullif(v.b, ''), tag_default(v.c), v.g, v.s from unions u cross join (values
  ('407', '임대주택 매각수입(부속토지)', 'revenue', '분양금수입-일반분양금수입-임대및보금자리아파트', '수익', 73),
  ('454', '임대주택 매각원가', 'expense', '', '분양원가', 78)) v(c, n, k, b, g, s)
where exists (select 1 from accounts a where a.union_id = u.id and a.code = '405')
on conflict (union_id, code) do nothing;
update accounts a set name = '임대주택 매각수입(건축물)' where code = '405' and name = '임대주택 매각수입' and not exists (select 1 from journal_lines l where l.union_id = a.union_id and l.account_code = '405');

-- 일반분양 계약금액에서 임대주택을 뺀다
select pg_temp.patch('public.progress_contract(uuid,date)', $a$where sc.seg in ('general', 'rental') and sc.buyer$a$, $b$where sc.seg = 'general' and sc.buyer$b$);
select pg_temp.patch('public.progress_contract(uuid,date)', $a$sc.seg in ('general', 'general_store', 'reserve', 'rental'))$a$, $b$sc.seg in ('general', 'general_store', 'reserve'))$b$);

-- 기말 계산
select pg_temp.patch('public.progress_calc_j(uuid,date,numeric,numeric)', $a$b259 numeric; b268 numeric;$a$, $b$b259 numeric; b268 numeric; rt jsonb;$b$);
select pg_temp.patch('public.progress_calc_j(uuid,date,numeric,numeric)', $a$  cg := c.gen_apt + c.gen_store;
$a$, $b$  -- 임대주택 몫을 일반분양분에서 먼저 떼어낸다
  rt := rental_calc(p_union, p_to);
  g_nl := g_nl - (rt->>'r_nl')::numeric; g_l1 := g_l1 - (rt->>'r_l1')::numeric; g_l2 := g_l2 - (rt->>'r_l2')::numeric;
  cg := c.gen_apt + c.gen_store;
$b$);
select pg_temp.patch('public.progress_calc_j(uuid,date,numeric,numeric)', $a$'c199_s', round(s_l1 * v_due));
$a$, $b$'c199_s', round(s_l1 * v_due),
    'c198_r', round(((rt->>'r_nl')::numeric + (rt->>'r_l2')::numeric * v_rate) * (rt->>'sold')::numeric), 'c199_r', round((rt->>'r_l1')::numeric * v_rate * (rt->>'sold')::numeric),
    'rev_r_b', round((rt->>'price')::numeric * v_rate) - round((rt->>'price')::numeric * v_rate * (rt->>'land_share')::numeric), 'rev_r_l', round((rt->>'price')::numeric * v_rate * (rt->>'land_share')::numeric));
  cum := cum || jsonb_build_object('cost_r', (cum->>'c198_r')::numeric + (cum->>'c199_r')::numeric);
$b$);
select pg_temp.patch('public.progress_calc_j(uuid,date,numeric,numeric)', $a$'cum', cum, 'prev', prev, 'cur', cur);$a$, $b$'cum', cum, 'prev', prev, 'cur', cur, 'rental', rt);$b$);

select pg_temp.patch('public.progress_calc(uuid,date)', $a$ pl jsonb;
$a$, $b$ pl jsonb; rt jsonb;
$b$);
select pg_temp.patch('public.progress_calc(uuid,date)', $a$pl := j->'pool';
$a$, $b$pl := j->'pool'; rt := j->'rental';
$b$);
select pg_temp.patch('public.progress_calc(uuid,date)', $a$    (30, '3. 조합원분(납입기일 도래 비율)', '조합원 총분양계약대금(아파트)',$a$, $b$    (26, '2-1. 임대주택 매각(진행기준)', '매각 계약금액', (rt->>'price')::numeric, '건축물 ' || to_char((rt->>'price_b')::numeric, n) || ' + 부속토지 ' || to_char((rt->>'price_l')::numeric, n) || ' · 나눈 기준: ' || (rt->>'basis')),
    (27, '2-1. 임대주택 매각(진행기준)', '누적 수익 = 매각 계약금액 × 작업진행률', (cm->>'rev_r_b')::numeric + (cm->>'rev_r_l')::numeric, '당기 ' || to_char((cr->>'rev_r_b')::numeric + (cr->>'rev_r_l')::numeric, n) || ' · 선수금(263) → 임대주택 매각수입(405 건축물·407 부속토지)'),
    (28, '2-1. 임대주택 매각(진행기준)', '누적 원가 = (공사원가 몫 + 토지 몫 × 작업진행률) × 계약된 비율', (cm->>'cost_r')::numeric, '당기 ' || to_char((cr->>'cost_r')::numeric, n) || ' · 임대 몫 공사원가 ' || to_char((rt->>'r_nl')::numeric, n) || ', 토지 ' || to_char((rt->>'r_l1')::numeric + (rt->>'r_l2')::numeric, n) || ' · ' || coalesce('건축물 ' || (rt->>'pb_src') || ' ' || round((rt->>'pb')::numeric * 100, 2) || '%, 토지 ' || (rt->>'pl_src') || ' ' || round((rt->>'pl')::numeric * 100, 2) || '%', '비율 없음')),
    (29, '2-1. 임대주택 매각(진행기준)', '누적 손익(수익 − 원가)', (cm->>'rev_r_b')::numeric + (cm->>'rev_r_l')::numeric - (cm->>'cost_r')::numeric, coalesce(rt->>'err', '인수가격이 실제 원가보다 낮으면 손실로 나옵니다.')),
    (30, '3. 조합원분(납입기일 도래 비율)', '조합원 총분양계약대금(아파트)',$b$);
select pg_temp.patch('public.progress_calc(uuid,date)', $a$  ) v(ord, grp, item, amount, note);$a$, $b$  ) v(ord, grp, item, amount, note) where v.ord not between 26 and 29 or (rt->>'on')::boolean;$b$);

-- 기말 확정 전표
select pg_temp.patch('public.progress_confirm(uuid,date,numeric,numeric,text)', $a$  if (j->>'gen_apt')::numeric + (j->>'gen_store')::numeric > 0$a$, $b$  if j->'rental'->>'err' is not null then raise exception '%', j->'rental'->>'err'; end if;
  if (j->>'gen_apt')::numeric + (j->>'gen_store')::numeric + (j->'rental'->>'price')::numeric > 0$b$);
select pg_temp.patch('public.progress_confirm(uuid,date,numeric,numeric,text)', $a$revg := (cr->>'rev_g_apt')::numeric + (cr->>'rev_g_store')::numeric;$a$, $b$revg := (cr->>'rev_g_apt')::numeric + (cr->>'rev_g_store')::numeric + (cr->>'rev_r_b')::numeric + (cr->>'rev_r_l')::numeric;$b$);
select pg_temp.patch('public.progress_confirm(uuid,date,numeric,numeric,text)', $a$revs = 0 and (cr->>'cost_g')::numeric = 0$a$, $b$revs = 0 and (cr->>'cost_r')::numeric = 0 and (cr->>'cost_g')::numeric = 0$b$);
select pg_temp.patch('public.progress_confirm(uuid,date,numeric,numeric,text)', $a$'일반분양 상가수입(작업진행률 ' || round((j->>'rate')::numeric * 100, 2) || '%)'));$a$, $b$'일반분양 상가수입(작업진행률 ' || round((j->>'rate')::numeric * 100, 2) || '%)'),
    jsonb_build_object('a', '405', 'v', -(cr->>'rev_r_b')::numeric, 'm', '임대주택 매각수입 건축물(' || (j->'rental'->>'basis') || ')', 's', 'rental'),
    jsonb_build_object('a', '407', 'v', -(cr->>'rev_r_l')::numeric, 'm', '임대주택 매각수입 부속토지(' || (j->'rental'->>'basis') || ')', 's', 'rental'));$b$);
select pg_temp.patch('public.progress_confirm(uuid,date,numeric,numeric,text)', $a$    jsonb_build_object('a', '451', 'v', (cr->>'cost_m')::numeric,$a$, $b$    jsonb_build_object('a', '454', 'v', (cr->>'cost_r')::numeric, 'm', '임대주택 매각원가(일반분양분 원가 중 임대 몫)', 's', 'rental'),
    jsonb_build_object('a', '198', 'v', -(cr->>'c198_r')::numeric, 'm', '임대주택 몫 미완성건물 → 매각원가', 's', 'rental'),
    jsonb_build_object('a', '199', 'v', -(cr->>'c199_r')::numeric, 'm', '임대주택 몫 건설용지 → 매각원가', 's', 'rental'),
    jsonb_build_object('a', '451', 'v', (cr->>'cost_m')::numeric,$b$);
select pg_temp.patch('public.progress_confirm(uuid,date,numeric,numeric,text)', $a$          (cr->>'cost_g')::numeric + (cr->>'cost_m')::numeric$a$, $b$          (cr->>'cost_r')::numeric + (cr->>'cost_g')::numeric + (cr->>'cost_m')::numeric$b$);
select pg_temp.patch('public.progress_checks(uuid,date,date)', $a$l.account_code in ('401', '402', '403', '404');$a$, $b$l.account_code in ('401', '402', '403', '404', '405', '407');$b$);

-- 준공 때 한 번에 돌리는 초안
select pg_temp.patch('public.closing_draft(uuid,date,text)', $a$ i int := 0; t jsonb;$a$, $b$ i int := 0; t jsonb; rt jsonb; x numeric; y numeric; v_r numeric := 0;$b$);
select pg_temp.patch('public.closing_draft(uuid,date,text)', $a$  if p_kind = 'revenue' then
$a$, $b$  rt := rental_calc(p_union, p_date);
  if rt->>'err' is not null then raise exception '%', rt->>'err'; end if;
  if p_kind = 'revenue' then
    select greatest((rt->>'price')::numeric - coalesce(sum(l.credit - l.debit), 0), 0) into x from journal_lines l join journal_headers jh on jh.id = l.header_id and jh.status in ('approved', show_draft())
      where l.union_id = p_union and l.account_code in ('405', '407') and jh.jdate <= p_date;
$b$);
select pg_temp.patch('public.closing_draft(uuid,date,text)', $a$      lines := lines || jsonb_build_array(jsonb_build_object('account', r.code, 'debit', r.amount), jsonb_build_object('account', r.rev, 'credit', r.amount));$a$, $b$      if r.code = '263' and x > 0 then
        x := least(x, r.amount); y := round(x * (rt->>'land_share')::numeric);
        lines := lines || jsonb_build_array(jsonb_build_object('account', '263', 'debit', r.amount));
        if r.amount > x then lines := lines || jsonb_build_array(jsonb_build_object('account', '401', 'credit', r.amount - x)); end if;
        if x > y then lines := lines || jsonb_build_array(jsonb_build_object('account', '405', 'credit', x - y)); end if;
        if y > 0 then lines := lines || jsonb_build_array(jsonb_build_object('account', '407', 'credit', y)); end if;
        continue;
      end if;
      lines := lines || jsonb_build_array(jsonb_build_object('account', r.code, 'debit', r.amount), jsonb_build_object('account', r.rev, 'credit', r.amount));$b$);
select pg_temp.patch('public.closing_draft(uuid,date,text)', $a$    insert into journal_headers(union_id, jdate, memo, source) values (p_union, p_date, '분양원가 대체$a$, $b$    select round((rt->>'r_nl')::numeric + (rt->>'r_l1')::numeric + (rt->>'r_l2')::numeric + coalesce(sum(l.debit - l.credit), 0)) into v_r
      from journal_lines l join journal_headers jh on jh.id = l.header_id and jh.status in ('approved', show_draft())
      where l.union_id = p_union and l.account_code in ('198', '199') and l.tax_tags->>'t1' = 'rental' and jh.jdate between stage_start(p_union, p_date) and p_date;
    insert into journal_headers(union_id, jdate, memo, source) values (p_union, p_date, '분양원가 대체$b$);
select pg_temp.patch('public.closing_draft(uuid,date,text)', $a$select 1 o, '452' a, g v, null::text s, '일반분양원가' mm where g <> 0$a$, $b$select 1 o, '452' a, g - v_r v, null::text s, '일반분양원가' mm where g - v_r <> 0
        union all select 1, '454', v_r, 'rental', '임대주택 매각원가(일반분양분 원가 중 임대 몫)' where v_r <> 0$b$);

commit;
