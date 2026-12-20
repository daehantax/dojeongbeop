// 책 조각 찾기 (BM25). 외부 라이브러리 없이 Deno와 Node 모두에서 돌아갑니다.
// 한국어는 띄어쓰기와 조사가 제각각이라, 낱말 대신 "두 글자씩 끊은 조각"(바이그램)으로 셉니다.
// 조문 번호·사건번호(예: 제72조, 조심2021부2860, 재산세제과-1024)는 통째로도 세어 정확히 맞으면 점수를 크게 줍니다.

export interface Chunk {
  id: string;
  page: string;
  file: string;
  section: string;
  url: string;
  line: number;
  text: string;
  check_box: boolean;
  track?: Track; // 재건축·재개발·주택조합·가로주택·리모델링·도시개발·공통(책 쪽 위치로 정함)
  refs: Record<string, { status: string; verified_number: string; verified_date: string; note: string }>;
}

export type Track = "재건축" | "재개발" | "주택조합" | "가로주택" | "리모델링" | "도시개발" | "공통";

// 질문 글에서 사업 유형을 짐작합니다. 둘 다 나오거나 둘 다 없으면 정하지 않습니다.
// 주택조합(주택법) 말이 나오고 "재건축·재개발"을 직접 쓰지 않았으면 주택조합으로 봅니다(매도청구는 주택법에도 있음).
export function detectTrack(q: string): Track | "" {
  // 가로주택(소규모주택정비법) 말이 나오고 "재건축·재개발"을 직접 쓰지 않았으면 가로주택으로 봅니다.
  const g = /가로주택|소규모주택|소규모정비|가로구역|모아타운|모아주택|주민합의체/.test(q);
  if (g && !/재건축|재개발|도시개발|환지/.test(q)) return "가로주택";
  // 리모델링 말이 나오고 재건축·재개발·지역/직장주택조합을 직접 쓰지 않았으면 리모델링으로 봅니다("리모델링주택조합"도 리모델링).
  const r = /리모델링|수직증축|증축형|세대수 ?증가형|권리변동계획|안전성 ?검토|입주자대표회의/.test(q);
  if (r && !/재건축|재개발|지역주택|지주택|직장주택|도시개발|환지/.test(q)) return "리모델링";
  if (r && /재건축|재개발/.test(q)) return ""; // "리모델링과 재건축 비교"처럼 둘을 견주는 질문은 정하지 않음
  const h = /주택조합|지역주택|지주택|직장주택|업무대행|가입비|조합원 ?모집|모집 ?신고|사업계획승인|주택법/.test(q);
  if (h && !/재건축|재개발|도시개발|환지/.test(q)) return "주택조합";
  const a = /재개발|세입자|주거이전비|영업손실|수용재결|공공재개발|정비기반시설|임대주택 인수/.test(q);
  const b = /재건축(?!부담금)|매도청구|재건축부담금|재초환/.test(q);
  // 도시개발(도시개발법 환지방식) 말이 나오면 재개발·재건축 말과 견줘 한 유형만 나올 때 정합니다.
  const c = /도시개발|환지|체비지|증환지|감환지|토지부담률|감보율|개발부담금|입체\s?환지/.test(q);
  const hit = [a && "재개발", b && "재건축", c && "도시개발"].filter(Boolean) as Track[];
  return hit.length === 1 ? hit[0] : "";
}

export interface Hit {
  chunk: Chunk;
  score: number;
}

const KEY_RE =
  /(제\d+조(?:의\d+)?|(?:조심|국심)\d{4}[가-힣]{1,2}\d{1,5}|\d{4}(?:두|다|도|누|구합|나|가합)\d{2,7}|(?:서면|사전|기준)-\d{4}-[가-힣]*-?\d{3,5}|[가-힣]{2,8}(?:세제과|세과|과|팀)-\d{2,5}|\d+(?:\.\d+)?%|\d+일)/g;

// 같은 뜻의 줄임말을 하나로 맞춤
const ALIASES: [RegExp, string][] = [
  [/도시\s?및\s?주거환경정비법|도시정비법/g, "도정법"],
  [/조세특례제한법/g, "조특법"],
  [/종합부동산세/g, "종부세"],
  [/부가가치세/g, "부가세"],
  [/재건축초과이익|재초환/g, "재건축부담금"],
  [/양도소득세/g, "양도세"],
];

export function normalize(s: string): string {
  let t = s.normalize("NFC");
  for (const [re, to] of ALIASES) t = t.replace(re, to);
  return t;
}

