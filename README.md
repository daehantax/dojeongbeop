# 도정법 회계·세무

정비사업조합 실무자를 위한 단계별 회계·세무 가이드 (VitePress).

## 구성 (5판)

5판(2026-12-20)은 4판의 확인 필요 상자와 예규·판례 표를 원문과 대조해 틀린 곳을 본문에 고친 판입니다. 바뀐 내용은 `docs/review/검수-결과.md` 맨 위에 있습니다.

4판(2026-12-18)은 3판 내용을 그대로 두고, 말투를 「찾기쉬운 생활법령정보」식 `~합니다` 체로, 화면을 국세청 「주택과 세금」 책자처럼 바꿨습니다(`docs/.vitepress/theme/`, `docs/.vitepress/book-style.mjs`).


- `docs/guide/` 이 책을 보는 법, 사업 전체 한눈에
- `docs/redev/` 재개발 트랙(초안, 2026-12-20). 재건축과 같은 내용은 `docs/stages/` 장으로 이어 주고, 재개발에서 달라지는 내용만 14장으로 씀
- `docs/garo/` 가로주택정비사업 트랙(초안, 2026-12-20). 소규모주택정비법 사업. 재건축과 같은 내용은 `docs/stages/` 장으로 이어 주고, 가로주택에서 달라지는 내용만 14장으로 씀. 근거는 `research/2026-12-20-가로주택-자료대조/`
- `docs/stages/` 사업 단계 14장 (정비구역 지정 → 해산·청산). 장마다 실무 → 회계 → 조합 세금 → 조합원 세금 → 예규·판례 → 쟁점 문답 → 체크리스트
- `docs/accounting/` 회계처리 기준(확정 규칙 10개)과 분개 모음
- `docs/issues/` 단계를 넘나드는 핵심 쟁점
- `docs/reference/` 예규·판례 모음, 용어 풀이
- `docs/articles/` 조문 해설 (제38조, 제74조)
- `docs/review/` 검수 결과와 확인 필요 목록
- `_guide/집필-가이드.md` 집필 규칙

## 로컬에서 보기

```bash
npm install
npm run dev
```

## 배포

`main`에 올라가면 GitHub Actions가 GitHub Pages로 배포합니다(저장소 설정에서 Pages 소스를 GitHub Actions로 지정해야 함).

## 쓰는 규칙

- 페이지 머리말(frontmatter)에 `title`, `stage`, `taxes`, `order`를 적으면 세목별·단계별 색인에 자동으로 들어갑니다.
- 원문 대조 전 내용은 `::: warning 확인 필요` 상자로 표시하고 `docs/review/검수-결과.md` 목록에 추가합니다.
