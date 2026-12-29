<script setup>
// 새 소식 게시판. page 를 주면 그 장과 관련된 소식만 작게 보여 준다. limit 를 주면 최근 몇 건만 보여 준다.
// refs 를 함께 주면 장의 근거 자료 자리에 들어가는 펼치기 상자가 된다(법령·판례·심판례·해석별 표).
import { ref, computed, onMounted } from 'vue'
import { withBase } from 'vitepress'
import board from '../../../../data/board/news.json'

const props = defineProps({ page: { type: String, default: '' }, limit: { type: Number, default: 0 }, refs: Boolean })
const kinds = ['전체', '법령', '판례', '심판례', '해석']
const kind = ref('전체')
const q = ref('')
const today = ref('')
onMounted(() => { today.value = new Date(Date.now() + 9 * 3600e3).toISOString().slice(0, 10) })

const all = board.items.filter((i) => !i.hide)
const full = computed(() => !props.page && !props.limit)
const list = computed(() => {
  let l = all
  if (props.page) l = l.filter((i) => (i.pages || []).some((p) => p.url === props.page))
  if (kind.value !== '전체') l = l.filter((i) => i.kind === kind.value)
  const w = q.value.trim().replace(/\s+/g, '')
  if (w) l = l.filter((i) => [i.title, i.number, i.summary, ...(i.tags || [])].join('').replace(/\s+/g, '').includes(w))
  return props.limit ? l.slice(0, props.limit) : l
})
const groups = computed(() => kinds.slice(1).map((k) => ({ k, rows: list.value.filter((i) => i.kind === k) })).filter((g) => g.rows.length))
const dot = (d) => (d ? d.replace(/^(\d+)-0?(\d+)-0?(\d+)$/, '$1.$2.$3.') : '')
const waiting = (i) => today.value && i.effective && i.effective > today.value
</script>

<template>
  <details v-if="refs && list.length" class="details custom-block">
    <summary>근거 자료 펼치기: 새로 나온 법령·판례·심판례·해석({{ list.length }}건)</summary>
    <p>새 소식에 올라온 자료 가운데 이 장과 관련된 것입니다. {{ dot(board.checked_until) }}까지 확인했습니다.</p>
    <template v-for="g in groups" :key="g.k">
      <p><strong>{{ g.k }}</strong></p>
      <table>
        <thead><tr><th>날짜</th><th>제목</th><th>번호</th></tr></thead>
        <tbody>
          <tr v-for="i in g.rows" :key="i.id">
            <td>{{ dot(i.date) }}<template v-if="i.effective"><br>시행 {{ dot(i.effective) }}</template></td>
            <td><a v-if="i.link" :href="i.link" target="_blank" rel="noreferrer">{{ i.title }}</a><template v-else>{{ i.title }}</template><template v-if="i.summary"><br>{{ i.summary }}</template></td>
            <td>{{ i.number }}</td>
          </tr>
        </tbody>
      </table>
    </template>
  </details>
  <div v-else-if="!refs && (full || list.length)" :class="['news', full ? 'news-full' : 'news-mini']">
    <header v-if="full" class="n-head">
      <h1>새 소식</h1>
      <p>정비사업과 관련된 법 개정, 판례, 조세심판원 결정, 국세청 등의 해석을 모읍니다. {{ dot(board.checked_until) }}까지 확인했습니다.</p>
      <div class="n-tools">
        <button v-for="k in kinds" :key="k" type="button" :class="{ on: kind === k }" :aria-pressed="kind === k" @click="kind = k">{{ k }}</button>
        <input v-model="q" type="search" placeholder="제목·번호로 찾기" aria-label="소식 찾기">
      </div>
    </header>
    <h2 v-else-if="page" class="n-rel">이 장과 관련된 새 소식</h2>

    <ul class="n-list">
      <li v-for="i in list" :key="i.id">
        <div class="n-meta">
          <span class="n-kind">{{ i.kind }}</span>
          <span>{{ dot(i.date) }}</span>
          <span v-if="i.effective">시행 {{ dot(i.effective) }}</span>
          <span v-if="waiting(i)" class="n-wait">시행 예정</span>
          <span v-if="i.auto && full" class="n-auto">자동 등록</span>
        </div>
        <h3><a v-if="i.link" :href="i.link" target="_blank" rel="noreferrer">{{ i.title }}</a><template v-else>{{ i.title }}</template></h3>
        <p v-if="i.number" class="n-num">{{ i.number }}</p>
        <p v-if="i.summary && !limit" class="n-sum">{{ i.summary }}</p>
        <p v-if="full && i.pages && i.pages.length" class="n-pages">
          <a v-for="p in i.pages" :key="p.url" :href="withBase(p.url)">{{ p.title }}</a>
        </p>
      </li>
    </ul>
    <p v-if="full && !list.length" class="n-none">찾는 소식이 없습니다.</p>
  </div>
</template>

<style scoped>
.news { word-break: keep-all; }
.news-full { max-width: 900px; margin: 0 auto; padding: 32px 24px 64px; }
.n-head h1 { margin: 0; font-size: 36px; line-height: 1.3; font-weight: 800; color: var(--bk-green-dark); }
.n-head p { margin: 10px 0 18px; font-size: 17px; line-height: 1.7; color: var(--vp-c-text-2); }
.n-tools { display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 20px; }
.n-tools button { min-height: 44px; padding: 0 16px; border-radius: 999px; border: 1px solid var(--vp-c-divider); font-size: 16px; font-weight: 600; background: var(--vp-c-bg); color: var(--vp-c-text-1); }
.n-tools button.on { background: var(--bk-green); border-color: var(--bk-green); color: #fff; }
.n-tools input { flex: 1 1 200px; min-height: 44px; padding: 0 14px; border-radius: 10px; border: 1px solid var(--vp-c-divider); font-size: 16px; background: var(--vp-c-bg); color: var(--vp-c-text-1); }
.n-list { list-style: none; margin: 0; padding: 0; }
.n-list li { margin: 0; padding: 18px 0; border-top: 1px solid var(--vp-c-divider); }
.n-meta { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 12px; font-size: 14px; color: var(--vp-c-text-2); }
.n-kind { padding: 2px 10px; border-radius: 999px; font-weight: 700; background: var(--bk-green-light); color: var(--bk-green-dark); }
.n-wait { font-weight: 700; color: var(--bk-green); }
.n-list h3 { margin: 6px 0 2px; padding: 0; border: 0; font-size: 20px; line-height: 1.5; font-weight: 700; }
.n-list h3 a { color: var(--vp-c-text-1); text-decoration: underline; text-underline-offset: 4px; text-decoration-color: var(--bk-green-line); }
.n-num { margin: 0; font-size: 15px; color: var(--vp-c-text-2); }
.n-sum { margin: 8px 0 0; font-size: 17px; line-height: 1.75; }
.n-pages { display: flex; flex-wrap: wrap; gap: 6px 14px; margin: 10px 0 0; font-size: 15px; }
.n-pages a { font-weight: 600; color: var(--bk-green) !important; }
.n-none { font-size: 17px; color: var(--vp-c-text-2); }
.news-mini .n-list li { padding: 12px 0; }
.news-mini .n-list h3 { font-size: 17px; }
.news-mini .n-sum { font-size: 16px; }
.n-rel { margin: 32px 0 8px; font-size: 20px; font-weight: 800; }
</style>
