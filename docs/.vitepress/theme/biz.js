// 대문(첫 화면)과 사업별 페이지가 함께 쓰는 사업 목록.
//
// 각 사업의 책 목차(장 목록)는 여기 적지 않고 config.mjs 의 사이드바에서 가져온다.
// prefix 로 시작하는 링크가 사이드바에 있으면 그 사업 카드가 켜지고, 없으면 "준비 중"으로 보인다.
// 그래서 새 트랙(예: 도시개발 /urban/)이 사이드바에 들어오면 대문 카드가 저절로 켜진다.

export const APP_URL = '/dojeongbeop/app/'
export const REMODEL_CALC_URL = '/dojeongbeop/app/remodel.html'

// 로그인 여부: 조합 프로그램(app/)이 쓰는 Supabase 로그인 정보가 같은 사이트 저장소에 남아 있는지만 본다.
export const SB_AUTH_KEY = 'sb-xojwrvszwjtqsufivwvd-auth-token'
// 지난번에 본 사업을 기억하는 열쇠
export const LAST_BIZ_KEY = 'dj_last_biz'

export const BIZ = [
  {
    key: 'rebuild',
    name: '재건축',
    law: '도시정비법',
    line: '낡은 아파트를 허물고 다시 짓는 사업',
    prefix: '/stages/',
    guide: { text: '이 책을 보는 법', link: '/guide/이-책을-보는-법' },
    extra: [{ text: '사업 전체 한눈에', link: '/guide/사업-한눈에' }],
    draft: false,
  },
  {
    key: 'redev',
    name: '재개발',
    law: '도시정비법',
    line: '낡은 주택가를 통째로 정비하는 사업',
    prefix: '/redev/',
    guide: { text: '재개발 트랙 보는 법', link: '/redev/' },
    draft: true,
  },
  {
    key: 'housing',
    name: '주택조합',
    law: '주택법',
    line: '조합원을 모아 땅을 사고 집을 짓는 지역·직장주택조합',
    prefix: '/housing/',
    guide: { text: '주택조합 트랙 보는 법', link: '/housing/' },
    draft: true,
  },
  {
    key: 'garo',
    name: '가로주택정비',
    law: '소규모주택정비법',
    line: '도로로 둘러싸인 한 블록을 작게 정비하는 사업',
    prefix: '/garo/',
    guide: { text: '가로주택 트랙 보는 법', link: '/garo/' },
    draft: true,
  },
  {
    key: 'remodel',
    name: '리모델링',
    law: '주택법',
    line: '아파트를 허물지 않고 늘리고 고치는 사업',
    prefix: '/remodel/',
    guide: { text: '리모델링 트랙 보는 법', link: '/remodel/' },
    calc: { text: '리모델링 계산 화면', link: REMODEL_CALC_URL },
    draft: true,
  },
  {
    key: 'urban',
    name: '도시개발',
    law: '도시개발법',
    line: '환지 방식과 수용 방식으로 새 시가지를 만드는 도시개발사업',
    prefix: '/urban/',
    guide: { text: '도시개발 트랙 보는 법', link: '/urban/' },
    draft: true,
  },
]

// 사업이 아니라 사람 기준의 트랙. 조합 프로그램과 이어지지 않는다.
export const OWNER = {
  key: 'owner',
  name: '조합원·투자자',
  title: '조합원·투자자 세금',
  law: '취득세·보유세·양도세·상속세·증여세',
  line: '살 때, 갖고 있을 때, 입주권이 될 때, 팔 때, 물려줄 때 개인이 내는 세금',
  prefix: '/owner/',
  guide: { text: '조합원·투자자 세금 보는 법', link: '/owner/' },
  draft: true,
  draftText: '초안입니다. 2026년 12월 28일 현재 법령을 기준으로 적었습니다.',
  noProgram: true,
}

export const bizByKey = (k) => (k === OWNER.key ? OWNER : BIZ.find((b) => b.key === k))

// 사이드바에서 prefix 로 시작하는 장 목록을 꺼낸다(보는 법 페이지 자체는 뺀다).
export function chaptersOf(sidebar, biz) {
  const out = []
  const walk = (items) => {
    for (const it of items || []) {
      if (it.items) walk(it.items)
      else if (it.link && it.link.startsWith(biz.prefix) && it.link !== biz.prefix) out.push({ text: it.text, link: it.link })
    }
  }
  walk(Array.isArray(sidebar) ? sidebar : Object.values(sidebar || {}).flat())
  return out
}

export function isReady(sidebar, biz) {
  return chaptersOf(sidebar, biz).length > 0
}

export function rememberBiz(key) {
  try { localStorage.setItem(LAST_BIZ_KEY, key) } catch (e) { /* 저장 못 해도 그만 */ }
}

export function readLastBiz() {
  try { return localStorage.getItem(LAST_BIZ_KEY) } catch (e) { return null }
}

// 로그인 정보가 있으면 true. 기한이 지났어도 새로고침 열쇠가 있으면 프로그램이 다시 이어 주므로 있다고 본다.
export function isLoggedIn() {
  try {
    const raw = localStorage.getItem(SB_AUTH_KEY)
    if (!raw) return false
    const v = JSON.parse(raw)
    return !!(v && (v.refresh_token || v.access_token || (v.currentSession && v.currentSession.access_token)))
  } catch (e) { return false }
}
