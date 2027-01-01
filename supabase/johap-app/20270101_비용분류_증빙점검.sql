-- 비용 분류와 증빙·귀속 시기 점검(v67): 총회비·강제집행비·손해배상금 계정, 적격증빙 경고, 귀속 시기 확인.
-- 먼저 세무규칙표.sql(v66)을 적용해야 합니다. 하나라도 어긋나면 아무것도 바뀌지 않습니다.
-- 이미 넣은 전표의 계정과 금액은 바꾸지 않습니다. 계정 세 개(165, 166, 961)가 늘고, 통장 자동분류가 그 계정을 씁니다.
begin;
do $chk$ begin
  if to_regprocedure('public.tax_checks(uuid,date,date)') is not null then raise exception '이미 적용되어 있습니다. 다시 실행하지 않아도 됩니다.'; end if;
  if to_regclass('public.tax_rules') is null then raise exception '세무규칙표.sql을 먼저 적용해야 합니다.'; end if;
  if exists (select 1 from accounts where code in ('165', '166', '961')) then raise exception '165, 166, 961 계정을 이미 쓰고 있는 조합이 있습니다. 먼저 확인합니다.'; end if;
end $chk$;
set local check_function_bodies = off;
create or replace function pg_temp.fx(f text, o text, n text) returns void language plpgsql as $fx$
declare d text := replace(pg_get_functiondef(f::regprocedure), chr(13), ''); c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '% 에서 바꿀 줄이 %번 나옵니다', f, c; end if;
  execute replace(d, o, n);
end $fx$;

-- 1. 규칙표에 새 계정의 답을 넣는다. 165 총회비는 840의 답을 그대로 쓴다.
insert into public.tax_rules(code, use_key, start_on, end_on, sort, label, tags, decision, alt, sure, hint, basis)
  select '165', use_key, start_on, end_on, sort, label, tags, decision, alt, sure, hint, basis from public.tax_rules where code = '840';
insert into public.tax_rules(code, use_key, sort, label, tags, decision, alt, sure, hint, basis) values
  ('166', '', 0, '', '{"t1":"common","t2":"common","t3":"nd_land","t4":"out","t5":"building","t6":"yes","t7":"none"}', 'move_vat', '{"t3":"common"}', 'auto', null, '명도소송과 같게 봅니다: 조심2009서4079, 서울고법 2025누4861. 사업비로 둔 것은 직접 규정이 없어 판단한 것입니다'),
  ('961', '', 0, '무엇에 대한 배상인가요?', '{"t1":"common","t2":"period","t3":"na","t4":"out","t5":"out","t6":"review","t7":"review"}', null, null, 'ask', null, '손금 시기: 법인세법 제40조, 서면2팀-37(판결이 확정된 해). 원천징수: 소득세법 시행령 제41조 제8항'),
  ('961', 'contract', 1, '계약 위반 위약금·지연손해금', '{}', null, null, 'auto', '위약|지연 ?손해|계약|해제|해지', '개인에게 계약 대금을 넘겨 물어 준 돈은 기타소득 원천징수 대상입니다(소득세법 시행령 제41조 제8항)'),
  ('961', 'tort', 2, '사고·업무상 피해 배상', '{"t7":"none","t8":"review"}', null, null, 'review', '사고|부상|파손|위자료', '고의나 중과실이 아니고 업무와 관련된 배상이면 손금입니다(법인46012-2666)'),
  ('961', 'punish', 3, '실제 손해를 넘는 징벌적 배상', '{"t8":"no"}', null, null, 'auto', '징벌', '법인세법 제21조의2');
update public.tax_rules set label = '손해배상금(961 계정을 쓰는 것이 기본)' where code = '960' and use_key = 'damage';

