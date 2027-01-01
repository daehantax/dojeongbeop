// 이북 수정함(book_edits)에 모인 글을 원고(docs/*.md)에 옮긴다.
// 쓰는 법: node tools/book-edits.mjs 수정함.json [--write]
//   수정함.json = [{id,path,tag,line_hint,kind,before_md,after_md,note}, ...]
//   --write 없이 돌리면 어디가 어떻게 바뀌는지만 보여 준다. 자리를 못 찾은 것은 고치지 않고 "사람 확인"으로 남긴다.
import fs from 'node:fs'
import { createMarkdownRenderer } from 'vitepress'
import { editMarks } from '../docs/.vitepress/edit-marks.mjs'

const LINK = /\[([^\]]*)\]\(([^)\s]*)(?:\s+"[^"]*")?\)/g
const ENT = { '&lt;': '<', '&gt;': '>', '&amp;': '&', '&nbsp;': ' ', '&quot;': '"' }
export const norm = (s) => s.replace(/<br\s*\/?>/gi, '\n').replace(LINK, '$1').replace(/<(https?:[^>]+)>/g, '$1')
  .replace(/&(lt|gt|amp|nbsp|quot);/g, (m) => ENT[m]).replace(/\\([\\`*_{}[\]()#+\-.!|<>~])/g, '$1').replace(/__([^_]+)__/g, '**$1**')
  .replace(/[ \t]*\n[ \t]*/g, '\n').replace(/[ \t\u00a0]+/g, ' ').trim()
const flat = (s) => norm(s).replace(/\s+/g, ' ')
const PREFIX = { h1: /^(?:(?:재개발|주택조합|리모델링|도시개발)\s*)?\d+단계\.\s*/, h2: /^\d+\.\s*/, h3: /^(?:Q\d+(?:-\d+)*|\d+-\d+)\.\s*/ }

let md
export async function init() { md = await createMarkdownRenderer('docs', { config: (m) => m.use(editMarks) }, '/dojeongbeop/') }
export function parse(src) {
  const fm = src.match(/^---\r?\n[\s\S]*?\r?\n---\r?\n/)?.[0] || '', off = fm.split('\n').length - 1, body = src.slice(fm.length)
  const t = md.parse(body, { path: '', relativePath: '' }), out = []
  let row = null, col = 0
  const li = []
  for (let i = 0; i < t.length; i++) {
    const k = t[i]
    if (k.type === 'tr_open') { row = k.map; col = -1 }
    if (k.type === 'list_item_open') li.push({ tag: 'li', map: k.map, raw: null, open: k })
    if (k.type === 'list_item_close') { const x = li.pop(); if (x.raw !== null) out.push(x) }
    if (/^t[dh]_open$/.test(k.type)) out.push({ tag: k.tag, map: row, col: ++col, raw: t[i + 1].content })
    if (k.type === 'heading_open') out.push({ tag: k.tag, map: k.map, raw: t[i + 1].content.replace(/\s*\{#[^}]+\}\s*$/, '') })
    if (k.type === 'paragraph_open') { if (k.hidden) { const x = li[li.length - 1]; if (x && x.raw === null) { x.raw = t[i + 1].content; x.pmap = k.map } } else out.push({ tag: 'p', map: k.map, raw: t[i + 1].content }) }
  }
  return { off, blocks: out }
}
export function locate(src, e) {
  const { off, blocks } = parse(src), want = flat(e.before_md)
  const hit = blocks.filter((b) => b.tag === e.tag).map((b) => {
    if (flat(b.raw) === want) return { ...b, prefix: '' }
    const p = b.raw.match(PREFIX[b.tag])?.[0]
    return p && flat(b.raw.slice(p.length)) === want ? { ...b, prefix: p } : null
  }).filter(Boolean).sort((a, b) => Math.abs(a.map[0] - e.line_hint) - Math.abs(b.map[0] - e.line_hint))
  return hit[0] ? { ...hit[0], off, same: hit.length } : null
}
// 화면 글을 원고 글로: 링크 주소는 원고에 있던 모양으로 되돌리고, 책을 깨뜨리는 글자는 바꾼다
function toRaw(b, e) {
  const body = b.raw.slice(b.prefix.length), rawL = [...body.matchAll(LINK)], befL = [...e.before_md.matchAll(LINK)]
  const map = new Map(); let ri = 0
  for (const m of befL) { const r = rawL[ri]; if (r && norm(r[1]) === norm(m[1])) { map.set(m[2], r[2]); ri++ } else map.set(m[2], null) }
  let s = e.after_md.replace(/<(?!br>)/g, '&lt;').replace(/\{\{/g, '{ {')
  s = s.replace(LINK, (m, t, u) => { const o = map.get(u); return o === undefined ? m : o === null ? t : `[${t}](${o})` })
  return b.prefix + s
}
function splitRow(line) { return [...line.matchAll(/(?:\\.|`[^`]*`|[^|\\])+|\|/g)].map((m) => m[0]) }
export function apply(src, e) {
  const b = locate(src, e); if (!b) return { err: '원고에서 그 글을 찾지 못했습니다' }
  const L = src.split('\n'), a = b.map[0] + b.off, z = b.map[1] + b.off
  if (e.kind === 'remove') {
    let end = z; while (end > a && !L[end - 1].trim()) end--
    if (b.tag === 'th') return { err: '표 머리줄은 사람이 확인해 뺍니다' }
    L.splice(a, end - a); if (a > 0 && !L[a - 1]?.trim() && !L[a]?.trim()) L.splice(a, 1)
    return { src: L.join('\n'), line: a + 1, same: b.same }
  }
  let now = flat(e.after_md) === flat(e.before_md) && norm(e.after_md) === norm(e.before_md) && e.after_md === e.before_md ? b.raw : toRaw(b, e)
  if (b.col !== undefined) {
    const parts = splitRow(L[a]); let c = -1, done = false
    const lead = parts[0].trim() === '' || parts[0] === '|' ? 0 : 1 // 줄이 | 로 시작하지 않는 표
    if (lead) c = 0
    for (let i = 0; i < parts.length; i++) {
      if (parts[i] === '|') { c++; if (parts[i + 1] === '|' && c === b.col) { parts.splice(i + 1, 0, ` ${now} `); done = true; break } continue }
      if (c === b.col && (i > 0 || lead)) { if (flat(parts[i]) !== flat(b.raw)) return { err: '표 칸이 맞지 않습니다' }; parts[i] = ` ${(now === b.raw ? parts[i].trim() : now.replace(/\n/g, '<br>').replace(/(?<!\\)\|/g, '\\|'))} `; done = true; break }
    }
    if (!done) return { err: '표 칸을 찾지 못했습니다' }
    L[a] = parts.join('')
    return { src: L.join('\n'), line: a + 1, same: b.same }
  }
  const seg = L.slice(a, z).join('\n'), at = seg.indexOf(b.raw)
  if (at < 0) return { err: '여러 줄로 나뉜 글이라 사람이 옮깁니다' }
  if (now !== b.raw) {
    const ls = seg.lastIndexOf('\n', at - 1) + 1, head = seg.slice(ls, at)
    if (b.tag === 'li') now = now.split('\n').join('\n' + head)
    else if (b.tag === 'p') now = now.split('\n').join('\n' + head.trimEnd() + '\n' + head)
    else now = now.replace(/\n/g, ' ')
  }
  L.splice(a, z - a, ...(seg.slice(0, at) + now + seg.slice(at + b.raw.length)).split('\n'))
  return { src: L.join('\n'), line: a + 1, same: b.same }
}

