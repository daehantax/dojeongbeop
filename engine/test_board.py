"""게시판 시험: python engine/test_board.py"""
import datetime as dt
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import board  # noqa: E402
import lawwatch  # noqa: E402

FIX = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")
CH = json.load(open(os.path.join(board.ROOT, "data", "refs", "chapters.json"), encoding="utf-8"))


class T(unittest.TestCase):
    def result(self):
        with tempfile.TemporaryDirectory() as d:
            return lawwatch.run("20261214", "20261220", lawwatch.Client(offline_dir=FIX), d)[0]

    def test_adds_once_and_keeps_human_edit(self):
        b = {"checked_until": "2026-12-01", "items": []}
        items = board.items_from(self.result(), CH)
        first = board.merge(b, items, "2026-12-21")
        self.assertTrue(first)
        b["items"][0]["hide"] = True
        b["items"][0]["summary"] = "사람이 고친 글"
        self.assertEqual(board.merge(b, items, "2026-12-28"), [])
        self.assertTrue(any(i.get("hide") and i["summary"] == "사람이 고친 글" for i in b["items"]))

    def test_cited_article_links_to_chapter(self):
        items = board.items_from(self.result(), CH)
        dj = [i for i in items if i["title"].startswith("도시 및 주거환경정비법")][0]
        self.assertIn("제72조", dj["summary"])
        self.assertTrue(dj["pages"] and dj["pages"][0]["url"].startswith("/"))

    def test_same_number_as_existing_is_skipped(self):
        b = {"checked_until": "2026-12-28", "items": [{"id": "x", "number": "대법원 2025두34147", "date": "2026-01-08"},
                                                       {"id": "y", "number": "법률 제22151호", "date": "2026-12-22"}]}
        dup = [{"id": "prec-2025두34147", "kind": "판례", "number": "법원 판례 2025두34147", "date": "2026-01-08"},
               {"id": "law-소득세법-22151", "kind": "법령", "number": "공포번호 22151", "date": "2026-12-22"},
               {"id": "law-소득세법-2215", "kind": "법령", "number": "공포번호 2215", "date": "2026-12-22"}]
        self.assertEqual([i["id"] for i in board.merge(b, dup, "2026-12-29")], ["law-소득세법-2215"])

    def test_ruling_goes_to_chapter(self):
        def urls(title, *kw):
            return [p["url"] for p in board.ruling_pages(title, list(kw))]
        self.assertEqual(urls("조합설립추진위원회 승인처분 취소"), ["/stages/02-추진위원회"])
        self.assertEqual(urls("조합설립인가처분 취소", "재개발조합"), ["/redev/03-조합설립"])
        self.assertEqual(urls("총회결의무효확인", "정비구역"), ["/stages/10-공사기간-조합운영"])
        self.assertEqual(urls("부당이득금", "추진위원회"), ["/stages/02-추진위원회"])   # 제목에 없으면 검색 낱말로
        self.assertEqual(urls("조합원입주권 양도소득세 비과세"), ["/owner/03-입주권이-될-때", "/owner/04-팔-때"])
        self.assertEqual(urls("업무대행비 반환", "지역주택조합"), [])   # 새 소식에만
        self.assertEqual(urls("손해배상"), [])

    def test_ruling_does_not_ask_for_review(self):
        items = board.items_from(self.result(), CH)
        self.assertTrue(all("pages" in i for i in items))
        for i in items:
            for p in i["pages"]:
                self.assertTrue(os.path.exists(os.path.join(board.ROOT, "docs", p["url"].lstrip("/") + ".md")), p)

    def test_key_never_leaks(self):
        rec = {"판례일련번호": "123", "판례상세링크": "/DRF/lawService.do?OC=secret&target=prec&ID=123"}
        self.assertNotIn("secret", lawwatch.public_link("prec", rec))
        rec = {"법령해석상세링크": "https://www.law.go.kr/DRF/lawService.do?OC=secret&ID=1"}
        self.assertEqual(lawwatch.public_link("ntsCgmExpc", rec), "")

    def test_window(self):
        self.assertEqual(board.window({"checked_until": "2026-12-28"}, dt.date(2027, 1, 4)), ("20261214", "20260708"))


if __name__ == "__main__":
    unittest.main()
