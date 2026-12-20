"""본문에서 법령 조문·예규·심판례·판례 인용을 뽑아 데이터로 만든다.
사용: python3 -I extract_refs.py <레포 경로> <1단계 final-boxes.json> <1단계 final-cases.json> <출력 폴더> [재개발 대조 redev-cases.json] [주택조합 대조 housing-cases.json] [가로주택 대조 garo-cases.json] [리모델링 대조 remodel-cases.json] [도시개발 대조 urban-cases.json]
트랙: docs/stages = 재건축, docs/redev = 재개발, docs/housing = 주택조합, docs/garo = 가로주택, docs/remodel = 리모델링, docs/urban = 도시개발, 그 밖 = 공통. 인용마다 나온 트랙을 tracks에 적는다.
주택조합·리모델링 쪽 '제N조'에 법령명이 없으면 도정법이 아니라 주택법으로 본다.
가로주택 쪽 '제N조'는 소규모주택정비법(빈집 및 소규모주택 정비에 관한 특례법)으로 보고, 같은 칸·같은 문장 안의 법령명만 따진다.
도시개발 쪽 '제N조'에 법령명이 없으면 도시개발법으로 본다.
"""
import os, re, sys, json, collections, datetime
repo, fboxes, fcases, out = sys.argv[1:5]
fredev = sys.argv[5] if len(sys.argv) > 5 else None
fhousing = sys.argv[6] if len(sys.argv) > 6 else None
fgaro = sys.argv[7] if len(sys.argv) > 7 else None
fremodel = sys.argv[8] if len(sys.argv) > 8 else None
furban = sys.argv[9] if len(sys.argv) > 9 else None
CHECKED = '2026-12-20'

