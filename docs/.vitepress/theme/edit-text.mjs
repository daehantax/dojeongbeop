// 화면의 글자 ↔ 원고 글자(마크다운)로 바꾸는 규칙. 고치기 화면이 쓴다.
const SKIP = 'header-anchor|ch-badge|sec-num|sub-num|q-badge|q-no'.split('|')
export const isBadge = (n) => n.nodeType === 1 && SKIP.some((c) => n.classList.contains(c))
const isList = (n) => n.nodeType === 1 && /^(UL|OL)$/.test(n.tagName)

export function toMd(el) {
  const walk = (n) => {
    if (n.nodeType === 3) return n.nodeValue.replace(/\u00a0/g, ' ').replace(/\u200b/g, '')
    if (n.nodeType !== 1 || isBadge(n) || isList(n)) return ''
    const s = [...n.childNodes].map(walk).join('')
    const wrap = (m) => { const t = s.trim(); return t ? s.replace(t, () => m + t + m) : s }
    switch (n.tagName) {
      case 'BR': return '\n'
      case 'STRONG': case 'B': return wrap('**')
      case 'EM': case 'I': return wrap('*')
      case 'CODE': return wrap('`')
      case 'A': return s.trim() ? `[${s}](${n.getAttribute('href') || ''})` : ''
      case 'DIV': case 'P': return '\n' + s
      default: return s
    }
  }
  return [...el.childNodes].map(walk).join('').replace(/[ \t]*\n[ \t]*/g, '\n').replace(/\n{2,}/g, '\n').replace(/ {2,}/g, ' ').trim()
}

const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')
export function toHtml(md) {
  return esc(md)
    .replace(/\[([^\]]*)\]\(([^)\s]*)\)/g, (_, t, u) => /^\s*(javascript|data|vbscript):/i.test(u) ? t : `<a href="${u}">${t}</a>`)
    .replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>').replace(/\*([^*\n]+)\*/g, '<em>$1</em>').replace(/`([^`]+)`/g, '<code>$1</code>')
    .replace(/\n/g, '<br>')
}

// 배지와 아래 목록은 두고 글자만 바꾼다
export function setMd(el, md) {
  ;[...el.childNodes].forEach((n) => { if (!isBadge(n) && !isList(n)) n.remove() })
  const box = document.createElement('template'); box.innerHTML = toHtml(md)
  const lead = [...el.childNodes].filter((n) => isBadge(n) && !n.classList.contains('header-anchor')).pop()
  if (lead) lead.after(box.content); else el.prepend(box.content)
}
