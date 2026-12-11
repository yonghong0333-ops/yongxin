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
  kind       text not null,   -- in 上班 / out 下班 / urgent 臨時有事外出 / urgent_back 臨時有事回來 / meal 吃飯外出 / meal_back 吃飯回來
  punched_at timestamptz not null default now(),
  lat        double precision not null,
  lng        double precision not null,
  accuracy_m int not null,
  distance_m int not null,
  ip         text not null
);
alter table public.punches drop constraint if exists punches_kind_check;
alter table public.punches add constraint punches_kind_check check (kind in ('in','out','urgent','urgent_back','meal','meal_back'));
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
  me public.punch_employees; s public.punch_settings; net text; dist double precision; r public.punches; last_kind text;
begin
  select * into me from public.punch_employees
    where email = lower(auth.jwt() ->> 'email') and active and role <> 'pending'
    for update;   -- 避免連點兩下寫入兩筆
  if not found then raise exception '你不在員工名單內'; end if;
  if p_kind is null or p_kind not in ('in','out','urgent','urgent_back','meal','meal_back') then raise exception '打卡類型不正確'; end if;
  if (now() at time zone 'Asia/Taipei')::time not between '08:30' and '23:00' then
    raise exception '打卡時間是 08:30 到 23:00';
  end if;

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

  -- 依今天最後一筆打卡決定能打什麼：外出了才能回來，上班了才能下班
  select p.kind into last_kind from public.punches p
    where p.email = me.email
      and (p.punched_at at time zone 'Asia/Taipei')::date = (now() at time zone 'Asia/Taipei')::date
    order by p.punched_at desc limit 1;
  if last_kind = 'urgent' and p_kind <> 'urgent_back' then
    raise exception '目前臨時有事外出中，請先按「臨時有事（回來）」';
  elsif last_kind = 'meal' and p_kind <> 'meal_back' then
    raise exception '目前吃飯外出中，請先按「吃飯（回來）」';
  elsif (last_kind is null or last_kind = 'out') and p_kind <> 'in' then
    raise exception '請先打上班卡';
  elsif last_kind in ('in','urgent_back','meal_back') and p_kind not in ('out','urgent','meal') then
    raise exception '已經在上班中了';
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

-- ---------- 請假、公休、曠職 ----------
create or replace function public.taipei_now() returns timestamp
language sql stable set search_path = '' as $$ select now() at time zone 'Asia/Taipei' $$;

-- 曠職從通過審核（或重新啟用）的隔天開始算
alter table public.punch_employees add column if not exists joined_on date not null
  default ((now() at time zone 'Asia/Taipei')::date);

create or replace function public.punch_mark_joined() returns trigger
language plpgsql set search_path = '' as $$
begin
  if (old.role = 'pending' and new.role <> 'pending') or (not old.active and new.active) then
    new.joined_on := public.taipei_now()::date;
  end if;
  return new;
end $$;
drop trigger if exists punch_joined on public.punch_employees;
create trigger punch_joined before update on public.punch_employees
  for each row execute function public.punch_mark_joined();

-- 週日固定公休；國定假日、店休登記在這裡
create table if not exists public.punch_holidays (
  day  date primary key,
  note text not null default ''
);

create table if not exists public.leave_requests (
  id          bigint generated always as identity primary key,
  email       text not null,
  name        text not null,
  type        text not null check (type in ('公假','臨時有事','事假','病假','喪假')),
  start_date  date not null,
  end_date    date not null check (end_date >= start_date),
  note        text not null default '',
  status      text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at  timestamptz not null default now(),
  reviewed_by text,
  reviewed_at timestamptz
);

alter table public.punch_holidays enable row level security;
alter table public.leave_requests enable row level security;

drop policy if exists holidays_read on public.punch_holidays;
create policy holidays_read on public.punch_holidays for select to authenticated using (public.is_staff());
drop policy if exists holidays_admin on public.punch_holidays;
create policy holidays_admin on public.punch_holidays
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists leave_read on public.leave_requests;
create policy leave_read on public.leave_requests for select to authenticated
  using (public.is_admin() or email = lower(auth.jwt() ->> 'email'));
-- 自己的申請在審核前可以取消
drop policy if exists leave_cancel on public.leave_requests;
create policy leave_cancel on public.leave_requests for delete to authenticated
  using (status = 'pending' and email = lower(auth.jwt() ->> 'email'));

revoke all on public.punch_holidays, public.leave_requests from anon, authenticated;
grant select, insert, update, delete on public.punch_holidays to authenticated;
grant select, delete on public.leave_requests to authenticated;