# 1) 법령 이름: 본문에 쓰인 줄임말 -> 정식 이름(국가법령정보센터 법령명)
LAWS = {
 '도시 및 주거환경정비법': ['도정법','도시정비법','도시 및 주거환경정비법','정비법'],
 '도시 및 주거환경정비법 시행령': ['도정법 시행령','도시정비법 시행령','도시 및 주거환경정비법 시행령'],
 '도시 및 주거환경정비법 시행규칙': ['도정법 시행규칙','도시정비법 시행규칙'],
 '법인세법': ['법인세법','법인법'],
 '법인세법 시행령': ['법인세법 시행령','법인령'],
 '법인세법 시행규칙': ['법인세법 시행규칙','법인칙'],
 '소득세법': ['소득세법','소득법'],
 '소득세법 시행령': ['소득세법 시행령','소득령'],
 '소득세법 시행규칙': ['소득세법 시행규칙'],
 '부가가치세법': ['부가가치세법','부가세법','부가법'],
 '부가가치세법 시행령': ['부가가치세법 시행령','부가세법 시행령','부가령'],
 '부가가치세법 시행규칙': ['부가가치세법 시행규칙','부가세법 시행규칙'],
 '조세특례제한법': ['조세특례제한법','조특법'],
 '조세특례제한법 시행령': ['조세특례제한법 시행령','조특법 시행령','조특령'],
 '지방세법': ['지방세법'],
 '지방세법 시행령': ['지방세법 시행령'],
 '지방세특례제한법': ['지방세특례제한법','지특법'],
 '종합부동산세법': ['종합부동산세법','종부세법'],
 '종합부동산세법 시행령': ['종합부동산세법 시행령','종부세법 시행령'],
 '국세기본법': ['국세기본법','국기법'],
 '국세기본법 시행령': ['국세기본법 시행령'],
 '재건축초과이익 환수에 관한 법률': ['재건축초과이익 환수에 관한 법률','재건축초과이익환수법','재건축이익환수법','재초환법'],
 '재건축초과이익 환수에 관한 법률 시행령': ['재초환법 시행령','재건축초과이익환수법 시행령'],
 '상속세 및 증여세법': ['상속세 및 증여세법','상증법'],
 '민법': ['민법'], '상법': ['상법'], '행정소송법': ['행정소송법'], '주택법': ['주택법'], '건축법': ['건축법'],
 '주택법 시행령': ['주택법 시행령'], '주택법 시행규칙': ['주택법 시행규칙'],
 '주식회사 등의 외부감사에 관한 법률': ['외부감사법','외감법'],
 '건설산업기본법': ['건설산업기본법'], '농어촌특별세법': ['농어촌특별세법'],
 '공익사업을 위한 토지 등의 취득 및 보상에 관한 법률': ['토지보상법'],
 '공익사업을 위한 토지 등의 취득 및 보상에 관한 법률 시행규칙': ['토지보상법 시행규칙'],
 '공공주택 특별법': ['공공주택 특별법','공공주택특별법'],
 '지방세특례제한법 시행령': ['지방세특례제한법 시행령','지특법 시행령'],
 '개발이익 환수에 관한 법률': ['개발이익환수법'],
 '도시개발법': ['도시개발법'],
 '도시개발법 시행령': ['도시개발법 시행령'],
 '도시개발법 시행규칙': ['도시개발법 시행규칙'],
 '개발이익 환수에 관한 법률 시행령': ['개발이익환수법 시행령','개발이익 환수에 관한 법률 시행령'],
 '학교용지 확보 등에 관한 특례법': ['학교용지 확보 등에 관한 특례법','학교용지법','학교용지특례법'],
 '대도시권 광역교통 관리에 관한 특별법': ['대도시권 광역교통 관리에 관한 특별법','대도시권광역교통법','광역교통법'],
 '빈집 및 소규모주택 정비에 관한 특례법': ['소규모주택정비법','빈집 및 소규모주택 정비에 관한 특례법','소규모주택정비에 관한 특례법','소규모법'],
 '빈집 및 소규모주택 정비에 관한 특례법 시행령': ['소규모주택정비법 시행령','빈집 및 소규모주택 정비에 관한 특례법 시행령','소규모법 시행령'],
 '빈집 및 소규모주택 정비에 관한 특례법 시행규칙': ['소규모주택정비법 시행규칙','빈집 및 소규모주택 정비에 관한 특례법 시행규칙','소규모법 시행규칙'],
 '주택임대차보호법': ['주택임대차보호법','주임법'],
 '상가건물 임대차보호법': ['상가건물 임대차보호법','상가임대차법','상임법'],
 '집합건물의 소유 및 관리에 관한 법률': ['집합건물의 소유 및 관리에 관한 법률','집합건물법'],
}
alias = sorted(((a, k) for k, v in LAWS.items() for a in v), key=lambda t: -len(t[0]))
ALIAS_RE = '|'.join(re.escape(a) for a, _ in alias)
amap = dict(alias)
ART = r'제(\d+)조(?:의(\d+))?(?:\s*제(\d+)항)?'
LAW_ART = re.compile(r'(' + ALIAS_RE + r')\s*' + ART)
BARE_ART = re.compile(r'(?<![가-힣0-9])' + ART)
# 2) 예규·심판례·판례 번호
CASE_PATS = [
 ('판례', re.compile(r'(대법원|서울고등법원|서울고법|부산고법|부산고등법원|서울행정법원|서울행법|부산지방법원|부산지법|수원지방법원|서울중앙지방법원|서울중앙지법|의정부지방법원)\s*(\d{4}[가-힣]{1,3}\d{2,7})')),
 ('판례', re.compile(r'(?<![가-힣0-9])(\d{4}(?:두|다|도|누|구합|나|가합|카단|재두)\d{2,7})')),
 ('심판례', re.compile(r'((?:조심|국심)\s?\d{4}[가-힣]{1,2}\d{1,5})')),
 ('심판례', re.compile(r'(행심\s?\d{4}-\d{2,4})')),
 ('예규', re.compile(r'((?:서면|사전|기준|질의)-\d{4}-[가-힣]+-\d{3,5})')),
 ('예규', re.compile(r'((?:서면|사전|기준)-\d{4}-\d{3,5}|재조세-\d+)')),
 ('예규', re.compile(r'(서면\d팀-\d{2,5}|서면법규과-\d+|[가-힣]{2,8}(?:세제과|세과|관리과|과|팀)-\d{2,5}|부가46015-\d+|서이46012-\d+|서삼-\d+|법규부가\d{4}-\d+|심사[가-힣]*\d{4}-\d{4})')),
 ('해석례', re.compile(r'(법제처\s?\d{2}-\d{4})')),
 ('감사원', re.compile(r'(감심\d{4}-\d+)')),
 ('해석례', re.compile(r'(지방세특례제도과-\d+)')),
 ('지방세 해석', re.compile(r'(서울세제-\d+)')),
 ('통칙', re.compile(r'(기본통칙\s?\d+-\d+…\d+|집행기준\s?\d+-\d+-\d+)')),
]
def norm(s): return re.sub(r'\s+', '', s).replace('서울고등법원','서울고법').replace('서울행정법원','서울행법').replace('부산고등법원','부산고법').replace('부산지방법원','부산지법')

