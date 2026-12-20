// 리모델링주택조합 계산 모음 (데이터베이스 없이 브라우저에서 계산)
// 화면: docs/public/app/remodel.html   시험: node docs/public/app/remodel-calc.test.mjs
// 근거 장: docs/remodel/ 3·5·7·8·10·11·12장. 숫자 기준은 모두 "기본값"이라 화면에서 바꿀 수 있습니다.
// 추가분담금 계산은 여기 없습니다(조합 프로그램의 추가분담금 화면을 그대로 씁니다).

// ---------- 공통 ----------
export const won = (n) => Math.round(Number(n) || 0);
export const num = (v) => {
  const s = String(v ?? "").replace(/[,\s원㎡%]/g, "");
  const x = Number(s);
  return Number.isFinite(x) ? x : 0;
};
const yes = (v) => /^(y|yes|o|○|동의|1|true|예|찬성)$/i.test(String(v ?? "").trim());

// 명부 한 줄: { dong, ho, owner, before, after, consent_set, consent_permit, sale }
// before/after = 리모델링 전후 주거전용면적(㎡). sale = 일반분양 세대(조합원 아님)이면 true.
export function parseRoster(text) {
  const rows = String(text || "").split(/\r?\n/).map((l) => l.split(/\t|,/).map((c) => c.trim())).filter((r) => r.some((c) => c));
  if (!rows.length) return [];
  const head = rows[0].join("|");
  const hasHead = /동|호|면적|소유/.test(head);
  const body = hasHead ? rows.slice(1) : rows;
  return body.map((r) => ({
    dong: r[0] || "", ho: r[1] || "", owner: r[2] || "",
    before: num(r[3]), after: num(r[4]),
    consent_set: yes(r[5]), consent_permit: yes(r[6]), sale: yes(r[7]),
  })).filter((u) => u.dong || u.ho);
}

export function rosterToText(units) {
  const h = "동\t호\t소유자\t전 전용면적\t후 전용면적\t설립 결의 동의\t허가 동의\t일반분양";
  return [h, ...units.map((u) => [u.dong, u.ho, u.owner, u.before, u.after, u.consent_set ? "O" : "", u.consent_permit ? "O" : "", u.sale ? "O" : ""].join("\t"))].join("\n");
}

// 보기 자료: ○○아파트 300세대(책 계산사례와 같은 구성), 3개 동
export function sampleRoster() {
  const out = [];
  const plan = [[59, 79, 120], [84, 109, 150], [101, 131, 30]];
  let i = 0;
  for (const [b, a, n] of plan) {
    for (let k = 0; k < n; k++, i++) {
      const dong = `${101 + (i % 3)}동`;
      const ho = `${Math.floor(i / 12) + 1}${String((i % 4) + 1).padStart(2, "0")}호-${i + 1}`;
      out.push({ dong, ho, owner: `조합원${i + 1}`, before: b, after: a, consent_set: i % 10 !== 0, consent_permit: i % 5 !== 0, sale: false });
    }
  }
  return out;
}

// ---------- 화면 1. 결의·허가 동의율 ----------
// 설립 결의(주택법 제11조 제3항): 단지 전체 = 구분소유자·의결권 각 2/3 이상 + 각 동 구분소유자·의결권 각 과반수
//                                   동 리모델링 = 그 동 구분소유자·의결권 각 2/3 이상
// 허가 동의(시행령 제75조, 별표 4): 단지 전체 = 각 75% + 각 동 각 50%, 동 리모델링 = 각 75%
//   2027.1.1. 이후 허가 신청분은 75% → 70% (2026.11.17. 국무회의 의결, 공포 확인 필요). 각 동 50%는 그대로.
// 의결권은 기본값으로 전유면적 비율(집합건물법 원칙, 규약으로 달리 정할 수 있음).
// 구분소유자 수는 소유자 이름이 같으면 한 사람으로 셉니다(이름이 비면 세대마다 한 사람).
export function permitRate(applyDate) {
  return String(applyDate || "") >= "2027-01-01" ? 0.70 : 0.75;
}

