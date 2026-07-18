-- ============================================================
-- FUNCTIONS: business logic (แทนฟังก์ชันใน code.gs ทั้งหมด)
-- รันไฟล์นี้หลังจาก 01_schema.sql
-- ทุกฟังก์ชันเป็น SECURITY DEFINER เพื่อให้เขียนตารางได้
-- แม้ RLS จะปิดการเขียนตรงจาก client ไว้
-- ============================================================

-- ค่าคงที่: PIN สำหรับลบรายการ (ของเดิม hardcode ไว้ใน code.gs เป็น '1234')
-- ⚠️ คำเตือน: นี่คือความปลอดภัยแบบเดียวกับระบบเดิม (อ่อนแอ) แนะนำให้ปรับเป็น
-- Supabase Auth + role-based policy ในอนาคตแทนการเช็ค PIN แบบ plaintext
create or replace function _check_delete_pin(p_pin text)
returns boolean
language sql
immutable
as $$
  select p_pin = '1234';
$$;

-- ------------------------------------------------------------
-- addLog() — internal helper
-- ------------------------------------------------------------
create or replace function _add_log(p_emp_code text, p_emp_name text, p_action text, p_detail text)
returns void
language plpgsql
security definer
as $$
begin
  insert into logs(emp_code, emp_name, action, detail)
  values (coalesce(p_emp_code, ''), coalesce(p_emp_name, ''), coalesce(p_action, ''), coalesce(p_detail, ''));
end;
$$;

-- ------------------------------------------------------------
-- getBusyEmpCodes() — internal helper: หาคนที่มีการโอนย้ายซ้อนช่วงวันที่
-- ------------------------------------------------------------
create or replace function _busy_emp_codes(p_start date, p_end date)
returns table(emp_code text)
language sql
stable
as $$
  select distinct t.emp_code
  from transfers t
  where t.status not in ('ปฏิเสธ', 'คืนแล้ว')
    and p_start <= t.end_date
    and p_end >= t.start_date;
$$;

-- ------------------------------------------------------------
-- 1) get_employees_by_dept() — แทน getEmployeesByDept()
-- ------------------------------------------------------------
create or replace function get_employees_by_dept(p_dept text, p_start date default null, p_end date default null)
returns setof employees
language sql
stable
as $$
  select e.*
  from employees e
  where lower(trim(e.department)) = lower(trim(p_dept))
    and e.emp_code <> ''
    and (
      p_start is null or p_end is null
      or e.emp_code not in (select emp_code from _busy_emp_codes(p_start, p_end))
    )
  order by e.emp_name;
$$;

-- ------------------------------------------------------------
-- 2) submit_ot() — แทน submitOT()
-- p_employees: jsonb array เช่น [{"code":"001","name":"..","department":".."}, ...]
-- ------------------------------------------------------------
create or replace function submit_ot(
  p_employees  jsonb,
  p_start_date date,
  p_end_date   date,
  p_dept_name  text,
  p_remark     text default ''
)
returns jsonb
language plpgsql
security definer
as $$
declare
  emp          jsonb;
  v_code       text;
  v_name       text;
  v_src_dept   text;
  v_saved_count int := 0;
  v_saved_codes text[] := '{}';
begin
  if p_employees is null or jsonb_array_length(p_employees) = 0 then
    return jsonb_build_object('success', false, 'message', 'กรุณาเลือกพนักงานอย่างน้อย 1 คน');
  end if;

  for emp in select * from jsonb_array_elements(p_employees)
  loop
    v_code     := trim(emp->>'code');
    v_name     := trim(coalesce(emp->>'name', ''));
    v_src_dept := trim(coalesce(emp->>'department', ''));

    insert into transfers (emp_code, src_dept, dest_dept, start_date, end_date, status, remark, type)
    values (v_code, v_src_dept, p_dept_name, p_start_date, p_end_date, 'รอดำเนินการ', coalesce(p_remark, ''), 'transfer');

    -- เขียน end_dept (แผนกปลายทาง) ลง employees เหมือนเดิม (ไม่แตะ department/ต้นทาง)
    update employees set end_dept = p_dept_name, updated_at = now() where emp_code = v_code;

    perform _add_log(v_code, v_name, 'บันทึกการโอนย้าย → ' || p_dept_name, coalesce(p_remark, ''));

    v_saved_count := v_saved_count + 1;
    v_saved_codes := array_append(v_saved_codes, v_code);
  end loop;

  return jsonb_build_object(
    'success', true,
    'message', 'บันทึกสำเร็จ ' || v_saved_count || ' รายการ',
    'count', v_saved_count,
    'codes', to_jsonb(v_saved_codes)
  );
end;
$$;

-- ------------------------------------------------------------
-- 3) update_ot_record() — แทน updateOTRecord()
-- ------------------------------------------------------------
create or replace function update_ot_record(
  p_row_id     int,
  p_dept_name  text,
  p_start_date date,
  p_end_date   date,
  p_remark     text default ''
)
returns jsonb
language plpgsql
security definer
as $$
declare
  v_emp_code text;
  v_ts       text := to_char(now(), 'DD/MM/YYYY HH24:MI');