def track_of(rel):
    if rel.startswith('docs/stages/'): return '재건축'
    if rel.startswith('docs/redev/'): return '재개발'
    if rel.startswith('docs/housing/'): return '주택조합'
    if rel.startswith('docs/garo/'): return '가로주택'
    if rel.startswith('docs/remodel/'): return '리모델링'
    if rel.startswith('docs/urban/'): return '도시개발'
    return '공통'

def front(txt):
    m = re.match(r'---\n(.*?)\n---\n', txt, re.S); d = {}
    if m:
        for l in m.group(1).split('\n'):
            if ':' in l: k, v = l.split(':', 1); d[k.strip()] = v.strip().strip('"')
    return d

cites = {}
def add(key, typ, law, art, raw, occ):
    c = cites.setdefault(key, {'key': key, 'type': typ, 'law': law, 'article': art, 'raw': set(), 'occurrences': []})
    c['raw'].add(raw); c['occurrences'].append(occ)

pages = []
for dp, dn, fn in os.walk(os.path.join(repo, 'docs')):
    if '.vitepress' in dp or 'public' in dp or dp.endswith('review'): continue
    for f in sorted(fn):
        if not f.endswith('.md'): continue
        p = os.path.join(dp, f); rel = os.path.relpath(p, repo)
        txt = open(p, encoding='utf-8').read(); fm = front(txt)
        pages.append({'file': rel, 'title': fm.get('title',''), 'stage': fm.get('stage',''), 'order': fm.get('order',''), 'track': track_of(rel)})
        h2 = h3 = ''; inbox = False; sec_law = None
        default_law = '주택법' if rel.startswith(('docs/housing/', 'docs/remodel/')) else ('빈집 및 소규모주택 정비에 관한 특례법' if rel.startswith('docs/garo/') else ('도시개발법' if rel.startswith('docs/urban/') else '도시 및 주거환경정비법'))
        fm_end = txt.find('\n---\n', 4) + 5 if txt.startswith('---') else 0
        fm_lines = txt[:fm_end].count('\n')
        for i, line in enumerate(txt.split('\n'), 1):
            if i <= fm_lines: continue
            if line.startswith('## '): h2 = line[3:].strip(); h3 = ''; sec_law = None
            elif line.startswith('### '): h3 = line[4:].strip(); sec_law = None
            if line.strip().startswith('::: warning 확인 필요'): inbox = True
            elif line.strip() == ':::': inbox = False
            occ = {'file': rel, 'line': i, 'section': (h2 + (' > ' + h3 if h3 else ''))[:120], 'in_check_box': inbox}
            spans = []
            last_law = None
            for m in LAW_ART.finditer(line):
                law = amap[m.group(1)]; last_law = law
                art = f"제{m.group(2)}조" + (f"의{m.group(3)}" if m.group(3) else '')
                add(f"{law} {art}", '법령', law, art, m.group(0), occ); spans.append(m.span())
            # 법령명 없는 '제N조': 같은 줄 앞쪽 법령, 없으면 도정법으로 추정
            for m in BARE_ART.finditer(line):
                if any(a <= m.start() < b for a, b in spans): continue
                before = line[:m.start()]
                if rel.startswith('docs/garo/'):
                    # 가로주택 쪽은 도정법·세법과 나란히 비교하는 표가 많다. 같은 칸·같은 문장 안의 법령명만 본다.
                    before = re.split(r'\||(?<=[다요])\. ', before)[-1]
                laws_before = [amap[x.group(1)] for x in LAW_ART.finditer(before)] or [amap[x.group(0)] for x in re.finditer(ALIAS_RE, before)]
                base = laws_before[-1] if laws_before else (sec_law or default_law)
                if rel.startswith('docs/garo/') and not laws_before: base = default_law
                if rel.startswith('docs/garo/') and before.endswith('(') and laws_before and laws_before[-1] == '도시 및 주거환경정비법':
                    # "도정법 제90조를 준용합니다(제56조 제1항)"처럼 괄호 첫머리의 조문은 근거인 소규모주택정비법 조문이다.
                    laws_before = []; base = default_law
                inferred = 'line' if laws_before else ('section' if (sec_law and not rel.startswith('docs/garo/')) else 'default')
                tail = before[-8:]
                mo = re.search(r'([가-힣]+\s?[가-힣]*(?:기준|규칙|규정|정관|조례|고시|지침|세칙|운영규정|별표\s?\d*))\s*$', before[-25:])
                if mo and re.search(r'시행(?:규칙|령)$', mo.group(1).strip()): mo = None
                if mo and not laws_before:
                    other = mo.group(1).strip()
                    art = f"제{m.group(1)}조" + (f"의{m.group(2)}" if m.group(2) else '')
                    o = dict(occ); o['law_inferred'] = 'other'
                    add(f"[기타] {other} {art}", '기타 규범', other, art, m.group(0), o)
                    continue
                if re.search(r'(시행령|시행규칙)\s*$', tail):
                    kind = '시행령' if '시행령' in tail[-5:] else '시행규칙'
                    root = re.sub(r' (시행령|시행규칙)$', '', base)
                    cand = f"{root} {kind}"
                    base = cand if cand in LAWS else base
                law = base
                if rel.startswith('docs/garo/') and re.search(r'부칙[\s제0-9조의항·,및]*$', before): continue
                if rel.startswith('docs/garo/') and not laws_before and law.startswith('빈집') and int(m.group(1)) > (60 if law.endswith('시행령') else 71):
                    # 소규모주택정비법(약 70개 조)·시행령 범위를 넘는 번호는 준용하는 도정법이나 세법 시행령 조문이다.
                    law = '소득세법 시행령' if law.endswith('시행령') else '도시 및 주거환경정비법'; inferred = 'range'
                art = f"제{m.group(1)}조" + (f"의{m.group(2)}" if m.group(2) else '')
                o = dict(occ); o['law_inferred'] = inferred
                add(f"{law} {art}", '법령', law, art, m.group(0), o)
            exp = [amap[x.group(1)] for x in LAW_ART.finditer(line)]
            if exp: sec_law = exp[-1]
            seen = set()
            for typ, rx in CASE_PATS:
                for m in rx.finditer(line):
                    num = norm(m.group(m.lastindex))
                    court = m.group(1) if (typ=='판례' and m.lastindex==2) else ''
                    if num in seen: continue
                    seen.add(num)
                    add(num, typ, '', '', (court+' '+m.group(m.lastindex)).strip(), occ)