export function tokens(s: string): string[] {
  const t = normalize(s);
  const out: string[] = [];
  for (const m of t.matchAll(KEY_RE)) out.push("#" + m[0].replace(/\s/g, ""));
  for (const w of t.split(/[^0-9A-Za-z가-힣]+/)) {
    if (!w) continue;
    if (/^[0-9A-Za-z]+$/.test(w)) {
      out.push(w.toLowerCase());
      continue;
    }
    if (w.length === 1) {
      out.push(w);
      continue;
    }
    for (let i = 0; i < w.length - 1; i++) out.push(w.slice(i, i + 2));
  }
  return out;
}

export class Index {
  private docs: { chunk: Chunk; tf: Map<string, number>; len: number }[] = [];
  private df = new Map<string, number>();
  private avg = 0;

  constructor(chunks: Chunk[]) {
    let total = 0;
    for (const chunk of chunks) {
      const toks = tokens(chunk.page + " " + chunk.section + " " + chunk.section + " " + chunk.text);
      const tf = new Map<string, number>();
      for (const k of toks) tf.set(k, (tf.get(k) ?? 0) + 1);
      for (const k of tf.keys()) this.df.set(k, (this.df.get(k) ?? 0) + 1);
      this.docs.push({ chunk, tf, len: toks.length });
      total += toks.length;
    }
    this.avg = total / Math.max(1, this.docs.length);
  }

  // track: 고른 사업 유형(재건축·재개발·주택조합·가로주택·리모델링·도시개발). 비우면 질문 글에서 짐작합니다.
  // 고른 유형과 다른 트랙의 조각은 점수를 낮춰(0.6배) 뒤로 보냅니다. 공통 조각은 그대로입니다.
  search(query: string, k = 8, track: Track | "" = ""): Hit[] {
    const want = track || detectTrack(query);
    const q = [...new Set(tokens(query))];
    const N = this.docs.length;
    const k1 = 1.2, b = 0.75;
    const hits: Hit[] = [];
    for (const d of this.docs) {
      let s = 0;
      for (const t of q) {
        const f = d.tf.get(t);
        if (!f) continue;
        const df = this.df.get(t) ?? 0;
        const idf = Math.log(1 + (N - df + 0.5) / (df + 0.5));
        const w = t.startsWith("#") ? 3 : 1; // 조문·번호가 정확히 맞으면 더 무겁게
        s += w * idf * (f * (k1 + 1)) / (f + k1 * (1 - b + b * d.len / this.avg));
      }
      const t = d.chunk.track ?? "공통";
      if (want && t !== "공통" && t !== want) s *= 0.6;
      if (s > 0) hits.push({ chunk: d.chunk, score: s });
    }
    hits.sort((a, c) => c.score - a.score);
    // 같은 소제목이 여러 조각으로 나뉜 경우 하나만 먼저 보여 주고, 같은 쪽이 너무 몰리지 않게 함
    const seen = new Set<string>();
    const perPage = new Map<string, number>();
    const out: Hit[] = [];
    for (const h of hits) {
      const base = h.chunk.id.replace(/~\d+$/, "");
      if (seen.has(base)) continue;
      const n = perPage.get(h.chunk.file) ?? 0;
      if (n >= 4) continue;
      seen.add(base);
      perPage.set(h.chunk.file, n + 1);
      out.push(h);
      if (out.length >= k) break;
    }
    return out;
  }
}

// 찾은 조각을 Claude에게 넘길 문서 블록(인용 기능 켬)으로 만듭니다.
// 대조 결과(고칠 것·못 찾음 등)는 조각 끝에 붙여, 답할 때 주의 표시를 할 수 있게 합니다.
export function toDocuments(hits: Hit[]) {
  return hits.map((h) => {
    const c = h.chunk;
    const notes = Object.entries(c.refs)
      .filter(([, v]) => v.status !== "맞음")
      .map(([k, v]) => `- ${k}: 원문 대조 ${v.status}${v.note ? " — " + v.note : ""}`);
    const extra = notes.length ? `\n\n[이 조각에 나오는 예규·판례의 원문 대조 기록(2026-12-20)]\n${notes.join("\n")}` : "";
    return {
      type: "document" as const,
      source: { type: "text" as const, media_type: "text/plain" as const, data: c.text + extra },
      title: `${c.track && c.track !== "공통" ? `[${c.track}] ` : ""}${c.page} — ${c.section}`,
      context: c.url,
      citations: { enabled: true },
    };
  });
}
