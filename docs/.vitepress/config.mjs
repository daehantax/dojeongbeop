import { defineConfig } from 'vitepress'
import { bookStyle } from './book-style.mjs'
import { editMarks } from './edit-marks.mjs'

const stages = [
  ['01-정비구역-지정', '1. 정비구역 지정'],
  ['02-추진위원회', '2. 추진위원회'],
  ['03-조합설립', '3. 조합설립인가'],
  ['04-시공자-선정', '4. 시공자 선정'],
  ['05-사업시행계획인가', '5. 사업시행계획인가'],
  ['06-분양신청-종전자산평가', '6. 분양신청·종전자산 평가'],
  ['07-관리처분계획인가', '7. 관리처분계획인가'],
  ['08-이주-철거-착공', '8. 이주·철거·착공'],
  ['09-일반분양', '9. 일반분양'],
  ['10-공사기간-조합운영', '10. 공사 기간 조합 운영'],
  ['11-준공-입주', '11. 준공인가·입주'],
  ['12-이전고시', '12. 이전고시·보존등기'],
  ['13-청산금-재건축부담금', '13. 청산금·재건축부담금'],
  ['14-해산-청산', '14. 해산·청산'],
]

const redevStages = [
  ['01-정비구역-지정', '1. 정비구역 지정'],
  ['02-추진위원회', '2. 추진위원회'],
  ['03-조합설립', '3. 조합설립인가'],
  ['04-시공자-선정', '4. 시공자 선정'],
  ['05-사업시행계획인가', '5. 사업시행계획인가'],
  ['06-분양신청-종전자산평가', '6. 분양신청·종전자산 평가'],
  ['07-관리처분계획인가', '7. 관리처분계획인가'],
  ['08-이주-철거-착공', '8. 이주·철거·착공'],
  ['09-일반분양', '9. 일반분양'],
  ['10-공사기간-조합운영', '10. 공사 기간 조합 운영'],
  ['11-준공-입주', '11. 준공인가·입주'],
  ['12-이전고시', '12. 이전고시'],
  ['13-청산금-현금청산', '13. 청산금·현금청산'],
  ['14-해산-청산', '14. 해산·청산'],
  ['15-도시정비형-재개발', '별도. 도시정비형 재개발(도심 오피스·상가)'],
]

const housingStages = [
  ['01-사업구상-모집주체', '1. 사업 구상·모집주체'],
  ['02-조합원-모집신고', '2. 조합원 모집 신고'],
  ['03-가입-가입비', '3. 가입·가입비'],
  ['04-조합설립인가', '4. 조합설립인가'],
  ['05-업무대행-자금관리', '5. 업무대행·자금관리'],
  ['06-토지확보-매도청구', '6. 토지 확보·매도청구'],
  ['07-사업계획승인', '7. 사업계획승인'],
  ['08-시공자-계약-착공', '8. 시공자 계약·착공'],
  ['09-분담금-중도금', '9. 분담금·중도금'],
  ['10-일반분양', '10. 일반분양'],
  ['11-공사기간-조합운영', '11. 공사 기간 조합 운영'],
  ['12-사용검사-입주', '12. 사용검사·입주'],
  ['13-탈퇴-제명-분쟁', '13. 탈퇴·제명·분쟁'],
  ['14-해산-청산', '14. 해산·청산'],
  ['15-리모델링주택조합', '부록. 리모델링주택조합'],
]

const garoStages = [
  ['01-사업대상-확인', '1. 사업 대상 확인'],
  ['02-조합설립-준비', '2. 조합설립 준비'],
  ['03-조합설립인가', '3. 조합설립인가'],
  ['04-시공자-선정', '4. 시공자 선정'],
  ['05-건축심의-통합심의', '5. 건축심의·통합심의'],
  ['06-분양신청-종전자산평가', '6. 분양신청·종전자산 평가'],
  ['07-사업시행계획인가', '7. 사업시행계획인가'],
  ['08-매도청구-현금청산', '8. 매도청구·현금청산'],
  ['09-이주-철거-착공', '9. 이주·철거·착공'],
  ['10-일반분양', '10. 일반분양'],
  ['11-공사기간-조합운영', '11. 공사 기간 조합 운영'],
  ['12-준공-입주', '12. 준공·입주'],
  ['13-이전고시-청산금', '13. 이전고시·청산금'],
  ['14-해산-청산', '14. 해산·청산'],
]