if (process.argv[1]?.endsWith('book-edits.mjs')) {
  const rows = JSON.parse(fs.readFileSync(process.argv[2], 'utf8')), write = process.argv.includes('--write'), ok = [], no = []
  await init()
  const files = {}
  for (const e of rows) {
    if (e.kind === 'note') { no.push([e, '메모']); continue }
    if (!/^[^/][^\0]*\.md$/.test(e.path) || e.path.includes('..')) { no.push([e, '경로가 이상합니다']); continue }
    const p = 'docs/' + e.path; files[p] ??= fs.readFileSync(p, 'utf8')
    const r = apply(files[p], e)
    if (r.err) no.push([e, r.err]); else { files[p] = r.src; ok.push(e.id); console.log(`옮김 ${e.path}:${r.line}${r.same > 1 ? ` (같은 글이 ${r.same}곳, 가장 가까운 곳)` : ''}\n  - ${e.before_md}\n  + ${e.after_md ?? '(빼기)'}`) }
  }
  if (write) for (const [p, s] of Object.entries(files)) fs.writeFileSync(p, s)
  console.log(`\n옮긴 것 ${ok.length}건${write ? '' : ' (아직 파일에 쓰지 않음)'}: ${ok.join(',')}`)
  for (const [e, why] of no) console.log(`사람 확인 [${why}] ${e.id} ${e.path}:${e.line_hint} ${e.before_md.slice(0, 80)}${e.note ? '\n   메모: ' + e.note : ''}${e.after_md ? '\n   새 글: ' + e.after_md : ''}`)
}
