// 기본 테마에 「주택과 세금」 책자식 모양(custom.css)을 덧입히고,
// 기본 꼬리말이 안 보이는 본문 페이지(사이드바 있는 페이지)에도 면책 문구와 저작 표시를 붙인다.
import { h } from 'vue'
import { useData } from 'vitepress'
import DefaultTheme from 'vitepress/theme'
import './custom.css'
import PortalHome from './components/PortalHome.vue'
import BizHub from './components/BizHub.vue'
import ProgramCta from './components/ProgramCta.vue'
import NewsBoard from './components/NewsBoard.vue'
import BookEdit from './components/BookEdit.vue'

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

// 책 장 끝에 그 장과 관련된 새 소식을 붙인다. 소식이 없으면 아무것도 나오지 않는다.
// 근거 자료 자리에 <NewsBoard page="..." refs />를 직접 넣은 장은 머리말에 newsInline: true 를 적어 겹치지 않게 한다.
const ChapterNews = {
  setup() {
    const { page, frontmatter } = useData()
    return () => {
      if (frontmatter.value.newsInline) return null
      const url = '/' + page.value.relativePath.replace(/\.md$/, '')
      return h(NewsBoard, { page: url, key: url })
    }
  },
}

export default {
  extends: DefaultTheme,
  // 대문(PortalHome), 사업별 페이지(BizHub), 녹색 프로그램 상자(ProgramCta)를 마크다운에서 바로 쓰게 등록한다.
  enhanceApp({ app }) {
    app.component('PortalHome', PortalHome)
    app.component('BizHub', BizHub)
    app.component('ProgramCta', ProgramCta)
    app.component('NewsBoard', NewsBoard)
  },
  Layout() {
    return h(DefaultTheme.Layout, null, {
      'doc-after': () => [h(ChapterNews), h(DocNotice)],
      // 책 고치기(주소 끝에 ?edit 을 붙여 연다. 편집자만 쓸 수 있다)
      'layout-bottom': () => h(BookEdit),
    })
  },
}
