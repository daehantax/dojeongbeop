import { defineConfig } from 'vitepress'

const practice = [
  ['01-추진위원회', '1. 추진위원회'],
  ['02-조합설립', '2. 조합설립'],
  ['03-사업시행계획', '3. 사업시행계획인가'],
  ['04-분양신청-관리처분', '4. 분양신청·관리처분'],
  ['05-이주-철거-착공', '5. 이주·철거·착공'],
  ['06-일반분양', '6. 일반분양'],
  ['07-준공-이전고시', '7. 준공·이전고시'],
  ['08-해산-청산', '8. 해산·청산'],
]
const tax = [
  ['법인세', '법인세'],
  ['부가가치세', '부가가치세'],
  ['취득세-재산세', '취득세·재산세·종부세'],
  ['원천세-지급명세서', '원천세·지급명세서'],
  ['조합원-양도소득세', '조합원 양도소득세'],
]

export default defineConfig({
  lang: 'ko-KR',
  title: '도정법 회계·세무',
  description: '정비사업조합 실무자를 위한 단계별 회계·세무 가이드',
  base: '/dojeongbeop/',
  lastUpdated: true,
  cleanUrls: true,
  themeConfig: {
    nav: [
      { text: '이 책 보는 법', link: '/guide/이-책을-보는-법' },
      { text: '단계별 실무', link: '/practice/01-추진위원회' },
      { text: '세목별 정리', link: '/tax/법인세' },
      { text: '쟁점 모음', link: '/issues/자주-생기는-쟁점' },
      { text: '검수 결과', link: '/review/검수-결과' },
    ],
    sidebar: [
      { text: '시작', items: [
        { text: '이 책 보는 법', link: '/guide/이-책을-보는-법' },
        { text: '조합 세무 한눈에 보기', link: '/guide/조합-세무-한눈에' },
      ] },
      { text: '단계별 실무', items: practice.map(([f, t]) => ({ text: t, link: `/practice/${f}` })) },
      { text: '세목별 정리', items: tax.map(([f, t]) => ({ text: t, link: `/tax/${f}` })) },
      { text: '회계', items: [
        { text: '조합 회계처리 기준과 분개', link: '/accounting/회계처리-기준' },
      ] },
      { text: '쟁점', items: [
        { text: '자주 생기는 쟁점', link: '/issues/자주-생기는-쟁점' },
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
      copyright: '대한세무법인',
    },
  },
})
