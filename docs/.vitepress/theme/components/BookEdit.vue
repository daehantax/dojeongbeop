<script setup>
// 이북 고치기: 로그인한 편집자만 쓴다. 고친 글은 Supabase의 book_edits에 모이고, 검토한 뒤 원고에 반영한다.
import { ref, computed, onMounted, onBeforeUnmount, watch, nextTick } from 'vue'
import { useData, useRoute } from 'vitepress'
import { toMd, setMd, isBadge } from '../edit-text.mjs'

const URL_ = 'https://xojwrvszwjtqsufivwvd.supabase.co', KEY = 'sb_publishable_l656Cj1PnAgm6A4kjZ3mgw_Scuv0jna' // 공개 키
const FLAG = 'book-edit-on'
const { page } = useData(), route = useRoute()
const on = ref(false), ready = ref(false), show = ref(''), msg = ref(''), bad = ref(false), busy = ref(false)
const email = ref(''), pw = ref(''), edits = ref([]), cur = ref(null), noteOpen = ref(false), note = ref(''), pos = ref({})
let sb = null, orig = new WeakMap(), saving = null, timer = 0, noteEl = null
const here = computed(() => edits.value.filter((e) => e.path === page.value.relativePath))
const KIND = { edit: '고침', remove: '빼기', note: '메모' }
const say = (t, b = false) => { msg.value = t; bad.value = b; clearTimeout(timer); if (!b) timer = setTimeout(() => { msg.value = '' }, 4000) }
const store = { get: () => { try { return localStorage.getItem(FLAG) } catch { return null } }, set: (v) => { try { v ? localStorage.setItem(FLAG, '1') : localStorage.removeItem(FLAG) } catch { /* 저장이 막힌 창 */ } } }
const run = async (p) => { const { data, error } = await p; if (error) throw new Error(error.message); return data }

async function start() {
  on.value = true
  try {
    if (!sb) sb = (await import('@supabase/supabase-js')).createClient(URL_, KEY)
    const { data } = await sb.auth.getSession()
    if (!data.session) { show.value = 'login'; return }
    const me = await run(sb.from('book_editors').select('user_id').limit(1))
    if (!me.length) { show.value = 'login'; say('이 계정에는 고치기 권한이 없습니다. 다른 계정으로 로그인합니다.', true); return }
    show.value = ''; ready.value = true; store.set(true)
    document.documentElement.classList.add('be-on')
    await load(); await paint()
  } catch (e) { say('연결하지 못했습니다. 인터넷을 확인하고 다시 누릅니다. (' + e.message + ')', true) }
}
async function login() {
  busy.value = true
  const { error } = await sb.auth.signInWithPassword({ email: email.value.trim(), password: pw.value })
  busy.value = false; pw.value = ''
  if (error) return say(/Invalid login/i.test(error.message) ? '이메일 또는 비밀번호가 맞지 않습니다.' : error.message, true)
  msg.value = ''; await start()
}
async function stop() {
  if (cur.value && !(await commit())) return
  store.set(false); location.href = location.pathname
}
async function load() {
  edits.value = await run(sb.from('book_edits').select('*').in('status', ['pending', 'held']).order('created_at', { ascending: false }).limit(1000))
}
const blocks = () => [...document.querySelectorAll('.vp-doc [data-ln]')]
async function paint() {
  await nextTick()
  for (const el of blocks()) if (!orig.has(el)) orig.set(el, toMd(el))
  for (const el of document.querySelectorAll('.be-edited,.be-removed,.be-noted')) { if (el.classList.contains('be-edited')) setMd(el, orig.get(el)); el.classList.remove('be-edited', 'be-removed', 'be-noted') }
  for (const e of here.value) {
    const el = find(e); if (!el) continue
    if (e.kind === 'edit') { setMd(el, e.after_md); el.classList.add('be-edited') } else el.classList.add(e.kind === 'remove' ? 'be-removed' : 'be-noted')
  }
}
function find(e) {
  const c = blocks().filter((el) => el.tagName.toLowerCase() === e.tag && orig.get(el) === e.before_md)
  return c.sort((a, b) => Math.abs(a.dataset.ln - e.line_hint) - Math.abs(b.dataset.ln - e.line_hint))[0]
}
const rowOf = (el, kind) => here.value.find((e) => (kind === 'note' ? e.kind === 'note' : e.kind !== 'note') && find(e) === el)

