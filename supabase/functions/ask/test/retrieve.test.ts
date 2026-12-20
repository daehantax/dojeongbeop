// 찾기 품질 시험: node --experimental-strip-types supabase/functions/ask/test/retrieve.test.ts
import { readFileSync } from "node:fs";
import { Index, tokens, toDocuments, detectTrack } from "../retrieve.ts";

const idx = JSON.parse(readFileSync(new URL("../book_index.json", import.meta.url), "utf-8"));
const index = new Index(idx.chunks);

// [질문, 맞는 조각 파일 일부, 맞는 소제목 일부]
const cases: [string, string, string][] = [
  ["조합원 토지 현물출자 취득시기는 언제인가요?", "", "취득"],
  ["공사비 검증 요청 기준 비율이 몇 퍼센트인가요", "04-", "공사비"],
  ["분양신청 통지 기한이 며칠이죠", "06-", "분양신청"],
  ["청산금 양도시기", "13-", "청산금"],
  ["이주비 이자를 조합이 대신 내면 배당소득인가요", "08-", "이주비"],
  ["해산 잔여재산 분배 의제배당 원천징수", "14-", "잔여재산"],
  ["재건축부담금 1세대 1주택 감경", "13-", "재건축부담금"],
  ["일반분양 수익 진행기준 작업진행률 계산", "", "진행"],
  ["85㎡ 초과 일반분양 부가세 토지분 면세", "09-", "부가"],
  ["대체주택 비과세 요건 사업시행인가일 이후 취득", "", "대체주택"],
  ["조심2021부2860", "", ""],
  ["재산세제과-1024 적용 시기", "", ""],
  ["추진위원회 사업자등록 고유번호 매입세액", "02-", ""],
  ["매도청구 현금청산 지연이자 기타소득", "", ""],
  ["이전고시 후 일반분양분 토지 취득세", "12-", "취득세"],
];

let ok = 0;
for (const [q, f, s] of cases) {
  const hits = index.search(q, 6);
  const good = hits.slice(0, 5).some((h) => h.chunk.file.includes(f) && h.chunk.section.includes(s));
  if (good) ok++;
  console.log(`${good ? "OK " : "--  "} ${q}`);
  for (const h of hits.slice(0, 3)) console.log(`      ${h.score.toFixed(1)}  ${h.chunk.page.slice(0, 18)} | ${h.chunk.section.slice(0, 50)}`);
}
console.log(`\n상위 5개 안에 맞는 조각: ${ok}/${cases.length}`);

// 재개발 질문: [질문, 고른 사업 유형, 맞는 파일 일부 목록]
const redev: [string, "" | "재개발" | "재건축", string[]][] = [
  ["재개발 세입자 주거이전비 원천징수", "", ["redev/05-", "redev/08-"]],
  ["재개발 조합원 취득세 감면 60㎡ 이하", "", ["redev/11-", "redev/12-"]],
  ["현금청산자 공익사업 양도세 감면 10%", "재개발", ["redev/13-"]],
  ["정비기반시설 무상양도 취득세", "", ["redev/05-", "redev/12-"]],
  ["재개발 임대주택 인수가격", "", ["redev/05-", "redev/07-", "redev/09-"]],
  ["조합원 이사비 배당소득 원천징수", "재개발", ["redev/08-"]],
  ["영업손실보상 사업소득", "", ["redev/05-", "redev/08-"]],
  ["재개발 조합설립 동의율 토지등소유자 4분의 3", "", ["redev/03-"]],
];
let rok = 0;
for (const [q, t, files] of redev) {
  const hits = index.search(q, 6, t);
  const good = hits.slice(0, 5).some((h) => files.some((f) => h.chunk.file.includes(f)));
  if (good) rok++;
  console.log(`${good ? "OK " : "--  "} [${t || "짐작:" + (detectTrack(q) || "없음")}] ${q}`);
  for (const h of hits.slice(0, 3)) console.log(`      ${h.score.toFixed(1)}  ${h.chunk.file.replace("docs/", "").slice(0, 26)} | ${h.chunk.section.slice(0, 40)}`);
}
console.log(`\n재개발 질문 상위 5개 안에 맞는 조각: ${rok}/${redev.length}`);
// 도시개발 질문: [질문, 고른 사업 유형, 맞는 파일 일부 목록]
const urban: [string, "" | "재개발" | "재건축" | "도시개발", string[]][] = [
  ["도시개발조합 체비지 매각 수익 법인세 수익사업", "", ["urban/09-", "urban/03-"]],
  ["감환지 청산금 양도시기", "", ["urban/13-", "urban/07-"]],
  ["증환지 청산금 수익사업 2021.6.4.", "도시개발", ["urban/13-", "urban/07-"]],
  ["환지예정지 지정 후 8년 자경 감면", "", ["urban/08-"]],
  ["체비지 취득세 비례산식 75% 경감", "", ["urban/12-"]],
  ["조합원 환지 취득세 초과 면적", "도시개발", ["urban/12-", "urban/13-"]],
  ["도시개발조합 설립 동의 토지면적 3분의 2", "", ["urban/03-", "urban/02-"]],
  ["토지부담률 감보율 평가식", "", ["urban/06-"]],
  ["개발부담금 조합 해산 뒤 조합원 납부", "", ["urban/10-"]],
  ["입체환지 분양권 주택 수", "", ["urban/참고B"]],
];
let uok = 0;
for (const [q, t, files] of urban) {
  const hits = index.search(q, 6, t);
  const good = hits.slice(0, 5).some((h) => files.some((f) => h.chunk.file.includes(f)));
  if (good) uok++;
  console.log(`${good ? "OK " : "--  "} [${t || "짐작:" + (detectTrack(q) || "없음")}] ${q}`);
  for (const h of hits.slice(0, 3)) console.log(`      ${h.score.toFixed(1)}  ${h.chunk.file.replace("docs/", "").slice(0, 26)} | ${h.chunk.section.slice(0, 40)}`);
}
console.log(`\n도시개발 질문 상위 5개 안에 맞는 조각: ${uok}/${urban.length}`);
if (detectTrack("환지예정지 재산세") !== "도시개발" || detectTrack("재개발 환지 의제") !== "") throw new Error("detectTrack 도시개발 실패");

if (detectTrack("재건축부담금 감경") !== "재건축" || detectTrack("세입자 주거이전비") !== "재개발" || detectTrack("청산금 양도시기") !== "") throw new Error("detectTrack 실패");

// 기본 동작
const t = tokens("도시정비법 제29조의2 공사비");
if (!t.includes("#제29조의2") || !t.includes("공사")) throw new Error("tokens 실패");
const docs = toDocuments(index.search("재산세제과-1024", 2));
if (!docs[0].citations.enabled || !docs[0].context.startsWith("https://")) throw new Error("문서 블록 실패");
if (ok < cases.length - 1) { console.error("찾기 품질이 기준(14/15)보다 낮음"); process.exit(1); }
if (rok < redev.length - 1) { console.error("재개발 찾기 품질이 기준(7/8)보다 낮음"); process.exit(1); }
if (uok < urban.length - 1) { console.error("도시개발 찾기 품질이 기준(9/10)보다 낮음"); process.exit(1); }
