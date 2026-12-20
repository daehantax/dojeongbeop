# 질문 기능 (4단계, 시험판)

직원이 실무 중 궁금한 것을 물으면, **책 내용만 근거로** 답하고 문장마다 어느 장·절에서 왔는지 링크를 붙입니다.

## 어떻게 돌아가나

```
질문 화면(docs/public/ask/index.html, GitHub Pages)
   │  회사 메일 로그인(Supabase Auth, 미리 등록한 직원만)
   ▼
중간 서버: Supabase Edge Function `ask` (supabase/functions/ask/index.ts)
   1. 로그인 확인: 허용 도메인(taxdh.net) 메일만
   2. 하루 질문 수 확인(기본 30개, ask_log 표)
   3. 책 색인(book_index.json, 조각 1,019개)에서 관련 조각 8개 찾기 — 두 글자 조각 + 조문·사건번호 가중
   4. Claude(claude-opus-5-5)에게 조각만 문서로 주고 답하게 함. 인용 기능으로 문장별 출처를 받음
   5. 답 + 출처 링크 돌려주기, 질문·답 기록
```

- **API 키는 화면 코드에 없습니다.** Claude API 키는 Supabase Secrets에만 둡니다. GitHub Pages에는 Supabase 공개 키(anon)만 들어갑니다. 공개 키만으로는 기록 표를 읽을 수 없습니다(RLS, 정책 없음).
- **답의 규칙(시스템 지시):** 조각에 없는 번호·날짜·세율은 쓰지 않음, 근거가 없으면 없다고 먼저 말함, 1단계 대조에서 '고칠 것'·'못 찾음'으로 나온 예규를 쓰면 그 사실을 밝힘, 공포 전 개정은 확정처럼 쓰지 않음, 끝에 원문 확인 안내.
- 책 본문을 고친 뒤에는 `python engine/build_index.py --dist docs/.vitepress/dist`(사이트를 먼저 빌드)로 색인을 다시 만들고 함수를 다시 배포합니다.

## 켜려면 (모두 석제 세무사님 승인이 필요한 일)

1. Claude API 키 발급(Claude Console). 비용이 듭니다.
2. Supabase 프로젝트 고르기(D허브 프로젝트에 붙일지, 새로 만들지).
3. `supabase/migrations/20261220000000_ask_log.sql` 적용(기록 표).
4. Secrets 등록: `ANTHROPIC_API_KEY`, `ALLOWED_EMAIL_DOMAINS=taxdh.net`, `DAILY_LIMIT`, `ALLOWED_ORIGIN=https://daehantax.github.io`.
5. 함수 배포: `supabase functions deploy ask`.
6. Supabase Auth: 이메일 로그인 켜고, **아무나 가입하지 못하게** 하고(Disable signups), 쓸 직원만 초대.
7. `docs/public/ask/index.html`의 `SUPABASE_URL`, `SUPABASE_ANON_KEY`를 채우고 main에 반영 → `https://daehantax.github.io/dojeongbeop/ask/`. 메뉴에는 아직 넣지 않았습니다.

## 비용 (추정)

질문 하나에 입력 약 5천~7천 토큰, 출력(생각 포함) 약 2천~3천 토큰으로 보면, Claude Opus 5.5 요금(입력 100만 토큰당 4달러, 출력 20달러) 기준 **질문당 약 0.05~0.09달러**입니다. 첫 시험 때 `ask_log`의 토큰 수로 실제 값을 확인합니다. 하루 질문 수 제한으로 상한을 둡니다.

## 시험

```bash
node --experimental-strip-types supabase/functions/ask/test/retrieve.test.ts   # 찾기 품질: 실무 질문 15개
```

- 실무 질문 15개 모두 맞는 장·절이 상위 5개 안에 들어왔습니다(2026-12-20).
- `deno check`로 함수 코드의 형식 검사를 통과했습니다.
- Claude API 키가 없어 실제 답은 아직 만들어 보지 못했습니다. 켠 뒤 같은 질문 15개로 답을 받아 세무사가 맞는지 봅니다.

## 한계

- 책에 없는 내용(새 예규 등)은 답하지 않습니다. 새 자료는 3단계 엔진이 알려 주면 책에 반영한 뒤 색인을 다시 만듭니다.
- 찾기는 낱말 기반이라, 책과 전혀 다른 말로 물으면 놓칠 수 있습니다. 놓치는 질문이 쌓이면 시험 질문에 넣고 고칩니다.

## 재개발 트랙(2026-12-20 추가)

- `engine/build_index.py`가 조각마다 `track`(재건축·재개발·공통)을 붙입니다. docs/stages는 재건축, docs/redev는 재개발입니다.
- 질문 화면에 "사업 유형"(질문 글로 짐작·재건축·재개발)을 골라 보낼 수 있습니다. 고르지 않으면 질문 글의 낱말(재개발·세입자·주거이전비·매도청구 등)로 짐작합니다.
- 고른 유형과 다른 트랙 조각은 점수를 0.6배로 낮춥니다. 공통 조각은 그대로입니다. 답변 근거 목록에 [재건축]·[재개발] 표시가 붙습니다.
- 시험: 재건축 15문항 15/15, 재개발 8문항 8/8 (`node --experimental-strip-types supabase/functions/ask/test/retrieve.test.ts`).
- 켜는 방법(API 키·Supabase·배포)은 위 내용과 같고, 아직 켜지 않았습니다.

## 도시개발 트랙(2026-12-21 추가)

- `engine/build_index.py`가 docs/urban 조각에 `track: 도시개발`을 붙입니다. 조각 1,825개(도시개발 632개), 색인 약 4.1MB.
- 빌드 없이 다시 만들 때는 `python3 -I engine/build_index.py --keep <이전 book_index.json>`으로 돌립니다. 이전 색인에 있던 조각(같은 쪽·줄·소제목)은 빌드한 화면 기준 앵커를 그대로 씁니다. 이번에 재건축·재개발 조각 1,193개의 링크는 하나도 바뀌지 않았습니다. 도시개발 조각의 앵커는 VitePress 방식을 흉내 낸 것이라, 사이트를 빌드한 뒤 `--dist`로 한 번 더 만들면 정확해집니다.
- 질문 화면의 사업 유형에 "도시개발"을 더했습니다. 고르지 않으면 질문 글의 낱말(도시개발·환지·체비지·감보율·토지부담률·개발부담금·입체환지 등)로 짐작하고, 두 유형 이상이 섞이면 정하지 않습니다.
- 답변 지침에 "도시개발은 조합원이 땅을 넘기지 않고 정비조합 특례·관리처분계획·입주권이 없으므로, 정비사업 조각으로 도시개발 질문에 답하지 않는다"를 더했습니다.
- 시험: 재건축 15/15, 재개발 8/8, 도시개발 10/10.
- 배포는 재건축·재개발과 같은 Edge Function 하나로 합니다. 새로 필요한 키나 설정은 없습니다.
