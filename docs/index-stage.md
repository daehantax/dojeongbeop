---
title: 단계별 색인
---

<script setup>
import { withBase } from 'vitepress'
import { data as pages } from './.vitepress/articles.data.mjs'
const order = ['구역지정', '추진위', '조합설립', '실시계획', '시공자선정', '사업시행', '분양신청', '관리처분', '환지계획', '환지예정지', '이주·철거', '일반분양', '체비지', '공사기간', '준공', '이전고시', '환지처분', '청산금', '청산', '전반']
const groups = order
  .map((s) => ({ stage: s, items: pages.filter((p) => p.stage === s) }))
  .filter((g) => g.items.length)
</script>

# 단계별 색인

각 페이지 머리말의 `stage` 값을 모아 자동으로 만든 목록입니다.

<div v-for="g in groups" :key="g.stage">
  <h2>{{ g.stage }}</h2>
  <ul>
    <li v-for="p in g.items" :key="p.url"><a :href="withBase(p.url)">{{ p.title }}</a></li>
  </ul>
</div>