function tally(units, flag) {
  const owners = new Map(); // 소유자 → 동의 여부(한 세대라도 동의하지 않으면 미동의로 봄: 보수적 기본값)
  let area = 0, areaYes = 0;
  units.forEach((u, i) => {
    const key = u.owner ? `o:${u.owner}` : `u:${u.dong}/${u.ho}/${i}`;
    const prev = owners.get(key);
    owners.set(key, prev === undefined ? !!u[flag] : prev && !!u[flag]);
    area += u.before; if (u[flag]) areaYes += u.before;
  });
  const n = owners.size; const y = [...owners.values()].filter(Boolean).length;
  return { owners: n, ownersYes: y, area, areaYes };
}

// 필요한 사람 수: 비율 이상(≥) 또는 과반수(>) 기준
function need(total, yes, rate, strict) {
  const req = strict ? Math.floor(total * rate) + 1 : Math.ceil(total * rate - 1e-9);
  return { req, short: Math.max(0, req - yes) };
}
// 의결권(면적) 부족분을 채우려면 동의하지 않은 세대 중 큰 세대부터 몇 세대가 더 필요한지
function unitsForArea(units, flag, areaShort) {
  if (areaShort <= 1e-9) return 0;
  const rest = units.filter((u) => !u[flag]).map((u) => u.before).sort((a, b) => b - a);
  let s = 0, k = 0;
  for (const a of rest) { if (s >= areaShort - 1e-9) break; s += a; k++; }
  return s >= areaShort - 1e-9 ? k : null; // null = 전부 받아도 모자람
}

export function consentCheck(allUnits, { kind = "설립", scope = "단지", dong = "", applyDate = "" } = {}) {
  const members = allUnits.filter((u) => !u.sale);
  const units = scope === "동" ? members.filter((u) => u.dong === dong) : members;
  const flag = kind === "허가" ? "consent_permit" : "consent_set";
  const allRate = kind === "허가" ? permitRate(applyDate) : 2 / 3;
  const dongRule = scope === "동" ? null : kind === "허가" ? { rate: 0.5, strict: false, label: "각 동 50% 이상" } : { rate: 0.5, strict: true, label: "각 동 과반수" };

  const t = tally(units, flag);
  const o = need(t.owners, t.ownersYes, allRate, false);
  const areaReq = t.area * allRate;
  const areaShort = Math.max(0, areaReq - t.areaYes);
  const total = {
    label: scope === "동" ? `${dong} 전체` : "단지 전체", rate: allRate,
    owners: t.owners, ownersYes: t.ownersYes, ownerPct: t.owners ? t.ownersYes / t.owners : 0, ownerShort: o.short,
    area: t.area, areaYes: t.areaYes, areaPct: t.area ? t.areaYes / t.area : 0, areaShortUnits: unitsForArea(units, flag, areaShort),
  };
  total.ok = total.ownerShort === 0 && areaShort <= 1e-9;

  const dongs = [];
  if (dongRule) {
    const names = [...new Set(units.map((u) => u.dong))].sort();
    for (const d of names) {
      const du = units.filter((u) => u.dong === d);
      const dt = tally(du, flag);
      const dn = need(dt.owners, dt.ownersYes, dongRule.rate, dongRule.strict);
      // 의결권 과반수: 면적이 절반을 넘어야 함 / 50% 이상: 절반 이상
      const areaOk = dongRule.strict ? dt.areaYes > dt.area / 2 + 1e-9 : dt.areaYes >= dt.area / 2 - 1e-9;
      const aShort = areaOk ? 0 : dt.area / 2 - dt.areaYes + (dongRule.strict ? 1e-6 : 0);
      const row = {
        dong: d, owners: dt.owners, ownersYes: dt.ownersYes, ownerPct: dt.owners ? dt.ownersYes / dt.owners : 0, ownerShort: dn.short,
        area: dt.area, areaYes: dt.areaYes, areaPct: dt.area ? dt.areaYes / dt.area : 0, areaShortUnits: areaOk ? 0 : unitsForArea(du, flag, aShort),
      };
      row.ok = row.ownerShort === 0 && areaOk;
      dongs.push(row);
    }
  }
  const ok = total.ok && dongs.every((d) => d.ok);
  return { kind, scope, rate: allRate, dongRule: dongRule?.label ?? "", total, dongs, ok };
}

// ---------- 화면 2. 권리변동계획 ----------
// 증축 한도(주택법 제2조 제25호 나목): 주거전용면적의 30% 이내, 85㎡ 미만은 40% 이내
// 세대수 증가(같은 호 다목): 기존 세대수의 15% 이내, 각 세대 증축 가능 면적 합계 범위 안
// 분담금: 조합원 몫(사업비 − 일반분양 수입)을 리모델링 후 전용면적 비례로 나눔(기본값, 7장 3-1)
export function increaseLimit(before) {
  return before < 85 ? 0.40 : 0.30;
}

