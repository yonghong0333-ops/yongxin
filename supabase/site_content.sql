-- 首頁可編輯內容（後台「前台編輯區」）：所有人可讀，只有管理員能寫。is_admin() 定義在 punch.sql
create table if not exists public.site_content (
  id int primary key default 1 check (id = 1),
  data jsonb not null default '{}'::jsonb check (pg_column_size(data) < 20000),
  updated_at timestamptz not null default now()
);
alter table public.site_content enable row level security;
revoke all on public.site_content from anon, authenticated;
grant select on public.site_content to anon, authenticated;
grant insert, update on public.site_content to authenticated;
drop policy if exists site_content_read on public.site_content;
create policy site_content_read on public.site_content for select to anon, authenticated using (true);
drop policy if exists site_content_insert on public.site_content;
create policy site_content_insert on public.site_content for insert to authenticated with check (public.is_admin());
drop policy if exists site_content_update on public.site_content;
create policy site_content_update on public.site_content for update to authenticated using (public.is_admin()) with check (public.is_admin());