begin
  select emp_code into v_emp_code from transfers where id = p_row_id;
  if v_emp_code is null then
    return jsonb_build_object('success', false, 'message', 'ไม่พบรายการ');
  end if;

  update transfers
  set dest_dept  = p_dept_name,
      start_date = p_start_date,
      end_date   = p_end_date,
      remark     = case when trim(remark) = '' then '[' || v_ts || '] แก้ไข: ' || coalesce(p_remark, '')
                        else remark || E'\n[' || v_ts || '] แก้ไข: ' || coalesce(p_remark, '') end
  where id = p_row_id;

  update employees set end_dept = p_dept_name, updated_at = now() where emp_code = v_emp_code;

  return jsonb_build_object('success', true, 'message', 'แก้ไขสำเร็จ');
end;
$$;

-- ------------------------------------------------------------
-- 4) delete_transfer() — แทน deleteRow() / deleteOTRecord()
-- ฝั่ง Sender เรียกโดยส่ง p_pin = '1234' อัตโนมัติ (เหมือนโค้ดเดิม)
-- ฝั่ง Receiver ให้ผู้ใช้กรอก PIN เอง
-- ------------------------------------------------------------
create or replace function delete_transfer(p_row_id int, p_pin text)
returns jsonb
language plpgsql
security definer
as $$
declare
  v_emp_code text;
begin
  if not _check_delete_pin(p_pin) then
    return jsonb_build_object('success', false, 'message', 'รหัสยืนยันไม่ถูกต้อง');
  end if;

  select emp_code into v_emp_code from transfers where id = p_row_id;
  if v_emp_code is null then
    return jsonb_build_object('success', false, 'message', 'ไม่พบรายการ');
  end if;

  delete from transfers where id = p_row_id;

  perform _add_log(v_emp_code, (select emp_name from employees where emp_code = v_emp_code), 'ลบรายการโอนย้าย', '');

  return jsonb_build_object('success', true, 'message', 'ลบรายการสำเร็จ');
end;
$$;

-- ------------------------------------------------------------
-- 5) set_answer() — แทน setAnswer() (อนุมัติ/ปฏิเสธเดี่ยว)
-- ------------------------------------------------------------
create or replace function set_answer(p_row_id int, p_answer text, p_remark text default '', p_unit text default '')
returns jsonb
language plpgsql
security definer
as $$
declare
  v_current_status text;
  v_emp_code text;
  v_dest_dept text;
  v_ts text := to_char(now(), 'DD/MM/YYYY HH24:MI');
begin
  select status, emp_code, dest_dept into v_current_status, v_emp_code, v_dest_dept
  from transfers where id = p_row_id;

  if v_emp_code is null then
    return jsonb_build_object('success', false, 'message', 'ไม่พบรายการ');
  end if;

  if v_current_status in ('ตกลง', 'ปฏิเสธ', 'คืนแล้ว') then
    return jsonb_build_object('success', false, 'message', 'รายการนี้ถูกดำเนินการแล้ว');
  end if;

  update transfers
  set status = p_answer,
      unit = coalesce(p_unit, ''),
      approved_at = now(),
      remark = case when p_remark is null or p_remark = '' then remark
                    when trim(remark) = '' then '[' || v_ts || '] ' || p_remark
                    else remark || E'\n[' || v_ts || '] ' || p_remark end
  where id = p_row_id;

  if p_answer = 'ตกลง' then
    update employees set end_units = coalesce(p_unit, ''), updated_at = now() where emp_code = v_emp_code;
  end if;

  perform _add_log(v_emp_code, (select emp_name from employees where emp_code = v_emp_code),
                    p_answer || ' การโอนย้าย → ' || coalesce(v_dest_dept, ''), coalesce(p_remark, ''));

  return jsonb_build_object('success', true, 'message', 'บันทึก "' || p_answer || '" สำเร็จ');
end;
$$;

-- ------------------------------------------------------------
-- 6) set_answer_batch() — แทน setAnswerBatch() (อนุมัติหลายคนพร้อมกัน)
-- ------------------------------------------------------------
create or replace function set_answer_batch(p_row_ids int[], p_unit text default '')
returns jsonb
language plpgsql
security definer
as $$
declare
  v_row_id int;
  v_current_status text;
  v_emp_code text;
  v_dest_dept text;
  v_success_count int := 0;
  v_errors text[] := '{}';
  v_ts text := to_char(now(), 'DD/MM/YYYY HH24:MI');
