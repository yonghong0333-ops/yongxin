-- 首頁可編輯內容（後台「前台編輯區」）：所有人可讀，只有管理員能寫。is_admin() 定義在 punch.sql
create table if not exists public.site_content (
  id int primary key default 1 check (id = 1),
  data jsonb not null default '{}'::jsonb check (pg_column_size(data) < 100000),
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

-- 最新消息圖片：公開讀取，只有管理員能上傳
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('site-images','site-images',true,3145728,array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;
drop policy if exists site_images_admin_insert on storage.objects;
create policy site_images_admin_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'site-images' and public.is_admin());
drop policy if exists site_images_admin_select on storage.objects;
create policy site_images_admin_select on storage.objects for select to authenticated
  using (bucket_id = 'site-images' and public.is_admin());
