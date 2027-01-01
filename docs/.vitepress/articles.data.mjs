import { createContentLoader } from 'vitepress'

export default createContentLoader(
  ['guide/*.md', 'stages/*.md', 'redev/*.md', 'housing/*.md', 'garo/*.md', 'remodel/*.md', 'urban/*.md', 'owner/*.md', 'accounting/*.md', 'issues/*.md', 'reference/*.md', 'articles/*.md'],
  {
    transform(raw) {
      return raw
        .filter((p) => p.frontmatter && p.frontmatter.title)
        .map((p) => ({
          url: p.url,
          title: p.frontmatter.title,
          stage: p.frontmatter.stage || '전반',
          taxes: p.frontmatter.taxes || [],
          order: p.frontmatter.order ?? 999,
        }))
        .sort((a, b) => a.order - b.order || a.url.localeCompare(b.url))
    },
  },
)
