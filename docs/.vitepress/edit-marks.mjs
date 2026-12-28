// 책 화면에서 고칠 수 있는 칸(문단·제목·목록·표 칸)에 원고 줄 번호를 붙인다.
// 화면의 [고치기]와 tools/book-edits.mjs가 이 표시를 쓴다.
export function editMarks(md) {
  md.core.ruler.push('edit_marks', (state) => {
    let row = null
    for (const t of state.tokens) {
      if (t.type === 'tr_open') row = t.map
      const map = /^(paragraph_open|heading_open|list_item_open)$/.test(t.type) && !t.hidden ? t.map
        : /^t[dh]_open$/.test(t.type) ? row : null
      if (map) t.attrSet('data-ln', String(map[0]))
    }
  })
}
