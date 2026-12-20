-- 질문 기능 기록 표. 화면(브라우저)에서는 읽거나 쓸 수 없고, Edge Function이 서비스 키로만 씁니다.
create table if not exists public.ask_log (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  user_id uuid not null,
  email text not null,
  question text not null,
  answer text,
  chunks text[],
  model text,
  input_tokens int,
  output_tokens int
);
create index if not exists ask_log_user_time on public.ask_log (user_id, created_at desc);
alter table public.ask_log enable row level security;
-- 정책을 하나도 두지 않아 anon·authenticated 역할은 접근할 수 없습니다(서비스 키는 RLS를 건너뜀).
