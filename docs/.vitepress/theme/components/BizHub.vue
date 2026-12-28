<script setup>
// 사업별 페이지: 위에는 그 사업의 책(이북) 목차, 맨 아래에는 녹색으로 강조한 회계 프로그램 버튼.
import { computed, onMounted } from 'vue'
import { useData, withBase } from 'vitepress'
import { BIZ, bizByKey, chaptersOf, rememberBiz } from '../biz.js'
import ProgramCta from './ProgramCta.vue'

const props = defineProps({ biz: { type: String, required: true } })
const { theme } = useData()
const b = bizByKey(props.biz)
const chapters = computed(() => chaptersOf(theme.value.sidebar, b))
const others = computed(() => BIZ.filter((x) => x.key !== b.key && chaptersOf(theme.value.sidebar, x).length > 0))

onMounted(() => { if (chapters.value.length && !b.noProgram) rememberBiz(b.key) })
</script>

<template>
  <div class="hub">
    <a class="back" :href="withBase('/')">← 대문으로</a>

    <header class="hub-head">
      <div class="hub-law">{{ b.law }}</div>
      <h1 class="hub-name">{{ b.title || b.name + ' 조합 회계·세무' }}</h1>
      <p class="hub-line">{{ b.line }}</p>
    </header>

    <template v-if="chapters.length">
      <p v-if="b.draft" class="draft">{{ b.draftText || '이 사업의 책은 초안입니다. 원문 대조가 끝나지 않은 내용은 본문에 "확인 필요" 상자로 표시했습니다.' }}</p>

      <h2 class="sec">책(이북) 목차</h2>
      <div class="start">
        <a class="start-main" :href="withBase(b.guide.link)">
          <span class="start-k">처음이라면</span>
          <b>{{ b.guide.text }}</b>
          <span aria-hidden="true">→</span>
        </a>
        <a v-for="x in (b.extra || [])" :key="x.link" class="start-sub" :href="withBase(x.link)">{{ x.text }}</a>
      </div>
      <ol class="toc">
        <li v-for="c in chapters" :key="c.link">
          <a :href="withBase(c.link)">{{ c.text }}</a>
        </li>
      </ol>
    </template>
    <div v-else class="soon">
      <b>{{ b.name }} 책은 지금 쓰고 있습니다.</b>
      <p>준비가 끝나면 이 자리에 목차가 열립니다. 회계 프로그램의 {{ b.name }} 유형도 함께 준비하고 있습니다. 그동안 다른 사업의 책과 프로그램은 그대로 쓸 수 있습니다.</p>
    </div>

    <ProgramCta v-if="!b.noProgram" :biz="chapters.length ? b.key : ''" />

    <template v-if="others.length">
      <h2 class="sec sec-small">다른 사업 보기</h2>
      <div class="others">
        <a v-for="o in others" :key="o.key" :href="withBase('/biz/' + o.key)">{{ o.name }}</a>
      </div>
    </template>
  </div>
</template>

<style scoped>
.hub { max-width: 960px; margin: 0 auto; padding: 24px 24px 64px; word-break: keep-all; }
.back { font-size: 15px; font-weight: 600; color: var(--bk-green) !important; text-decoration: none !important; }
.hub-head { margin: 14px 0 8px; padding: 26px 28px; border-radius: 16px; background: var(--bk-green-light); border-left: 8px solid var(--bk-green); }
.hub-law { font-size: 15px; font-weight: 700; color: var(--bk-green-dark); }
.hub-name { margin: 4px 0 6px; font-size: 36px; line-height: 1.3; font-weight: 800; color: var(--vp-c-text-1); border: 0; padding: 0; }
.hub-line { margin: 0; font-size: 18px; color: var(--vp-c-text-2); }
.draft { margin: 14px 0 0; padding: 10px 14px; border-radius: 10px; font-size: 15px; background: var(--vp-c-warning-soft); color: var(--vp-c-text-1); }
.sec { margin: 32px 0 14px; font-size: 22px; font-weight: 800; border: 0; padding: 0; color: var(--vp-c-text-1); }
.sec-small { font-size: 18px; margin-top: 28px; }
.start { display: flex; flex-wrap: wrap; gap: 10px; margin-bottom: 14px; }
.start-main {
  display: flex; align-items: center; gap: 12px; padding: 14px 20px; border-radius: 12px;
  border: 2px solid var(--bk-green); color: inherit !important; text-decoration: none !important; font-size: 18px;
}
.start-main:hover { background: var(--bk-green-light); }
.start-k { font-size: 13px; font-weight: 700; padding: 2px 8px; border-radius: 999px; background: var(--bk-green); color: #fff; }
.start-sub {
  display: flex; align-items: center; padding: 14px 18px; border-radius: 12px; font-size: 17px;
  background: var(--vp-c-bg-soft); color: inherit !important; text-decoration: none !important;
}
.start-sub:hover { background: var(--bk-green-light); }
.toc { list-style: none; padding: 0; margin: 0; display: grid; grid-template-columns: repeat(2, 1fr); gap: 8px; }
.toc li { margin: 0; }
.toc a {
  display: block; padding: 12px 16px; border-radius: 10px; font-size: 17px; font-weight: 600;
  border: 1px solid var(--vp-c-divider); color: var(--vp-c-text-1) !important; text-decoration: none !important;
}
.toc a:hover { border-color: var(--bk-green); background: var(--bk-green-light); }
.soon { margin-top: 24px; padding: 24px; border-radius: 14px; border: 2px dashed var(--vp-c-divider); }
.soon b { font-size: 19px; }
.soon p { margin: 6px 0 0; color: var(--vp-c-text-2); }
.others { display: flex; flex-wrap: wrap; gap: 8px; }
.others a {
  padding: 8px 16px; border-radius: 999px; font-size: 16px; font-weight: 600;
  background: var(--vp-c-bg-soft); color: var(--vp-c-text-1) !important; text-decoration: none !important;
}
.others a:hover { background: var(--bk-green-light); color: var(--bk-green-dark) !important; }
@media (max-width: 640px) {
  .toc { grid-template-columns: 1fr; }
  .hub-name { font-size: 28px; }
}
</style>