# 3) 1단계 대조 결과 잇기
B = json.load(open(fboxes, encoding='utf-8')); C = json.load(open(fcases, encoding='utf-8'))
ver = {}
for x in C:
    k = norm(re.sub(r'^(대법원|기획재정부|국세청|서울고등법원|서울고법|부산고법|부산고등법원|서울행정법원|서울행법|부산지방법원|부산지법|수원지방법원|서울중앙지방법원|서울중앙지법|의정부지방법원)\s*', '', x['number_in_book']))
    ver[k] = {'status': x['status'], 'verified_number': x.get('verified_number',''), 'verified_date': x.get('verified_date',''),
              'conclusion': x.get('original_conclusion',''), 'sources': [s.get('url') for s in x.get('sources',[]) if s.get('opened') and s.get('url','').startswith('http')][:3],
              'checked': CHECKED, 'from': f"예규·판례 표 줄 {x['row']}"}
for c in cites.values():
    c['raw'] = sorted(c['raw'])
    c['pages'] = sorted({o['file'] for o in c['occurrences']})
    c['tracks'] = sorted({track_of(f) for f in c['pages']})
    c['count'] = len(c['occurrences'])
    c['verification'] = ver.get(c['key']) or ver.get(re.sub(r'^(서울고법|서울행법|부산고법|부산지법)', '', c['key'])) or {'status': '미대조'}
