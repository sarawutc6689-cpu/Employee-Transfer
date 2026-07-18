-- ============================================================
-- ตัวอย่างการใส่ข้อมูลเริ่มต้น / วิธีย้ายข้อมูลจาก Google Sheet เดิม
-- ============================================================

-- วิธีย้ายข้อมูลจริงจาก Google Sheet (แนะนำ — เร็วและชัวร์กว่าพิมพ์เอง):
--   1. เปิด Google Sheet เดิม (CENTRAL_SHEET_ID) → File > Download > Comma-separated values (.csv)
--      ทำทีละชีต: employees, departments, units
--   2. ไปที่ Supabase Dashboard > Table Editor > เลือกตาราง (employees/departments/units)
--      > Insert > Import data from CSV > อัปโหลดไฟล์ แล้ว map คอลัมน์ให้ตรงกับ schema ใน 01_schema.sql
--      (employees ต้อง map: A→emp_code, B→emp_name, C→section, D→department, E→position, F→end_dept, G→end_units)
--   3. ชีต transfers และ logs แนะนำให้ "เริ่มต้นใหม่เป็นค่าว่าง" ในระบบใหม่ (ประวัติเก่าจะยังอยู่ใน Google Sheet
--      เดิมเป็น archive ได้) เพราะโครงสร้างคอลัมน์เปลี่ยนจาก sheet-row เป็น serial id
--      ถ้าจำเป็นต้องย้ายประวัติเก่าจริง ๆ บอกมาได้ ผมช่วยเขียนสคริปต์แปลงคอลัมน์ให้อีกทีนึง

-- ตัวอย่างข้อมูลตั้งต้นแบบพิมพ์มือ (ลบ/แก้ให้ตรงของจริงก่อนใช้งาน):

insert into departments (name, code) values
  ('แผนกบัญชี', 'ACC'),
  ('แผนกจัดซื้อ', 'PUR'),
  ('แผนกคลังสินค้า', 'WH')
on conflict do nothing;

insert into units (unitsname, unitscode) values
  ('หน่วยงาน PD1', 'PD1'),
  ('หน่วยงาน PD2', 'PD2')
on conflict do nothing;

insert into employees (emp_code, emp_name, section, department, position) values
  ('EMP001', 'สมชาย ใจดี', 'ส่วนที่ 1', 'แผนกบัญชี', 'เจ้าหน้าที่'),
  ('EMP002', 'สมหญิง รักงาน', 'ส่วนที่ 2', 'แผนกจัดซื้อ', 'เจ้าหน้าที่อาวุโส')
on conflict (emp_code) do nothing;
