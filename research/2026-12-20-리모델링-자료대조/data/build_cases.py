"""리모델링 조사 기록(A·B·C)에서 장에 나온 예규·판례 번호별 판정을 뽑아 remodel-cases.json을 만든다.
사용: python3 -I build_cases.py <레포 경로>
판정은 표 줄의 마지막 칸(또는 같은 줄)에서 맞음/고칠 것/일부 확인/못 찾음/보류를 찾는다. 못 찾으면 '기록에 판정 없음'."""
import re, sys, os, glob, json
repo = sys.argv[1]
R = os.path.join(repo, 'research/2026-12-20-리모델링-자료대조')
PATS = [r'\d{4}(?:두|다|도|누|구합|나|가합)\d{2,7}', r'(?:조심|국심)\s?\d{4}[가-힣]{1,2}\d{1,5}', r'(?:서면|사전|기준|질의)-\d{4}-[가-힣]+-\d{3,5}',
        r'[가-힣]{2,8}(?:세제과|세과|관리과|과|팀)-\d{2,5}', r'심사[가-힣]*\d{4}-\d{2,4}', r'행심\d{4}-\d{2,4}', r'서면\d팀-\d{2,5}', r'법제처\s?\d{2}-\d{4}']
nums = set()
for f in glob.glob(os.path.join(repo, 'docs/remodel/*.md')):
    s = open(f, encoding='utf-8').read()
    for p in PATS:
        nums.update(re.sub(r'\s', '', m) for m in re.findall(p, s))
recs = {}
for f in sorted(glob.glob(os.path.join(R, '[ABC]-*.md'))):
    recs[os.path.basename(f)] = open(f, encoding='utf-8').read().split('\n')
URL = re.compile(r'https?://[^\s)|>]+')
ST = ['고칠 것', '일부 확인', '못 찾음', '보류', '맞음']
out = []
# 본문 기록(굵은 글씨 줄)에는 판정 칸이 없어, 그 기록과 C 요약을 읽고 정한 판정을 적어 둔다.
OVERRIDE = {
 '조심2015지0971': '맞음',          # C 87줄: 증축분 납세의무자는 사용승인서상 건축주
 '행심2006-332': '일부 확인',       # C 81줄: 구분소유자 취득·공사비 면적 안분. 2006년 구법 기준
 '행심2006-194': '일부 확인',       # C 158줄: 공사 중 주택분 재산세 기각(과세 유지). 2006년 구법 기준
 '지방세운영과-401': '맞음',        # C 83줄: 공통비 면적 안분 가능(원문 링크)
 '부동산세제과-1076': '일부 확인',  # C 164줄: 재건축 철거 중 해석. 리모델링엔 비교용
 '조심2022지1792': '일부 확인',     # C 224줄: 정비사업 비교례
 '조심2025지0114': '일부 확인',     # C 148줄: 재개발 신축 녹색건축 감면 중복. 리모델링엔 비교용
}
for n in sorted(nums):
    # 고르는 순서: 첫 칸에 번호가 있는 표 줄(그 번호의 기록) > "- **번호" 줄(본문 기록) > 다른 표 줄 > 그 밖
    def rank(l):
        c = l.strip().strip('|').split('|')[0] if l.startswith('|') else ''
        if l.startswith('|') and n in re.sub(r'\s', '', c): return 0
        if re.match(r'^\s*-\s*\*\*', l) and n in re.sub(r'\s', '', l.split('**')[1] if '**' in l else ''): return 1
        return 2 if l.startswith('|') else 3
    hit = None
    for name, lines in recs.items():
        for i, l in enumerate(lines):
            if n in re.sub(r'\s', '', l) and (hit is None or rank(l) < hit[3]): hit = (name, i, l, rank(l))
    if hit: hit = hit[:3]
    if not hit:
        out.append({'number': n, 'status': '기록 없음', 'summary': '', 'sources': [], 'checked': '2026-12-20', 'from': []}); continue
    name, i, l = hit
    lines = recs[name]
    a = i
    while a > 0 and not lines[a].startswith('#'): a -= 1
    b = i + 1
    while b < len(lines) and not lines[b].startswith('#'): b += 1
    block = lines[a:b]
    cells = [c.strip() for c in l.strip().strip('|').split('|')] if l.startswith('|') else [l]
    last = cells[-1]
    status = next((s for s in ST if s in last), None) or next((s for s in ST if s in l), None)
    if not status:
        pj = [x for x in block if '판정' in x]
        status = next((s for s in ST if pj and s in pj[0]), '대조 기록 있음(판정 없음)')
    if n in OVERRIDE: status = OVERRIDE[n]
    summary = re.sub(r'\*\*', '', max(cells, key=len))[:300]
    tail = (re.findall(r'\d{3,5}$', n) or [''])[0]
    srcs = URL.findall(l)
    srcs += [u for x in block if (n in re.sub(r'\s', '', x) or (tail and f'({tail})' in x)) for u in URL.findall(x)]
    if not srcs: srcs = [u for x in block for u in URL.findall(x)]
    out.append({'number': n, 'status': status, 'summary': summary, 'sources': list(dict.fromkeys(srcs))[:3], 'checked': '2026-12-20', 'from': [f'{name} {i + 1}줄']})
json.dump(out, open(os.path.join(R, 'data/remodel-cases.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
import collections; print(len(out), collections.Counter(x['status'] for x in out))
