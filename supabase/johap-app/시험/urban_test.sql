-- 도시개발 SQL 시험: 가짜 조합 30필지, 동의율, 환지 대장, 다른 조합 차단, 계정표 맞추기 뒤 꼬리표 유지, seed 직접 호출 차단
\set ON_ERROR_STOP 1
insert into auth.users values ('00000000-0000-0000-0000-0000000000a1'),('00000000-0000-0000-0000-0000000000a2'),('00000000-0000-0000-0000-0000000000a3');
insert into unions(id,name) values ('11111111-1111-1111-1111-111111111111','가짜 ○○지구 도시개발사업조합'),('22222222-2222-2222-2222-222222222222','다른 조합');
insert into memberships values ('00000000-0000-0000-0000-0000000000a1','11111111-1111-1111-1111-111111111111','tax'),
 ('00000000-0000-0000-0000-0000000000a2','22222222-2222-2222-2222-222222222222','tax'),
 ('00000000-0000-0000-0000-0000000000a3','11111111-1111-1111-1111-111111111111','chair');
select seed_accounts('11111111-1111-1111-1111-111111111111');
select seed_accounts_more('11111111-1111-1111-1111-111111111111');
set test.uid = '00000000-0000-0000-0000-0000000000a1';
set role authenticated;
select init_union('11111111-1111-1111-1111-111111111111','urban',false,'2024-03-01','after');
select project_type from unions where id='11111111-1111-1111-1111-111111111111';
select count(*) urban_accounts from accounts where union_id='11111111-1111-1111-1111-111111111111' and code in ('144','145','146','143','168','167','275','274','408','409','455','907');
select key, value from tax_params where key like 'urban%' order by key;
select code, tax_tags->>'t3' t3, tax_tags->>'t4' t4 from accounts where union_id='11111111-1111-1111-1111-111111111111' and code in ('167','408','144') order by code;
-- 30필지 명부: 25명 단독(1명은 2필지 → 같은 사람), 공유 1필지(3명 묶음), 국공유지 관리청 1줄 → 총수 25+1+1 = 27명
insert into consent_owners(union_id, owner_name, owner_key, co_group, land_area, dong)
select '11111111-1111-1111-1111-111111111111', '소유자'||g, case when g in (1,2) then 'K1' else null end, null, 1000, '' from generate_series(1,26) g;
insert into consent_owners(union_id, owner_name, co_group, land_area) select '11111111-1111-1111-1111-111111111111', '공유자'||g, 'G1', 1000 from generate_series(1,3) g;
insert into consent_owners(union_id, owner_name, land_area) values ('11111111-1111-1111-1111-111111111111','○○시(국공유지 관리청)', 4000);
-- 동의: 소유자1~14(K1 포함) 유효, 공유자 1·2만 유효(묶음 불충족), 관리청 미동의
insert into consents(union_id, owner_id, kind, signed_on, sign_ok, thumb_ok, id_copy)
select union_id, id, 'est', '2024-01-10', true, true, true from consent_owners where owner_name ~ '^소유자([1-9]|1[0-4])$' or owner_name in ('공유자1','공유자2');
select ord, scope, total, agreed, ratio, need_more, ok from consent_status('11111111-1111-1111-1111-111111111111','est');
select ord, scope, ok from consent_status('11111111-1111-1111-1111-111111111111','committee');
-- 환지 대장 30필지
insert into urban_parcels(union_id, seq, owner_name, jibun, area_before, value_before, kind, lot, area_after, unit_after)
select '11111111-1111-1111-1111-111111111111', g, '조합원'||g, '○○동 '||g, 1000, 100000000, case when g=30 then '부지정' else '환지' end, 'A-'||g, case when g=30 then 0 else 500 + (g%3-1)*20 end, 300000 from generate_series(1,30) g;
select count(*), sum(area_before), sum(area_after) from urban_parcels;
insert into urban_chebi(union_id, lot, kind, area, planned_price, contract_amount, contract_on) values ('11111111-1111-1111-1111-111111111111','C-1','체비지',2000,600000000,620000000,'2025-05-01');
insert into urban_settle_pay(union_id, parcel_id, seq, due_on, amount) select union_id, id, 1, '2027-03-01', 6000000 from urban_parcels where seq = 1;
-- 다른 조합 사람은 못 봄
set test.uid = '00000000-0000-0000-0000-0000000000a2';
select count(*) other_sees_parcels from urban_parcels; select count(*) other_sees_chebi from urban_chebi;
-- 다른 조합 필지에 회차 붙이기 막힘
\set ON_ERROR_STOP 0
insert into urban_settle_pay(union_id, parcel_id, seq, amount) select '22222222-2222-2222-2222-222222222222', id, 9, 1 from urban_parcels limit 1;
\set ON_ERROR_STOP 1
reset role; select count(*) cross_rows from urban_settle_pay where seq=9; set role authenticated;
-- 다른 조합이 우리 필지 id로 회차를 만들려 해도(필지를 못 봐도) 트리거가 막음
\set ON_ERROR_STOP 0
reset role; set test.uid = '00000000-0000-0000-0000-0000000000a2'; set role authenticated;
insert into urban_settle_pay(union_id, parcel_id, seq, amount) values ('22222222-2222-2222-2222-222222222222', (select id from public.urban_parcels limit 1), 8, 1);
\set ON_ERROR_STOP 1
-- 조합장이 유형 바꾸기, 재무책임자 계정표 맞추기 뒤 꼬리표 유지
reset role; set test.uid = '00000000-0000-0000-0000-0000000000a3'; set role authenticated;
select set_project_type('11111111-1111-1111-1111-111111111111','urban');
reset role; set test.uid = '00000000-0000-0000-0000-0000000000a1'; set role authenticated;
select refresh_chart('11111111-1111-1111-1111-111111111111');
select code, tax_tags->>'t3' t3, tax_tags->>'t4' t4, tax_tags->>'t1' t1 from accounts where union_id='11111111-1111-1111-1111-111111111111' and code in ('167','408','144','143') order by code;
-- 재건축 조합 동의율 계산은 그대로인지(유형 바꿔 봄)
select set_project_type('11111111-1111-1111-1111-111111111111','rebuild');
select ord, scope, total, agreed from consent_status('11111111-1111-1111-1111-111111111111','est') limit 2;
-- seed 직접 호출 막힘
\set ON_ERROR_STOP 0
select seed_accounts_urban('11111111-1111-1111-1111-111111111111');
\set ON_ERROR_STOP 1
-- 화면 사업 유형 틀: 도시개발이면 urban 기능과 숨김 메뉴
reset role; set test.uid = '00000000-0000-0000-0000-0000000000a3'; set role authenticated;
select set_project_type('11111111-1111-1111-1111-111111111111','urban');
select type_profile('11111111-1111-1111-1111-111111111111')->>'label' label, type_profile('11111111-1111-1111-1111-111111111111')->'features' features, type_profile('11111111-1111-1111-1111-111111111111')->'hide' hide;
-- 전표가 생기면 유형을 못 바꿈(johap-test v42 막음 유지)
reset role; insert into journal_headers(union_id) values ('11111111-1111-1111-1111-111111111111'); set role authenticated;
\set ON_ERROR_STOP 0
select set_project_type('11111111-1111-1111-1111-111111111111','rebuild');
-- 454는 표준 임대주택 매각원가 그대로, 체비지 매각원가는 455
reset role;
select code, name from accounts where union_id='11111111-1111-1111-1111-111111111111' and code in ('454','455') order by code;
-- 표준 165·166은 그대로, 도시개발은 167·168
select code, name from accounts where union_id='11111111-1111-1111-1111-111111111111' and code in ('165','166','167','168') order by code;
