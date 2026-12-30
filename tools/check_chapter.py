"""한 장의 자동 검사. 사용: python3 tools/check_chapter.py docs/stages/14-해산-청산.md [--before 이전원고.md]
번호 짝, 날짜 일치, 관련 절, 쓰지 않는 말, 굵은 글씨, 링크, 바뀐 숫자를 봅니다. 문제가 없으면 '이상 없음'만 나옵니다."""
import re, sys, os, glob
from collections import Counter

NUM = (r'(?:조심|국심)\d{4}[가-힣]{1,2}\d{4}|\d{4}(?:두|다|누|나|구합|구단|가합)\d{3,6}'
       r'|(?:서면|사전|기준)-\d{4}-[가-힣]+-\d+|서면\d팀-\d+|서이46012-\d+|법인46012-\d+|부가46\d+-\d+'
       r'|지방세정팀-\d+|서면법규과-\d+|[가-힣]+과-\d+호?')
BANNED = ['갈래', '갈린', '꼬리표', '초기 숫자', '한눈에', '확인 필요', '확인이 필요']

def norm(n): return n.rstrip('호')

def check(path, before=None):
    s = open(path, encoding='utf-8').read(); out = []
    root = path.split('docs/')[0] + 'docs' if 'docs/' in path else 'docs'
    m = re.search(r'^::: details 근거 자료', s, re.M)
    if m:
        end = re.search(r'^## \d+\. 펼쳐보기', s, re.M)
        body, ref = s[:end.start() if end else m.start()], s[m.start():]
        B, R = {norm(x) for x in re.findall(NUM, body)}, {norm(x) for x in re.findall(NUM, ref)}
        out += [f'근거 표에 없음: {x}' for x in sorted(B - R)] 
        secs = {x[1]: x[0] for x in re.finditer(r'^### (\d+-\d+)\..*?(?=^##|\Z)', s, re.M | re.S)}
        for l in ref.splitlines():
            c = [x.strip() for x in l.strip('| ').split(' | ')]
            if not l.startswith('| ') or len(c) < 4 or c[0] == '쟁점': continue
            for q in re.findall(r'\d+-\d+', c[-1]):
                if q not in secs: out.append(f'없는 절: {q} ({c[2]})')
    dates = {}
    for a, b in re.findall(r'(' + NUM + r')[,)\s(]{1,3}(\d{4}\.\d{1,2}\.\d{1,2})(?!\d|\.? 선고)', s): dates.setdefault(norm(a), set()).add(b)
    for b, a in re.findall(r'(\d{4}\.\d{1,2}\.\d{1,2})\.? 선고 (' + NUM + ')', s): dates.setdefault(norm(a), set()).add(b)
    out += [f'날짜가 다름: {k} {sorted(v)}' for k, v in dates.items() if len(v) > 1]
    text = re.sub(r'<[^>]+>|\]\([^)]*\)', '', s)
    for w in BANNED:
        if w in text: out.append(f'쓰지 않는 말: {w} {text.count(w)}곳')
    if re.search(r'^### Q\d', s, re.M): out.append('쟁점 문답이 남아 있음')
    for x in re.findall(r'\*\*[^*\n]+[)%”"’\']\*\*[가-힣]', s): out.append(f'굵은 글씨 기호가 보일 곳: {x}')
    for p in set(re.findall(r'\]\((/[^)#]+)', s)):
        if p != '/' and not any(os.path.exists(root + p.rstrip('/') + t) for t in ('.md', '/index.md')) and not os.path.exists(root + '/public' + p):
            out.append(f'없는 링크: {p}')
    if before:
        pat = NUM + r'|제\d+조(?:의\d+)?(?: 제\d+항)?(?: 제\d+호)?|\d[\d,.]*(?:%|억|만|개월|년|일|주|명|원)?'
        o = Counter(re.findall(pat, open(before, encoding='utf-8').read())); n = Counter(re.findall(pat, s))
        d = [f'-{k}×{v}' for k, v in (o - n).items()] + [f'+{k}×{v}' for k, v in (n - o).items()]
        if d: print('바뀐 숫자와 번호(대장과 대조할 것):', ', '.join(d))
    return out

if __name__ == '__main__':
    a = sys.argv[1:]; b = None
    if '--before' in a: i = a.index('--before'); b = a[i + 1]; del a[i:i + 2]
    bad = 0
    for p in a or sorted(glob.glob('docs/stages/*.md')):
        r = check(p, b); bad += len(r)
        print(os.path.basename(p), '이상 없음' if not r else f'{len(r)}건'); [print('  ', x) for x in r]
    sys.exit(1 if bad else 0)