function place() { const el = cur.value; if (!el) return; const r = el.getBoundingClientRect(); pos.value = { top: r.bottom + scrollY + 6 + 'px', left: Math.max(8, Math.min(r.left, innerWidth - 340)) + 'px' } }
function open(el, ev) {
  msg.value = ''; cur.value = el; noteOpen.value = false; note.value = rowOf(el, 'note')?.note || ''
  ;[...el.children].forEach((c) => { if (isBadge(c) || /^(UL|OL)$/.test(c.tagName)) c.contentEditable = 'false' })
  el.contentEditable = 'true'; el.classList.add('be-cur')
  el.dataset.start = toMd(el)
  el.focus({ preventScroll: true })
  const r = document.caretRangeFromPoint ? document.caretRangeFromPoint(ev.clientX, ev.clientY) : null
  if (r && el.contains(r.startContainer)) { const s = getSelection(); s.removeAllRanges(); s.addRange(r) }
  place()
}
function close() {
  const el = cur.value; if (!el) return
  el.removeAttribute('contenteditable'); el.classList.remove('be-cur'); delete el.dataset.start; el.blur()
  ;[...el.children].forEach((c) => c.removeAttribute('contenteditable')); cur.value = null; noteOpen.value = false
}
function cancel() { const el = cur.value; if (el) { setMd(el, el.dataset.start); close(); msg.value = '' } }
// 저장: 바뀐 것이 없으면 그냥 닫는다. 실패하면 칸을 열어 둔다.
function commit() { return saving || (saving = doCommit().finally(() => { saving = null })) }
async function doCommit() {
  const el = cur.value; if (!el) return true
  const now = toMd(el), start = el.dataset.start
  if (now === start) { close(); return true }
  if (!now) { say('글이 모두 지워졌습니다. 이 부분을 없애려면 [빼기]를 누릅니다.', true); return false }
  return put(el, now === orig.get(el) ? 'back' : 'edit', now)
}
async function put(el, kind, after, text) {
  try {
    const old = rowOf(el, kind === 'note' ? 'note' : 'edit'), t = new Date().toISOString()
    if (kind === 'back') { if (old) await run(sb.from('book_edits').update({ status: 'withdrawn', updated_at: t }).eq('id', old.id).select('id')) }
    else if (old) { const d = await run(sb.from('book_edits').update({ kind, after_md: after ?? null, note: text ?? null, status: 'pending', updated_at: t }).eq('id', old.id).select('id')); if (!d.length) throw new Error('이미 반영된 부분입니다. 화면을 새로 고칩니다.') }
    else await run(sb.from('book_edits').insert({ path: page.value.relativePath, tag: el.tagName.toLowerCase(), line_hint: +el.dataset.ln, kind, before_md: orig.get(el), after_md: after ?? null, note: text ?? null }))
    if (cur.value === el) close()
    await load(); await paint(); say(kind === 'back' ? '원래대로 돌렸습니다.' : '저장했습니다.'); return true
  } catch (e) { say('저장하지 못했습니다. 고친 글은 화면에 그대로 있습니다. 다시 [저장]을 누릅니다. (' + e.message + ')', true); return false }
}
async function removeBlock() { const el = cur.value; setMd(el, orig.get(el)); el.dataset.start = orig.get(el); await put(el, 'remove') }
async function saveNote() {
  const el = cur.value, t = note.value.trim(); if (!t) return say('메모를 적습니다.', true)
  if (toMd(el) !== el.dataset.start) { if (!(await commit())) return }
  await put(el, 'note', null, t)
}
async function undo(e) {
  try { await run(sb.from('book_edits').update({ status: 'withdrawn', updated_at: new Date().toISOString() }).eq('id', e.id).select('id')); await load(); await paint(); say('되돌렸습니다.') } catch (x) { say('되돌리지 못했습니다. (' + x.message + ')', true) }
}
const link = (e) => '/dojeongbeop/' + e.path.replace(/\.md$/, '')
function jump(e) { const el = find(e); show.value = ''; el?.scrollIntoView({ block: 'center', behavior: 'smooth' }) }