export function rightsPlan(allUnits, { cost = 0, saleIncome = 0, basis = "after", landArea = 0 } = {}) {
  const members = allUnits.filter((u) => !u.sale);
  const sales = allUnits.filter((u) => u.sale);
  const rows = members.map((u) => {
    const lim = increaseLimit(u.before);
    const inc = u.after - u.before;
    const max = u.before * (1 + lim);
    return { ...u, inc, incPct: u.before ? inc / u.before : 0, limit: lim, max, over: u.after > max + 1e-9 };
  });
  const existing = members.length;
  const newCount = sales.length;
  const capCount = Math.floor(existing * 0.15 + 1e-9);
  const possibleArea = members.reduce((s, u) => s + u.before * increaseLimit(u.before), 0);
  const usedArea = rows.reduce((s, r) => s + Math.max(0, r.inc), 0) + sales.reduce((s, u) => s + u.after, 0);

  const share = Math.max(0, cost - saleIncome);
  const w = (r) => (basis === "before" ? r.before : basis === "inc" ? Math.max(0, r.inc) : r.after);
  const wsum = rows.reduce((s, r) => s + w(r), 0);
  const perM2 = wsum ? share / wsum : 0;
  rows.forEach((r) => { r.charge = won(w(r) * perM2); });
  // 끝수 차이는 가장 큰 세대에 붙여 합계를 맞춤
  const diff = won(share) - rows.reduce((s, r) => s + r.charge, 0);
  if (rows.length && diff) rows.reduce((m, r) => (w(r) > w(m) ? r : m), rows[0]).charge += diff;

  // 대지지분(기본값): 리모델링 후 전용면적 비율. 세대수가 늘지 않으면 대지사용권은 바뀌지 않음(주택법 제76조 제1항)
  if (landArea > 0) {
    const allAfter = rows.reduce((s, r) => s + r.after, 0) + sales.reduce((s, u) => s + u.after, 0);
    const allBefore = rows.reduce((s, r) => s + r.before, 0);
    rows.forEach((r) => {
      r.landBefore = allBefore ? landArea * r.before / allBefore : 0;
      r.landAfter = newCount === 0 ? r.landBefore : allAfter ? landArea * r.after / allAfter : 0;
    });
  }
  return {
    rows, existing, newCount, capCount, countOk: newCount <= capCount,
    possibleArea, usedArea, areaOk: usedArea <= possibleArea + 1e-9,
    overCount: rows.filter((r) => r.over).length,
    share: won(share), perM2, basis,
  };
}

// ---------- 화면 3. 공사원가 구분 ----------
// 공통분을 면적 비율(증가면적 : 기존면적)로 증축분·개수분에 배부(지방세운영과-401, 기본값). 11장 3-2.
export function allocateCost({ ext = 0, rep = 0, common = 0, baseArea = 0, incArea = 0 } = {}) {
  const site = baseArea + incArea;
  const toExt = site ? won(common * incArea / site) : 0;
  const toRep = won(common) - toExt;
  return {
    toExt, toRep, extTotal: won(ext) + toExt, repTotal: won(rep) + toRep, site,
    entry: [{ dr: "공사원가-증축분", amt: toExt }, { dr: "공사원가-개수분", amt: toRep }, { cr: "공사원가-공통분", amt: won(common) }],
  };
}

// ---------- 화면 4. 취득세 과세표준 ----------
// 늘어난 면적: 원시취득 2.8%(지방교육세 0.16%, 농특세 0.2% → 3.16%, 국민주택규모 이하 2.96%)
// 개수: 중과기준세율 2%(농특세 0.2% → 2.2%, 국민주택규모 이하 2.0%)
// 과세표준: 증가면적 × (증축분 ÷ 증가면적 합), 기존면적 × (개수분 ÷ 기존면적 합) (행심2006-332 산식, 12장)
// 국민주택규모 판단은 리모델링 후 전용면적 85㎡(책 계산사례와 같음). 실효세율은 기본값이라 바꿀 수 있음.
export const ACQ_RATES = { ext: 3.16, extSmall: 2.96, rep: 2.2, repSmall: 2.0 };

