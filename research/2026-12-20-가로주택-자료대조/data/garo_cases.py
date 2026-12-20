"""가로주택 자료 대조 기록(A·B·C)에서 예규·심판례·판례 번호를 뽑아 garo-cases.json을 만든다."""
import re, sys, json, glob, os
src, out = sys.argv[1], sys.argv[2]
PATS = [
 re.compile(r'(?:대법원|서울고등법원|서울고법|부산고법|서울행정법원|서울행법|부산지법|수원지방법원|서울중앙지법)?\s*(\d{4}(?:두|다|도|누|구합|나|가합|재두)\d{2,7})'),
 re.compile(r'((?:조심|국심)\s?\d{4}[가-힣]{1,2}\d{1,5})'),
 re.compile(r'((?:서면|사전|기준|질의)-\d{4}-[가-힣]+-\d{3,5})'),
 re.compile(r'([가-힣]{2,8}(?:세제과|세과|관리과)-\d{2,5})'),
 re.compile(r'(법제처\s?\d{2}-\d{4})'),
]
norm = lambda s: re.sub(r'\s+', '', s)
res = {}
for f in sorted(glob.glob(os.path.join(src, '[ABC]-*.md'))):
    name = os.path.basename(f)
    for line in open(f, encoding='utf-8'):
        urls = re.findall(r'\((https?://[^)\s]+)\)', line)
        opened = '열어 봄' in line
        for rx in PATS:
            for m in rx.finditer(line):
                k = norm(m.group(1))
                x = res.setdefault(k, {'number': k, 'status': '가로주택 대조 기록에 있음', 'summary': '', 'sources': [], 'from': [], 'checked': '2026-12-20'})
                if name not in x['from']: x['from'].append(name)
                if opened and urls: x['status'] = '가로주택 대조에서 확인(열어 본 페이지)'
                for u in urls:
                    if u not in x['sources']: x['sources'].append(u)
                if not x['summary']:
                    t = re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', line).strip(' -*|\n')
                    x['summary'] = t[:200]
json.dump(sorted(res.values(), key=lambda x: x['number']), open(out, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print(len(res), sum(1 for x in res.values() if x['status'].endswith('페이지)')))
