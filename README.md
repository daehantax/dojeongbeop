# 도정법 회계·세무

정비사업조합 실무자를 위한 단계별 회계·세무 가이드 (VitePress).

## 구성

- `docs/guide/` 이 책 보는 법, 조합 세무 한눈에
- `docs/practice/` 단계별 실무 8장 (추진위 → 청산)
- `docs/tax/` 세목별 정리 (법인세, 부가세, 취득세·재산세, 원천세, 조합원 양도세)
- `docs/accounting/` 회계처리 기준과 분개
- `docs/issues/` 자주 생기는 쟁점 문답
- `docs/articles/` 조문 해설 (제38조, 제74조)
- `docs/review/` 검수 결과와 확인 필요 목록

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