-- 2. 계정과 자동분류 규칙
select pg_temp.fx('seed_accounts(uuid)', $o$  ('198','분양원가 대체액$o$, $n$  ('165','총회비','asset','사업비-총회비','{}','사업비'),
  ('166','명도·강제집행비','asset','사업비-기타사업비-기타 사업비','{}','사업비'),
  ('198','분양원가 대체액$n$);
select pg_temp.fx('seed_accounts(uuid)', $o$'총회비','expense'$o$, $n$'총회비(운영비로 처리할 때)','expense'$n$);
select pg_temp.fx('seed_accounts(uuid)', $o$  ('998','법인세등'$o$, $n$  ('961','손해배상금·위약금','expense','기타지출-잡손실','{}','영업외·법인세'),
  ('998','법인세등'$n$);
select pg_temp.fx('seed_rules(uuid)', $o$(86,'총회|대관','out','840','')$o$, $n$(86,'총회|대관','out','165','')$n$);
select pg_temp.fx('seed_rules(uuid)', $o$  (70,'세무|회계법인$o$, $n$  (69,'강제 ?집행|집행관|명도 ?집행|인도 ?집행','out','166',''),
  (70,'세무|회계법인$n$);
select pg_temp.fx('seed_rules(uuid)', $o$  (80,'보상|손실보상$o$, $n$  (79,'손해 ?배상|위약금|위자료','out','961','판결이나 합의가 확정된 날을 적요에 적습니다'),
  (80,'보상|손실보상$n$);
select pg_temp.fx('seed_rules(uuid)', $o$'주거이전비|이사비|이주정착','out','180','')$o$, $n$'주거이전비|이사비|이주정착','out','180','조합원에게 준, 갚지 않는 이사비는 배당소득 원천징수 대상인지 확인')$n$);

-- 고른 안에 맞춰 자동분류가 쓸 계정을 정한다
create function public.apply_acct_picks(p_union uuid) returns void language sql security definer set search_path to 'public' as $f$
  update posting_rules r set account_code = case when coalesce(k.pick, 'rec') = 'alt' then m.alt else m.rec end
  from (values ('meet_acct', 86, '165', '840'), ('eject_acct', 69, '166', '186'), ('damage_acct', 79, '961', '196')) m(d, p, rec, alt)
  left join tax_rule_picks k on k.union_id = p_union and k.decision = m.d
  where r.union_id = p_union and r.builtin and r.priority = m.p and r.account_code in (m.rec, m.alt) $f$;
revoke all on function public.apply_acct_picks(uuid) from public, anon, authenticated;
grant execute on function public.apply_acct_picks(uuid) to service_role;
select pg_temp.fx('seed_rules(uuid)', $o$) v(p, m, d, a, n) $o$, $n$) v(p, m, d, a, n);
  select apply_acct_picks(p_union) $n$);
select pg_temp.fx('set_rule_pick(uuid,text,text)', $o$jsonb_build_object('pick', p_pick));$o$, $n$jsonb_build_object('pick', p_pick));
  perform apply_acct_picks(p_union);$n$);
select pg_temp.fx('tax_decisions(uuid)', $o$원가로 넘기지 않습니다.')$o$, $n$원가로 넘기지 않습니다.'),
    (6, 'meet_acct', '총회비를 적는 계정', '사업비(165 총회비): 미완성건물에 쌓음', '운영비(840): 그해 비용', '표준 예산·회계규정은 총회비를 사업비 항목에 둡니다. 안을 바꾸면 자동분류가 그 계정을 쓰고, 이미 넣은 전표는 점검 목록에 나옵니다.'),
    (7, 'eject_acct', '강제집행 비용을 적는 계정', '사업비(166 명도·강제집행비)', '소송·법무용역비(186)에 함께', '직접 밝힌 규정이나 회신을 찾지 못해, 소송비가 사업비인 것에 맞춘 판단입니다. 어느 쪽이든 사업비입니다. 변호사·법무사에게 준 돈은 186에 적습니다.'),
    (8, 'damage_acct', '조합 잘못으로 문 손해배상금·위약금을 적는 계정', '정비사업외비용(961): 그해 비용', '기타사업비(196): 미완성건물에 쌓음', '직접 밝힌 규정이나 회신을 찾지 못해, 시행세칙 제15조의 잡손실에 맞춘 판단입니다. 공사 피해를 본 이웃에게 준 보상금은 195 민원처리비에 적습니다.')$n$);
select pg_temp.fx('tx_tags(uuid,text,text,uuid,date)', $o$  return t;$o$, $n$  if c = '961' and t->>'t7' = 'review' and (select kind from partners where id = p_partner) in ('business', 'bank', 'public') then t := t || '{"t7":"none"}'; end if;
  return t;$n$);

-- 이미 만든 조합에 계정과 규칙을 더한다. 840을 쓴 적이 없으면 이름도 맞춘다
insert into accounts(union_id, code, name, kind, budget_code, tax_tags, grp, sort)
  select u.id, v.c, v.n, v.k, v.b, rule_tags(u.id, v.c), v.g, coalesce((select a.sort from accounts a where a.union_id = u.id and a.code = v.near), 50)
  from unions u, (values ('165', '총회비', 'asset', '사업비-총회비', '사업비', '196'), ('166', '명도·강제집행비', 'asset', '사업비-기타사업비-기타 사업비', '사업비', '196'),
                         ('961', '손해배상금·위약금', 'expense', '기타지출-잡손실', '영업외·법인세', '960')) v(c, n, k, b, g, near);
update accounts a set name = '총회비(운영비로 처리할 때)' where code = '840' and not exists (select 1 from journal_lines l where l.union_id = a.union_id and l.account_code = '840');
update posting_rules set account_code = '165' where account_code = '840';
insert into posting_rules(union_id, priority, match_text, direction, account_code, note, builtin)
  select id, v.p, v.m, 'out', v.a, v.n, true from unions, (values (69, '강제 ?집행|집행관|명도 ?집행|인도 ?집행', '166', null), (79, '손해 ?배상|위약금|위자료', '961', '판결이나 합의가 확정된 날을 적요에 적습니다')) v(p, m, a, n);
update posting_rules set note = '조합원에게 준, 갚지 않는 이사비는 배당소득 원천징수 대상인지 확인' where builtin and priority = 82 and account_code = '180';

-- 3. 적격증빙 없는 지출. pen: 법인세법 제75조의5(2%), ent: 제25조 제2항(업무추진비 전액 손금불산입)
create function public.evid_missing(p_union uuid, p_from date, p_to date)
returns table(line_id uuid, header_id uuid, jdate date, kind text, partner text, biz_no text, account text, amount numeric, penalty numeric, memo text)
language sql stable set search_path to 'public' as $f$
  with l as (
    select l.*, h.jdate jd, h.memo hm, p.name pname, p.biz_no bno, p.kind pkind, a.name aname, coalesce(nullif(l.memo, ''), h.memo, '') txt,
           sum(l.debit) over (partition by l.header_id, l.partner_id) pay
    from journal_lines l join journal_headers h on h.id = l.header_id and h.status <> 'cancelled' and h.kind <> 'closing' and h.reverses is null and h.source not in ('card', 'invoice', 'vatsplit', 'vatalloc', 'stage') and h.source not like 'opening%'
    join accounts a on a.union_id = l.union_id and a.code = l.account_code left join partners p on p.id = l.partner_id
    where l.union_id = p_union and can_read(p_union) and h.jdate between p_from and p_to and l.debit > 0
      and (l.account_code between '160' and '196' or l.account_code between '811' and '840')),
  k as (select l.*, case when l.account_code = '813' then 'ent' else 'pen' end knd from l
    where not l.tax_tags ? 'pi' and coalesce(l.tax_tags->>'q_evid', '') not in ('tax', 'exempt', 'card') and coalesce(pay_method_of(l.header_id), '') <> 'card'
      -- 부가세대급금을 나눈 전표는 세금계산서를, 예수금이 있는 전표는 원천징수영수증을 갖춘 것이다
      and not exists (select 1 from journal_lines x where x.header_id = l.header_id and x.account_code in ('135', '254'))
      and not exists (select 1 from tax_invoices i join journal_lines x on x.id = i.matched_line where x.header_id = l.header_id)
      and not exists (select 1 from tax_invoices i where i.union_id = p_union and i.direction = 'buy' and i.partner_id = l.partner_id and i.issue_date between l.jd - 45 and l.jd + 75 and l.debit in (i.total, i.supply))
      and _hdr_live(l.header_id))
  select id, header_id, jd, knd, pname, bno, account_code || ' ' || aname, debit, case knd when 'pen' then round(debit * 0.02) end, txt from k
  where (knd = 'ent' and pay > case when txt ~ '경조|축의|부의|조의|화환|결혼|장례' then 200000 else 30000 end)
     or (knd = 'pen' and pkind = 'business' and pay > 30000 and (coalesce(tax_tags->>'t3', '') <> 'na' or tax_tags->>'q_evid' = 'none')
         and coalesce(tax_tags->>'t1', '') not in ('member', 'member_store')   -- 비영리법인의 수익사업 밖(시행령 제120조 제3항)
         and account_code not in ('170', '178', '814') and txt !~ '택시|통행료|하이패스|철도|KTX|코레일')  -- 시행규칙 제79조
  order by jd, id $f$;

-- 4. 점검: 적격증빙, 귀속 시기, 고르지 않은 안의 계정
create function public.tax_checks(p_union uuid, p_from date, p_to date)
returns table(lv text, cd text, rf text, jd date, hid uuid, acc text, pn text, amt numeric, msg text)
language sql stable set search_path to 'public' as $f$
  with ln as materialized (
    select l.id, l.header_id, l.account_code c, l.account_code || ' ' || a.name acc, l.debit, l.tax_tags t, h.jdate, extract(year from h.jdate)::int y, h.source, p.name pname, coalesce(l.memo, '') || ' ' || coalesce(h.memo, '') txt
    from journal_lines l join journal_headers h on h.id = l.header_id and h.status <> 'cancelled' and h.kind <> 'closing' and h.reverses is null and h.source not in ('vatsplit', 'vatalloc', 'stage') and h.source not like 'opening%'
    join accounts a on a.union_id = l.union_id and a.code = l.account_code left join partners p on p.id = l.partner_id
    where l.union_id = p_union and can_read(p_union) and h.jdate between p_from and p_to and l.debit > 0
      and (l.account_code between '160' and '196' or l.account_code between '801' and '899' or l.account_code in ('931', '960', '961')) and _hdr_live(h.id)),
  m as (select ln.*, substring(txt from '(20[0-9]{2}) ?[년.-] ?[0-9]{1,2} ?월? ?분(?!담|양|기|쟁|할)')::int y1, substring(txt from '(20[0-9]{2}) ?년 ?(?:귀속|분(?!담|양|기|쟁|할))')::int y2,
               substring(txt from '(?:^|[^0-9])([0-9]{1,2}) ?월 ?분(?!담|양|기|쟁|할)')::int mm, (select max(x[1]::int) from regexp_matches(txt, '(20[0-9]{2}) ?[년./-]', 'g') x) ymax,
               substring(txt from '(20[0-9]{2}) ?[년./-] ?[0-9]{1,2}')::int yd from ln)
  select 'yellow', case e.kind when 'ent' then 'EVID_ENT' else 'EVID_NONE' end, e.line_id::text, e.jdate, e.header_id, e.account, e.partner, e.amount,
         case e.kind when 'ent' then '업무추진비를 건당 3만원(경조금 20만원) 넘게 썼는데 법인카드나 세금계산서가 없습니다. 증빙이 없으면 전액 손금에서 빠집니다(법인세법 제25조 제2항).'
           else '사업자에게 3만원을 넘게 줬는데 세금계산서·계산서·카드·현금영수증이 없습니다. 받지 못하면 수익사업 몫의 2%(최대 ' || to_char(e.penalty, 'FM999,999,999,999') || '원)를 가산세로 냅니다(법인세법 제75조의5). 받았으면 홈택스 자료를 올리거나 전표의 증빙을 고릅니다.' end
  from evid_missing(p_union, p_from, p_to) e
  union all
  select 'yellow', 'TIME_INV', m.id::text, m.jdate, m.header_id, m.acc, m.pname, m.debit,
         '세금계산서 작성일(' || i.issue_date || ')과 장부 날짜가 다른 ' || case when extract(year from i.issue_date) <> m.y then '해입니다. 비용은 용역을 받은 해에 미지급금(253)으로 잡고, 매입세액은 작성일이 든 과세기간에 신고합니다.'
           else '부가가치세 과세기간(반기)입니다. 매입세액은 작성일이 든 과세기간에 신고합니다.' end
  from m join tax_invoices i on i.matched_line = m.id and i.direction = 'buy'
  where m.c not in ('169', '177') and (extract(year from i.issue_date), extract(month from i.issue_date) > 6) is distinct from (extract(year from m.jdate), extract(month from m.jdate) > 6)
  union all
  select 'yellow', 'TIME_PAST', m.id::text, m.jdate, m.header_id, m.acc, m.pname, m.debit,
         '적요로 보아 지난해 비용입니다. 비용은 확정된 해에 잡습니다(법인세법 제40조). 지난해 결산 전이면 지난해 12월 31일로 비용과 미지급비용(262)을 잡고, 이 전표는 262를 줄이는 것으로 고칩니다.'
  from m where not m.t ? 'pi' and m.c not in ('960', '961') and (coalesce(m.y1, m.y2) < m.y or m.y1 is null and m.mm between 1 and 12 and m.mm > extract(month from m.jdate) or m.txt ~ '작년|지난해|전년도? ?분')
  union all
  select 'yellow', 'TIME_NEXT', m.id::text, m.jdate, m.header_id, m.acc, m.pname, m.debit,
         '다음 해까지 걸치는 비용으로 보입니다. 다음 해 몫은 선급비용(133)으로 두었다가 다음 해에 비용으로 돌립니다.'
  from m where m.c between '811' and '840' and m.c <> '813' and (m.ymax > m.y or m.txt ~ '1년 ?분|일년 ?분|연납|12개월 ?분' and extract(month from m.jdate) > 1)
    and not exists (select 1 from journal_lines x where x.header_id = m.header_id and x.account_code = '133')
  union all
  select 'yellow', 'TIME_DAMAGE', m.id::text, m.jdate, m.header_id, m.acc, m.pname, m.debit,
         case when m.yd is null then '손해배상금은 판결이나 합의가 확정된 해의 손금입니다. 확정된 날을 적요에 적습니다(예: 2027-03-15 확정).'
              else m.yd || '년에 확정된 배상금으로 보입니다. 나눠 주더라도 확정된 해의 손금입니다(서면2팀-37). 확정된 해에 미지급금으로 잡았는지 확인합니다.' end
  from m where (m.c = '961' or m.c = '960' and m.t->>'q_use' = 'damage') and m.yd is distinct from m.y
  union all
  select 'yellow', 'TIME_PAY', pr.id::text, h.jdate, h.id, pr.ym || ' 귀속 급여·소득', null, null,
         '지난해 일한 몫이 올해 비용으로 들어갔습니다. 지난해 12월 31일로 비용과 미지급비용(262)을 잡고, 지급 전표는 262를 줄이는 것으로 고칩니다. 원천세는 지급한 달 기준 그대로입니다.'
  from pay_runs pr join journal_headers h on h.id = pr.header_id and h.status <> 'cancelled'
  where pr.union_id = p_union and can_read(p_union) and h.jdate between p_from and p_to and left(pr.ym, 4)::int < extract(year from h.jdate) and _hdr_live(h.id)
  union all
  select 'yellow', 'ACCT_PICK', m.id::text, m.jdate, m.header_id, m.acc, m.pname, m.debit,
         '총회비는 ' || case m.c when '840' then '사업비(165)' else '운영비(840)' end || '로 적기로 골랐습니다. 대체 전표로 옮기거나, 세무 > 세무 규칙에서 안을 바꿉니다.'
  from m where m.c = case when exists (select 1 from tax_rule_picks k where k.union_id = p_union and k.decision = 'meet_acct' and k.pick = 'alt') then '165' else '840' end $f$;
revoke all on function public.evid_missing(uuid, date, date), public.tax_checks(uuid, date, date) from public, anon;
grant execute on function public.evid_missing(uuid, date, date), public.tax_checks(uuid, date, date) to authenticated, service_role;
select pg_temp.fx('audit_checks(uuid,date,date)', $o$    union all
    select 'grey', 'INFRA_VAT'$o$, $n$    union all
    select tk.lv, tk.cd, tk.rf, tk.jd, tk.hid, tk.acc, tk.pn, tk.amt, tk.msg from tax_checks(p_union, p_from, p_to) tk
    union all
    select 'grey', 'INFRA_VAT'$n$);

do $cr$ declare r record; begin
  for r in select pg_get_functiondef(oid) d from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f' and prosrc like '%' || chr(13) || '%' loop execute replace(r.d, chr(13), ''); end loop;
end $cr$;
notify pgrst, 'reload schema';
select count(*) || '개 함수, 규칙 ' || (select count(*) from public.tax_rules) || '줄' as "적용 결과" from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f';
commit;