create or replace function public.request_leave(p_type text, p_from date, p_to date, p_note text)
returns void language plpgsql security definer set search_path = '' as $$
declare me public.punch_employees; today date := public.taipei_now()::date;
begin
  select * into me from public.punch_employees
    where email = lower(auth.jwt() ->> 'email') and active and role <> 'pending' for update;
  if not found then raise exception '你不在員工名單內'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception '請假日期不正確'; end if;
  if p_from < today - 30 or p_to > today + 180 or p_to - p_from > 30 then
    raise exception '只能申請 30 天前到半年內，每次最多 31 天';
  end if;
  if exists (select 1 from public.leave_requests where email = me.email and status <> 'rejected'
             and start_date <= p_to and end_date >= p_from) then
    raise exception '這段日期已經請過假了';
  end if;
  insert into public.leave_requests (email, name, type, start_date, end_date, note)
  values (me.email, me.name, p_type, p_from, p_to, left(coalesce(p_note, ''), 200));
end $$;

create or replace function public.review_leave(p_id bigint, p_approve boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '只有管理員能審核'; end if;
  update public.leave_requests
    set status = case when p_approve then 'approved' else 'rejected' end,
        reviewed_by = lower(auth.jwt() ->> 'email'), reviewed_at = now()
    where id = p_id and status = 'pending';
  if not found then raise exception '這筆申請已經處理過或已取消'; end if;
end $$;

-- 出勤：回傳請假日與曠職日（員工只看得到自己的）
-- 曠職 = 非週日、非公休、整天沒打卡、沒有通過的請假；當天要過 23:00 才算
create or replace function public.attendance(p_from date, p_to date)
returns table (email text, name text, day date, status text)
language sql stable security definer set search_path = '' as $$
  select e.email, e.name, d.day, coalesce(l.type, u.type, '曠職')
  from public.punch_employees e
  cross join lateral (select g::date as day
                      from generate_series(p_from, least(p_to, p_from + 62), interval '1 day') g) d
  left join lateral (select r.type from public.leave_requests r
                     where r.email = e.email and r.status = 'approved'
                       and d.day between r.start_date and r.end_date limit 1) l on true
  left join lateral (select '臨時有事'::text as type from public.punches p
                     where p.email = e.email and p.kind = 'urgent'
                       and (p.punched_at at time zone 'Asia/Taipei')::date = d.day limit 1) u on true
  where e.active and e.role <> 'pending'
    and (public.is_admin() or e.email = lower(auth.jwt() ->> 'email'))
    and extract(isodow from d.day) <> 7
    and not exists (select 1 from public.punch_holidays h where h.day = d.day)
    and (l.type is not null or u.type is not null or (
          d.day > e.joined_on
          and (d.day < public.taipei_now()::date
               or (d.day = public.taipei_now()::date and public.taipei_now()::time >= '23:00'))
          and not exists (select 1 from public.punches p where p.email = e.email
                          and (p.punched_at at time zone 'Asia/Taipei')::date = d.day)))
  order by e.name, d.day
$$;

-- ---------- 現在能不能打卡（網頁用來自動跳出打卡畫面） ----------
create or replace function public.punch_ready(p_lat double precision, p_lng double precision, p_accuracy double precision)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((
    select public.taipei_now()::time between '08:30' and '23:00'
       and public.client_network() = any (s.networks)
       and p_accuracy between 0 and 200
       and 2 * 6371000 * asin(least(1, sqrt(
             power(sin(radians(p_lat - s.lat) / 2), 2) +
             cos(radians(s.lat)) * cos(radians(p_lat)) * power(sin(radians(p_lng - s.lng) / 2), 2)))) <= s.radius_m
    from public.punch_settings s where s.id = 1
      and exists (select 1 from public.punch_employees e
                  where e.email = lower(auth.jwt() ->> 'email') and e.active and e.role <> 'pending')
  ), false)
$$;

revoke execute on function public.request_leave(text, date, date, text), public.review_leave(bigint, boolean),
  public.attendance(date, date), public.punch_ready(double precision, double precision, double precision) from public, anon;
grant execute on function public.request_leave(text, date, date, text), public.review_leave(bigint, boolean),
  public.attendance(date, date), public.punch_ready(double precision, double precision, double precision) to authenticated;

-- ---------- 管理員代員工請假 ----------
-- 代請的假直接通過；created_by 記錄是誰代請的，方便日後查
alter table public.leave_requests add column if not exists created_by text;

create or replace function public.admin_add_leave(p_email text, p_type text, p_from date, p_to date, p_note text)
returns void language plpgsql security definer set search_path = '' as $$
declare emp public.punch_employees; today date := public.taipei_now()::date; admin_mail text := lower(auth.jwt() ->> 'email');
begin
  if not public.is_admin() then raise exception '只有管理員能代請假'; end if;
  select * into emp from public.punch_employees
    where email = lower(p_email) and active and role <> 'pending';
  if not found then raise exception '找不到這位員工'; end if;
  if p_type is null or p_type not in ('公假','臨時有事','事假','病假','喪假') then raise exception '假別不正確'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception '請假日期不正確'; end if;
  if p_from < today - 90 or p_to > today + 180 or p_to - p_from > 30 then
    raise exception '只能代請 90 天前到半年內，每次最多 31 天';
  end if;
  if exists (select 1 from public.leave_requests where email = emp.email and status <> 'rejected'
             and start_date <= p_to and end_date >= p_from) then
    raise exception '這位員工這段日期已經有請假了';
  end if;
  insert into public.leave_requests (email, name, type, start_date, end_date, note, status, reviewed_by, reviewed_at, created_by)
  values (emp.email, emp.name, p_type, p_from, p_to, left(coalesce(p_note, ''), 200),
          'approved', admin_mail, now(), admin_mail);
end $$;

-- 撤銷已通過的請假（管理員）
create or replace function public.admin_remove_leave(p_id bigint)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '只有管理員能撤銷請假'; end if;
  delete from public.leave_requests where id = p_id;
  if not found then raise exception '找不到這筆請假'; end if;
end $$;

revoke execute on function public.admin_add_leave(text, text, date, date, text),
  public.admin_remove_leave(bigint) from public, anon;
grant execute on function public.admin_add_leave(text, text, date, date, text),
  public.admin_remove_leave(bigint) to authenticated;

-- ---------- 改員工名字：舊的打卡與請假紀錄跟著改 ----------
create or replace function public.punch_rename_sync() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.name is distinct from old.name then
    update public.punches        set name = new.name where email = new.email;
    update public.leave_requests set name = new.name where email = new.email;
  end if;
  return new;
end $$;
drop trigger if exists punch_rename on public.punch_employees;
create trigger punch_rename after update of name on public.punch_employees
  for each row execute function public.punch_rename_sync();

-- ---------- 年度出勤統計與薪資確認單 ----------
-- 員工的「薪資單姓名」，由管理員自行填寫（跟 Google 顯示名稱分開）
alter table public.punch_employees add column if not exists full_name text not null default '';

create or replace function public.admin_set_full_name(p_email text, p_name text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '只有管理員能填寫'; end if;
  update public.punch_employees set full_name = left(coalesce(trim(p_name), ''), 60) where email = lower(p_email);
  if not found then raise exception '找不到這位員工'; end if;
end $$;

-- 區間出勤統計（月或年）：應出勤 = 非週日、非公休日；實際出勤 = 有打卡的日數
drop function if exists public.attendance_summary(date, date);
create or replace function public.attendance_summary(p_from date, p_to date)
returns table (email text, name text, full_name text, required_days int, present_days int,
               gong int, urgent int, personal int, sick int, funeral int)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '只有管理員能查看'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 370 then
    raise exception '日期範圍不正確';
  end if;
  return query
  with days as (
    select g::date as day from generate_series(p_from, p_to, interval '1 day') g
    where extract(isodow from g) <> 7 and not exists (select 1 from public.punch_holidays h where h.day = g::date)
  ),
  emps as (select e.* from public.punch_employees e where e.active and e.role <> 'pending'),
  lv as (
    select e.email, r.type, count(*)::int as n
    from emps e join public.leave_requests r on r.email = e.email and r.status = 'approved'
    join days d on d.day between r.start_date and r.end_date
    group by e.email, r.type
  ),
  pres as (
    select e.email, count(distinct (p.punched_at at time zone 'Asia/Taipei')::date)::int as n
    from emps e join public.punches p on p.email = e.email
    where (p.punched_at at time zone 'Asia/Taipei')::date between p_from and p_to
    group by e.email
  )
  select e.email, e.name, e.full_name, (select count(*)::int from days),
         coalesce(pr.n, 0),
         coalesce((select n from lv where lv.email = e.email and lv.type = '公假'), 0),
         coalesce((select n from lv where lv.email = e.email and lv.type = '臨時有事'), 0),
         coalesce((select n from lv where lv.email = e.email and lv.type = '事假'), 0),
         coalesce((select n from lv where lv.email = e.email and lv.type = '病假'), 0),
         coalesce((select n from lv where lv.email = e.email and lv.type = '喪假'), 0)
  from emps e left join pres pr on pr.email = e.email
  order by e.name;
end $$;

revoke execute on function public.admin_set_full_name(text, text), public.attendance_summary(date, date) from public, anon;
grant execute on function public.admin_set_full_name(text, text), public.attendance_summary(date, date) to authenticated;

-- ---------- 請假時段 ----------
-- start_time 空白 = 整天；end_time 空白 = 到結束
alter table public.leave_requests add column if not exists start_time time;
alter table public.leave_requests add column if not exists end_time time;

drop function if exists public.request_leave(text, date, date, text);
create or replace function public.request_leave(p_type text, p_from date, p_to date, p_note text,
  p_start time default null, p_end time default null)
returns void language plpgsql security definer set search_path = '' as $$
declare me public.punch_employees; today date := public.taipei_now()::date;
begin
  select * into me from public.punch_employees
    where email = lower(auth.jwt() ->> 'email') and active and role <> 'pending' for update;
  if not found then raise exception '你不在員工名單內'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception '請假日期不正確'; end if;
  if (p_start is null and p_end is not null) or (p_from = p_to and p_end is not null and p_end <= p_start) then
    raise exception '結束時間要晚於開始時間';
  end if;
  if p_from < today - 30 or p_to > today + 180 or p_to - p_from > 30 then
    raise exception '只能申請 30 天前到半年內，每次最多 31 天';
  end if;
  if exists (select 1 from public.leave_requests where email = me.email and status <> 'rejected'
             and start_date <= p_to and end_date >= p_from) then
    raise exception '這段日期已經請過假了';
  end if;
  insert into public.leave_requests (email, name, type, start_date, end_date, start_time, end_time, note)
  values (me.email, me.name, p_type, p_from, p_to, p_start, p_end, left(coalesce(p_note, ''), 200));
end $$;
revoke execute on function public.request_leave(text, date, date, text, time, time) from public, anon;
grant execute on function public.request_leave(text, date, date, text, time, time) to authenticated;

-- ---------- 管理員不用打卡，不列入曠職與出勤統計 ----------
create or replace function public.attendance(p_from date, p_to date)
returns table (email text, name text, day date, status text)
language sql stable security definer set search_path = '' as $$
  select e.email, e.name, d.day, coalesce(l.type, u.type, '曠職')
  from public.punch_employees e
  cross join lateral (select g::date as day
                      from generate_series(p_from, least(p_to, p_from + 62), interval '1 day') g) d
  left join lateral (select r.type from public.leave_requests r
                     where r.email = e.email and r.status = 'approved'
                       and d.day between r.start_date and r.end_date limit 1) l on true
  left join lateral (select '臨時有事'::text as type from public.punches p
                     where p.email = e.email and p.kind = 'urgent'
                       and (p.punched_at at time zone 'Asia/Taipei')::date = d.day limit 1) u on true
  where e.active and e.role = 'tech' and e.email not in ('yonghong0333@gmail.com','r81882@gmail.com')
    and (public.is_admin() or e.email = lower(auth.jwt() ->> 'email'))
    and extract(isodow from d.day) <> 7
    and not exists (select 1 from public.punch_holidays h where h.day = d.day)
    and (l.type is not null or u.type is not null or (
          d.day > e.joined_on
          and (d.day < public.taipei_now()::date
               or (d.day = public.taipei_now()::date and public.taipei_now()::time >= '23:00'))
          and not exists (select 1 from public.punches p where p.email = e.email
                          and (p.punched_at at time zone 'Asia/Taipei')::date = d.day)))
  order by e.name, d.day
$$;

create or replace function public.attendance_summary(p_from date, p_to date)
returns table (email text, name text, full_name text, required_days int, present_days int,
               gong int, urgent int, personal int, sick int, funeral int)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '只有管理員能查看'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 370 then
    raise exception '日期範圍不正確';
  end if;
  return query
  with days as (
    select g::date as day from generate_series(p_from, p_to, interval '1 day') g
    where extract(isodow from g) <> 7 and not exists (select 1 from public.punch_holidays h where h.day = g::date)
  ),
  emps as (select e.* from public.punch_employees e where e.active and e.role = 'tech' and e.email not in ('yonghong0333@gmail.com','r81882@gmail.com')),
  lv as (
    select e.email, r.type, count(*)::int as n
    from emps e join public.leave_requests r on r.email = e.email and r.status = 'approved'
    join days d on d.day between r.start_date and r.end_date
    group by e.email, r.type
  ),
  pres as (
    select e.email, count(distinct (p.punched_at at time zone 'Asia/Taipei')::date)::int as n
    from emps e join public.punches p on p.email = e.email
    where (p.punched_at at time zone 'Asia/Taipei')::date between p_from and p_to
    group by e.email
  )
  select e.email, e.name, e.full_name, (select count(*)::int from days),
         coalesce(pr.n, 0),
         coalesce((select n from lv where lv.email = e.email and lv.type = '公假'), 0),
         coalesce((select n from lv where lv.email = e.email and lv.type = '臨時有事'), 0),
         coalesce((select n from lv where lv.email = e.email and lv.type = '事假'), 0),
         coalesce((select n from lv where lv.email = e.email and lv.type = '病假'), 0),
         coalesce((select n from lv where lv.email = e.email and lv.type = '喪假'), 0)
  from emps e left join pres pr on pr.email = e.email
  order by e.name;
end $$;
