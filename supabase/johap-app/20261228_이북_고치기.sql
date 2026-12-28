-- 이북 고치기(마이그레이션 book_edits, 2026-12-28 적용)
create table public.book_editors (user_id uuid primary key references auth.users(id) on delete cascade, created_at timestamptz not null default now());
create table public.book_edits (
  id uuid primary key default gen_random_uuid(), user_id uuid not null default auth.uid() references auth.users(id),
  path text not null, tag text not null, line_hint int,
  kind text not null default 'edit' check (kind in ('edit', 'remove', 'note')),
  before_md text not null, after_md text, note text,
  status text not null default 'pending' check (status in ('pending', 'applied', 'held', 'withdrawn')), reply text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), applied_at timestamptz,
  constraint book_edits_size check (length(before_md) <= 20000 and length(coalesce(after_md, '')) <= 20000 and length(coalesce(note, '')) <= 5000));
create index book_edits_path_idx on public.book_edits (path, status);
alter table public.book_editors enable row level security;
alter table public.book_edits enable row level security;
revoke all on public.book_editors, public.book_edits from anon, authenticated;
grant select on public.book_editors, public.book_edits to authenticated;
grant insert (path, tag, line_hint, kind, before_md, after_md, note) on public.book_edits to authenticated;
grant update (kind, after_md, note, status, updated_at) on public.book_edits to authenticated;
create policy book_editors_self on public.book_editors for select to authenticated using (user_id = (select auth.uid()));
create policy book_edits_read on public.book_edits for select to authenticated using (exists (select 1 from public.book_editors b where b.user_id = (select auth.uid())));
create policy book_edits_add on public.book_edits for insert to authenticated with check (user_id = (select auth.uid()) and exists (select 1 from public.book_editors b where b.user_id = (select auth.uid())));
create policy book_edits_change on public.book_edits for update to authenticated
  using (status in ('pending', 'held') and exists (select 1 from public.book_editors b where b.user_id = (select auth.uid())))
  with check (status in ('pending', 'withdrawn') and exists (select 1 from public.book_editors b where b.user_id = (select auth.uid())));
-- 편집자 등록은 관리자만: insert into public.book_editors(user_id) select id from auth.users where email = '...';