const remodelStages = [
  ['01-사업검토-기본계획', '1. 사업 검토·기본계획'],
  ['02-추진위원회', '2. 추진위원회'],
  ['03-조합설립', '3. 조합설립 결의·인가'],
  ['04-1차-안전진단', '4. 안전진단'],
  ['05-시공자-선정', '5. 시공자 선정'],
  ['06-건축심의-안전성검토', '6. 건축심의·안전성 검토'],
  ['07-권리변동계획-허가', '7. 권리변동계획·허가'],
  ['08-매도청구', '8. 매도청구'],
  ['09-이주-착공-2차안전진단', '9. 이주·착공·상세 안전진단'],
  ['10-일반분양', '10. 일반분양'],
  ['11-공사기간-조합운영', '11. 공사 기간 조합 운영'],
  ['12-사용검사-입주', '12. 사용검사·입주'],
  ['13-권리확정-등기-정산', '13. 권리 확정·등기·정산'],
  ['14-해산-청산', '14. 해산·청산'],
  ['15-부록-입주자대표회의', '부록. 입주자대표회의 방식'],
]

const urbanStages = [
  ['01-구역지정-시행방식', '1. 구역 지정과 시행 방식'],
  ['02-조합설립-준비-동의', '2. 조합설립 준비와 동의'],
  ['03-조합설립인가', '3. 조합설립인가'],
  ['04-개발계획-실시계획', '4. 개발계획과 실시계획 인가'],
  ['05-시공자-업무대행-자금', '5. 시공자, 업무대행, 자금'],
  ['06-환지계획', '6. 환지계획'],
  ['07-환지예정지-지정', '7. 환지예정지 지정'],
  ['08-지장물보상-착공', '8. 지장물 보상과 착공'],
  ['09-체비지-매각', '9. 체비지 매각'],
  ['10-공사기간-조합운영', '10. 공사 기간의 조합 운영'],
  ['11-준공검사-공공시설귀속', '11. 준공검사와 공공시설의 귀속'],
  ['12-환지처분-등기', '12. 환지처분과 등기'],
  ['13-청산금', '13. 청산금'],
  ['14-해산-청산', '14. 해산·청산'],
]

const ownerStages = [
  ['01-살-때', '1. 살 때'],
  ['02-갖고-있을-때', '2. 갖고 있을 때'],
  ['03-입주권이-될-때', '3. 입주권이 될 때'],
  ['04-팔-때', '4. 팔 때'],
  ['05-물려줄-때', '5. 물려줄 때(증여·상속)'],
]

