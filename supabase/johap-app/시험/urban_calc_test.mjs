import fs from 'node:fs';
// 사용: node supabase/johap-app/시험/urban_calc_test.mjs  (레포 맨 위에서)
// 조합 프로그램(docs/public/app/index.html)에서 도시개발 블록만 떼어 계산식과 화면 5개를 가짜 조합(30필지)으로 돌려 봅니다.
const app = fs.readFileSync(new URL('../../../docs/public/app/index.html', import.meta.url), 'utf8');
const i0 = app.indexOf('/* ===== 도시개발(환지방식)'), i1 = app.indexOf('/* ===== 재건축부담금·청산 (블록 8)');
const blk = app.slice(i0, i1);
const els = {};
const mk = id => els[id] || (els[id] = { id, innerHTML: '', value: '', onchange: null, onclick: null, files: [], addEventListener() {}, classList: { contains: () => false } });
const DB = { urban_info: [], urban_parcels: [], urban_chebi: [], urban_settle_pay: [] };
const chain = (t) => { const c = { _t: t, select() { return c; }, eq() { return c; }, order() { return c; }, then(res) { return Promise.resolve(DB[t]).then(res); } }; return c; };
const ctx = {
  S: { U: 'u1', role: 'tax', month: '2027-06', uname: '가짜 조합', taxYear: 2026 },
  $: sel => mk(sel), document: { querySelectorAll: () => [] },
  sb: { from: t => chain(t) }, q: async x => x,
  call: async (n, a) => n === 'progress_tax' ? [{ ord: 3, item: '누적 진행률(%)', amount: a.p_year === 2026 ? 60 : 30 }] : [],
  fmt: n => (n === null || n === undefined || n === '') ? '' : Number(n).toLocaleString('ko-KR'),
  esc: s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])),
  footList: a => `<ul>${a.map(x => `<li>${x}</li>`).join('')}</ul>`,
  toNum: v => Number(String(v ?? '').replace(/[^0-9.\-]/g, '')) || 0,
  today: () => '2031-06-01', toast: () => {}, xlsxDownload: () => {}, readSheet: async () => ({}), col: () => -1, confirm: () => true,
};
ctx.can = { write: () => true, tax: () => true };
const fn = new Function(...Object.keys(ctx), blk + '\nreturn { URB, vUrban, setView: v => { ubView = v; } };');
const { URB, vUrban, setView } = fn(...Object.values(ctx));
const eq = (a, b, m) => { if (Math.abs(a - b) > 1e-6) { console.log('FAIL', m, a, b); process.exitCode = 1; } else console.log('ok', m); };
// 이북 6장 계산사례
const b = URB.burden({ priv: 180000, pub: 20000, facility: 70000, chebi: 40000 });
eq(b.rate, 0.5, '토지부담률 50%'); eq(b.hwanji, 90000, '환지 90,000㎡'); console.log(' level', b.level);
eq(URB.burden({ priv: 100, pub: 0, facility: 30, chebi: 25 }).level === 'approve' ? 1 : 0, 1, '55%는 지정권자 인정');
eq(URB.burden({ priv: 100, pub: 0, facility: 40, chebi: 25 }).level === 'consent' ? 1 : 0, 1, '65%는 3분의 2 동의');
eq(URB.ratio(1800e8, 2700e8), 1.5, '비례율 150%');
const A = URB.parcel({ value_before: 1e9, unit_after: 3e6, area_after: 500 }, 1.5); eq(A.right, 1.5e9, 'A 권리가액 15억'); eq(A.rightArea, 500, 'A 권리면적 500'); eq(A.settle, 0, 'A 청산금 0');
const C = URB.parcel({ value_before: 1e8, unit_after: 3e6, area_after: 90 }, 1.5); eq(C.rightArea, 50, 'C 권리면적 50'); eq(C.settle, 1.2e8, 'C 증환지 청산금 1.2억'); console.log(' C kind', C.kind);
const C2 = URB.parcel({ value_before: 1e8, kind: '부지정' }, 1.5); eq(C2.settle, -1.5e8, 'C 부지정 교부 1.5억');
const D = URB.parcel({ value_before: 1e8, unit_after: 3e6, area_after: 90, settle_fixed: 110000000 }, 1.5); eq(D.settle, 1.1e8, '확정 청산금 우선');
eq(URB.fixDay('2027-03-10') === '2027-03-11' ? 1 : 0, 1, '확정일 공고 다음 날');
console.log(' 시효 끝', URB.expiry('2027-03-10'), '/ 윤년', URB.expiry('2027-02-27'), URB.expiry('2028-02-28'));
eq(URB.expiry('2027-03-10') === '2032-03-10' ? 1 : 0, 1, '5년 시효 끝 2032-03-10');
eq(URB.expiry('2028-02-28') === '2033-02-28' ? 1 : 0, 1, '2월 29일 기산은 2033-02-28 끝'); eq(URB.expiry('2027-02-27') === '2032-02-27' ? 1 : 0, 1, '2월 28일 기산'); eq(URB.cgtDue('2027-03-10') === '2027-05-31' ? 1 : 0, 1, '양도세 예정신고 2027-05-31');
eq(URB.cgtDue('2027-12-15') === '2028-02-29' ? 1 : 0, 1, '양도세 예정신고 해 넘김 2028-02-29');
const sp = URB.split(100000000, 4, 6, 5, '2027-03-11'); console.log(' split', JSON.stringify(sp));
eq(sp.reduce((a, x) => a + x.amount, 0), 1e8, '분할 원금 합계'); eq(sp[1].interest, Math.round(75e6 * 0.05 / 2), '2회 이자 = 남은 7,500만 × 5% × 6/12');
eq(URB.addMonths('2027-08-31', 6) === '2028-02-29' ? 1 : 0, 1, '월말 더하기');
const pr = URB.progressRevenue([{ contract_on: '2025-05-01', contract_amount: 100 }, { contract_on: '2026-02-01', contract_amount: 50 }, { contract_on: null, contract_amount: 0 }], 2026, 0.6, 0.3);
eq(pr.year, 150 * 0.6 - 100 * 0.3, '체비지 진행기준 2026년 수익 60');
// 가짜 조합 30필지
DB.urban_info = [{ union_id: 'u1', notice_date: '2027-03-10', plan_approved: '2020-11-02', impl_approved: '2019-05-01', settle_rate_pct: 4 }];
DB.urban_parcels = Array.from({ length: 30 }, (_, i) => ({ id: 'p' + (i + 1), seq: i + 1, owner_name: '조합원' + (i + 1), owner_key: i < 2 ? 'K1' : null, jibun: '가짜동 ' + (i + 1), area_before: 1000, value_before: 100000000,
  acquired_on: '2010-01-0' + (i % 9 + 1), kind: i === 29 ? '부지정' : i === 28 ? '입체환지' : '환지', lot: 'A-' + (i + 1), area_after: i === 29 ? 0 : 480 + (i % 3 - 1) * 20, unit_after: 300000, value_after: null, settle_fixed: null }));