async function onClick(ev) {
  if (!ready.value || !(ev.target instanceof Element)) return
  if (ev.target.closest('.be-ui')) return
  const el = ev.target.closest('.vp-doc [data-ln]')
  if (el && ev.target.closest('a')) { ev.preventDefault(); ev.stopPropagation() }
  if (el === cur.value) return
  if (cur.value && !(await commit())) return
  if (el && el.isConnected) open(el, ev)
}
function onKey(ev) {
  if (!cur.value || !cur.value.contains(ev.target)) return
  if (ev.key === 'Escape') { ev.preventDefault(); cancel() }
  else if (ev.key === 'Enter' && !ev.isComposing) { ev.preventDefault(); if (ev.ctrlKey || ev.metaKey) commit(); else { document.execCommand('insertLineBreak'); place() } }
}
function onPaste(ev) { if (cur.value?.contains(ev.target)) { ev.preventDefault(); document.execCommand('insertText', false, ev.clipboardData.getData('text/plain').replace(/\s*\n\s*/g, ' ')) } }
const onLeave = (ev) => { if (cur.value && toMd(cur.value) !== cur.value.dataset.start) { ev.preventDefault(); ev.returnValue = '' } }
// 책의 링크 처리보다 먼저 막으려고 본문에 표시를 단다(vp-raw가 있으면 책의 쪽 이동이 멈춘다)
const guard = () => { if (ready.value) document.querySelectorAll('.vp-doc').forEach((d) => d.classList.add('vp-raw')) }

onMounted(() => {
  document.addEventListener('click', onClick, true); document.addEventListener('keydown', onKey, true); document.addEventListener('paste', onPaste, true); document.addEventListener('input', place)
  addEventListener('beforeunload', onLeave); addEventListener('resize', place)
  if (new URLSearchParams(location.search).has('edit') || store.get()) start()
})
onBeforeUnmount(() => { document.removeEventListener('click', onClick, true); document.removeEventListener('keydown', onKey, true); document.removeEventListener('paste', onPaste, true); document.removeEventListener('input', place); removeEventListener('beforeunload', onLeave); removeEventListener('resize', place) })
watch([() => route.path, ready], async () => { if (!ready.value) return; cur.value = null; await nextTick(); setTimeout(async () => { guard(); await paint() }, 60) })
watch(noteOpen, async (v) => { if (v) { await nextTick(); noteEl?.focus() } })
</script>

<template>
  <div v-if="on" class="be-ui">
    <div v-if="cur" class="be-tool" :style="pos">
      <div class="be-row">
        <button class="be-b pri" @mousedown.prevent @click="commit">저장</button>
        <button class="be-b" @mousedown.prevent @click="cancel">취소</button>
        <button class="be-b" @mousedown.prevent @click="removeBlock">{{ /^T[DH]$/.test(cur.tagName) ? '이 줄 빼기' : '빼기' }}</button>
        <button class="be-b" @mousedown.prevent @click="noteOpen = !noteOpen">메모</button>
      </div>
      <div v-if="noteOpen" class="be-note">
        <textarea :ref="(e) => (noteEl = e)" v-model="note" rows="3" aria-label="메모" placeholder="예: 이 표는 빼 줘 / 이건 무슨 뜻?"></textarea>
        <button class="be-b pri" @click="saveNote">메모 저장</button>
      </div>
    </div>

    <form v-if="show === 'login'" class="be-panel" @submit.prevent="login">
      <b>책 고치기 로그인</b>
      <p>조합 회계·세무 프로그램과 같은 이메일과 비밀번호를 씁니다.</p>
      <label>이메일<input v-model="email" type="email" autocomplete="username" required></label>
      <label>비밀번호<input v-model="pw" type="password" autocomplete="current-password" required></label>
      <button class="be-b pri" :disabled="busy">로그인</button>
      <p v-if="msg" :class="{ 'be-bad': bad }" role="status">{{ msg }}</p>
    </form>

    <div v-if="show === 'list'" class="be-panel be-list">
      <b>수정함 {{ edits.length }}건</b>
      <p>아직 책에 반영되지 않은 것입니다. Claude에게 "수정함 반영해 줘"라고 말합니다.</p>
      <p v-if="!edits.length">아직 고친 곳이 없습니다.</p>
      <div v-for="e in edits" :key="e.id" class="be-item">
        <div class="be-meta">{{ KIND[e.kind] }} · {{ e.path.replace(/\.md$/, '') }}<span v-if="e.status === 'held'" class="be-bad"> · 보류</span></div>
        <div class="be-old">{{ e.before_md }}</div>
        <div v-if="e.after_md" class="be-new">{{ e.after_md }}</div>
        <div v-if="e.note" class="be-new">메모: {{ e.note }}</div>
        <div v-if="e.reply" class="be-meta">답: {{ e.reply }}</div>
        <button v-if="e.path === page.relativePath" class="be-b" @click="jump(e)">그 자리로</button>
        <a v-else class="be-b" :href="link(e)">그 쪽으로</a>
        <button class="be-b" @click="undo(e)">되돌리기</button>
      </div>
    </div>

    <div class="be-bar">
      <template v-if="ready"><b>고치기 켜짐</b><button class="be-b" @click="show = show === 'list' ? '' : 'list'">수정함 {{ edits.length }}</button></template>
      <b v-else>고치기</b>
      <span v-if="msg && show !== 'login'" :class="{ 'be-bad': bad }" role="status">{{ msg }}</span>
      <span v-else-if="ready" class="be-hint">고칠 글을 누릅니다</span>
      <button class="be-b" @click="stop">끝내기</button>
    </div>
  </div>
