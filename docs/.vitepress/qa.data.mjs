import fs from 'node:fs'
import path from 'node:path'

// VitePress와 같은 방식으로 제목 앵커를 만든다
const rControl = /[\u0000-\u001f]/g
const rSpecial = /[\s~`!@#$%^&*()\-_+=[\]{}|\\;:"'“”‘’<>,.?/]+/g
const rCombining = /[\u0300-\u036F]/g
const slugify = (str) =>
  str.normalize('NFKD').replace(rCombining, '').replace(rControl, '')
    .replace(rSpecial, '-').replace(/-{2,}/g, '-').replace(/^-+|-+$/g, '')
    .replace(/^(\d)/, '_$1').toLowerCase()

const plain = (s) => s.replace(/\*\*|`|::: ?\w*/g, '').replace(/\[([^\]]*)\]\([^)]*\)/g, '$1').trim()

export default {
  watch: ['../stages/*.md', '../redev/*.md', '../housing/*.md', '../garo/*.md', '../remodel/*.md', '../urban/*.md'],
  load(files) {
    const out = []
    for (const file of files.sort()) {
      const src = fs.readFileSync(file, 'utf8')
      const title = (src.match(/^title:\s*"?(.+?)"?\s*$/m) || [])[1] || ''
      const stage = (src.match(/^stage:\s*(.+)$/m) || [])[1] || ''
      const url = '/' + path.basename(path.dirname(file)) + '/' + path.basename(file, '.md')
      const lines = src.split('\n')
      lines.forEach((line, i) => {
        const m = line.match(/^### (Q[A-Z]?[\d-]+)\.\s*(.+)$/)
        if (!m) return
        const heading = line.slice(4).trim()
        let answer = []
        for (let j = i + 1; j < lines.length && answer.join(' ').length < 400; j++) {
          if (/^#{2,3} /.test(lines[j])) break
          if (lines[j].trim()) answer.push(plain(lines[j]))
        }
        const text = answer.join(' ')
        out.push({
          no: m[1], q: m[2].trim(), chapter: title, stage, url,
          anchor: slugify(heading),
          snippet: text.length > 160 ? text.slice(0, 160) + '…' : text,
          body: text,
        })
      })
    }
    return out
  },
}
