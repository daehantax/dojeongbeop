"""엔진 시험: python engine/test_lawwatch.py (레포 맨 위 폴더에서)"""
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lawwatch  # noqa: E402

FIX = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")


class T(unittest.TestCase):
    def test_jo_code(self):
        self.assertEqual(lawwatch.jo_code("제2조"), "000200")
        self.assertEqual(lawwatch.jo_code("제29조의2"), "002902")
        self.assertEqual(lawwatch.jo_code("제104조의7"), "010407")

    def test_find_records_dict_or_list(self):
        one = {"a": {"law": {"법령명한글": "x"}}}
        many = {"a": {"law": [{"법령명한글": "x"}, {"법령명한글": "y"}]}}
        self.assertEqual(len(lawwatch.find_records(one, ("법령명한글",))), 1)
        self.assertEqual(len(lawwatch.find_records(many, ("법령명한글",))), 2)

    def test_auth_failure_is_caught(self):
        bad = ('<?xml version="1.0" encoding="UTF-8"?><Response><result>사용자 정보 검증에 실패하였습니다.</result>'
               '<msg>OPEN API 호출 시 사용자 검증을 위하여 정확한 서버장비의 IP주소 및 도메인주소를 등록해 주세요.</msg></Response>')
        with self.assertRaises(lawwatch.AuthError):
            lawwatch.check_auth(bad)
        lawwatch.check_auth('{"LawSearch": {"law": []}}')  # 정상 응답은 통과

    def test_read_oc_from_env(self):
        old = os.environ.get("LAW_OC")
        os.environ["LAW_OC"] = " abc "
        try:
            self.assertEqual(lawwatch.read_oc(), "abc")
        finally:
            if old is None:
                del os.environ["LAW_OC"]
            else:
                os.environ["LAW_OC"] = old

    def test_offline_run(self):
        with tempfile.TemporaryDirectory() as d:
            c = lawwatch.Client(offline_dir=FIX)
            r, path = lawwatch.run("20261214", "20261220", c, d)
            names = sorted(l["law"] for l in r["laws"])
            self.assertEqual(names, ["도시 및 주거환경정비법", "도시개발법", "소득세법"])  # 관계없는 법은 빠짐
            dj = [l for l in r["laws"] if l["law"] == "도시 및 주거환경정비법"][0]
            self.assertEqual([a["article"] for a in dj["articles"]], ["제72조"])  # 2019년에 바뀐 제29조의2는 빠짐
            self.assertTrue(dj["articles"][0]["places"])  # 영향받는 쪽이 붙음
            nums = [x["number"] for x in r["rulings"]]
            self.assertIn("조심2099서0001", nums)
            self.assertNotIn("조심2021부2860", nums)  # 책에 이미 있음
            self.assertNotIn("조심2099서0002", nums)  # 기간 밖
            self.assertTrue(os.path.exists(path))
            text = open(path, encoding="utf-8").read()
            self.assertIn("책 본문은 고치지 않았습니다", text)

    def test_offline_redev_keyword(self):
        # 재개발 트랙 검색어(주거이전비)로 찾은 새 해석은 후보에 오르고, 재개발 장에 이미 있는 번호는 빠짐
        with tempfile.TemporaryDirectory() as d:
            c = lawwatch.Client(offline_dir=FIX)
            r, path = lawwatch.run("20261214", "20261220", c, d)
            nums = [x["number"] for x in r["rulings"]]
            self.assertIn("서면-2099-법규소득-0002", nums)
            self.assertNotIn("서면-2019-소득-2660", nums)
            ids = [p["id"] for p in r["pending"]]
            self.assertIn("2027-조특법-제77조", ids)

    def test_offline_housing_keyword(self):
        # 주택조합 트랙 검색어(지역주택조합)로 찾은 새 해석은 후보에 오르고, 주택조합 장에 이미 있는 번호는 빠짐
        with tempfile.TemporaryDirectory() as d:
            c = lawwatch.Client(offline_dir=FIX)
            r, path = lawwatch.run("20261214", "20261220", c, d)
            nums = [x["number"] for x in r["rulings"]]
            self.assertIn("서면-2099-법규재산-0003", nums)
            self.assertNotIn("서면-2019-징세-1699", nums)
            ids = [p["id"] for p in r["pending"]]
            self.assertIn("주택법-2026-지주택개정", ids)

    def test_housing_laws_watched(self):
        # 주택조합 장이 인용하는 주택법·주택법 시행령이 지켜볼 법령 목록에 들어 있음
        laws = json.load(open(os.path.join(lawwatch.ROOT, "data", "refs", "laws.json"), encoding="utf-8"))
        names = {l["name"] for l in laws}
        self.assertIn("주택법", names)
        self.assertIn("주택법 시행령", names)

    def test_offline_garo_keyword(self):
        # 가로주택 트랙 검색어(가로주택정비사업)로 찾은 새 해석은 후보에 오르고, 가로주택 장에 이미 있는 번호는 빠짐
        with tempfile.TemporaryDirectory() as d:
            c = lawwatch.Client(offline_dir=FIX)
            r, path = lawwatch.run("20261214", "20261220", c, d)
            nums = [x["number"] for x in r["rulings"]]
            self.assertIn("서면-2099-법규재산-0007", nums)
            self.assertNotIn("서면-2021-법규재산-5143", nums)
            ids = [p["id"] for p in r["pending"]]
            self.assertIn("소규모주택정비법-제명변경", ids)

    def test_garo_laws_watched(self):
        # 가로주택 장이 인용하는 소규모주택정비법·시행령이 지켜볼 법령 목록에 들어 있음
        laws = json.load(open(os.path.join(lawwatch.ROOT, "data", "refs", "laws.json"), encoding="utf-8"))
        names = {l["name"] for l in laws}
        self.assertIn("빈집 및 소규모주택 정비에 관한 특례법", names)
        self.assertIn("빈집 및 소규모주택 정비에 관한 특례법 시행령", names)

    def test_renamed_law_followed(self):
        # 2027.9.9. 법 이름이 바뀐 뒤 변경이력에 새 이름으로 나와도 책이 쓰는 이름으로 잡힘
        class Fake:
            calls = 0
            def get(self, endpoint, **p):
                return {"LawSearch": {"law": {"법령명한글": "소규모주택정비에 관한 특례법", "법령ID": "012805",
                        "법령일련번호": "999100", "공포일자": "20270910", "시행일자": "20270910", "제개정구분명": "일부개정"}}}
        import datetime as _dt
        out = lawwatch.changed_laws(Fake(), [_dt.date(2027, 9, 10)], ["빈집 및 소규모주택 정비에 관한 특례법"],
                                    {"소규모주택정비에 관한 특례법": "빈집 및 소규모주택 정비에 관한 특례법"})
        self.assertEqual([x["law"] for x in out], ["빈집 및 소규모주택 정비에 관한 특례법"])

    def test_offline_remodel_keyword(self):
        # 리모델링 트랙 검색어(수직증축)로 찾은 새 해석은 후보에 오르고, 리모델링 장에 이미 있는 번호는 빠짐
        with tempfile.TemporaryDirectory() as d:
            c = lawwatch.Client(offline_dir=FIX)
            r, path = lawwatch.run("20261214", "20261220", c, d)
            nums = [x["number"] for x in r["rulings"]]
            self.assertIn("서면-2099-법규부가-0004", nums)
            self.assertNotIn("서면-2018-법령해석부가-2990", nums)
            hit = [x for x in r["rulings"] if x["number"] == "서면-2099-법규부가-0004"][0]
            self.assertIn("수직증축", hit["keywords"])
            ids = [p["id"] for p in r["pending"]]
            self.assertIn("주택법시행령-리모델링허가동의율-리모델링트랙", ids)
            self.assertIn("주택법-임대동토지분할안", ids)

    def test_remodel_laws_watched(self):
        # 리모델링 장이 인용하는 임대차 법령·집합건물법도 지켜볼 법령 목록에 들어 있음
        laws = json.load(open(os.path.join(lawwatch.ROOT, "data", "refs", "laws.json"), encoding="utf-8"))
        names = {l["name"] for l in laws}
        for n in ("주택임대차보호법", "상가건물 임대차보호법", "집합건물의 소유 및 관리에 관한 법률"):
            self.assertIn(n, names)

    def test_offline_urban(self):
        # 도시개발 트랙: 도시개발법 제42조 개정은 도시개발 장 줄로 이어지고, 체비지 검색어로 찾은 새 해석은 후보에 오름
        with tempfile.TemporaryDirectory() as d:
            c = lawwatch.Client(offline_dir=FIX)
            r, path = lawwatch.run("20261214", "20261220", c, d)
            ud = [l for l in r["laws"] if l["law"] == "도시개발법"][0]
            self.assertEqual([a["article"] for a in ud["articles"]], ["제42조"])
            self.assertTrue(any("docs/urban/" in str(p) for p in ud["articles"][0]["places"]))
            nums = [x["number"] for x in r["rulings"]]
            self.assertIn("서면-2099-법규법인-0003", nums)
            self.assertNotIn("서면-2017-법인-1216", nums)  # 도시개발 장에 이미 있음
            ids = [p["id"] for p in r["pending"]]
            self.assertIn("2026-지특법-제74조-체비지", ids)

    def test_no_key_online_stops(self):
        c = lawwatch.Client(oc=None)
        with self.assertRaises(SystemExit):
            c.get("lawSearch.do", target="lsHstInf", regDt="20261216")


if __name__ == "__main__":
    unittest.main()
