"""질문 기능용 책 색인 만들기 (4단계)
책 본문을 소제목(###, 없으면 ##) 단위 조각으로 나누고, 조각마다 쪽 주소·제목·인용(1단계 대조 결과 포함)을 붙입니다.
사용: python engine/build_index.py [--dist docs/.vitepress/dist]
  --dist 를 주면 빌드된 화면에서 실제 제목 앵커(#...)를 읽어 정확한 링크를 만듭니다.
결과: supabase/functions/ask/book_index.json
조각마다 track(재건축·재개발·주택조합·가로주택·리모델링·도시개발·공통)을 붙입니다. docs/stages = 재건축, docs/redev = 재개발, docs/housing = 주택조합, docs/garo = 가로주택, docs/remodel = 리모델링, docs/urban = 도시개발, 그 밖 = 공통.
  --keep 이전 book_index.json 을 주면, 빌드 없이 다시 만들 때 같은 쪽·같은 줄·같은 소제목 조각은 이전 색인의 앵커(빌드한 화면 기준)를 그대로 씁니다.
"""
import argparse, html, json, os, re, unicodedata

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SITE = "https://daehantax.github.io/dojeongbeop/"
MAX = 2400  # 조각 최대 글자 수

def slugify(s):  # VitePress(@mdit-vue/shared) 방식을 흉내 냄 — --dist가 없을 때만 씀
    s = unicodedata.normalize("NFKD", s)
    s = re.sub(r"[\u0300-\u036F]", "", s)
    s = re.sub(r"[\u0000-\u001f]", "", s)
    s = re.sub(r"[\s~`!@#$%^&*()\-_+=\[\]{}|\\;:\"'“”‘’<>,.?/]+", "-", s)
    s = re.sub(r"-{2,}", "-", s).strip("-")
    s = re.sub(r"^(\d)", r"_\1", s)
    return s.lower()

def track_of(rel):
    if rel.startswith("docs/stages/"): return "재건축"
    if rel.startswith("docs/redev/"): return "재개발"
    if rel.startswith("docs/housing/"): return "주택조합"
    if rel.startswith("docs/garo/"): return "가로주택"
    if rel.startswith("docs/remodel/"): return "리모델링"
    if rel.startswith("docs/urban/"): return "도시개발"
    return "공통"

def plain(md):
    md = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", md)
    md = re.sub(r"[*`]", "", md)
    md = re.sub(r"^::: ?(\w+)\s*(.*)$", lambda m: f"[{m.group(2) or m.group(1)}]", md, flags=re.M)
    md = re.sub(r"^:::$", "", md, flags=re.M)
    return re.sub(r"\n{3,}", "\n\n", md).strip()

def headings_md(lines):
    out, fence = [], False
    for i, l in enumerate(lines):
        if l.startswith("```"): fence = not fence
        if not fence and re.match(r"^#{2,3} ", l): out.append(i)
    return out

def dist_ids(dist, rel):
    p = os.path.join(dist, os.path.splitext(os.path.relpath(rel, "docs"))[0] + ".html")
    if not os.path.exists(p): return None
    t = open(p, encoding="utf-8").read()
    return [html.unescape(x) for x in re.findall(r'<h[23][^>]*\sid="([^"]+)"', t)]

def main():
    ap = argparse.ArgumentParser(); ap.add_argument("--dist"); ap.add_argument("--keep"); a = ap.parse_args()
    keep = {}
    if a.keep:
        for c in json.load(open(a.keep, encoding="utf-8"))["chunks"]:
            keep[(c["file"], c["line"], c["section"])] = c["url"].split("#", 1)[1]
    cites = json.load(open(os.path.join(ROOT, "data/refs/citations.json"), encoding="utf-8"))
    by_loc = {}
    for c in cites:
        for o in c["occurrences"]:
            by_loc.setdefault((o["file"], o["line"]), []).append(c)
    chunks, mism = [], []
    for dp, dn, fn in os.walk(os.path.join(ROOT, "docs")):
        if any(x in dp for x in (".vitepress", "public")): continue
        for f in sorted(fn):
            if not f.endswith(".md"): continue
            rel = os.path.relpath(os.path.join(dp, f), ROOT)
            if rel in ("docs/index.md", "docs/index-stage.md", "docs/index-tax.md", "docs/문답-찾기.md"): continue
            txt = open(os.path.join(ROOT, rel), encoding="utf-8").read()
            m = re.match(r"---\n(.*?)\n---\n", txt, re.S)
            title = re.search(r'title:\s*"?([^"\n]+)"?', m.group(1)).group(1) if m else f
            off = txt[:m.end()].count("\n") if m else 0
            lines = txt.split("\n")
            hs = headings_md(lines)
            ids = dist_ids(a.dist, rel) if a.dist else None
            if ids is not None and len(ids) != len(hs):
                mism.append((rel, len(hs), len(ids))); ids = None
            page = SITE + os.path.splitext(os.path.relpath(rel, "docs"))[0]
            h2 = ""
            bounds = hs + [len(lines)]
            for k, start in enumerate(hs):
                end = bounds[k + 1]
                head = lines[start]
                level = len(head.split(" ")[0]); htxt = head[level + 1:].strip()
                if level == 2: h2 = htxt
                body = "\n".join(lines[start + 1:end])
                if level == 2 and not plain(body): continue
                sec = (h2 + " > " + htxt) if level == 3 else htxt
                anchor = ids[k] if ids else keep.get((rel, start + 1, sec)) or slugify(htxt)
                refs = {}
                for ln in range(start + 1, end + 1):
                    for c in by_loc.get((rel, ln), []):
                        if c["type"] in ("법령", "기타 규범"): continue
                        v = c["verification"]
                        refs[c["key"]] = {"status": v.get("status", "미대조"), "verified_number": v.get("verified_number", ""),
                                          "verified_date": v.get("verified_date", ""), "note": (v.get("conclusion") or v.get("note") or "")[:400]}
                text = plain(body)
                parts = [text[i:i + MAX] for i in range(0, len(text), MAX)] or [""]
                for j, part in enumerate(parts):
                    chunks.append({"id": f"{rel}#{anchor}" + (f"~{j+1}" if len(parts) > 1 else ""),
                                   "page": title, "file": rel, "track": track_of(rel), "section": (h2 + " > " + htxt) if level == 3 else htxt,
                                   "url": page + "#" + anchor, "line": start + 1, "text": part,
                                   "check_box": "[확인 필요]" in part, "refs": refs if j == 0 else {}})
    out = os.path.join(ROOT, "supabase/functions/ask/book_index.json")
    json.dump({"built": __import__("datetime").date.today().isoformat(), "site": SITE, "chunks": chunks},
              open(out, "w", encoding="utf-8"), ensure_ascii=False)
    print(f"조각 {len(chunks)}개 → {out} ({os.path.getsize(out)//1024}KB)")
    if mism: print("제목 수가 화면과 달라 앵커를 추정한 쪽:", mism)

if __name__ == "__main__":
    main()