for c in cites.values():
    if c['type']!='법령' and c['verification']['status']=='미대조':
        hits=[x for x in B if c['key'] in re.sub(r'\s','',x.get('finding','')+' '+' '.join(s.get('number','') for s in x.get('sources',[])))]
        if hits:
            x=hits[0]; c['verification']={'status': '상자 대조에서 확인: '+x['status'], 'box_id': x['id'], 'note': x['finding'][:300], 'checked': CHECKED,
               'sources':[s.get('url') for s in x.get('sources',[]) if s.get('opened') and s.get('url','').startswith('http')][:3]}
# 재개발 대조 결과는 1단계 결과가 없는(미대조) 인용에만 잇는다
if fredev:
    rv = {norm(x['number']): x for x in json.load(open(fredev, encoding='utf-8'))}
    for c in cites.values():
        x = rv.get(c['key'])
        if c['type'] != '법령' and x and c['verification']['status'] == '미대조':
            c['verification'] = {'status': x['status'], 'conclusion': x.get('summary',''), 'sources': x.get('sources',[])[:3],
                                 'checked': x.get('checked', CHECKED), 'from': '재개발 대조 ' + ', '.join(x.get('from',[]))}
# 주택조합 대조 결과도 미대조 인용에만 잇는다
if fhousing:
    hv = {norm(x['number']): x for x in json.load(open(fhousing, encoding='utf-8'))}
    for c in cites.values():
        x = hv.get(c['key'])
        if c['type'] != '법령' and x and c['verification']['status'] == '미대조':
            c['verification'] = {'status': x['status'], 'conclusion': x.get('summary',''), 'sources': x.get('sources',[])[:3],
                                 'checked': x.get('checked', CHECKED), 'from': '주택조합 대조 ' + ', '.join(x.get('from',[]))}
# 가로주택 대조 결과도 미대조 인용에만 잇는다
if fgaro:
    gv = {norm(x['number']): x for x in json.load(open(fgaro, encoding='utf-8'))}
    for c in cites.values():
        x = gv.get(c['key'])
        if c['type'] != '법령' and x and c['verification']['status'] == '미대조':
            c['verification'] = {'status': x['status'], 'conclusion': x.get('summary',''), 'sources': x.get('sources',[])[:3],
                                 'checked': x.get('checked', CHECKED), 'from': '가로주택 대조 ' + ', '.join(x.get('from',[]))}
