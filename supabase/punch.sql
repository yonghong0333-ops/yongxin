-- 永鑫車業 打卡系統
-- 到 Supabase → SQL Editor 整份貼上執行一次（重複執行也沒問題）

-- ---------- 人員名單與角色 ----------
-- role：pending 待審核 / tech 技師 / admin 管理員
create table if not exists public.punch_employees (
  email      text primary key check (email = lower(email)),
  name       text not null,
  active     boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.punch_employees add column if not exists role text not null default 'tech'
  check (role in ('pending','tech','admin'));

-- 審核者：只有這個帳號能審核、改角色（要換請同步改 index.html 的 OWNER）
create or replace function public.is_owner() returns boolean
language sql stable set search_path = '' as $$
  select coalesce(lower(auth.jwt() ->> 'email') = 'yonghong0333@gmail.com', false)
$$;

-- 管理員：固定的兩個帳號，加上審核者指定為「管理員」的人
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_owner()
    or coalesce(lower(auth.jwt() ->> 'email') = 'r81882@gmail.com', false)
    or exists (select 1 from public.punch_employees e
               where e.email = lower(auth.jwt() ->> 'email') and e.role = 'admin' and e.active)
$$;

-- ---------- 新車記錄的權限 ----------
-- 技師：查看、新增、修改；刪除只有管理員。待審核、停用、未登入的人完全看不到
create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_admin()
    or exists (select 1 from public.punch_employees e
               where e.email = lower(auth.jwt() ->> 'email') and e.role = 'tech' and e.active)
$$;

alter table public.vehicle_records enable row level security;
drop policy if exists vehicle_admin_allow on public.vehicle_records;
drop policy if exists vehicle_admin_only on public.vehicle_records;
drop policy if exists vehicle_staff_allow on public.vehicle_records;
create policy vehicle_staff_allow on public.vehicle_records
  for all to authenticated using (public.is_staff()) with check (public.is_staff());
drop policy if exists vehicle_staff_only on public.vehicle_records;
create policy vehicle_staff_only on public.vehicle_records as restrictive
  for all to anon, authenticated using (public.is_staff()) with check (public.is_staff());
drop policy if exists vehicle_delete_admin on public.vehicle_records;
create policy vehicle_delete_admin on public.vehicle_records as restrictive
  for delete to anon, authenticated using (public.is_admin());

-- ---------- 資料表 ----------
create table if not exists public.punch_settings (
  id       int primary key default 1 check (id = 1),
  lat      double precision,
  lng      double precision,
  radius_m int not null default 150 check (radius_m between 30 and 2000),
  networks text[] not null default '{}'
);
insert into public.punch_settings (id) values (1) on conflict do nothing;

create table if not exists public.punches (
  id         bigint generated always as identity primary key,
  email      text not null,
  name       text not null,
  kind       text not null check (kind in ('in','out')),
  punched_at timestamptz not null default now(),
  lat        double precision not null,
  lng        double precision not null,
  accuracy_m int not null,
  distance_m int not null,
  ip         text not null
);
create index if not exists punches_time_idx  on public.punches (punched_at desc);
create index if not exists punches_email_idx on public.punches (email, punched_at desc);

alter table public.punch_employees enable row level security;
alter table public.punch_settings  enable row level security;
alter table public.punches         enable row level security;

drop policy if exists emp_admin on public.punch_employees;
create policy emp_admin on public.punch_employees
  for select to authenticated using (public.is_admin());
drop policy if exists emp_owner on public.punch_employees;
create policy emp_owner on public.punch_employees
  for all to authenticated using (public.is_owner()) with check (public.is_owner());

drop policy if exists settings_admin on public.punch_settings;
create policy settings_admin on public.punch_settings
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- 打卡紀錄：只能讀（自己的，或管理者讀全部）；寫入一律走 clock_punch()
drop policy if exists punches_read on public.punches;
create policy punches_read on public.punches
  for select to authenticated
  using (public.is_admin() or email = lower(auth.jwt() ->> 'email'));

grant select, insert, update, delete on public.punch_employees, public.punch_settings to authenticated;
revoke all on public.punches from anon, authenticated;
grant select on public.punches to authenticated;

-- ---------- 目前連線的網路 ----------
-- IPv4 取單一位址；IPv6 取 /64（同一個 WiFi 下每支手機位址不同，但前 64 位元相同）
create or replace function public.client_network() returns text
language plpgsql stable set search_path = '' as $$
declare h json; raw text; a inet;
begin
  h := nullif(current_setting('request.headers', true), '')::json;
  raw := coalesce(h ->> 'cf-connecting-ip', trim(split_part(h ->> 'x-forwarded-for', ',', 1)));
  if raw is null or raw = '' then return null; end if;
  a := raw::inet;
  if family(a) = 6 then return network(set_masklen(a, 64))::text; end if;
  return host(a);
end $$;

-- ---------- 我是誰 ----------
create or replace function public.punch_me() returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'is_admin', public.is_admin(),
    'role',   (select e.role from public.punch_employees e where e.email = lower(auth.jwt() ->> 'email')),
    'active', (select e.active from public.punch_employees e where e.email = lower(auth.jwt() ->> 'email')),
    'name', (select e.name from public.punch_employees e
             where e.email = lower(auth.jwt() ->> 'email') and e.active and e.role <> 'pending'))
