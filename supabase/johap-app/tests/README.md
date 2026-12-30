# 조합 프로그램 데이터베이스 시험

운영이 아니라 내 컴퓨터의 PostgreSQL에서 돌립니다. 모든 시험은 `begin … rollback`이라 자료가 남지 않습니다.

1. 빈 PostgreSQL에 `stub.sql`(역할), 새 데이터베이스에 `stubdb.sql`(Supabase가 원래 갖고 있는 것의 흉내)을 넣습니다.
2. 운영의 마이그레이션 기록(`supabase_migrations.schema_migrations`)을 순서대로 적용합니다.
3. 이 폴더에서 `psql -d 데이터베이스 -f 시험.sql`을 돌립니다. 줄마다 PASS 또는 FAIL이 나옵니다.

| 파일 | 보는 것 |
|---|---|
| `h.sql`, `hbase.sql`, `seg.sql` | 다른 시험이 불러 쓰는 바탕 |
| `rc01.sql` | 기간이 겹친 입금 파일 |
| `tx02.sql` | 기간이 겹친 부가세 대체 |
| `bk05.sql` | 기말 확정 취소와 재확정 |
| `tp07.sql` | 리모델링 공통분 배부 |
| `tp0102.sql`, `tp02b.sql` | 주택조합 입주 정리, 탈퇴·환급 |
| `life.sql` | 추진위부터 청산까지 정상 흐름(`-v typ=rebuild`). 고치기 전후 출력이 같은지 비교 |
