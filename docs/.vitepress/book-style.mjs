// 「주택과 세금」 책자식 모양을 위한 markdown-it 규칙.
// 제목 글자는 그대로 두고(앵커·검색이 바뀌지 않게) 번호만 따로 감싼다.
// 앵커가 만들어진 뒤에 돌도록 core 규칙 맨 끝에 붙인다.
const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')

function wrapFirstText(inline, re, render) {
  const kids = inline.children || []
  const first = kids[0]
  if (!first || first.type !== 'text') return false
  const m = first.content.match(re)
  if (!m) return false
  const html = new inline.constructor('html_inline', '', 0)
  html.content = render(m)
  first.content = first.content.slice(m[0].length)
  kids.unshift(html)
  return true
}

export function bookStyle(md) {
  md.core.ruler.push('book_style', (state) => {
    const t = state.tokens
    for (let i = 0; i < t.length; i++) {
      const tok = t[i]
      if (tok.type === 'heading_open') {
        const inline = t[i + 1]
        if (tok.tag === 'h1') {
          if (wrapFirstText(inline, /^((?:재개발|주택조합|가로주택|리모델링|도시개발)\s*)?(\d+)단계\.\s*/, (m) => `<span class="ch-badge">${m[1] ? m[1].trim() + ' ' : ''}제<b>${m[2]}</b>장</span>`)
            || wrapFirstText(inline, /^(도시개발\s*)참고\s*([A-Z])\.\s*/, (m) => `<span class="ch-badge">${m[1].trim()} 참고 <b>${m[2]}</b></span>`)) {
            tok.attrJoin('class', 'ch-head')
          }
        } else if (tok.tag === 'h2') {
          if (wrapFirstText(inline, /^(\d+)\.\s*/, (m) => `<span class="sec-num">${m[1]}</span>`)) {
            tok.attrJoin('class', 'sec-head')
          }
        } else if (tok.tag === 'h3') {
          if (wrapFirstText(inline, /^Q([A-Z]?\d*(?:-\d+)*)\.\s*/, (m) => `<span class="q-badge">Q</span><span class="q-no">${esc(m[1])}</span>`)) {
            tok.attrJoin('class', 'q-head')
          } else if (wrapFirstText(inline, /^(\d+-\d+)\.\s*/, (m) => `<span class="sub-num">${m[1]}</span>`)) {
            tok.attrJoin('class', 'sub-head')
          } else {
            tok.attrJoin('class', 'sub-head')
          }
        }
      } else if (tok.type === 'paragraph_open') {
        const inline = t[i + 1]
        if (inline && /^\*\*▸/.test(inline.content)) {
          tok.attrJoin('class', /한눈에 정리/.test(inline.content) ? 'tbl-cap sum-cap' : 'tbl-cap')
        }
      }
    }
  })
}
