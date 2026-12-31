# 화면이 쓰는 외부 도구

외부 서버에서 받지 않고 저장소에 담아 둡니다. npm 공식 꾸러미에서 그대로 꺼냈습니다.

- `supabase.js`: @supabase/supabase-js 2.45.4 의 dist/umd/supabase.js (MIT)
- `xlsx.full.min.js`: xlsx 0.18.5 의 dist/xlsx.full.min.js (Apache-2.0, `xlsx-LICENSE.txt`)

xlsx 0.18.5에는 조작한 파일로 화면의 바탕 객체를 바꾸는 취약점(CVE-2023-30533)이 있습니다. 화면의 `readBook()`이 파일을 읽은 뒤 바뀐 것이 있으면 지우고 파일을 받지 않습니다. 엑셀 파일은 반드시 `readBook()`으로 읽습니다.