begin
  if p_row_ids is null or array_length(p_row_ids, 1) is null then
    return jsonb_build_object('success', false, 'message', 'กรุณาเลือกพนักงานอย่างน้อย 1 คน');
  end if;

  foreach v_row_id in array p_row_ids
  loop
    select status, emp_code, dest_dept into v_current_status, v_emp_code, v_dest_dept
    from transfers where id = v_row_id;

    if v_emp_code is null then
      v_errors := array_append(v_errors, 'ไม่พบรายการ id ' || v_row_id);
      continue;
    end if;

    if v_current_status in ('ตกลง', 'ปฏิเสธ', 'คืนแล้ว') then
      v_errors := array_append(v_errors, 'แถว ' || v_row_id || ' ถูกดำเนินการแล้ว');
      continue;
    end if;

    update transfers
    set status = 'ตกลง',
        unit = coalesce(p_unit, ''),
        approved_at = now(),
        remark = case when trim(remark) = '' then '[' || v_ts || '] อนุมัติโดยหน่วยงาน: ' || coalesce(p_unit, '')
                      else remark || E'\n[' || v_ts || '] อนุมัติโดยหน่วยงาน: ' || coalesce(p_unit, '') end
    where id = v_row_id;

    update employees set end_units = coalesce(p_unit, ''), updated_at = now() where emp_code = v_emp_code;

    perform _add_log(v_emp_code, (select emp_name from employees where emp_code = v_emp_code),
                      'อนุมัติการโอนย้าย → ' || coalesce(v_dest_dept, ''), 'หน่วยงาน: ' || coalesce(p_unit, ''));

    v_success_count := v_success_count + 1;
  end loop;

  return jsonb_build_object(
    'success', true,
    'message', 'อนุมัติสำเร็จ ' || v_success_count || ' รายการ'
      || case when array_length(v_errors, 1) > 0 then ' (' || array_to_string(v_errors, ', ') || ')' else '' end
  );
end;
$$;

-- ------------------------------------------------------------
-- 7) return_employee() — แทน returnEmployee() (คืนพนักงานก่อนกำหนด)
-- ------------------------------------------------------------
create or replace function return_employee(p_row_id int, p_actual_end_date date, p_reason text)
returns jsonb
language plpgsql
security definer
as $$
declare
  v_emp_code text;
  v_src_dept text;
  v_dest_dept text;
  v_start_date date;
  v_end_date date;
  v_return_status text;
  v_remark text;
  v_ts text := to_char(now(), 'DD/MM/YYYY HH24:MI');
begin
  select emp_code, src_dept, dest_dept, start_date, end_date, return_status, remark
  into v_emp_code, v_src_dept, v_dest_dept, v_start_date, v_end_date, v_return_status, v_remark
  from transfers where id = p_row_id;

  if v_emp_code is null then
    return jsonb_build_object('success', false, 'message', 'ไม่พบรายการ');
  end if;

  if v_return_status = 'returned' then
    return jsonb_build_object('success', false, 'message', 'พนักงานนี้ถูกคืนแล้ว');
  end if;

  if p_actual_end_date < v_start_date then
    return jsonb_build_object('success', false, 'message', 'วันที่คืนต้องไม่น้อยกว่าวันที่เริ่มต้น');
  end if;
  if p_actual_end_date > v_end_date then
    return jsonb_build_object('success', false, 'message', 'วันที่คืนต้องไม่เกินวันที่สิ้นสุดเดิม');
  end if;

  update transfers
  set actual_return_date = p_actual_end_date,
      remark = case when trim(coalesce(v_remark,'')) = '' then '[' || v_ts || '] คืนพนักงาน: ' || coalesce(p_reason, '')
                    else v_remark || E'\n[' || v_ts || '] คืนพนักงาน: ' || coalesce(p_reason, '') end,
      return_status = 'returned',
      type = 'return'
  where id = p_row_id;

  update employees set end_units = '', updated_at = now() where emp_code = v_emp_code;

  -- เปิดรายการใหม่แบบ "โอนกลับ" (สลับ src/dest, สถานะรอดำเนินการ)
  insert into transfers (emp_code, src_dept, dest_dept, start_date, end_date, status, remark, return_status, type)
  values (
    v_emp_code, v_dest_dept, v_src_dept, p_actual_end_date, v_end_date,
    'รอดำเนินการ', '[โอนกลับ] เนื่องจาก: ' || coalesce(p_reason, ''), 'pending', 'return'
  );

  perform _add_log(v_emp_code, (select emp_name from employees where emp_code = v_emp_code),
                    'คืนพนักงาน → ' || coalesce(v_src_dept, ''), coalesce(p_reason, ''));

  return jsonb_build_object('success', true, 'message', 'คืนพนักงานสำเร็จ');
end;
$$;

-- ------------------------------------------------------------
-- GRANTS: อนุญาตให้ role anon เรียกฟังก์ชันเหล่านี้ผ่าน RPC ได้
-- (ตารางยังถูกล็อกไว้ด้วย RLS ไม่ให้เขียนตรง)
-- ------------------------------------------------------------
grant execute on function get_employees_by_dept(text, date, date) to anon, authenticated;
grant execute on function submit_ot(jsonb, date, date, text, text) to anon, authenticated;
grant execute on function update_ot_record(int, text, date, date, text) to anon, authenticated;
grant execute on function delete_transfer(int, text) to anon, authenticated;
grant execute on function set_answer(int, text, text, text) to anon, authenticated;
grant execute on function set_answer_batch(int[], text) to anon, authenticated;
grant execute on function return_employee(int, date, text) to anon, authenticated;
