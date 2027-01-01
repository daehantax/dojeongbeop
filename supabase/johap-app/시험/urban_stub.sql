-- 도시개발 SQL 시험용 가짜 바탕(johap-test의 필요한 표·함수만 흉내 냄). 사용: README의 "시험" 줄 참고
create extension if not exists pgcrypto;
create schema auth;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('test.uid', true), '')::uuid $$;
do $$ begin create role anon; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated; exception when duplicate_object then null; end $$;
create table public.unions(id uuid primary key default gen_random_uuid(), name text, region text default 'gyeonggi', created_at timestamptz default now(),
  store_separate boolean default false, require_purpose boolean default false, contractor_timing text default 'after' check (contractor_timing in ('before','after')),
  handover_date date, est_date date, completion_date date, project_type text default 'rebuild', speculative_zone boolean default false, transfer_notice_date date);
alter table public.unions add constraint unions_project_type_check check (project_type = any (array['rebuild','redevelop','housing','remodel','garo']));
create table public.memberships(user_id uuid references auth.users(id), union_id uuid references unions(id) on delete cascade, role text, primary key(user_id, union_id));
create table public.accounts(union_id uuid references unions(id) on delete cascade, code text, name text, kind text check (kind in ('asset','liability','equity','revenue','expense')), budget_code text, tax_tags jsonb default '{}', grp text, sort int, seg_class text, seg_basis text, primary key(union_id, code));
create table public.tax_params(union_id uuid references unions(id), key text, value numeric, note text, updated_at timestamptz default now(), primary key(union_id, key));
create table public.journal_lines(id uuid default gen_random_uuid(), union_id uuid, account_code text, debit numeric, credit numeric);
create table public.consent_owners(id uuid primary key default gen_random_uuid(), union_id uuid references unions(id) on delete cascade, dong text default '', ho text default '', owner_name text, owner_key text, co_group text, is_welfare boolean default false, in_complex boolean default true, land_area numeric default 0, memo text, created_at timestamptz default now());
create table public.consents(union_id uuid references unions(id) on delete cascade, owner_id uuid references consent_owners(id) on delete cascade, kind text check (kind in ('committee','est','est_change')), signed_on date, sign_ok boolean, thumb_ok boolean, id_copy boolean, withdrawn_on date, memo text, updated_at timestamptz, primary key(owner_id, kind));
create function public.my_role(p_union uuid) returns text language sql stable security definer set search_path to 'public' as $$ select role from memberships where user_id = auth.uid() and union_id = p_union $$;
create function public.can_read(p_union uuid) returns boolean language sql stable set search_path to 'public' as $$ select coalesce(my_role(p_union),'') in ('chair','staff','auditor','tax') $$;
create function public.can_write(p_union uuid) returns boolean language sql stable set search_path to 'public' as $$ select coalesce(my_role(p_union),'') in ('staff','tax') $$;
create function public.tag_default(p_code text) returns jsonb language sql immutable set search_path to 'public' as $$
  select case when p_code in ('170','178','179') then '{"t1":"common","t2":"land","t3":"na","t4":"out","t5":"land","t6":"yes","t7":"none"}'
    when p_code in ('189','190') then '{"t1":"common","t2":"common","t3":"na","t4":"in","t5":"review","t6":"yes","t7":"none"}'
    when p_code in ('259','114','118','403','451') then '{"t1":"member","t2":"none","t3":"na"}'
    when p_code in ('263','401','405','452') then '{"t1":"general","t2":"none","t3":"out_split"}'
    else '{"t1":"common","t2":"none","t3":"na"}' end::jsonb $$;
create function public.consent_people(p_union uuid, p_kind text) returns table(person text, dong text, welfare boolean, cx boolean, area numeric, yes boolean) language sql stable set search_path to 'public' as $function$
  with b as (
    select coalesce(o.co_group, o.owner_key, o.id::text) person, o.co_group is not null grp, o.dong, o.is_welfare, o.in_complex, o.land_area,
      coalesce(c.signed_on is not null and c.withdrawn_on is null and c.sign_ok and c.thumb_ok and c.id_copy, false) y
    from consent_owners o left join consents c on c.owner_id = o.id and c.kind = p_kind
    where o.union_id = p_union and can_read(p_union))
  select person, dong, is_welfare, in_complex, land_area,
    case when grp then bool_and(y) over (partition by person) else bool_or(y) over (partition by person) end
  from b $function$;
create function public.seed_accounts(p uuid) returns void language plpgsql as $$ begin
  insert into accounts(union_id, code, name, kind, grp, sort) values (p,'118','청산금 미수금(조합원 징수)','asset','채권·대여금',25),(p,'170','토지(종전자산)','asset','사업비',19),(p,'197','앞 단계 승계 사업비','asset','사업비',45),
  -- 2027-01-02 johap-test처럼 표준 계정 165·166을 넣음: 도시개발 계정(167·168)과 겹치지 않는지 시험
  (p,'165','총회비','asset','사업비',46),(p,'166','명도·강제집행비','asset','사업비',46) on conflict do nothing; end $$;
create function public.seed_accounts_more(p uuid) returns void language plpgsql as $$ begin
  -- 2026-12-25 johap-test처럼 표준 계정 454(임대주택 매각원가)를 모든 조합에 넣음: 도시개발 체비지 매각원가가 454와 겹치지 않는지 시험
  insert into accounts(union_id, code, name, kind, grp, sort) values (p,'454','임대주택 매각원가','expense','분양원가',78) on conflict do nothing; end $$;
create function public.seed_accounts_redevelop(p uuid) returns void language plpgsql as $$ begin end $$;
create function public.seed_rules(p uuid) returns void language plpgsql as $$ begin end $$;
create function public.seed_card_rules(p uuid) returns void language plpgsql as $$ begin end $$;
grant usage on schema public, auth to authenticated; grant select, insert, update, delete on all tables in schema public to authenticated; grant execute on all functions in schema public to authenticated; grant execute on function auth.uid() to authenticated;
alter default privileges in schema public grant select, insert, update, delete on tables to authenticated; -- Supabase처럼 새 표에도 권한(행 보안 정책이 실제로 막음)
-- 2026-12-24 johap-test에 맞춤: 전표 머리(유형 바꾸기 막음·type_profile이 읽음), 리모델링 seed(적용됨)
create table if not exists public.journal_headers(id uuid primary key default gen_random_uuid(), union_id uuid);
-- 2026-12-31 johap-test처럼 유형 잠금 함수(전표가 있으면 막음, 나머지 대장 점검은 시험에 필요 없어 뺌)
create or replace function public._type_lock(p uuid) returns text language plpgsql stable security definer set search_path to 'public' as $$ begin
  if exists (select 1 from journal_headers where union_id = p) then return '전표가 생긴 뒤에는 사업 유형을 바꿀 수 없습니다. 유형마다 계정과 수익 인식 방법이 달라 장부가 어긋납니다.'; end if; return null; end $$;
create or replace function public.seed_accounts_remodel(p uuid) returns void language plpgsql as $$ begin end $$;
grant select, insert, update, delete on public.journal_headers to authenticated;
-- 2027-01-02 johap-test처럼 세무규칙표의 rule_tags(시험에선 tag_default를 그대로 돌려줌)
create or replace function public.rule_tags(p_union uuid, p_code text, p_use text default '', p_date date default current_date) returns jsonb language sql stable as $$ select tag_default(p_code) $$;
