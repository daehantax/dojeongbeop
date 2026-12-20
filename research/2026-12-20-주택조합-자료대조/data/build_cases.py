"""주택조합 조사 기록(A·B·C)에서 장에 나온 예규·판례 번호별 판정을 뽑아 housing-cases.json을 만든다.
사용: python3 -I build_cases.py <레포 경로>
판정은 표 줄의 마지막 칸(또는 같은 줄)에서 맞음/고칠 것/일부 확인/못 찾음/보류를 찾는다. 못 찾으면 '기록에 판정 없음'."""
import re, sys, os, glob, json
repo = sys.argv[1]
R = os.path.join(repo, 'research/2026-12-20-주택조합-자료대조')
PATS = [r'\d{4}(?:두|다|도|누|구합|나|가합)\d{2,7}', r'(?:조심|국심)\s?\d{4}[가-힣]{1,2}\d{1,5}', r'(?:서면|사전|기준|질의)-\d{4}-[가-힣]+-\d{3,5}',
        r'[가-힣]{2,8}(?:세제과|세과|관리과|과|팀)-\d{2,5}', r'심사[가-힣]*\d{4}-\d{2,4}']
nums = set()
for f in glob.glob(os.path.join(repo, 'docs/housing/*.md')):
    s = open(f, encoding='utf-8').read()
    for p in PATS:
        nums.update(re.sub(r'\s', '', m) for m in re.findall(p, s))
recs = {}
for f in sorted(glob.glob(os.path.join(R, '[ABC]-*.md'))):
    recs[os.path.basename(f)] = open(f, encoding='utf-8').read().split('\n')
URL = re.compile(r'https?://[^\s)|>]+')
ST = ['고칠 것', '일부 확인', '못 찾음', '보류', '맞음']
out = []
for n in sorted(nums):
    hit = None
    for name, lines in recs.items():
        for i, l in enumerate(lines):
            if n in re.sub(r'\s', '', l):
                if hit is None or (l.startswith('|') and not hit[2].startswith('|')): hit = (name, i, l)
        if hit and hit[2].startswith('|'): break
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
    summary = re.sub(r'\*\*', '', max(cells, key=len))[:300]
    tail = (re.findall(r'\d{3,5}$', n) or [''])[0]
    srcs = URL.findall(l)
    srcs += [u for x in block if (n in re.sub(r'\s', '', x) or (tail and f'({tail})' in x)) for u in URL.findall(x)]
    if not srcs: srcs = [u for x in block for u in URL.findall(x)]
    out.append({'number': n, 'status': status, 'summary': summary, 'sources': list(dict.fromkeys(srcs))[:3], 'checked': '2026-12-20', 'from': [f'{name} {i + 1}줄']})
json.dump(out, open(os.path.join(R, 'data/housing-cases.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
import collections; print(len(out), collections.Counter(x['status'] for x in out))
