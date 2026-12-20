// 리모델링 계산 시험: node supabase/johap-app/remodel-calc.test.mjs (레포 맨 위 폴더에서)
// 숫자는 docs/remodel 책 계산사례와 맞춰 봅니다.
import assert from "node:assert/strict";
import * as R from "../../docs/public/app/remodel-calc.js";

let n = 0;
const t = (name, f) => { f(); n++; console.log("OK ", name); };

t("허가 동의율: 2026년 신청 75%, 2027.1.1. 이후 70%", () => {
  assert.equal(R.permitRate("2026-12-31"), 0.75);
  assert.equal(R.permitRate("2027-01-01"), 0.70);
});

t("설립 결의: 2/3과 각 동 과반수(같은 수는 과반수 아님)", () => {
  const u = [];
  for (let i = 0; i < 6; i++) u.push({ dong: "101동", ho: String(i), owner: "", before: 84, after: 109, consent_set: i < 3, consent_permit: false, sale: false });
  for (let i = 0; i < 6; i++) u.push({ dong: "102동", ho: String(i), owner: "", before: 84, after: 109, consent_set: true, consent_permit: false, sale: false });
  const r = R.consentCheck(u, { kind: "설립" });
  assert.equal(r.total.ownersYes, 9); assert.equal(r.total.ownerShort, 0); // 9/12 = 75% ≥ 2/3
  const d101 = r.dongs.find((d) => d.dong === "101동");
  assert.equal(d101.ok, false); assert.equal(d101.ownerShort, 1); // 3/6은 과반수 아님 → 1세대 더
  assert.equal(d101.areaShortUnits, 1);
  assert.equal(r.ok, false);
});

t("허가 동의: 각 동 50%는 절반이면 통과, 단지 75% 모자라면 부족 세대 표시", () => {
  const u = [];
  for (let i = 0; i < 4; i++) u.push({ dong: "101동", ho: String(i), owner: "", before: 59, after: 79, consent_set: true, consent_permit: i < 2, sale: false });
  for (let i = 0; i < 4; i++) u.push({ dong: "102동", ho: String(i), owner: "", before: 59, after: 79, consent_set: true, consent_permit: i < 4, sale: false });
  const r = R.consentCheck(u, { kind: "허가", applyDate: "2026-12-01" });
  assert.equal(r.dongs.every((d) => d.ok), true); // 2/4 = 50%
  assert.equal(r.total.ownerShort, 0); // 6/8 = 75%
  const r2 = R.consentCheck(u.map((x, i) => ({ ...x, consent_permit: i === 0 || i >= 4 })), { kind: "허가", applyDate: "2027-03-01" });
  assert.equal(r2.rate, 0.70);
  assert.equal(r2.total.ownerShort, 1); // 5/8 → 70%는 5.6 → 6명 필요
});

t("같은 소유자가 여러 세대면 한 사람으로 셈", () => {
  const u = [
    { dong: "101동", ho: "1", owner: "갑", before: 84, after: 109, consent_set: true, sale: false },
    { dong: "101동", ho: "2", owner: "갑", before: 84, after: 109, consent_set: true, sale: false },
    { dong: "101동", ho: "3", owner: "을", before: 84, after: 109, consent_set: false, sale: false },
  ];
  const r = R.consentCheck(u, { kind: "설립" });
  assert.equal(r.total.owners, 2); assert.equal(r.total.ownersYes, 1);
});

t("증축 한도: 84㎡는 40%(117.6㎡), 85㎡는 30%(110.5㎡) — 1장 Q1-3", () => {
  const p = R.rightsPlan([
    { dong: "1", ho: "1", before: 84, after: 117.6 }, { dong: "1", ho: "2", before: 85, after: 110.6 },
  ]);
  assert.equal(p.rows[0].over, false); assert.equal(p.rows[1].over, true);
});

t("세대수 증가 15%: 300세대면 45세대까지", () => {
  const s = R.sampleRoster();
  const extra = Array.from({ length: 46 }, (_, i) => ({ dong: "신축", ho: String(i), before: 0, after: 59, sale: true }));
  assert.equal(R.rightsPlan([...s, ...extra.slice(0, 45)]).countOk, true);
  assert.equal(R.rightsPlan([...s, ...extra]).capCount, 45);
  assert.equal(R.rightsPlan([...s, ...extra]).countOk, false);
});

t("분담금 면적 비례: 750억 ÷ 29,760㎡, A(109㎡) 약 2억 7,468만원 — 7장 3-1", () => {
  const p = R.rightsPlan(R.sampleRoster(), { cost: 1000e8, saleIncome: 250e8 });
  assert.equal(p.share, 750e8);
  assert.equal(p.rows.reduce((s, r) => s + r.charge, 0), 750e8); // 합계가 맞음
  const a = p.rows.find((r) => r.before === 84);
  assert.ok(Math.abs(a.charge - 274_697_581) < 2, String(a.charge)); // 109 × 750억 / 29,760
});

t("공통비 배부: 150억을 6,000:24,000으로 → 증축 30억, 개수 120억 — 11장 3-2", () => {
  const c = R.allocateCost({ ext: 300e8, rep: 450e8, common: 150e8, baseArea: 24000, incArea: 6000 });
  assert.equal(c.toExt, 30e8); assert.equal(c.toRep, 120e8);
  assert.equal(c.extTotal, 330e8); assert.equal(c.repTotal, 570e8);
});

t("취득세: A(84→109㎡) 434만 5,000 + 438만 9,000 = 873만 4,000원 — 12장", () => {
  const r = R.acqTax([{ dong: "1", ho: "A", before: 84, after: 109 }, { dong: "1", ho: "B", before: 59, after: 79 }],
    { extTotal: 330e8, repTotal: 570e8, baseArea: 24000, incArea: 6000 });
  const a = r.rows[0];
  assert.equal(a.extBase, 137_500_000); assert.equal(a.extTax, 4_345_000);
  assert.equal(a.repBase, 199_500_000); assert.equal(a.repTax, 4_389_000);
  assert.equal(a.total, 8_734_000);
  assert.equal(r.rows[1].extRate, 2.96); assert.equal(r.rows[1].repRate, 2.0); // 79㎡는 국민주택규모
});

t("부가세 면세: 59→79 면세, 84→109 면세(130%), 101→131 과세 — 5장", () => {
  const v = R.vatJudge([
    { before: 59, after: 79 }, { before: 84, after: 109 }, { before: 84, after: 110 }, { before: 101, after: 131 },
    { before: 0, after: 84, sale: true }, { before: 0, after: 101, sale: true },
  ]);
  assert.deepEqual(v.rows.map((r) => r.exempt), [true, true, false, false, true, false]);
  const rural = R.vatJudge([{ before: 95, after: 120 }], { rural: true });
  assert.equal(rural.rows[0].exempt, true); // 100㎡ 이하, 95×1.3=123.5 이내
});

t("명부 붙여넣기 읽기와 되돌리기", () => {
  const txt = "동\t호\t소유자\t전\t후\t설립\t허가\t분양\n101동\t101호\t홍길동\t84\t109\tO\t\t\n신축\t1501호\t\t0\t84\t\t\tO";
  const u = R.parseRoster(txt);
  assert.equal(u.length, 2); assert.equal(u[0].consent_set, true); assert.equal(u[0].consent_permit, false); assert.equal(u[1].sale, true);
  assert.equal(R.parseRoster(R.rosterToText(u)).length, 2);
  assert.deepEqual(R.sellDemandCandidates(u).map((x) => x.ho), ["101호"]);
});

console.log(`\n리모델링 계산 시험 ${n}개 통과`);
