<script setup>
// 녹색으로 크게 강조한 "조합 회계·세무 프로그램" 들어가기 상자.
// 대문 아래쪽과 사업별 페이지 맨 아래에 놓는다.
import { ref, onMounted } from 'vue'
import { APP_URL, bizByKey, isLoggedIn, rememberBiz } from '../biz.js'

const props = defineProps({ biz: { type: String, default: '' } })
const b = props.biz ? bizByKey(props.biz) : null
const loggedIn = ref(false)
onMounted(() => { loggedIn.value = isLoggedIn() })

const go = () => { if (b) rememberBiz(b.key) }
</script>

<template>
  <section class="pcta">
    <div class="pcta-top">
      <span class="pcta-tag">시험판</span>
      <h2 class="pcta-title">{{ b ? b.name + ' ' : '' }}조합 회계·세무 프로그램</h2>
      <p class="pcta-lead">이 책의 회계 기준대로 만든 웹 장부입니다. 사업 유형을 고르면 그 사업에 맞는 계정과 화면으로 움직입니다.</p>
    </div>
    <ul class="pcta-feat">
      <li>통장 내역 올리기</li>
      <li>전표 결재</li>
      <li>시산표·원장</li>
      <li>결산서</li>
      <li>분담금 수납·연체</li>
      <li>더존 내보내기</li>
    </ul>
    <div class="pcta-act">
      <a class="pcta-btn" :href="APP_URL" target="_self" @click="go">
        {{ loggedIn ? '내 프로그램 바로가기' : '프로그램 열기' }} <span aria-hidden="true">→</span>
      </a>
      <a v-if="b && b.calc" class="pcta-btn2" :href="b.calc.link" target="_self" @click="go">{{ b.calc.text }}</a>
    </div>
    <p class="pcta-foot" v-if="!loggedIn">처음이면 이메일로 가입하고, 확인 메일의 링크를 누른 뒤 로그인합니다.</p>
  </section>
</template>

<style scoped>
.pcta {
  margin: 48px 0 16px;
  padding: 32px 32px 28px;
  border-radius: 18px;
  background: linear-gradient(135deg, #0c6b4d 0%, #12936a 60%, #18a878 100%);
  color: #fff;
  box-shadow: 0 10px 30px rgba(12, 107, 77, 0.25);
}
.pcta-tag {
  display: inline-block;
  font-size: 13px;
  font-weight: 700;
  padding: 2px 10px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.2);
}
.pcta-title {
  margin: 10px 0 6px;
  padding: 0;
  border: 0;
  font-size: 30px;
  line-height: 1.35;
  font-weight: 800;
  color: #fff;
  letter-spacing: -0.01em;
}
.pcta-lead { margin: 0; font-size: 17px; line-height: 1.7; color: rgba(255, 255, 255, 0.92); word-break: keep-all; }
.pcta-feat { list-style: none; display: flex; flex-wrap: wrap; gap: 8px; padding: 0; margin: 18px 0 22px; }
.pcta-feat li {
  margin: 0;
  font-size: 15px;
  line-height: 1.4;
  padding: 6px 12px;
  border-radius: 8px;
  background: rgba(255, 255, 255, 0.14);
  border: 1px solid rgba(255, 255, 255, 0.25);
}
.pcta-act { display: flex; flex-wrap: wrap; gap: 12px; align-items: center; }
.pcta-btn {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  padding: 14px 28px;
  border-radius: 12px;
  background: #fff;
  color: #0c6b4d !important;
  font-size: 19px;
  font-weight: 800;
  text-decoration: none !important;
  box-shadow: 0 4px 14px rgba(0, 0, 0, 0.15);
  transition: transform 0.15s;
}
.pcta-btn:hover { transform: translateY(-2px); }
.pcta-btn2 {
  padding: 13px 20px;
  border-radius: 12px;
  border: 2px solid rgba(255, 255, 255, 0.7);
  color: #fff !important;
  font-size: 16px;
  font-weight: 700;
  text-decoration: none !important;
}
.pcta-foot { margin: 14px 0 0; font-size: 14px; color: rgba(255, 255, 255, 0.8); }
@media (max-width: 640px) {
  .pcta { padding: 24px 20px; }
  .pcta-title { font-size: 24px; }
  .pcta-btn { width: 100%; justify-content: center; }
}
</style>