export default defineConfig({
  lang: 'ko-KR',
  title: '정비사업 회계·세무',
  description: '재건축·재개발·가로주택·주택조합·리모델링·도시개발 조합 실무자를 위한 단계별 회계·세무 가이드',
  base: '/dojeongbeop/',
  lastUpdated: true,
  head: [
    ['link', { rel: 'stylesheet', href: 'https://cdn.jsdelivr.net/gh/orioncactus/pretendard@v1.3.9/dist/web/static/pretendard.min.css' }],
  ],
  markdown: {
    config: (md) => { md.use(bookStyle); md.use(editMarks) },
  },
  cleanUrls: true,
  srcExclude: ['_design/**'],
  themeConfig: {
    nav: [
      { text: '사업 고르기', items: [
        { text: '재건축', link: '/biz/rebuild' },
        { text: '재개발', link: '/biz/redev' },
        { text: '주택조합', link: '/biz/housing' },
        { text: '가로주택정비', link: '/biz/garo' },
        { text: '리모델링', link: '/biz/remodel' },
        { text: '도시개발', link: '/biz/urban' },
        { text: '조합원·투자자 세금', link: '/biz/owner' },
      ] },
      { text: '새 소식', link: '/news/' },
      { text: '문답 찾기', link: '/문답-찾기' },
      { text: '핵심 쟁점', link: '/issues/핵심-쟁점' },
      { text: '예규·판례', link: '/reference/예규-판례' },
      { text: '검수 결과', link: '/review/검수-결과' },
      { text: '조합 회계·세무 프로그램', link: 'https://daehantax.github.io/dojeongbeop/app/', target: '_self' },
    ],
    sidebar: [
      { text: '시작', items: [
        { text: '이 책을 보는 법', link: '/guide/이-책을-보는-법' },
        { text: '사업 전체 한눈에', link: '/guide/사업-한눈에' },
      ] },
      { text: '재건축 14단계', items: stages.map(([f, t]) => ({ text: t, link: `/stages/${f}` })) },
      { text: '재개발 트랙(초안)', collapsed: true, items: [
        { text: '재개발 트랙 보는 법', link: '/redev/' },
        ...redevStages.map(([f, t]) => ({ text: t, link: `/redev/${f}` })),
      ] },
      { text: '주택조합 트랙(초안)', collapsed: true, items: [
        { text: '주택조합 트랙 보는 법', link: '/housing/' },
        ...housingStages.map(([f, t]) => ({ text: t, link: `/housing/${f}` })),
      ] },
      { text: '가로주택 트랙(초안)', collapsed: true, items: [
        { text: '가로주택 트랙 보는 법', link: '/garo/' },
        ...garoStages.map(([f, t]) => ({ text: t, link: `/garo/${f}` })),
      ] },
      { text: '리모델링 트랙(초안)', collapsed: true, items: [
        { text: '리모델링 트랙 보는 법', link: '/remodel/' },
        ...remodelStages.map(([f, t]) => ({ text: t, link: `/remodel/${f}` })),
      ] },
      { text: '도시개발 트랙(집필 중)', collapsed: true, items: [
        { text: '도시개발 트랙 보는 법', link: '/urban/' },
        ...urbanStages.map(([f, t]) => ({ text: t, link: `/urban/${f}` })),
      ] },
      { text: '조합원·투자자 세금 트랙(초안)', collapsed: true, items: [
        { text: '조합원·투자자 세금 보는 법', link: '/owner/' },
        ...ownerStages.map(([f, t]) => ({ text: t, link: `/owner/${f}` })),
      ] },
      { text: '회계', items: [
        { text: '회계처리 기준과 분개 모음', link: '/accounting/회계처리-기준' },
      ] },
      { text: '쟁점·자료', items: [
        { text: '새 소식(법 개정·판례·해석)', link: '/news/' },
        { text: '쟁점 문답 찾아보기', link: '/문답-찾기' },
        { text: '단계를 넘나드는 핵심 쟁점', link: '/issues/핵심-쟁점' },
        { text: '예규·판례 모음', link: '/reference/예규-판례' },
        { text: '용어 풀이', link: '/reference/용어-풀이' },
      ] },
      { text: '조문 해설', items: [
        { text: '제38조 조합의 법인격', link: '/articles/038-조합의-법인격' },
        { text: '제74조 관리처분계획의 인가', link: '/articles/074-관리처분계획의-인가' },
      ] },
      { text: '색인·검수', items: [
        { text: '세목별 색인', link: '/index-tax' },
        { text: '단계별 색인', link: '/index-stage' },
        { text: '검수 결과', link: '/review/검수-결과' },
      ] },
    ],
    outline: { level: [2, 3], label: '이 페이지' },
    docFooter: { prev: '이전', next: '다음' },
    lastUpdated: { text: '마지막 수정' },
    search: {
      provider: 'local',
      options: {
        detailedView: true,
        miniSearch: {
          // 한글은 조사가 붙어 띄어쓰기 단위로는 잘 안 찾아진다.
          // 낱말의 뒷부분도 색인해서 '비례율'로 '최종비례율이'를 찾게 한다.
          options: {
            tokenize: (text) => {
              const words = text.split(/[\s\-.,;:!?'"()\[\]{}<>~·…|/\\=+*#%]+/u).filter(Boolean)
              const out = []
              for (const w of words) {
                out.push(w)
                if (/[가-힣]/.test(w) && w.length > 2) {
                  for (let i = 1; i < w.length - 1; i++) out.push(w.slice(i))
                }
              }
              return out
            },
          },
          searchOptions: {
            tokenize: (text) => text.split(/[\s\-.,;:!?'"()\[\]{}<>~·…|/\\=+*#%]+/u).filter(Boolean),
            prefix: true,
            fuzzy: 0.15,
            combineWith: 'AND',
            boost: { title: 4, titles: 2, text: 1 },
          },
        },
        translations: {
          button: { buttonText: '검색', buttonAriaLabel: '검색' },
          modal: {
            noResultsText: '결과 없음',
            resetButtonTitle: '지우기',
            footer: { selectText: '선택', navigateText: '이동', closeText: '닫기' },
          },
        },
      },
    },
    footer: {
      message: '이 자료는 일반적인 정보 제공용이며 개별 사안에 대한 세무·법률 자문이 아닙니다. 법령 원문은 저작권 보호 대상이 아닙니다(저작권법 제7조).',
      copyright: '저작 : 대한세무법인 이석제세무사 임성진세무사',
    },
  },
})