$$;

-- ---------- 不認識的帳號登入：自動送出審核申請 ----------
create or replace function public.request_access() returns json
language plpgsql security definer set search_path = '' as $$
declare mail text := lower(auth.jwt() ->> 'email');
begin
  if mail is not null and not public.is_admin() then
    insert into public.punch_employees (email, name, role)
    values (mail, left(coalesce(nullif(auth.jwt() -> 'user_metadata' ->> 'full_name', ''), mail), 60), 'pending')
    on conflict (email) do nothing;
  end if;
  return public.punch_me();
end $$;

-- ---------- 打卡（GPS 與店內網路都符合才寫入） ----------
create or replace function public.clock_punch(p_kind text, p_lat double precision, p_lng double precision, p_accuracy double precision)
returns public.punches
language plpgsql security definer set search_path = '' as $$
declare
  me public.punch_employees; s public.punch_settings; net text; dist double precision; r public.punches;
begin
  select * into me from public.punch_employees
    where email = lower(auth.jwt() ->> 'email') and active and role <> 'pending'
    for update;   -- 避免連點兩下寫入兩筆
  if not found then raise exception '你不在員工名單內'; end if;
  if p_kind is null or p_kind not in ('in','out') then raise exception '打卡類型不正確'; end if;

  select * into s from public.punch_settings where id = 1;
  if s.lat is null or s.lng is null or cardinality(s.networks) = 0 then
    raise exception '管理者還沒設定店面位置與網路';
  end if;

  net := public.client_network();
  if net is null or not (net = any (s.networks)) then
    raise exception '請連上店內 WiFi 再打卡';
  end if;

  if p_lat is null or p_lng is null or p_accuracy is null
     or not (p_lat between -90 and 90) or not (p_lng between -180 and 180) or not (p_accuracy between 0 and 200) then
    raise exception '定位不夠準確，請開啟精確位置後再試一次';
  end if;
  dist := 2 * 6371000 * asin(least(1, sqrt(
            power(sin(radians(p_lat - s.lat) / 2), 2) +
            cos(radians(s.lat)) * cos(radians(p_lat)) * power(sin(radians(p_lng - s.lng) / 2), 2))));
  if dist > s.radius_m then
    raise exception '距離店面約 % 公尺，超出可打卡範圍', round(dist);
  end if;

  if exists (select 1 from public.punches
             where email = me.email and kind = p_kind and punched_at > now() - interval '1 minute') then
    raise exception '剛剛已經打過卡了';
  end if;

  insert into public.punches (email, name, kind, lat, lng, accuracy_m, distance_m, ip)
  values (me.email, me.name, p_kind, p_lat, p_lng, round(p_accuracy), round(dist), net)
  returning * into r;
  return r;
end $$;

revoke execute on function public.request_access() from public, anon;
grant execute on function public.request_access() to authenticated;
revoke execute on function public.punch_me(), public.client_network(),
  public.clock_punch(text, double precision, double precision, double precision) from public, anon;
grant execute on function public.punch_me(), public.client_network(),
  public.clock_punch(text, double precision, double precision, double precision) to authenticated;
