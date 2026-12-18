// 기본 테마에 「주택과 세금」 책자식 모양(custom.css)을 덧입히고,
// 기본 꼬리말이 안 보이는 본문 페이지(사이드바 있는 페이지)에도 면책 문구와 저작 표시를 붙인다.
import { h } from 'vue'
import { useData } from 'vitepress'
import DefaultTheme from 'vitepress/theme'
import './custom.css'

const DocNotice = {
  setup() {
    const { theme } = useData()
    return () => {
      const f = theme.value.footer || {}
      return h('div', { class: 'doc-notice' }, [
        f.message ? h('p', f.message) : null,
        f.copyright ? h('p', { class: 'doc-notice-by' }, f.copyright) : null,
      ])
    }
  },
}

export default {
  extends: DefaultTheme,
  Layout() {
    return h(DefaultTheme.Layout, null, {
      'doc-after': () => h(DocNotice),
    })
  },
}