# 리모델링 대조 결과도 미대조 인용에만 잇는다
if fremodel:
    rv = {norm(x['number']): x for x in json.load(open(fremodel, encoding='utf-8'))}
    for c in cites.values():
        x = rv.get(c['key'])
        if c['type'] != '법령' and x and c['verification']['status'] == '미대조':
            c['verification'] = {'status': x['status'], 'conclusion': x.get('summary',''), 'sources': x.get('sources',[])[:3],
                                 'checked': x.get('checked', CHECKED), 'from': '리모델링 대조 ' + ', '.join(x.get('from',[]))}
# 도시개발 대조 결과도 미대조 인용에만 잇는다(판례 번호는 '대법원'을 뗀 꼴로도 찾는다)
if furban:
    uv = {norm(x['number']): x for x in json.load(open(furban, encoding='utf-8'))}
    for c in cites.values():
        x = uv.get(c['key']) or uv.get(c['key'].replace('대법원', ''))
        if c['type'] != '법령' and x and c['verification']['status'] == '미대조':
            c['verification'] = {'status': x['status'], 'conclusion': x.get('summary',''), 'sources': x.get('sources',[])[:3],
                                 'checked': x.get('checked', CHECKED), 'from': '도시개발 대조 ' + ', '.join(x.get('from',[]))}
# 확인 필요 상자 판정
boxes_by_file = collections.defaultdict(list)
for x in B:
    boxes_by_file[x['file']].append({'id': x['id'], 'line': x['line'], 'where': x['where'], 'status': x['status']})

chap = []
for pg in pages:
    cs = [c for c in cites.values() if pg['file'] in c['pages']]
    laws = collections.Counter(c['law'] for c in cs if c['type']=='법령')
    st = collections.Counter(c['verification']['status'] for c in cs if c['type']!='법령')
    bx = boxes_by_file.get(pg['file'], [])
    chap.append({**pg,
        'laws': {k: sorted({c['article'] for c in cs if c['law']==k}, key=lambda a:[int(n) for n in re.findall(r'\d+', a)]) for k in laws},
        'cases': sorted(c['key'] for c in cs if c['type']!='법령'),
        'case_verification': dict(st),
        'check_boxes': {'total': len(bx), **collections.Counter(b['status'] for b in bx)},
        'last_checked': CHECKED,
        'note': '최종 확인일은 1단계 원문 대조일. 사이트 본문은 아직 고치지 않았으므로 고칠 것·못 찾음 항목이 남아 있음.'})

os.makedirs(out, exist_ok=True)
lawlist = [{'name': k, 'aliases': v, 'articles_cited': sorted({c['article'] for c in cites.values() if c['law']==k}, key=lambda a:[int(n) for n in re.findall(r'\d+', a)]),
            'pages': sorted({p for c in cites.values() if c['law']==k for p in c['pages']})} for k, v in LAWS.items()]
lawlist = [l for l in lawlist if l['articles_cited']]
json.dump(lawlist, open(os.path.join(out,'laws.json'),'w',encoding='utf-8'), ensure_ascii=False, indent=1)
json.dump(sorted(cites.values(), key=lambda c:(c['type'], c['key'])), open(os.path.join(out,'citations.json'),'w',encoding='utf-8'), ensure_ascii=False, indent=1)
json.dump(chap, open(os.path.join(out,'chapters.json'),'w',encoding='utf-8'), ensure_ascii=False, indent=1)
tc = collections.Counter(c['type'] for c in cites.values())
print('pages', len(pages), 'citations', len(cites), dict(tc))
print('tracks', collections.Counter(t for c in cites.values() for t in c['tracks']))
print('verification', collections.Counter(c['verification']['status'] for c in cites.values() if c['type']!='법령'))
print('laws', [(l['name'], len(l['articles_cited'])) for l in lawlist])
print('inferred', collections.Counter(o.get('law_inferred') for c in cites.values() for o in c['occurrences'] if c['type']=='법령'))