const L = URB.ledger(DB.urban_parcels, 0);
console.log(' 비례율(계산)', (L.auto * 100).toFixed(4), '부담률', (L.burden * 100).toFixed(2), '징수', L.collect, '교부', L.pay, '순', L.net);
eq(L.before, 30e8, '종전 평가액 합계 30억'); eq(L.after, 13900 * 300000, '환지 평가액 합계');
DB.urban_chebi = [{ id: 'c1', lot: 'C-1', kind: '체비지', area: 2000, contract_on: '2025-05-01', contract_amount: 620000000, received: 300000000 }, { id: 'c2', lot: 'C-2', kind: '보류지', area: 500 }];
DB.urban_settle_pay = [{ id: 's1', parcel_id: 'p1', seq: 1, due_on: '2027-09-11', amount: 4800000, interest: 0, paid_on: null, paid_amount: 0 }];
for (const v of ['calc', 'ledger', 'chebi', 'settle', 'mtax']) {
  setView(v); await vUrban(); const h = els['#ub'].innerHTML;
  const strip = h.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ');
  console.log(`\n== ${v} (${h.length}자)`, strip.slice(0, 50), '...');
  if (process.env.OUT) fs.writeFileSync(`${process.env.OUT}/${v}.html`, `<meta charset="utf-8"><style>body{font:13px sans-serif} td,th{border:1px solid #ccc;padding:2px 4px} .c-bad{color:#b00}.c-ok{color:#080}.c-warn{color:#a60}</style>` + h);
  if (/undefined|NaN/.test(strip)) { console.log('FAIL undefined/NaN in', v, (strip.match(/.{40}(undefined|NaN).{40}/) || [])[0]); process.exitCode = 1; }
}
