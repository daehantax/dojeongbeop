---
title: 세목별 색인
---

<script setup>
import { withBase } from 'vitepress'
import { data as pages } from './.vitepress/articles.data.mjs'
const order = ['법인세', '부가가치세', '취득세', '보유세', '원천세', '양도소득세', '종합소득세', '배당소득세', '재건축부담금', '회계', '전반']
const groups = order
  .map((t) => ({ tax: t, items: pages.filter((p) => p.taxes.includes(t)) }))
  .filter((g) => g.items.length)
</script>

# 세목별 색인

각 페이지 머리말(frontmatter)의 `taxes` 값을 모아 자동으로 만든 목록입니다.

<div v-for="g in groups" :key="g.tax">
  <h2>{{ g.tax }}</h2>
  <ul>
    <li v-for="p in g.items" :key="p.url"><a :href="withBase(p.url)">{{ p.title }}</a> <small>({{ p.stage }})</small></li>
  </ul>
</div>
