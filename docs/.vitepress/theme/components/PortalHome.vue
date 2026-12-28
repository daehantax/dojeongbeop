<script setup>
// 사이트 대문: 내 사업을 고르면 그 사업의 책(이북)과 회계 프로그램으로 바로 간다.
import { ref, computed, onMounted } from 'vue'
import { useData, withBase } from 'vitepress'
import { BIZ, OWNER, APP_URL, bizByKey, chaptersOf, isLoggedIn, readLastBiz, rememberBiz } from '../biz.js'
import NewsBoard from './NewsBoard.vue'
import ProgramCta from './ProgramCta.vue'

const { theme } = useData()
const cards = computed(() => BIZ.map((b) => {
  const ch = chaptersOf(theme.value.sidebar, b)
  return { ...b, count: ch.length, ready: ch.length > 0 }
}))

const ownerCount = computed(() => chaptersOf(theme.value.sidebar, OWNER).length)

const loggedIn = ref(false)
const last = ref(null)
onMounted(() => {
  loggedIn.value = isLoggedIn()
  const k = readLastBiz()
  last.value = k ? bizByKey(k) : null
})

const more = [
  { text: '쟁점 문답 찾아보기', link: '/문답-찾기', note: '현장에서 나온 질문과 답' },
  { text: '단계를 넘나드는 핵심 쟁점', link: '/issues/핵심-쟁점', note: '큰 쟁점을 짧은 글로' },
  { text: '예규·판례 모음', link: '/reference/예규-판례', note: '번호와 관련 단계' },
  { text: '회계처리 기준과 분개', link: '/accounting/회계처리-기준', note: '조합 장부의 기본 규칙' },
  { text: '용어 풀이', link: '/reference/용어-풀이', note: '모르는 말 찾기' },
  { text: '검수 결과', link: '/review/검수-결과', note: '원문 대조 기록' },
]
</script>

<template>
  <div class="portal">
    <!-- 로그인한 분: 맨 위에서 한 번에 프로그램으로 -->
    <a v-if="loggedIn" class="quick" :href="APP_URL" target="_self" @click="last && rememberBiz(last.key)">
      <span class="quick-badge">내 프로그램 바로가기</span>
      <span class="quick-text">{{ last ? last.name + ' ' : '' }}조합 회계·세무 프로그램 열기</span>
      <span class="quick-arrow" aria-hidden="true">→</span>
    </a>

    <header class="hero">
      <h1 class="hero-name">정비사업 회계·세무</h1>
      <p class="hero-text">우리 사업을 고르세요. 그 사업의 책과 회계 프로그램이 바로 열립니다.</p>
      <p class="hero-sub">재건축·재개발·가로주택·주택조합·리모델링·도시개발. 조합이 할 일, 장부, 조합의 세금, 조합원의 세금을 단계 순서대로 정리했습니다.</p>
    </header>

    <h2 class="sec">어떤 사업인가요?</h2>
    <div class="grid">
      <template v-for="c in cards" :key="c.key">
        <a v-if="c.ready" class="card" :href="withBase('/biz/' + c.key)" @click="rememberBiz(c.key)">
          <div class="card-head">
            <span class="card-name">{{ c.name }}</span>
            <span v-if="last && last.key === c.key" class="pill pill-last">지난번에 본 사업</span>
            <span v-else-if="c.draft" class="pill">초안</span>
          </div>
          <div class="card-law">{{ c.law }}</div>
          <p class="card-line">{{ c.line }}</p>
          <div class="card-foot">책 {{ c.count }}장 · 회계 프로그램 <span aria-hidden="true">→</span></div>
        </a>
        <div v-else class="card card-off" aria-disabled="true">
          <div class="card-head">
            <span class="card-name">{{ c.name }}</span>
            <span class="pill pill-off">준비 중</span>
          </div>
          <div class="card-law">{{ c.law }}</div>
          <p class="card-line">{{ c.line }}</p>
          <div class="card-foot">책을 쓰고 있습니다</div>
        </div>
      </template>
    </div>

    <h2 class="sec">조합원·투자자라면</h2>
    <a class="card owner" :href="withBase('/biz/owner')">
      <div class="card-head"><span class="card-name">{{ OWNER.title }}</span><span class="pill">초안</span></div>
      <div class="card-law">{{ OWNER.law }}</div>
      <p class="card-line">{{ OWNER.line }}</p>
      <div class="card-foot">책 {{ ownerCount }}장 <span aria-hidden="true">→</span></div>
    </a>

    <h2 class="sec">새 소식</h2>
    <NewsBoard :limit="3" />
    <p><a :href="withBase('/news/')">새 소식 모두 보기 →</a></p>

    <ProgramCta />

    <h2 class="sec">모든 사업이 함께 보는 자료</h2>
    <div class="more">
      <a v-for="m in more" :key="m.link" class="more-item" :href="withBase(m.link)">
        <b>{{ m.text }}</b><span>{{ m.note }}</span>
      </a>
    </div>

    <p class="asof">이 책은 2026년 12월 기준입니다.</p>
  </div>
