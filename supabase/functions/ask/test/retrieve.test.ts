// 찾기 품질 시험: node --experimental-strip-types supabase/functions/ask/test/retrieve.test.ts
import { readFileSync } from "node:fs";
import { Index, tokens, toDocuments } from "../retrieve.ts";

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

// 기본 동작
const t = tokens("도시정비법 제29조의2 공사비");
if (!t.includes("#제29조의2") || !t.includes("공사")) throw new Error("tokens 실패");
const docs = toDocuments(index.search("재산세제과-1024", 2));
if (!docs[0].citations.enabled || !docs[0].context.startsWith("https://")) throw new Error("문서 블록 실패");
if (ok < cases.length - 1) { console.error("찾기 품질이 기준(14/15)보다 낮음"); process.exit(1); }
