-- 新車記錄資料表（vehicle_records）。重建 Supabase 專案時：先執行這份，再執行 punch.sql，
-- 然後在網站上用「還原備份」把備份檔的資料匯回來。
-- 注意：is_admin()、is_staff() 兩個函式定義在 punch.sql，兩份都跑完權限規則才會生效（先後順序不拘，重複執行也沒問題）。
create table if not exists public.vehicle_records (
  id               uuid primary key default gen_random_uuid(),
  created_at       timestamptz default now(),
  record_date      date not null,
  owner_name       text not null,
  birth_date       date not null,
  national_id      text not null,
  phone            text,
  addr_city        text, addr_district text, addr_village text, addr_street text, addr_section text,
  addr_lane        text, addr_alley text, addr_number text, addr_floor text, addr_room text,
  brand            text not null,
  plate_number     text,
  vin              text,
  engine_number    text,
  issue_date       date,
  displacement     integer,
  subsidy_amount   integer default 0,
  dealer           text,
  has_old_car      boolean default false,
  remarks          text,
  old_car_scrapped boolean not null default false
);
create index if not exists idx_vehicle_plate on public.vehicle_records (plate_number);
create index if not exists idx_vehicle_owner on public.vehicle_records (owner_name);
create index if not exists idx_vehicle_vin   on public.vehicle_records (vin);

alter table public.vehicle_records enable row level security;
drop policy if exists "Allow public insert" on public.vehicle_records;
create policy "Allow public insert" on public.vehicle_records for insert to anon, authenticated with check (true);
drop policy if exists "Allowed admins full access" on public.vehicle_records;
create policy "Allowed admins full access" on public.vehicle_records for all to authenticated
  using (lower(coalesce(auth.jwt() ->> 'email', '')) = any (array['yonghong0333@gmail.com', 'r81882@gmail.com']))
  with check (lower(coalesce(auth.jwt() ->> 'email', '')) = any (array['yonghong0333@gmail.com', 'r81882@gmail.com']));
drop policy if exists vehicle_delete_admin on public.vehicle_records;
create policy vehicle_delete_admin on public.vehicle_records for delete to anon, authenticated using (public.is_admin());
drop policy if exists vehicle_staff_allow on public.vehicle_records;
create policy vehicle_staff_allow on public.vehicle_records for all to authenticated using (public.is_staff()) with check (public.is_staff());
drop policy if exists vehicle_staff_only on public.vehicle_records;
create policy vehicle_staff_only on public.vehicle_records for all to anon, authenticated using (public.is_staff()) with check (public.is_staff());