</template>

<style scoped>
.portal { max-width: 1120px; margin: 0 auto; padding: 24px 24px 64px; word-break: keep-all; }
.quick {
  display: flex; align-items: center; gap: 14px; flex-wrap: wrap;
  margin: 0 0 20px; padding: 16px 22px; border-radius: 14px;
  background: var(--bk-green); color: #fff !important; text-decoration: none !important;
  box-shadow: 0 6px 18px rgba(12, 107, 77, 0.25);
}
.quick:hover { filter: brightness(1.06); }
.quick-badge { font-size: 13px; font-weight: 700; padding: 3px 10px; border-radius: 999px; background: rgba(255,255,255,0.22); }
.quick-text { font-size: 19px; font-weight: 800; }
.quick-arrow { margin-left: auto; font-size: 22px; font-weight: 800; }
.hero { padding: 28px 0 8px; }
.hero-name { margin: 0; font-size: 44px; line-height: 1.25; font-weight: 800; color: var(--bk-green-dark); letter-spacing: -0.02em; }
.hero-text { margin: 14px 0 6px; font-size: 24px; line-height: 1.5; font-weight: 700; color: var(--vp-c-text-1); }
.hero-sub { margin: 0; font-size: 17px; line-height: 1.7; color: var(--vp-c-text-2); }
.sec { margin: 40px 0 16px; font-size: 22px; font-weight: 800; color: var(--vp-c-text-1); border: 0; padding: 0; }
.grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 16px; }
.card {
  display: flex; flex-direction: column; gap: 4px;
  padding: 22px 22px 18px; border-radius: 16px;
  border: 2px solid var(--bk-green-line); background: var(--vp-c-bg);
  color: inherit !important; text-decoration: none !important;
  transition: border-color 0.15s, transform 0.15s, box-shadow 0.15s;
}
a.card:hover { border-color: var(--bk-green); transform: translateY(-3px); box-shadow: 0 8px 22px rgba(12, 107, 77, 0.15); }
.card-head { display: flex; align-items: center; gap: 8px; }
.card-name { font-size: 26px; font-weight: 800; color: var(--bk-green-dark); }
.card-law { font-size: 14px; font-weight: 600; color: var(--vp-c-text-2); }
.card-line { margin: 8px 0 14px; font-size: 16px; line-height: 1.6; color: var(--vp-c-text-1); flex: 1; }
.card-foot { font-size: 15px; font-weight: 700; color: var(--bk-green); }
.pill { font-size: 12px; font-weight: 700; padding: 2px 8px; border-radius: 999px; background: var(--bk-green-light); color: var(--bk-green-dark); }
.pill-last { background: var(--bk-green); color: #fff; }
.pill-off { background: var(--vp-c-default-soft); color: var(--vp-c-text-2); }
.card-off { border-style: dashed; border-color: var(--vp-c-divider); opacity: 0.7; }
.card-off .card-name { color: var(--vp-c-text-2); }
.card-off .card-foot { color: var(--vp-c-text-3); }
.more { display: grid; grid-template-columns: repeat(3, 1fr); gap: 10px; }
.more-item {
  display: flex; flex-direction: column; gap: 2px; padding: 14px 16px; border-radius: 12px;
  background: var(--vp-c-bg-soft); color: inherit !important; text-decoration: none !important;
}
.more-item:hover { background: var(--bk-green-light); }
.more-item b { font-size: 16px; }
.more-item span { font-size: 14px; color: var(--vp-c-text-2); }
.asof { margin-top: 32px; font-size: 14px; color: var(--vp-c-text-3); }
@media (max-width: 900px) { .grid, .more { grid-template-columns: repeat(2, 1fr); } }
@media (max-width: 560px) {
  .grid, .more { grid-template-columns: 1fr; }
  .hero-name { font-size: 34px; }
  .hero-text { font-size: 20px; }
}
</style>
