-- 永鑫車業 打卡系統
-- 到 Supabase → SQL Editor 整份貼上執行一次（重複執行也沒問題）
-- 打卡採「兩段式時段」：每筆 punch_sessions 有 clock_in / clock_out，一天可以有多筆，不綁定固定時間、不判定遲到早退曠職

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
  select coalesce(lower(auth.jwt() ->> 'email') in ('yonghong0333@gmail.com','r81882@gmail.com'), false)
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
alter table public.punch_settings add column if not exists off_days int[] not null default '{0}';  -- 每週固定公休（0 週日 … 6 週六）
insert into public.punch_settings (id) values (1) on conflict do nothing;

-- 舊版單筆打卡（已停用，只保留歷史紀錄；資料已轉進 punch_sessions）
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

-- 舊打卡紀錄：只能讀（自己的，或管理者讀全部），不再寫入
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


-- =====================================================================
-- 兩段式打卡時段
-- =====================================================================
create table if not exists public.punch_sessions (
  id             bigint generated always as identity primary key,
  email          text not null,
  name           text not null,
  clock_in       timestamptz not null default now(),
  clock_out      timestamptz,
  in_distance_m  int,  in_ip  text,          -- 管理員補登的時段沒有距離與 IP
  out_distance_m int,  out_ip text,
  edited_by      text, edited_at timestamptz, -- 管理員最後修改的人與時間
  check (clock_out is null or clock_out > clock_in)
);
create index if not exists punch_sessions_time_idx  on public.punch_sessions (clock_in desc);
create index if not exists punch_sessions_email_idx on public.punch_sessions (email, clock_in desc);
alter table public.punch_sessions enable row level security;
drop policy if exists sessions_read on public.punch_sessions;
create policy sessions_read on public.punch_sessions for select to authenticated
  using (public.is_admin() or email = lower(auth.jwt() ->> 'email'));
revoke all on public.punch_sessions from anon, authenticated;
grant select on public.punch_sessions to authenticated;     -- 寫入一律走下面的函式

create or replace function public.taipei_now() returns timestamp
language sql stable set search_path = '' as $$ select now() at time zone 'Asia/Taipei' $$;

-- 打卡：店內 WiFi（固定 IP）與 GPS 都符合才寫入。
-- 依「今天最新一筆」決定：沒有紀錄或已下班 → 新增一筆上班；上班中 → 寫入下班。
-- 任何一次打卡後 60 秒內不能再打（防連點）。
create or replace function public.clock_toggle(p_lat double precision, p_lng double precision, p_accuracy double precision)
returns public.punch_sessions
language plpgsql security definer set search_path = '' as $$
declare
  me public.punch_employees; s public.punch_settings; net text; dist double precision;
  cur public.punch_sessions; r public.punch_sessions; lastat timestamptz;
  today date := (now() at time zone 'Asia/Taipei')::date;
begin
  select * into me from public.punch_employees
    where email = lower(auth.jwt() ->> 'email') and active and role <> 'pending'
    for update;
  if not found then raise exception '你不在員工名單內'; end if;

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

  select max(greatest(x.clock_in, coalesce(x.clock_out, x.clock_in))) into lastat
    from public.punch_sessions x where x.email = me.email;
  if lastat is not null and lastat > now() - interval '60 seconds' then
    raise exception '剛剛已經打過卡了，請 % 秒後再試', ceil(extract(epoch from (lastat + interval '60 seconds' - now())));
  end if;

  select * into cur from public.punch_sessions x
    where x.email = me.email and (x.clock_in at time zone 'Asia/Taipei')::date = today
    order by x.clock_in desc limit 1;
  if found and cur.clock_out is null then
    update public.punch_sessions set clock_out = now(), out_distance_m = round(dist), out_ip = net
      where id = cur.id returning * into r;
  else
    insert into public.punch_sessions (email, name, in_distance_m, in_ip)
      values (me.email, me.name, round(dist), net) returning * into r;
  end if;
  return r;
end $$;