export function acqTax(allUnits, { extTotal = 0, repTotal = 0, baseArea = 0, incArea = 0, rates = ACQ_RATES, smallLimit = 85 } = {}) {
  const members = allUnits.filter((u) => !u.sale);
  const extPer = incArea ? extTotal / incArea : 0;
  const repPer = baseArea ? repTotal / baseArea : 0;
  const rows = members.map((u) => {
    const inc = Math.max(0, u.after - u.before);
    const small = u.after <= smallLimit;
    const extBase = won(inc * extPer), repBase = won(u.before * repPer);
    const extRate = small ? rates.extSmall : rates.ext, repRate = small ? rates.repSmall : rates.rep;
    const extTax = won(extBase * extRate / 100), repTax = won(repBase * repRate / 100);
    return { ...u, inc, small, extBase, repBase, extRate, repRate, extTax, repTax, total: extTax + repTax };
  });
  const sum = (k) => rows.reduce((s, r) => s + r[k], 0);
  return { rows, extPer, repPer, extBase: sum("extBase"), repBase: sum("repBase"), tax: sum("total") };
}

// ---------- 화면 5. 부가세 면세 판정 ----------
// 국민주택 리모델링 용역 면세(조특법 제106조 제1항 제4호): 리모델링 전 85㎡ 이하(수도권 밖 읍·면 100㎡ 이하)
// 리모델링 뒤 국민주택규모를 넘어도 전 규모의 130% 이내면 면세(서면-2016-부가-6225). 5장.
// 일반분양 세대: 85㎡ 이하 면세, 초과는 건물분 과세(서면-2018-법령해석부가-2990). 10장.
export function vatJudge(allUnits, { rural = false, cost = 0, costBasis = "after" } = {}) {
  const lim = rural ? 100 : 85;
  const rows = allUnits.map((u) => {
    let exempt, why;
    if (u.sale) {
      exempt = u.after <= lim;
      why = exempt ? `일반분양 ${lim}㎡ 이하` : `일반분양 ${lim}㎡ 초과(건물분 과세)`;
    } else if (u.before > lim) {
      exempt = false; why = `전 면적이 ${lim}㎡ 초과`;
    } else if (u.after <= lim) {
      exempt = true; why = `전·후 모두 ${lim}㎡ 이하`;
    } else if (u.after <= u.before * 1.3 + 1e-9) {
      exempt = true; why = `후 ${lim}㎡ 초과지만 전의 130%(${(u.before * 1.3).toFixed(1)}㎡) 이내`;
    } else {
      exempt = false; why = `전의 130%(${(u.before * 1.3).toFixed(1)}㎡) 초과`;
    }
    return { ...u, exempt, why };
  });
  const members = rows.filter((r) => !r.sale);
  const w = (r) => (costBasis === "before" ? r.before : r.after);
  const wsum = members.reduce((s, r) => s + w(r), 0);
  members.forEach((r) => { r.cost = wsum ? won(cost * w(r) / wsum) : 0; });
  const exemptCost = members.filter((r) => r.exempt).reduce((s, r) => s + r.cost, 0);
  const taxCost = members.filter((r) => !r.exempt).reduce((s, r) => s + r.cost, 0);
  return {
    rows, limit: lim,
    exemptUnits: members.filter((r) => r.exempt).length, taxUnits: members.filter((r) => !r.exempt).length,
    exemptCost, taxCost, vat: won(taxCost * 0.1),
    saleExempt: rows.filter((r) => r.sale && r.exempt).length, saleTax: rows.filter((r) => r.sale && !r.exempt).length,
  };
}

// ---------- 화면 6. 매도청구·일반분양 대장 ----------
// 매도청구 대상 후보: 허가 동의를 하지 않은 조합원 세대(주택법 제22조 제2항). 대금·공탁·이전은 사람이 적음.
export function sellDemandCandidates(allUnits) {
  return allUnits.filter((u) => !u.sale && !u.consent_permit).map((u) => ({ dong: u.dong, ho: u.ho, owner: u.owner, before: u.before }));
}

export function csv(rows, cols) {
  const esc = (v) => { const s = String(v ?? ""); return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s; };
  return "\ufeff" + [cols.map((c) => esc(c[1])).join(","), ...rows.map((r) => cols.map((c) => esc(typeof c[0] === "function" ? c[0](r) : r[c[0]])).join(","))].join("\r\n");
}
