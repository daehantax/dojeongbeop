"""도시개발 원문 대조 기록(A·B·C)에서 예규·심판례·판례 번호와 판정을 뽑아 urban-cases.json을 만든다.
사용: python3 -I build_cases.py <대조 기록 폴더> <출력 json>
형식은 재개발의 redev-cases.json과 같다(number, status, summary, sources, from, checked).
"""
import re, sys, json, glob, os
src, out = sys.argv[1:3]
CASE = re.compile(r'(대법원\s?\d{4}[가-힣]{1,3}\d{2,7}|(?<![가-힣0-9])\d{4}(?:두|다|도|누|구합|나)\d{2,7}|(?:조심|국심)\s?\d{4}[가-힣]{1,2}\d{1,5}|(?:서면|사전|기준|질의)-\d{4}-[가-힣]+-\d{3,5}|[가-힣]{2,8}(?:세제과|세과|해석과|관리과)-\d{1,5}|법인46012-\d+|심사[가-힣]*\d{4}-\d{3,5}|감심\d{4}-\d+|법제처\s?\d{2}-\d{4})')
VERD = re.compile(r'판정:\s*\*\*([^*]+)\*\*')
URL = re.compile(r'\]\((https?://[^)\s]+)\)')
def norm(s): return re.sub(r'\s+', '', s).replace('대법원', '')
rows = {}
for f in sorted(glob.glob(os.path.join(src, '[ABC]-*.md'))):
    name = os.path.basename(f)
    txt = open(f, encoding='utf-8').read()
    body = txt.split('\n## 요약표', 1)[0]
    for blk in re.split(r'\n(?=### [ABC]-\d+)', body):
        blk = blk.split('\n## ', 1)[0]
        m = re.match(r'### ([ABC]-\d+)\.\s*(.+)', blk)
        if not m: continue
        item, title = m.group(1), m.group(2).strip()
        v = VERD.search(blk); verdict = v.group(1).strip() if v else '판정 없음'
        urls = URL.findall(blk)
        for c in set(CASE.findall(blk)):
            k = norm(c)
            r = rows.setdefault(k, {'number': k, 'status': '', 'summary': '', 'sources': [], 'from': [], 'items': [], 'checked': '2026-12-20'})
            r['items'].append(f'{item} {title}')
            if name not in r['from']: r['from'].append(name)
            for u in urls:
                if u not in r['sources']: r['sources'].append(u)
            # 판정은 처음 다룬 항목의 것을 쓰고, 다룬 항목은 items에 모두 적는다
            if not r['status']: r['status'] = f'도시개발 대조({item}): {verdict}'
            if not r['summary']: r['summary'] = title
    # 끝의 "새로 찾은 예규·판례" 표: | 번호 | 날짜 | 요지 | 출처 |
    sec = txt.split('## 새로 찾은 예규·판례', 1)
    if len(sec) == 2:
        for line in sec[1].split('\n## ')[0].split('\n'):
            cells = [x.strip() for x in line.strip().strip('|').split('|')]
            if len(cells) < 3 or cells[0] in ('번호', '---') or set(cells[0]) <= set('-'): continue
            for c in CASE.findall(cells[0]):
                k = norm(c)
                r = rows.setdefault(k, {'number': k, 'status': '도시개발 대조에서 확인(열어 본 페이지)', 'summary': '', 'sources': [], 'from': [], 'items': [], 'checked': '2026-12-20'})
                if len(cells) >= 3 and cells[2]: r['summary'] = cells[2] if not r['summary'] or len(r['summary']) < 8 else r['summary']
                if len(cells) >= 2 and cells[1] and 'date' not in r: r['date'] = cells[1]
                for u in URL.findall(line):
                    if u not in r['sources']: r['sources'].append(u)
                if name not in r['from']: r['from'].append(name)
out_rows = sorted(rows.values(), key=lambda r: r['number'])
json.dump(out_rows, open(out, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print(len(out_rows), 'cases')
