# 조합 통합관리 프로그램 데이터베이스 변경

조합 통합관리 프로그램(`docs/public/app/`)은 Supabase 프로젝트 **johap-test**를 씁니다. 그 데이터베이스 구조는 이 레포에 없어서, 바꿀 내용을 SQL 파일로만 둡니다. 질문 기능용 `supabase/functions`·`supabase/migrations`와는 다른 프로젝트입니다.

| 파일 | 내용 | 상태 |
|---|---|---|
| `20261220_주택조합_유형.sql` | 사업 유형에 주택조합·리모델링주택조합 추가, 주택조합 계정 9개, 조합 개설·표준 계정표 맞추기에서 자동으로 넣기 | 2026-12-21 적용 |
| `20261221_가로주택_유형.sql` | 사업 유형에 가로주택정비사업 추가, 가로주택 계정 4개(매도청구·현금청산 공탁금, 개발부담금, 임대주택 매각수입 부속토지, 조합설립 전 미추인비용), 동의율 기본값 3개(75%·66.67%·50%, 설정에서 바꿈), 동의율 계산(토지등소유자·토지면적·공동주택 동별 과반수·공동주택 외 건축물) | 2026-12-21 적용. 적용 전 로컬 PostgreSQL 16 시험, 적용 뒤 되돌리는 시험으로 계정 4개·기본값 3개 확인 |
| `20261221_리모델링_계정.sql` | 리모델링 계정 6개(공사원가 증축·개수·공통분, 안전진단·안전성 검토비, 매도청구 주택, 세대별 취득세 미지급금), 통장 적요 규칙 3개, 리모델링 유형일 때만 넣음. init_union·refresh_chart·set_project_type은 가로주택 SQL 정의에 리모델링 줄만 더함 | 승인 대기. 로컬 PostgreSQL 16에서 주택조합 → 가로주택 → 리모델링 순서로 적용 시험(계정 6개·규칙 3개가 한 번씩만, 가로주택 조합에는 안 들어감) |
| `20261221_도시개발_유형.sql` | 사업 유형에 도시개발조합(환지방식) 추가, 도시개발 계정 12개(체비지 재고·매각 미수금·선수금·매각수입·매각원가, 청산금 선급금, 조합원 부과금 미수금·수입, 개발부담금, 부지조성·기반시설 공사비, 미지급 부담금, 무상귀속 자산수증이익), 동의율 기본값 2개(토지면적 3분의 2, 소유자 총수 2분의 1), 동의율 계산, 새 표 4개(환지 기본 정보·환지 대장·체비지 대장·청산금 회차, 행 보안 정책 포함) | **아직 적용 안 함(승인 대기)**. 로컬 PostgreSQL 16에서 가로주택 SQL 뒤에 적용·두 번 적용 시험, 가짜 조합 30필지로 동의율·다른 조합 차단·계정표 맞추기 뒤 꼬리표 유지 확인 |

순서: ① SQL을 johap-test에 적용 → ② 화면 브랜치를 main에 합치기. 거꾸로 하면 주택조합을 고를 때 "허용되지 않는 사업 유형" 오류가 납니다.

추가분담금 기능과 기존 계정은 바꾸지 않습니다.

가로주택 SQL은 주택조합 SQL과 어느 순서로 적용해도 됩니다. 사업 유형 목록에 다섯 가지를 모두 넣고, 주택조합 계정 함수는 있을 때만 부릅니다. 재건축·재개발 동의율 계산은 지금 함수 그대로 옮겼습니다.

## 리모델링 계산 화면(2026-12-21)

- 화면: `docs/public/app/remodel.html`, 계산: `docs/public/app/remodel-calc.js`. 데이터베이스를 쓰지 않아 SQL 적용 전에도 씁니다. 조합 프로그램의 동의율 화면(리모델링주택조합 선택 시)에서 이 화면으로 가는 링크만 걸었습니다.
- 시험: `node supabase/johap-app/remodel-calc.test.mjs` (11개, 책 계산사례 숫자와 맞춤).
- 추가분담금 기능은 건드리지 않았습니다.

도시개발 SQL도 순서는 같습니다. ① `20261221_도시개발_유형.sql`을 johap-test에 적용 → ② 도시개발 화면이 든 브랜치를 main에 합치기. 거꾸로 하면 도시개발을 고를 때 "허용되지 않는 사업 유형" 오류가 나고, "환지·체비지·청산금" 화면이 표를 찾지 못합니다. 이 SQL은 가로주택·주택조합 SQL을 적용한 지금 함수(init_union·refresh_chart·set_project_type·consent_status)를 그대로 옮기고 도시개발 줄만 더했습니다. 계정 번호(142~145·158·159·274·275·408·409·454·907)는 표준·주택조합·가로주택·리모델링(140·141·160~162·273) 번호와 겹치지 않습니다.

2026-12-24 johap-test와 다시 대조했습니다. 그사이 app_v27~v43과 remodel_accounts가 적용돼 init_union·refresh_chart·set_project_type이 바뀌었고(전표가 있으면 유형을 못 바꾸는 막음, 리모델링 줄 등), 사업 유형 틀 type_profile이 새로 생겼습니다. 도시개발 SQL은 그날 정의를 그대로 옮기고 도시개발 줄만 더했습니다(도시개발 줄을 뺀 본문이 johap-test의 본문과 md5까지 같음). 리모델링이 141을 쓰게 되어 도시개발 청산금 선급금은 145로 옮겼습니다.

적용 직전 대조 쿼리(값이 바뀌었으면 SQL을 다시 맞춘 뒤 적용):
```
select proname, md5(prosrc) from pg_proc where pronamespace='public'::regnamespace
 and proname in ('init_union','refresh_chart','set_project_type','type_profile','consent_status') order by 1;
-- 2026-12-24 값: consent_status 11e2909f…, init_union 248b902d…, refresh_chart fa0b73d2…, set_project_type 6c60ce1e…, type_profile cdf72345…
```

참고(가로주택 SQL): 가로주택 계정 중 `197 개발부담금`은 표준 계정 `197 앞 단계 승계 사업비`와 번호가 같아서, 표준 계정이 이미 있는 조합에는 들어가지 않습니다(on conflict do nothing). 도시개발은 개발부담금을 `158`에 두었습니다. 가로주택 쪽 번호는 바꾸지 않았습니다.

시험(도시개발):
```
# 로컬 PostgreSQL 16에 빈 데이터베이스를 만든 뒤
psql -d <db> -f supabase/johap-app/시험/urban_stub.sql
psql -d <db> -f supabase/johap-app/20261221_가로주택_유형.sql
psql -d <db> -f supabase/johap-app/20261221_도시개발_유형.sql
psql -d <db> -f supabase/johap-app/20261221_리모델링_계정.sql   # 순서를 바꿔도 됨(리모델링 시험에는 posting_rules 표가 더 필요)
psql -d <db> -f supabase/johap-app/시험/urban_test.sql    # ERROR 두 줄(다른 조합 회차 차단, seed 직접 호출 차단)은 막혀야 맞는 것
node supabase/johap-app/시험/urban_calc_test.mjs           # 계산식 24개(이북 6장 계산사례 포함)와 화면 5개
```
