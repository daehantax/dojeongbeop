"""새 소식 게시판 채우기.

lawwatch.py 가 만든 결과(engine/reports/날짜.json)를 읽어 data/board/news.json 에 새 소식을 더합니다.
  python engine/board.py --window              # 다음에 살펴볼 기간을 한 줄로 알려 줌
  python engine/board.py engine/reports/20270104.json

규칙
  - 이미 있는 소식(id)은 다시 넣지 않고 고치지도 않습니다. 사람이 고친 글과 숨김(hide)이 그대로 남습니다.
  - 법제처가 준 제목·번호·날짜만 적습니다. 요지나 결론을 지어내지 않습니다.
  - 책 본문(docs/)은 고치지 않습니다.
"""
import argparse
import datetime as dt
import json
import os
import re
import sys
import urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BOARD = os.path.join(ROOT, "data", "board", "news.json")
KIND = {"ttSpecialDecc": "심판례", "prec": "판례"}
OVERLAP = 14        # 법령: 지난 실행보다 14일 앞부터 다시 본다
RULING_DAYS = 180   # 판례·해석: 선고 뒤 늦게 올라오므로 180일 앞부터 본다


def iso(s):
    s = re.sub(r"\D", "", s or "")
    return f"{s[:4]}-{s[4:6]}-{s[6:8]}" if len(s) >= 8 else ""


def page_of(f):
    return "/" + re.sub(r"\.md$", "", re.sub(r"^docs/", "", f))


def load():
    with open(BOARD, encoding="utf-8") as f:
        return json.load(f)


def window(board, today):
    last = dt.date.fromisoformat(board["checked_until"])
    return (last - dt.timedelta(OVERLAP)).strftime("%Y%m%d"), (today - dt.timedelta(RULING_DAYS)).strftime("%Y%m%d")


def items_from(result, chapters):
    title = {c["file"]: c.get("title") or c["file"] for c in chapters}
    out = []
    for lc in result["laws"]:
        pages, arts = {}, []
        for a in lc.get("articles", []):
            arts.append(a["article"])
            for f in a.get("places", {}):
                pages[page_of(f)] = title.get(f, f)
        num = lc["number"] or lc["mst"]
        out.append({
            "id": f"law-{lc['law']}-{num}", "kind": "법령", "date": iso(lc["promulgated"]) or iso(lc["seen_on"]),
            "effective": iso(lc["effective"]), "title": f"{lc['law']} {lc['kind'] or '개정'}",
            "number": f"공포번호 {lc['number']}" if lc["number"] else "",
            "summary": ("이 책이 인용한 조문 가운데 " + ", ".join(arts) + "가 바뀌었습니다.") if arts else "",
            "link": "https://www.law.go.kr/법령/" + urllib.parse.quote(lc["law"].replace(" ", "")),
            "pages": [{"url": u, "title": t} for u, t in sorted(pages.items())], "auto": True})
    for r in result["rulings"]:
        num = r["number"] or r["id"]
        if not num or not r["title"]:
            continue
        out.append({
            "id": f"{r['target']}-{num}", "kind": KIND.get(r["target"], "해석"), "date": iso(r["date"]), "effective": "",
            "title": r["title"], "number": f"{r['source']} {num}", "summary": "", "link": r["link"],
            "tags": r["keywords"], "pages": [], "auto": True})
    return out


def merge(board, items, added_on):
    known = {i["id"] for i in board["items"]}
    # 사람이 먼저 올린 소식과 번호가 같으면 겹쳐 올리지 않는다.
    numbers = [re.sub(r"\s", "", i.get("number", "")) for i in board["items"]]
    new = []
    for it in items:
        core = re.sub(r"\s", "", it["number"]).replace("공포번호", "")
        core = re.sub(r"^제?0*(\d+)호?$", r"제\1호", core) if it["kind"] == "법령" else core.split("판례")[-1].split("해석례")[-1].split("심판례")[-1].split("해석")[-1]
        if it["id"] in known or (core and any(core in n for n in numbers)):
            continue
        known.add(it["id"])
        new.append({**it, "added": added_on})
    board["items"] = sorted(board["items"] + new, key=lambda i: (i["date"], i["id"]), reverse=True)
    return new


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("report", nargs="?")
    ap.add_argument("--window", action="store_true")
    a = ap.parse_args(argv)
    board, today = load(), dt.date.today()
    if a.window:
        s, r = window(board, today)
        print(f"--since {s} --rulings-since {r}")
        return 0
    with open(a.report, encoding="utf-8") as f:
        result = json.load(f)
    with open(os.path.join(ROOT, "data", "refs", "chapters.json"), encoding="utf-8") as f:
        chapters = json.load(f)
    new = merge(board, items_from(result, chapters), today.isoformat())
    board["checked_until"] = iso(result["until"])
    with open(BOARD, "w", encoding="utf-8") as f:
        json.dump(board, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print(f"새 소식 {len(new)}건")
    flag = os.environ.get("GITHUB_OUTPUT")
    if flag:
        review = [i for i in new if i["pages"]]
        body = os.path.join(ROOT, "engine", "reports", "review.md")
        with open(body, "w", encoding="utf-8") as f:
            f.write("책이 인용한 조문이 바뀌었습니다. 본문은 고치지 않았습니다. 확인한 뒤 고칠지 정합니다.\n\n")
            for i in review:
                f.write(f"- **{i['title']}** ({i['date']} 공포, {i['effective']} 시행) {i['summary']}\n  {i['link']}\n")
                for p in i["pages"]:
                    f.write(f"  - {p['title']}: https://daehantax.github.io/dojeongbeop{urllib.parse.quote(p['url'])}\n")
        with open(flag, "a", encoding="utf-8") as f:
            f.write(f"new={len(new)}\nreview={len(review)}\nbody={body}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
