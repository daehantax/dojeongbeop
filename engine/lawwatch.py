"""도정법 회계·세무 책 — 주간 법령·판례 변경 감지 엔진

하는 일
  1. 지난 기간(기본 7일) 동안 바뀐 법령 목록을 국가법령정보센터 Open API로 받습니다(lsHstInf).
  2. 그중 이 책이 인용하는 법령(data/refs/laws.json)만 골라, 책이 인용한 조문이
     그 기간에 바뀌었는지 조문 이력(lsJoHstInf)으로 확인합니다.
  3. 정비사업 관련 새 심판례·판례·해석례를 낱말로 찾습니다(watchlist.json).
  4. 바뀐 것과 영향받는 장·줄을 engine/reports/날짜.md 와 .json 으로 남깁니다.

하지 않는 일
  - 책 본문(docs/)은 절대 고치지 않습니다. 고칠지는 세무사가 보고 정합니다.

사용
  python engine/lawwatch.py                       # 지난 7일, 인증값은 환경변수 LAW_OC
  python engine/lawwatch.py --since 20261214 --until 20261220
  python engine/lawwatch.py --offline engine/fixtures   # 인터넷 없이 가짜 자료로 시험

표준 라이브러리만 씁니다(설치할 것 없음).
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import datetime as dt
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = "https://www.law.go.kr/DRF/"
# 법제처는 등록된 IP나 도메인에서 온 호출만 받는다. 깃허브는 IP가 매번 바뀌므로
# open.law.go.kr 신청서의 도메인 칸에 등록한 우리 책 주소를 호출할 때 함께 보낸다.
REFERER = os.environ.get("LAW_REFERER") or "https://daehantax.github.io/dojeongbeop/"

# ---------- 작은 도구 ----------

def jo_code(article):
    """'제29조의2' -> '002902' (조번호 4자리 + 가지번호 2자리)."""
    m = re.match(r"제(\d+)조(?:의(\d+))?", article)
    if not m:
        raise ValueError(article)
    return f"{int(m.group(1)):04d}{int(m.group(2) or 0):02d}"


def ymd(d):
    return d.strftime("%Y%m%d")


def norm_name(s):
    return re.sub(r"\s+", "", s or "")


def find_records(obj, must_any):
    """API 응답(JSON) 안에서 '목록' 부분을 찾아 dict 목록으로 돌려줍니다.
    응답 모양이 대상(target)마다 조금씩 달라서, must_any 중 하나라도 키로 가진 dict를 모두 모읍니다."""
    out = []
    if isinstance(obj, dict):
        if any(k in obj for k in must_any):
            out.append(obj)
        for v in obj.values():
            out.extend(find_records(v, must_any))
    elif isinstance(obj, list):
        for v in obj:
            out.extend(find_records(v, must_any))
    return out


def pick(rec, *keys):
    for k in keys:
        if k in rec and rec[k] not in (None, ""):
            v = rec[k]
            return v if isinstance(v, str) else str(v)
    return ""

# ---------- API 접속 ----------

class Client:
    def __init__(self, oc=None, offline_dir=None, pause=0.3):
        self.oc = oc
        self.offline_dir = offline_dir
        self.pause = pause
        self.calls = 0
        self.lost = 0   # 끝내 받지 못한 조회 수

    def get(self, endpoint, **params):
        params = {k: v for k, v in params.items() if v not in (None, "")}
        if self.offline_dir:
            key = endpoint.replace(".do", "") + "_" + "_".join(
                f"{k}-{params[k]}" for k in sorted(params) if k not in ("OC", "type", "display", "page", "sort"))
            path = os.path.join(self.offline_dir, safe(key) + ".json")
            if not os.path.exists(path):
                return {}
            with open(path, encoding="utf-8") as f:
                return json.load(f)
        if not self.oc:
            raise SystemExit("LAW_OC(국가법령정보 Open API 인증값)가 없습니다. engine/LAW_OC.txt 첫 줄에 인증값을 적거나 환경변수 LAW_OC를 넣어 주세요. 시험만 하려면 --offline 을 씁니다.")
        params.update({"OC": self.oc, "type": "JSON"})
        url = BASE + endpoint + "?" + urllib.parse.urlencode(params)
        self.calls += 1
        t0 = time.time()
        for attempt in range(3):
            try:
                req = urllib.request.Request(url, headers={"Referer": REFERER, "User-Agent": "dojeongbeop-lawwatch/1.0"})
                with urllib.request.urlopen(req, timeout=30) as r:
                    body = read_within(r, 60).decode("utf-8", "replace")
                self.log(params, t0, "받음")
                time.sleep(self.pause)
                check_auth(body)
                try:
                    return json.loads(body)
                except json.JSONDecodeError:
                    # 인증값 오류 등은 HTML/텍스트로 옵니다.
                    raise RuntimeError(f"JSON이 아닌 응답: {body[:200]}")
            except AuthError:
                raise
            except Exception as e:  # noqa: BLE001
                self.log(params, t0, f"실패 {attempt + 1}번째 {type(e).__name__}")
                if attempt == 2:
                    raise
                time.sleep(2 * (attempt + 1))
        return {}


    def log(self, params, t0, what):
        """몇 번째 호출이 얼마나 걸렸는지 바로 찍습니다. 인증값과 주소는 적지 않습니다."""
        name = params.get("query") or params.get("regDt") or params.get("ID") or ""
        print(f"[{self.calls}] {params.get('target', '')} {name} {what} {time.time() - t0:.1f}초", flush=True)


def read_within(resp, seconds):
    """응답이 조금씩 새어 나와 끝없이 기다리는 일을 막습니다. 정한 시간이 넘으면 그만둡니다."""
    end = time.time() + seconds
    parts = []
    while True:
        part = resp.read1(65536)
        if not part:
            return b"".join(parts)
        parts.append(part)
        if time.time() > end:
            raise TimeoutError(f"{seconds}초 안에 다 받지 못했습니다")


class AuthError(RuntimeError):
    """인증값(OC)이나 등록한 IP·도메인이 맞지 않을 때."""


AUTH_HELP = (
    "국가법령정보 Open API가 사용자 검증을 거절했습니다.\n"
    "1) 인증값(OC)이 open.law.go.kr 에서 신청할 때 정한 API 인증키와 같은지 확인합니다.\n"
    "2) OPEN API 신청이 '승인'인지 공동활용 신청리스트에서 확인합니다.\n"
    "3) 신청서에 적은 서버 IP가 지금 이 PC의 공인 IP와 같은지 확인합니다.\n"
    "   (IP가 바뀌었으면 open.law.go.kr에서 신청 내용을 고칩니다. 문의 02-2109-6446)"
)


def check_auth(body):
    """응답이 HTTP 200이어도 본문에 검증 실패 문구가 있으면 멈춥니다."""
    if "사용자 정보 검증에 실패" in body or "IP주소 및 도메인주소를 등록" in body:
        raise AuthError(AUTH_HELP + "\n\n받은 응답: " + body[:300])


def read_oc():
    """인증값은 환경변수 LAW_OC, 없으면 engine/LAW_OC.txt 첫 줄에서 읽습니다."""
    oc = (os.environ.get("LAW_OC") or "").strip()
    if oc:
        return oc
    path = os.path.join(ROOT, "engine", "LAW_OC.txt")
    if os.path.exists(path):
        with open(path, encoding="utf-8-sig") as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#"):
                    return line
    return None


def check_connection(client):
    """인증값이 통하는지 한 번만 불러 봅니다."""
    data = client.get("lawSearch.do", target="law", query="도시 및 주거환경정비법", display=1)
    recs = find_records(data, ("법령명한글", "법령명"))
    if not recs:
        print("접속은 됐지만 결과가 비었습니다. 신청할 때 '법령' API에 체크했는지 확인합니다.")
        print("받은 응답 일부:", json.dumps(data, ensure_ascii=False)[:300])
        return 1
    print("인증값이 통합니다. 찾은 법령:", pick(recs[0], "법령명한글", "법령명"))
    return 0


def safe(s):
    return re.sub(r"[^0-9A-Za-z가-힣_.-]", "_", s)

# ---------- 1·2. 법령과 조문 ----------

def changed_laws(client, days, watched_names, renamed=None):
    """기간 안 매일의 법령 변경이력(lsHstInf)에서 책이 인용하는 법령만 골라 돌려줍니다.
    renamed: {새 이름: 책이 쓰는 이름}. 법 이름이 바뀐 뒤에도 같은 법으로 이어 봅니다."""
    watched = {norm_name(n): n for n in watched_names}
    for new, old in (renamed or {}).items():
        if norm_name(old) in watched:
            watched[norm_name(new)] = watched[norm_name(old)]
    found = {}
    for d in days:
        data = client.get("lawSearch.do", target="lsHstInf", regDt=ymd(d), display=100)
        for rec in find_records(data, ("법령명한글", "법령명")):
            name = pick(rec, "법령명한글", "법령명")
            if norm_name(name) not in watched:
                continue
            # 이력을 다시 정리한 날에는 수십 년 전 개정까지 한꺼번에 옵니다. 기간 안에 공포됐거나 시행되는 것만 남깁니다.
            first, last = ymd(days[0]), ymd(days[-1])
            dates = [re.sub(r"\D", "", pick(rec, k)) for k in ("공포일자", "시행일자")]
            if any(dates) and not any(first <= x <= last for x in dates if x):
                continue
            key = (watched[norm_name(name)], pick(rec, "법령일련번호", "MST"))
            found[key] = {
                "law": watched[norm_name(name)],
                "law_id": pick(rec, "법령ID", "ID"),
                "mst": pick(rec, "법령일련번호", "MST"),
                "promulgated": pick(rec, "공포일자"),
                "effective": pick(rec, "시행일자"),
                "kind": pick(rec, "제개정구분명", "제개정구분"),
                "number": pick(rec, "공포번호"),
                "seen_on": ymd(d),
            }
    return list(found.values())


def fetch_all(client, queries, workers=3):
    """여러 조회를 세 개씩 함께 보냅니다. 결과는 보낸 순서대로 돌려줍니다.
    법제처가 가끔 접속을 거절합니다. 실패한 것은 30초 쉬고 하나씩 다시 부르고, 그래도 안 되면 빈 결과로 두고 수를 셉니다.
    열에 하나 넘게 실패하면 빠진 소식이 많다는 뜻이므로 전체를 멈춥니다."""
    def one(q):
        try:
            return client.get("lawSearch.do", **q)
        except AuthError:
            raise
        except Exception:  # noqa: BLE001
            return None
    with ThreadPoolExecutor(max_workers=workers) as pool:
        out = list(pool.map(one, queries))
    if None in out:
        time.sleep(30)
        out = [one(q) if a is None else a for q, a in zip(queries, out)]
    lost = sum(a is None for a in out)
    if lost * 10 > len(queries):
        raise RuntimeError(f"조회 {len(queries)}건 가운데 {lost}건이 실패했습니다. 다음에 다시 돌립니다.")
    client.lost += lost
    return [a or {} for a in out]


def changed_articles(client, law_change, articles, since):
    """인용 조문마다 조문 이력(lsJoHstInf)을 보고, since 이후 바뀐 조문을 돌려줍니다."""
    out = []
    jobs = []
    for art in articles:
        try:
            jobs.append((art, jo_code(art)))
        except ValueError:
            continue
    answers = fetch_all(client, [dict(target="lsJoHstInf", ID=law_change["law_id"], JO=jo, display=20) for _, jo in jobs])
    for (art, jo), data in zip(jobs, answers):
        hits = []
        for rec in find_records(data, ("조문변경일", "변경일자", "조문개정일", "제개정일자")):
            when = re.sub(r"\D", "", pick(rec, "조문변경일", "변경일자", "조문개정일", "제개정일자"))
            if when and when >= since:
                hits.append({"date": when, "reason": pick(rec, "변경사유", "조문변경사유", "제개정구분명")})
        if hits:
            out.append({"article": art, "jo": jo, "changes": hits})
    return out

# ---------- 3. 새 판례·심판례·해석례 ----------

def date_of(rec):
    v = pick(rec, "선고일자", "의결일자", "결정일자", "회신일자", "해석일자", "생산일자", "등록일자", "처분일자")
    return re.sub(r"\D", "", v)


def public_link(target, rec):
    """화면에 걸 원문 주소. API가 주는 상세링크에는 인증값(OC)이 들어 있어 그대로 쓰지 않는다."""
    if target == "prec" and pick(rec, "판례일련번호"):
        return "https://www.law.go.kr/LSW/precInfoP.do?precSeq=" + pick(rec, "판례일련번호")
    if target == "expc" and pick(rec, "법령해석례일련번호", "해석례일련번호"):
        return "https://www.law.go.kr/LSW/expcInfoP.do?expcSeq=" + pick(rec, "법령해석례일련번호", "해석례일련번호")
    link = pick(rec, "법령해석상세링크", "특별행정심판재결례상세링크", "상세링크")
    if link.startswith("https://") and "OC=" not in link.upper().replace("%3D", "="):
        return link
    return ""


def on_topic(item):
    """'주택법'으로 찾으면 민간임대주택법, 공공주택 매입약정 같은 다른 이야기가 함께 나옵니다. 그 말로만 걸린 것은 뺍니다."""
    if item["keywords"] != ["주택법"]:
        return True
    return not re.search(r"민간임대주택|임대사업자|매입임대|합산배제|매도약정|공공주택사업자", item["title"])


def new_rulings(client, targets, keywords, since, known_numbers):
    seen = {}
    pairs = [(target, label, kw) for target, label in targets.items() for kw in keywords]
    answers = fetch_all(client, [dict(target=t, query=kw, display=50, sort="ddes") for t, _, kw in pairs])
    for (target, label, kw), data in zip(pairs, answers):
        if data:
            for rec in find_records(data, ("사건번호", "안건번호", "청구번호", "결정번호", "해석례일련번호", "판례일련번호")):
                num = pick(rec, "사건번호", "청구번호", "결정번호", "안건번호")
                when = date_of(rec)
                if not when or when < since:
                    continue
                nn = norm_name(num)
                if nn and nn in known_numbers:
                    continue
                key = (target, nn or pick(rec, "판례일련번호", "해석례일련번호", "특별행정심판재결례일련번호"))
                item = seen.setdefault(key, {
                    "source": label, "target": target, "number": num, "date": when,
                    "title": pick(rec, "사건명", "안건명", "제목"),
                    "id": pick(rec, "판례일련번호", "해석례일련번호", "특별행정심판재결례일련번호", "ID"),
                    "link": public_link(target, rec),
                    "keywords": [],
                })
                if kw not in item["keywords"]:
                    item["keywords"].append(kw)
    return sorted((x for x in seen.values() if on_topic(x)), key=lambda x: x["date"], reverse=True)

# ---------- 영향받는 장 ----------

def affected_places(citations, law, article):
    key = f"{law} {article}"
    for c in citations:
        if c["key"] == key:
            places = {}
            for o in c["occurrences"]:
                p = places.setdefault(o["file"], [])
                p.append({"line": o["line"], "section": o["section"], "inferred": o.get("law_inferred")})
            return places
    return {}

# ---------- 보고서 ----------

def page_title(chapters, f):
    for p in chapters:
        if p["file"] == f:
            return p.get("title") or f
    return f


def write_report(result, out_dir, chapters):
    os.makedirs(out_dir, exist_ok=True)
    stem = os.path.join(out_dir, result["until"])
    with open(stem + ".json", "w", encoding="utf-8") as f:
        json.dump(result, f, ensure_ascii=False, indent=1)
    L = [f"# 법령·판례 변경 감지 보고 ({result['since']} ~ {result['until']})", "",
         "> 이 보고는 바뀐 것을 알려 줄 뿐이고, 책 본문은 고치지 않았습니다. 고칠지는 세무사가 보고 정합니다.", ""]
    laws = result["laws"]
    L.append(f"## 1. 개정된 법령 ({len(laws)}건)\n")
    if not laws:
        L.append("이 기간에 책이 인용하는 법령의 개정은 없었습니다.\n")
    for lc in laws:
        L.append(f"### {lc['law']} — {lc['kind'] or '개정'} (공포 {lc['promulgated']}, 시행 {lc['effective']}, {lc['number']})\n")
        if not lc["articles"]:
            L.append("- 책이 인용한 조문 중 바뀐 것은 이력에서 찾지 못했습니다. 개정 내용 전체는 국가법령정보센터 신구조문대비표로 확인합니다.\n")
        for a in lc["articles"]:
            dates = ", ".join(sorted({h['date'] for h in a["changes"]}))
            L.append(f"- **{a['article']}** 바뀜({dates})")
            for f_, occ in sorted(a["places"].items()):
                lines = ", ".join(str(n) for n in sorted({o["line"] for o in occ})[:12])
                guess = " (법령명 추정 포함)" if any(o["inferred"] in ("default", "section") for o in occ) else ""
                L.append(f"  - {page_title(chapters, f_)}: {lines}줄{guess}")
        L.append("")
    pend = result["pending"]
    L.append(f"## 2. 기다리는 개정 ({len(pend)}건)\n")
    for p in pend:
        state = ("이 법령에 새 공포가 있습니다. 기다리던 개정인지 신구조문대비표로 확인하고, 맞으면 보류 항목을 다시 봅니다"
                 if p["promulgated"] else "이 기간에는 공포 소식이 없습니다")
        L.append(f"- **{p['law']}:** {p['note']} → {state}" + (f" ({p['promulgated']})" if p["promulgated"] else ""))
    L.append("")
    rs = result["rulings"]
    L.append(f"## 3. 새 심판례·판례·해석례 후보 ({len(rs)}건)\n")
    L.append("낱말로 찾은 것이라 관계없는 것도 섞일 수 있습니다. 책에 이미 인용된 번호는 뺐습니다.\n")
    if rs:
        L.append("| 날짜 | 출처 | 번호 | 제목 | 찾은 낱말 |")
        L.append("|---|---|---|---|---|")
        for r in rs[:80]:
            title = (r["title"] or "").replace("|", "\\|")[:60]
            num = r["number"] or r["id"]
            L.append(f"| {r['date']} | {r['source']} | {num} | {title} | {', '.join(r['keywords'])} |")
        if len(rs) > 80:
            L.append(f"\n…외 {len(rs) - 80}건은 {os.path.basename(stem)}.json 에 있습니다.")
    L.append("")
    L.append(f"---\nAPI 호출 {result['calls']}회 · 만든 때 {result['generated_at']}")
    with open(stem + ".md", "w", encoding="utf-8") as f:
        f.write("\n".join(L) + "\n")
    return stem + ".md"

# ---------- 실행 ----------

def run(since, until, client, out_dir, rulings_since=None):
    refs = os.path.join(ROOT, "data", "refs")
    laws = json.load(open(os.path.join(refs, "laws.json"), encoding="utf-8"))
    citations = json.load(open(os.path.join(refs, "citations.json"), encoding="utf-8"))
    chapters = json.load(open(os.path.join(refs, "chapters.json"), encoding="utf-8"))
    watch = json.load(open(os.path.join(ROOT, "engine", "watchlist.json"), encoding="utf-8"))
    d0 = dt.datetime.strptime(since, "%Y%m%d").date()
    d1 = dt.datetime.strptime(until, "%Y%m%d").date()
    days = [d0 + dt.timedelta(n) for n in range((d1 - d0).days + 1)]

    names = [l["name"] for l in laws] + [p["law"] for p in watch["pending"]]
    by_name = {l["name"]: l for l in laws}
    law_changes = changed_laws(client, days, sorted(set(names)), watch.get("renamed"))
    done = {}   # 같은 법이 여러 번 나와도 조문 이력은 한 번만 조회
    for lc in law_changes:
        arts = by_name.get(lc["law"], {}).get("articles_cited", [])
        key = (lc["law"], lc["law_id"])
        if key not in done:
            done[key] = changed_articles(client, lc, arts, since) if lc["law_id"] else []
        lc["articles"] = [dict(a) for a in done[key]]
        for a in lc["articles"]:
            a["places"] = affected_places(citations, lc["law"], a["article"])

    pending = []
    for p in watch["pending"]:
        hit = [lc for lc in law_changes if lc["law"] == p["law"] and (lc["promulgated"] or "") >= (p.get("passed") or "0")]
        pending.append({**p, "promulgated": hit[0]["promulgated"] if hit else ""})

    known = {norm_name(c["key"]) for c in citations if c["type"] not in ("법령", "기타 규범")}
    rulings = new_rulings(client, watch["ruling_targets"], watch["keywords"], rulings_since or since, known)

    result = {"since": since, "until": until, "laws": law_changes, "pending": pending, "rulings": rulings,
              "calls": client.calls, "generated_at": dt.datetime.now().isoformat(timespec="seconds")}
    path = write_report(result, out_dir, chapters)
    return result, path


def main(argv=None):
    ap = argparse.ArgumentParser(description="도정법 책 주간 법령·판례 변경 감지")
    today = dt.date.today()
    ap.add_argument("--since", default=ymd(today - dt.timedelta(days=7)))
    ap.add_argument("--until", default=ymd(today))
    ap.add_argument("--rulings-since", help="판례·해석은 이 날짜부터(선고일과 등록일이 달라 넉넉히 잡는다)")
    ap.add_argument("--offline", help="가짜 응답 폴더(시험용)")
    ap.add_argument("--out", default=os.path.join(ROOT, "engine", "reports"))
    ap.add_argument("--check", action="store_true", help="인증값이 통하는지 한 번만 시험")
    a = ap.parse_args(argv)
    client = Client(oc=read_oc(), offline_dir=a.offline)
    try:
        if a.check:
            return check_connection(client)
        result, path = run(a.since, a.until, client, a.out, a.rulings_since)
    except AuthError as e:
        print(e)
        return 2
    n_art = sum(len(l["articles"]) for l in result["laws"])
    print(f"보고서: {path}")
    print(f"끝내 받지 못한 조회 {client.lost}건")
    print(f"개정 법령 {len(result['laws'])}건, 바뀐 인용 조문 {n_art}개, 새 판례·해석 후보 {len(result['rulings'])}건")
    # GitHub Actions에서 '알릴 것이 있는지' 판단할 때 씁니다.
    flag = os.environ.get("GITHUB_OUTPUT")
    if flag:
        with open(flag, "a", encoding="utf-8") as f:
            f.write(f"report={path}\nchanged={'yes' if (result['laws'] or result['rulings']) else 'no'}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