-- 現在能不能打卡（網頁用來決定按鈕能不能按、自動跳出打卡畫面）；不限時段
create or replace function public.punch_ready(p_lat double precision, p_lng double precision, p_accuracy double precision)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((
    select public.client_network() = any (s.networks)
       and p_accuracy between 0 and 200
       and 2 * 6371000 * asin(least(1, sqrt(
             power(sin(radians(p_lat - s.lat) / 2), 2) +
             cos(radians(s.lat)) * cos(radians(p_lat)) * power(sin(radians(p_lng - s.lng) / 2), 2)))) <= s.radius_m
    from public.punch_settings s where s.id = 1
      and exists (select 1 from public.punch_employees e
                  where e.email = lower(auth.jwt() ->> 'email') and e.active and e.role <> 'pending')
  ), false)
$$;

-- 管理員補卡／修改：p_id 為 null 是新增一筆，否則修改那一筆；下班可留空（上班中）
create or replace function public.admin_save_session(p_id bigint, p_email text, p_in timestamptz, p_out timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare emp public.punch_employees; old public.punch_sessions; mail text;
begin
  if not public.is_admin() then raise exception '只有管理員能補卡或修改'; end if;
  if p_in is null then raise exception '請填上班時間'; end if;
  if p_out is not null and p_out <= p_in then raise exception '下班時間要晚於上班時間'; end if;
  if p_in > now() + interval '5 minutes' or (p_out is not null and p_out > now() + interval '5 minutes') then
    raise exception '時間不能晚於現在';
  end if;
  if p_id is not null then
    select * into old from public.punch_sessions where id = p_id for update;
    if not found then raise exception '找不到這筆打卡'; end if;
    mail := old.email;
  else
    mail := lower(p_email);
  end if;
  select * into emp from public.punch_employees where email = mail;
  if not found then raise exception '找不到這位員工'; end if;
  if exists (select 1 from public.punch_sessions s
             where s.email = mail and (p_id is null or s.id <> p_id)
               and s.clock_in < coalesce(p_out, p_in + interval '1 second')
               and coalesce(s.clock_out, 'infinity'::timestamptz) > p_in) then
    raise exception '這段時間和另一筆打卡重疊了';
  end if;
  if p_id is null then
    insert into public.punch_sessions (email, name, clock_in, clock_out, edited_by, edited_at)
    values (mail, emp.name, p_in, p_out, lower(auth.jwt() ->> 'email'), now());
  else
    update public.punch_sessions set clock_in = p_in, clock_out = p_out,
      edited_by = lower(auth.jwt() ->> 'email'), edited_at = now() where id = p_id;
  end if;
end $$;

create or replace function public.admin_delete_session(p_id bigint)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '只有管理員能刪除'; end if;
  delete from public.punch_sessions where id = p_id;
  if not found then raise exception '找不到這筆打卡'; end if;
end $$;

revoke execute on function public.clock_toggle(double precision, double precision, double precision),
  public.punch_ready(double precision, double precision, double precision),
  public.admin_save_session(bigint, text, timestamptz, timestamptz), public.admin_delete_session(bigint) from public, anon;
grant execute on function public.clock_toggle(double precision, double precision, double precision),
  public.punch_ready(double precision, double precision, double precision),
  public.admin_save_session(bigint, text, timestamptz, timestamptz), public.admin_delete_session(bigint) to authenticated;

-- =====================================================================
-- 請假：全天（1 天）／上午、下午（0.5 天）；待審核或已通過的日期不能重複申請
-- =====================================================================
create table if not exists public.leave_requests (
  id          bigint generated always as identity primary key,
  email       text not null,
  name        text not null,
  type        text not null,
  start_date  date not null,
  end_date    date not null check (end_date >= start_date),
  note        text not null default '',
  status      text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at  timestamptz not null default now(),
  reviewed_by text,
  reviewed_at timestamptz
);
alter table public.leave_requests add column if not exists created_by text;          -- 管理員代請的人
alter table public.leave_requests add column if not exists start_time time;           -- 舊版時段請假（已不使用）
alter table public.leave_requests add column if not exists end_time time;
alter table public.leave_requests add column if not exists day_part text not null default 'full';
alter table public.leave_requests add column if not exists reject_reason text;
alter table public.leave_requests drop constraint if exists leave_day_part_check;
alter table public.leave_requests add constraint leave_day_part_check check (day_part in ('full','am','pm'));
alter table public.leave_requests drop constraint if exists leave_requests_type_check;
alter table public.leave_requests add constraint leave_requests_type_check check (type in ('公假','事假','病假','喪假'));

alter table public.leave_requests enable row level security;
drop policy if exists leave_read on public.leave_requests;
create policy leave_read on public.leave_requests for select to authenticated
  using (public.is_admin() or email = lower(auth.jwt() ->> 'email'));
-- 自己的申請在審核前可以取消
drop policy if exists leave_cancel on public.leave_requests;
create policy leave_cancel on public.leave_requests for delete to authenticated
  using (status = 'pending' and email = lower(auth.jwt() ->> 'email'));
revoke all on public.leave_requests from anon, authenticated;
grant select, delete on public.leave_requests to authenticated;

drop function if exists public.request_leave(text, date, date, text);
drop function if exists public.request_leave(text, date, date, text, time, time);
create or replace function public.request_leave(p_type text, p_from date, p_to date, p_note text,
  p_start time default null, p_end time default null, p_part text default 'full')
returns void language plpgsql security definer set search_path = '' as $$
declare me public.punch_employees; today date := public.taipei_now()::date;
begin
  select * into me from public.punch_employees
    where email = lower(auth.jwt() ->> 'email') and active and role <> 'pending' for update;
  if not found then raise exception '你不在員工名單內'; end if;
  if p_type is null or p_type not in ('公假','事假','病假','喪假') then raise exception '假別不正確'; end if;
  if p_part is null or p_part not in ('full','am','pm') then raise exception '請假時段不正確'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception '請假日期不正確'; end if;
  if p_part <> 'full' and p_from <> p_to then raise exception '上午或下午請假只能選同一天'; end if;
  if p_from < today - 30 or p_to > today + 180 or p_to - p_from > 30 then
    raise exception '只能申請 30 天前到半年內，每次最多 31 天';
  end if;
  -- 未通過的不算，可以重新申請
  if exists (select 1 from public.leave_requests where email = me.email and status in ('pending','approved')
             and start_date <= p_to and end_date >= p_from) then
    raise exception '這段日期已經有請假（待審核或已通過），不能重複申請';
  end if;
  insert into public.leave_requests (email, name, type, start_date, end_date, day_part, note)
  values (me.email, me.name, p_type, p_from, p_to, p_part, left(coalesce(p_note, ''), 200));
end $$;

drop function if exists public.review_leave(bigint, boolean);
create or replace function public.review_leave(p_id bigint, p_approve boolean, p_reason text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '只有管理員能審核'; end if;
  update public.leave_requests
    set status = case when p_approve then 'approved' else 'rejected' end,
        reject_reason = case when p_approve then null else nullif(left(trim(coalesce(p_reason, '')), 200), '') end,
        reviewed_by = lower(auth.jwt() ->> 'email'), reviewed_at = now()
    where id = p_id and status = 'pending';
  if not found then raise exception '這筆申請已經處理過或已取消'; end if;
end $$;

-- 管理員代員工請假：直接通過
drop function if exists public.admin_add_leave(text, text, date, date, text);
create or replace function public.admin_add_leave(p_email text, p_type text, p_from date, p_to date, p_note text, p_part text default 'full')
returns void language plpgsql security definer set search_path = '' as $$
declare emp public.punch_employees; today date := public.taipei_now()::date; admin_mail text := lower(auth.jwt() ->> 'email');
begin
  if not public.is_admin() then raise exception '只有管理員能代請假'; end if;
  select * into emp from public.punch_employees
    where email = lower(p_email) and active and role <> 'pending';
  if not found then raise exception '找不到這位員工'; end if;
  if p_type is null or p_type not in ('公假','事假','病假','喪假') then raise exception '假別不正確'; end if;
  if p_part is null or p_part not in ('full','am','pm') then raise exception '請假時段不正確'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception '請假日期不正確'; end if;
  if p_part <> 'full' and p_from <> p_to then raise exception '上午或下午請假只能選同一天'; end if;
  if p_from < today - 90 or p_to > today + 180 or p_to - p_from > 30 then
    raise exception '只能代請 90 天前到半年內，每次最多 31 天';
  end if;
  if exists (select 1 from public.leave_requests where email = emp.email and status in ('pending','approved')
             and start_date <= p_to and end_date >= p_from) then
    raise exception '這位員工這段日期已經有請假了';
  end if;
  insert into public.leave_requests (email, name, type, start_date, end_date, day_part, note, status, reviewed_by, reviewed_at, created_by)
  values (emp.email, emp.name, p_type, p_from, p_to, p_part, left(coalesce(p_note, ''), 200),
          'approved', admin_mail, now(), admin_mail);
end $$;

-- 撤銷請假（管理員）
create or replace function public.admin_remove_leave(p_id bigint)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '只有管理員能撤銷請假'; end if;
  delete from public.leave_requests where id = p_id;
  if not found then raise exception '找不到這筆請假'; end if;
end $$;

revoke execute on function public.request_leave(text, date, date, text, time, time, text), public.review_leave(bigint, boolean, text),
  public.admin_add_leave(text, text, date, date, text, text), public.admin_remove_leave(bigint) from public, anon;
grant execute on function public.request_leave(text, date, date, text, time, time, text), public.review_leave(bigint, boolean, text),
  public.admin_add_leave(text, text, date, date, text, text), public.admin_remove_leave(bigint) to authenticated;

-- =====================================================================
-- 出勤統計：出勤天數（有打卡的不重複日數）、總工時（成對時段加總）、請假天數（已通過，公休日不計）
-- 管理員看全部技師；技師只看得到自己
-- =====================================================================
alter table public.punch_employees add column if not exists full_name text not null default '';   -- 薪資單姓名

create or replace function public.admin_set_full_name(p_email text, p_name text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '只有管理員能填寫'; end if;
  update public.punch_employees set full_name = left(coalesce(trim(p_name), ''), 60) where email = lower(p_email);
  if not found then raise exception '找不到這位員工'; end if;
end $$;

create or replace function public.attendance_stats(p_from date, p_to date)
returns table (email text, name text, full_name text, present_days int, work_minutes int,
               leave_days numeric, gong numeric, personal numeric, sick numeric, funeral numeric)
language plpgsql stable security definer set search_path = '' as $$
declare off int[] := coalesce((select s.off_days from public.punch_settings s where s.id = 1), '{0}');
begin
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 370 then
    raise exception '日期範圍不正確';
  end if;
  return query
  with emps as (
    select e.* from public.punch_employees e
    where e.active and e.role = 'tech' and e.email not in ('yonghong0333@gmail.com','r81882@gmail.com')
      and (public.is_admin() or e.email = lower(auth.jwt() ->> 'email'))
  ),
  ses as (
    select s.email, (s.clock_in at time zone 'Asia/Taipei')::date as d, s.clock_in, s.clock_out
    from public.punch_sessions s join emps e on e.email = s.email
    where (s.clock_in at time zone 'Asia/Taipei')::date between p_from and p_to
  ),
  pres as (
    select s.email, count(distinct s.d)::int as n,
           coalesce(sum(extract(epoch from (s.clock_out - s.clock_in)) / 60) filter (where s.clock_out is not null), 0)::int as m
    from ses s group by s.email
  ),
  lv as (
    select r.email, r.type,
           sum((select count(*) from generate_series(greatest(r.start_date, p_from)::timestamp, least(r.end_date, p_to)::timestamp, interval '1 day') g
                where not (extract(dow from g)::int = any (off))
                  and not exists (select 1 from public.punch_holidays h where h.day = g::date))
               * case when r.day_part = 'full' then 1 else 0.5 end)::numeric as n
    from public.leave_requests r join emps e on e.email = r.email
    where r.status = 'approved' and r.start_date <= p_to and r.end_date >= p_from
    group by r.email, r.type
  )
  select e.email, e.name, e.full_name, coalesce(p.n, 0), coalesce(p.m, 0),
         coalesce((select sum(l.n) from lv l where l.email = e.email), 0),
         coalesce((select l.n from lv l where l.email = e.email and l.type = '公假'), 0),
         coalesce((select l.n from lv l where l.email = e.email and l.type = '事假'), 0),
         coalesce((select l.n from lv l where l.email = e.email and l.type = '病假'), 0),
         coalesce((select l.n from lv l where l.email = e.email and l.type = '喪假'), 0)
  from emps e left join pres p on p.email = e.email
  order by e.name;
end $$;

revoke execute on function public.admin_set_full_name(text, text), public.attendance_stats(date, date) from public, anon;
grant execute on function public.admin_set_full_name(text, text), public.attendance_stats(date, date) to authenticated;

-- ---------- 改員工名字：舊的打卡與請假紀錄跟著改 ----------
create or replace function public.punch_rename_sync() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.name is distinct from old.name then
    update public.punches        set name = new.name where email = new.email;
    update public.punch_sessions set name = new.name where email = new.email;
    update public.leave_requests set name = new.name where email = new.email;
  end if;
  return new;
end $$;
drop trigger if exists punch_rename on public.punch_employees;
create trigger punch_rename after update of name on public.punch_employees
  for each row execute function public.punch_rename_sync();

-- =====================================================================
-- 移除舊功能：單筆打卡、遲到／早退／曠職判定
-- =====================================================================
drop function if exists public.clock_punch(text, double precision, double precision, double precision);
drop function if exists public.attendance(date, date);
drop function if exists public.attendance_summary(date, date);
drop trigger  if exists punch_joined on public.punch_employees;
drop function if exists public.punch_mark_joined();

-- =====================================================================
-- 公休日：每週固定公休（punch_settings.off_days，預設週日）＋ 特別公休日（國定假日、店休）
-- =====================================================================
create table if not exists public.punch_holidays (
  day  date primary key,
  note text not null default ''
);
alter table public.punch_holidays enable row level security;
drop policy if exists holidays_read on public.punch_holidays;
create policy holidays_read on public.punch_holidays for select to authenticated using (true);
drop policy if exists holidays_admin on public.punch_holidays;
create policy holidays_admin on public.punch_holidays for all to authenticated using (public.is_admin()) with check (public.is_admin());
revoke all on public.punch_holidays from anon, authenticated;
grant select, insert, update, delete on public.punch_holidays to authenticated;

-- 所有員工都能讀公休日（punch_settings 只有管理員能讀）
create or replace function public.punch_calendar() returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'off', coalesce((select s.off_days from public.punch_settings s where s.id = 1), '{0}'),
    'holidays', coalesce((select json_agg(json_build_object('day', h.day, 'note', h.note) order by h.day) from public.punch_holidays h), '[]'::json))
$$;
revoke execute on function public.punch_calendar() from public, anon;
grant execute on function public.punch_calendar() to authenticated;

-- =====================================================================
-- 從備份檔還原出勤資料（管理員）：相同編號／帳號的資料以備份為準，不會刪除目前多出來的資料
-- =====================================================================
create or replace function public.admin_restore_attendance(p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare n_emp int := 0; n_ses int := 0; n_lv int := 0; n_hol int := 0; st jsonb;
begin
  if not public.is_admin() then raise exception '只有管理員能還原'; end if;

  insert into public.punch_employees (email, name, active, created_at, role, joined_on, full_name)
  select lower(e.email), e.name, coalesce(e.active, true), coalesce(e.created_at, now()), coalesce(e.role, 'tech'),
         coalesce(e.joined_on, (now() at time zone 'Asia/Taipei')::date), coalesce(e.full_name, '')
  from jsonb_populate_recordset(null::public.punch_employees, coalesce(p->'punch_employees', '[]'::jsonb)) e
  where e.email is not null and e.name is not null
  on conflict (email) do update set name = excluded.name, active = excluded.active, role = excluded.role,
    joined_on = excluded.joined_on, full_name = excluded.full_name;
  get diagnostics n_emp = row_count;

  insert into public.punch_sessions (id, email, name, clock_in, clock_out, in_distance_m, in_ip, out_distance_m, out_ip, edited_by, edited_at)
  overriding system value
  select s.id, s.email, s.name, s.clock_in, s.clock_out, s.in_distance_m, s.in_ip, s.out_distance_m, s.out_ip, s.edited_by, s.edited_at
  from jsonb_populate_recordset(null::public.punch_sessions, coalesce(p->'punch_sessions', '[]'::jsonb)) s
  where s.id is not null and s.email is not null and s.clock_in is not null
  on conflict (id) do update set email = excluded.email, name = excluded.name, clock_in = excluded.clock_in, clock_out = excluded.clock_out,
    in_distance_m = excluded.in_distance_m, in_ip = excluded.in_ip, out_distance_m = excluded.out_distance_m, out_ip = excluded.out_ip,
    edited_by = excluded.edited_by, edited_at = excluded.edited_at;
  get diagnostics n_ses = row_count;
  perform setval(pg_get_serial_sequence('public.punch_sessions', 'id'), greatest((select max(id) from public.punch_sessions), 1));

  insert into public.leave_requests (id, email, name, type, start_date, end_date, note, status, created_at, reviewed_by, reviewed_at, created_by, start_time, end_time, day_part, reject_reason)
  overriding system value
  select l.id, l.email, l.name, l.type, l.start_date, l.end_date, coalesce(l.note, ''), coalesce(l.status, 'pending'), coalesce(l.created_at, now()),
         l.reviewed_by, l.reviewed_at, l.created_by, l.start_time, l.end_time, coalesce(l.day_part, 'full'), l.reject_reason
  from jsonb_populate_recordset(null::public.leave_requests, coalesce(p->'leave_requests', '[]'::jsonb)) l
  where l.id is not null and l.email is not null
  on conflict (id) do update set email = excluded.email, name = excluded.name, type = excluded.type, start_date = excluded.start_date,
    end_date = excluded.end_date, note = excluded.note, status = excluded.status, reviewed_by = excluded.reviewed_by,
    reviewed_at = excluded.reviewed_at, created_by = excluded.created_by, day_part = excluded.day_part, reject_reason = excluded.reject_reason;
  get diagnostics n_lv = row_count;
  perform setval(pg_get_serial_sequence('public.leave_requests', 'id'), greatest((select max(id) from public.leave_requests), 1));

  insert into public.punch_holidays (day, note)
  select h.day, coalesce(h.note, '') from jsonb_populate_recordset(null::public.punch_holidays, coalesce(p->'punch_holidays', '[]'::jsonb)) h
  where h.day is not null
  on conflict (day) do update set note = excluded.note;
  get diagnostics n_hol = row_count;

  st := p->'punch_settings'->0;
  if st is not null then
    update public.punch_settings s set
      lat = (st->>'lat')::double precision, lng = (st->>'lng')::double precision,
      radius_m = coalesce((st->>'radius_m')::int, s.radius_m),
      networks = coalesce(array(select jsonb_array_elements_text(st->'networks')), s.networks),
      off_days = coalesce(array(select (jsonb_array_elements_text(st->'off_days'))::int), s.off_days)
    where s.id = 1;
  end if;

  return jsonb_build_object('employees', n_emp, 'sessions', n_ses, 'leaves', n_lv, 'holidays', n_hol);
end $$;
revoke execute on function public.admin_restore_attendance(jsonb) from public, anon;
grant execute on function public.admin_restore_attendance(jsonb) to authenticated;
