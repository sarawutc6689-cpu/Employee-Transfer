-- ============================================================
-- SCHEMA: ระบบโอนย้ายพนักงาน (migrated from Google Apps Script)
-- รันไฟล์นี้ก่อน ใน Supabase SQL Editor
-- ============================================================

-- ---------- employees ----------
-- ห้ามให้ frontend เขียนคอลัมน์ department (ต้นทาง) โดยตรง
-- (นี่คือบั๊กเดิมที่ Fix-employees-data.txt พยายามแก้ — ในสคีมาใหม่เราจะบล็อกไว้ที่ระดับ DB เลย)
create table if not exists employees (
  emp_code    text primary key,
  emp_name    text not null default '',
  section     text not null default '',
  department  text not null default '',   -- แผนกต้นทาง (ห้ามถูกเขียนทับโดยระบบโอนย้าย)
  position    text not null default '',
  end_dept    text not null default '',   -- แผนกปลายทางปัจจุบัน (อัปเดตได้ตอนโอนย้าย/คืน)
  end_units   text not null default '',   -- หน่วยงานผู้อนุมัติ
  updated_at  timestamptz not null default now()
);

-- ---------- departments (dropdown ต้นทาง) ----------
create table if not exists departments (
  id   serial primary key,
  name text not null,
  code text default ''
);

-- ---------- units (dropdown หน่วยงาน/PD1) ----------
-- หมายเหตุ: ใช้ชื่อคอลัมน์ unitsname/unitscode (ไม่ใช่ name/code) เพื่อให้ตรงกับ
-- หัวคอลัมน์ในไฟล์ units.csv ต้นฉบับ (unitsname, unitscode)
create table if not exists units (
  id         serial primary key,
  unitsname  text not null,
  unitscode  text default ''
);

-- ---------- transfers (คำขอโอนย้าย) ----------
-- id ทำหน้าที่แทน "rowId" เดิมที่อ้างอิงเลขแถวใน Google Sheet
create table if not exists transfers (
  id                 serial primary key,
  emp_code           text not null references employees(emp_code),
  src_dept           text not null default '',
  dest_dept          text not null default '',
  start_date         date not null,
  end_date           date not null,
  status             text not null default 'รอดำเนินการ', -- รอดำเนินการ / ตกลง / ปฏิเสธ / คืนแล้ว
  unit               text not null default '',
  approved_at        timestamptz,
  remark             text not null default '',
  actual_return_date date,
  return_remark      text not null default '',
  return_status      text not null default '',            -- '' / pending / returned
  type               text not null default 'transfer',     -- transfer / return
  created_at         timestamptz not null default now()
);

create index if not exists idx_transfers_emp_code on transfers(emp_code);
create index if not exists idx_transfers_status on transfers(status);
create index if not exists idx_transfers_dates on transfers(start_date, end_date);

-- ---------- logs ----------
create table if not exists logs (
  id         serial primary key,
  created_at timestamptz not null default now(),
  emp_code   text not null default '',
  emp_name   text not null default '',
  action     text not null default '',
  detail     text not null default ''
);

-- ============================================================
-- VIEWS (แทนฟังก์ชันอ่านข้อมูลแบบซับซ้อนของเดิม)
-- ============================================================

-- แทน getTransferList() / getTransferListFromCentral()
create or replace view v_transfer_list as
select
  t.id                as row_id,
  t.id                as seq,
  t.emp_code          as code,
  coalesce(nullif(e.emp_name, ''), t.emp_code) as name,
  t.src_dept,
  t.dest_dept         as dept,
  t.start_date,
  t.end_date,
  t.actual_return_date,
  t.status            as answer,
  t.unit               as approved_by,
  t.approved_at,
  t.remark,
  t.return_remark,
  t.return_status,
  t.type
from transfers t
left join employees e on e.emp_code = t.emp_code
order by t.id desc;

-- แทน getTodayOTList()
create or replace view v_today_transfers as
select *
from v_transfer_list
where answer not in ('ปฏิเสธ', 'คืนแล้ว')
  and current_date between start_date and end_date;

-- ============================================================
-- ROW LEVEL SECURITY
-- อ่านได้แบบ public (ไม่มี auth ในเวอร์ชันนี้ตามที่ตกลงกัน)
-- เขียนได้เฉพาะผ่าน RPC functions (security definer) ใน 02_functions.sql เท่านั้น
-- ============================================================
alter table employees enable row level security;
alter table departments enable row level security;
alter table units enable row level security;
alter table transfers enable row level security;
alter table logs enable row level security;

create policy "public read employees" on employees for select using (true);
create policy "public read departments" on departments for select using (true);
create policy "public read units" on units for select using (true);
create policy "public read transfers" on transfers for select using (true);
create policy "public read logs" on logs for select using (true);

-- หมายเหตุ: ไม่มี policy insert/update/delete ให้ role anon/authenticated
-- ดังนั้นการเขียนข้อมูลทั้งหมดต้องผ่านฟังก์ชันใน 02_functions.sql (SECURITY DEFINER) เท่านั้น
-- ป้องกันไม่ให้ frontend ยิง insert/update ตรงเข้าตาราง (ปลอดภัยกว่าเดิมที่พึ่ง PIN ฝั่ง client อย่างเดียว)