</template>

<style>
.be-on .vp-doc [data-ln] { cursor: text; }
.be-on .vp-doc [data-ln]:hover { outline: 1px dashed var(--bk-green); outline-offset: 2px; }
.be-on .vp-doc li[data-ln]:hover:has(li:hover) { outline: none; }
.vp-doc .be-cur, .be-on .vp-doc .be-cur:hover { outline: 2px solid var(--bk-green) !important; outline-offset: 3px; background: var(--vp-c-bg); }
.vp-doc .be-edited { background: rgba(234, 179, 8, 0.22) !important; }
.vp-doc .be-removed { text-decoration: line-through; opacity: 0.5; }
.vp-doc .be-noted { box-shadow: inset 4px 0 0 #3b82f6; padding-left: 10px; }
.be-ui { font-size: 15px; line-height: 1.5; color: var(--vp-c-text-1); }
.be-ui .be-b { display: inline-flex; align-items: center; min-height: 36px; padding: 0 13px; border: 1px solid var(--vp-c-divider); border-radius: 8px; background: var(--vp-c-bg); color: var(--vp-c-text-1); font-weight: 600; font-size: 14.5px; cursor: pointer; white-space: nowrap; }
.be-ui .be-b:hover { border-color: var(--bk-green); }
.be-ui .be-b.pri { background: #0f7f5c; border-color: #0f7f5c; color: #fff; }
.be-ui .be-bad { color: #d64545; }
.be-tool { position: absolute; z-index: 60; max-width: 330px; padding: 8px; border: 1px solid var(--vp-c-divider); border-radius: 10px; background: var(--vp-c-bg); box-shadow: 0 6px 22px rgba(0, 0, 0, 0.18); }
.be-row { display: flex; flex-wrap: wrap; gap: 6px; }
.be-note { margin-top: 8px; display: grid; gap: 6px; }
.be-ui textarea, .be-ui input { width: 100%; padding: 8px 10px; border: 1px solid var(--vp-c-divider); border-radius: 8px; background: var(--vp-c-bg-alt); color: var(--vp-c-text-1); font: inherit; font-size: 16px; }
.be-bar { position: fixed; z-index: 61; left: 50%; bottom: 14px; transform: translateX(-50%); display: flex; align-items: center; justify-content: center; flex-wrap: wrap; gap: 8px 12px; width: max-content; max-width: calc(100vw - 20px); padding: 8px 14px; border: 1px solid var(--bk-green); border-radius: 12px; background: var(--vp-c-bg); box-shadow: 0 6px 22px rgba(0, 0, 0, 0.2); }
.be-hint { color: var(--vp-c-text-2); }
.be-panel { position: fixed; z-index: 62; right: 14px; bottom: 84px; width: min(420px, calc(100vw - 28px)); max-height: 70vh; overflow: auto; padding: 16px; border: 1px solid var(--vp-c-divider); border-radius: 12px; background: var(--vp-c-bg); box-shadow: 0 10px 34px rgba(0, 0, 0, 0.24); display: grid; gap: 10px; }
.be-panel p { margin: 0; color: var(--vp-c-text-2); }
.be-panel p.be-bad { color: #d64545; }
.be-panel label { display: grid; gap: 4px; font-weight: 600; }
.be-item { padding-top: 10px; border-top: 1px solid var(--vp-c-divider); overflow-wrap: anywhere; }
.be-meta { font-size: 13.5px; color: var(--vp-c-text-2); }
.be-old { text-decoration: line-through; color: var(--vp-c-text-2); display: -webkit-box; -webkit-line-clamp: 3; -webkit-box-orient: vertical; overflow: hidden; }
.be-new { margin: 4px 0; white-space: pre-wrap; }
.be-item .be-b { margin: 6px 6px 0 0; min-height: 32px; }
.be-on .VPFooter, .be-on .VPDoc { padding-bottom: 80px; }
@media (max-width: 520px) { .be-hint { display: none; } }
@media print { .be-ui { display: none; } }
</style>
