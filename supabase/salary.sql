-- 永鑫車業 每月薪資確認單（管理員填寫 → 送給技師 → 技師手機簽名 → 管理員與技師都保留）
-- 到 Supabase → SQL Editor 整份貼上執行一次（要先執行過 punch.sql；重複執行也沒問題）
--
-- 狀態：draft 草稿（只有管理員看得到）／ sent 已送出等簽名 ／ signed 已簽名（內容鎖定）
-- 寫入一律走下面的函式，前端不能直接改資料表，所以簽名後的內容沒辦法被偷改。

create table if not exists public.salary_statements (
  id         bigint generated always as identity primary key,
  email      text not null check (email = lower(email)),
  period     text not null check (period ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'),   -- 發薪月份 yyyy-mm
  data       jsonb not null default '{}'::jsonb,                            -- 薪資單內容（姓名、各項金額與備註、出勤天數…）
  status     text not null default 'draft' check (status in ('draft','sent','signed')),
  sent_at    timestamptz,
  signed_at  timestamptz,
  signature  text,                                                          -- 簽名圖片（PNG data URL）
  updated_by text,
  updated_at timestamptz not null default now(),
  unique (email, period)
);
create index if not exists salary_statements_period_idx on public.salary_statements (period);

alter table public.salary_statements enable row level security;
drop policy if exists salary_read on public.salary_statements;
-- 管理員看全部；技師只看得到自己「已送出／已簽名」的，草稿看不到
create policy salary_read on public.salary_statements for select to authenticated
  using (public.is_admin() or (email = lower(auth.jwt() ->> 'email') and status <> 'draft'));
revoke all on public.salary_statements from anon, authenticated;
grant select on public.salary_statements to authenticated;

-- 管理員：儲存草稿或送出（p_send = true 就是送給技師確認）。已簽名的不能改，要先「撤回」。
create or replace function public.admin_save_salary(p_email text, p_period text, p_data jsonb, p_send boolean default false)
returns public.salary_statements
language plpgsql security definer set search_path = '' as $$
declare mail text := lower(p_email); cur public.salary_statements; r public.salary_statements;
begin
  if not public.is_admin() then raise exception '只有管理員能製作薪資單'; end if;
  if not exists (select 1 from public.punch_employees e where e.email = mail and e.role <> 'pending') then
    raise exception '找不到這位員工';
  end if;
  select * into cur from public.salary_statements where email = mail and period = p_period for update;
  if found and cur.status = 'signed' then raise exception '員工已簽名，內容已鎖定；要修改請先按「撤回重簽」'; end if;
  insert into public.salary_statements (email, period, data, status, sent_at, updated_by, updated_at)
  values (mail, p_period, coalesce(p_data, '{}'::jsonb), case when p_send then 'sent' else 'draft' end,
          case when p_send then now() end, lower(auth.jwt() ->> 'email'), now())
  on conflict (email, period) do update
    set data = excluded.data, status = excluded.status,
        sent_at = case when excluded.status = 'sent' then now() else null end,
        updated_by = excluded.updated_by, updated_at = now()
  returning * into r;
  return r;
end $$;

-- 管理員：撤回（已送出或已簽名 → 回到草稿，簽名清掉，要重新送出、重新簽）
create or replace function public.admin_reopen_salary(p_id bigint)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '只有管理員能撤回薪資單'; end if;
  update public.salary_statements
    set status = 'draft', signature = null, signed_at = null, sent_at = null,
        updated_by = lower(auth.jwt() ->> 'email'), updated_at = now()
    where id = p_id;
end $$;

-- 管理員：刪除（已簽名的不能直接刪，要先撤回）
create or replace function public.admin_delete_salary(p_id bigint)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception '只有管理員能刪除薪資單'; end if;
  if exists (select 1 from public.salary_statements where id = p_id and status = 'signed') then
    raise exception '已簽名的薪資單不能直接刪除，請先撤回';
  end if;
  delete from public.salary_statements where id = p_id;
end $$;

-- 技師：簽名送回。只能簽自己的、狀態是「已送出」的那一張；簽名必須是 PNG 圖片
create or replace function public.sign_salary(p_id bigint, p_signature text)
returns public.salary_statements
language plpgsql security definer set search_path = '' as $$
declare r public.salary_statements;
begin
  if p_signature is null or p_signature not like 'data:image/png;base64,%' or length(p_signature) > 400000 then
    raise exception '簽名資料不正確，請重簽一次';
  end if;
  update public.salary_statements
    set status = 'signed', signature = p_signature, signed_at = now(), updated_at = now(),
        updated_by = lower(auth.jwt() ->> 'email')
    where id = p_id and email = lower(auth.jwt() ->> 'email') and status = 'sent'
    returning * into r;
  if not found then raise exception '這張薪資單現在不能簽名（可能已簽過，或管理員已撤回）'; end if;
  return r;
end $$;

-- 從備份檔還原薪資單（管理員）
create or replace function public.admin_restore_salary(p jsonb)
returns int language plpgsql security definer set search_path = '' as $$
declare n int := 0;
begin
  if not public.is_admin() then raise exception '只有管理員能還原'; end if;
  insert into public.salary_statements (id, email, period, data, status, sent_at, signed_at, signature, updated_by, updated_at)
  overriding system value
  select s.id, lower(s.email), s.period, coalesce(s.data, '{}'::jsonb), coalesce(s.status, 'draft'),
         s.sent_at, s.signed_at, s.signature, s.updated_by, coalesce(s.updated_at, now())
  from jsonb_populate_recordset(null::public.salary_statements, coalesce(p, '[]'::jsonb)) s
  where s.id is not null and s.email is not null and s.period is not null
  on conflict (id) do update set email = excluded.email, period = excluded.period, data = excluded.data,
    status = excluded.status, sent_at = excluded.sent_at, signed_at = excluded.signed_at,
    signature = excluded.signature, updated_by = excluded.updated_by, updated_at = excluded.updated_at;
  get diagnostics n = row_count;
  perform setval(pg_get_serial_sequence('public.salary_statements', 'id'), greatest((select max(id) from public.salary_statements), 1));
  return n;
end $$;

revoke execute on function public.admin_save_salary(text, text, jsonb, boolean), public.admin_reopen_salary(bigint),
  public.admin_delete_salary(bigint), public.sign_salary(bigint, text), public.admin_restore_salary(jsonb) from public, anon;
grant execute on function public.admin_save_salary(text, text, jsonb, boolean), public.admin_reopen_salary(bigint),
  public.admin_delete_salary(bigint), public.sign_salary(bigint, text), public.admin_restore_salary(jsonb) to authenticated;
