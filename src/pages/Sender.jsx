import { useEffect, useState, useCallback } from 'react';
import { Link } from 'react-router-dom';
import { supabase } from '../supabaseClient.js';
import { isoToDisplay, todayIso } from '../utils/date.js';

const DELETE_PIN = '1234'; // เดิม hardcode ไว้ในฝั่ง Code.gs เช่นกัน

export default function Sender() {
  const [departments, setDepartments] = useState([]);
  const [deptName, setDeptName] = useState('');
  const [startDate, setStartDate] = useState('');
  const [endDate, setEndDate] = useState('');
  const [employees, setEmployees] = useState([]);
  const [selected, setSelected] = useState(new Set());
  const [remark, setRemark] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [alert, setAlert] = useState(null); // {type:'ok'|'err', text}

  const [todayList, setTodayList] = useState([]);
  const [editing, setEditing] = useState(null); // row object being edited
  const [deleting, setDeleting] = useState(null); // row object pending delete

  useEffect(() => {
    supabase.from('departments').select('*').order('name').then(({ data, error }) => {
      if (!error) setDepartments(data || []);
    });
    loadTodayList();
  }, []);

  const loadTodayList = useCallback(() => {
    supabase.from('v_today_transfers').select('*').then(({ data, error }) => {
      if (!error) setTodayList(data || []);
    });
  }, []);

  // โหลดพนักงานเมื่อเลือกแผนก (และกรองคนซ้อนวันเมื่อมีวันที่ครบ)
  useEffect(() => {
    if (!deptName) {
      setEmployees([]);
      return;
    }
    supabase
      .rpc('get_employees_by_dept', {
        p_dept: deptName,
        p_start: startDate || null,
        p_end: endDate || null,
      })
      .then(({ data, error }) => {
        if (error) {
          setAlert({ type: 'err', text: error.message });
          return;
        }
        setEmployees(data || []);
        setSelected(new Set());
      });
  }, [deptName, startDate, endDate]);

  function toggleSelect(code) {
    setSelected((prev) => {
      const next = new Set(prev);
      if (next.has(code)) next.delete(code);
      else next.add(code);
      return next;
    });
  }

  function selectAll() {
    if (selected.size === employees.length) setSelected(new Set());
    else setSelected(new Set(employees.map((e) => e.emp_code)));
  }

  async function handleSubmit() {
    setAlert(null);
    if (!deptName) return setAlert({ type: 'err', text: 'กรุณาเลือกแผนกต้นทาง' });
    if (!startDate || !endDate) return setAlert({ type: 'err', text: 'กรุณาเลือกวันที่' });
    if (selected.size === 0) return setAlert({ type: 'err', text: 'กรุณาเลือกพนักงานอย่างน้อย 1 คน' });

    setSubmitting(true);
    const payload = employees
      .filter((e) => selected.has(e.emp_code))
      .map((e) => ({ code: e.emp_code, name: e.emp_name, department: e.department }));

    const { data, error } = await supabase.rpc('submit_ot', {
      p_employees: payload,
      p_start_date: startDate,
      p_end_date: endDate,
      p_dept_name: deptName,
      p_remark: remark,
    });
    setSubmitting(false);

    if (error) return setAlert({ type: 'err', text: error.message });
    if (!data.success) return setAlert({ type: 'err', text: data.message });

    setAlert({ type: 'ok', text: data.message });
    setSelected(new Set());
    setRemark('');
    loadTodayList();
  }

  async function confirmDelete() {
    if (!deleting) return;
    const { data, error } = await supabase.rpc('delete_transfer', {
      p_row_id: deleting.row_id,
      p_pin: DELETE_PIN,
    });
    setDeleting(null);
    if (error || !data.success) {
      setAlert({ type: 'err', text: error?.message || data.message });
      return;
    }
    loadTodayList();
  }

  async function saveEdit() {
    if (!editing) return;
    const { data, error } = await supabase.rpc('update_ot_record', {
      p_row_id: editing.row_id,
      p_dept_name: editing.dept,
      p_start_date: editing.start_date,
      p_end_date: editing.end_date,
      p_remark: editing.editRemark || '',
    });
    if (error || !data.success) {
      setAlert({ type: 'err', text: error?.message || data.message });
      return;
    }
    setEditing(null);
    loadTodayList();
  }

  return (
    <div className="container">
      <div className="page-header">
        <h1>📤 ฝั่งต้นทาง — บันทึกการโอนย้าย</h1>
        <Link className="back-link" to="/">← กลับหน้าหลัก</Link>
      </div>

      {alert && <div className={`alert alert-${alert.type}`}>{alert.text}</div>}

      <div className="card">
        <h2>1. เลือกแผนกต้นทางและช่วงวันที่</h2>
        <div className="field">
          <label>แผนกต้นทาง</label>
          <select className="input" value={deptName} onChange={(e) => setDeptName(e.target.value)}>
            <option value="">-- เลือกแผนก --</option>
            {departments.map((d) => (
              <option key={d.id} value={d.name}>{d.name}</option>
            ))}
          </select>
        </div>
        <div className="row">
          <div className="field">
            <label>วันที่เริ่มต้น</label>
            <input type="date" className="input" value={startDate} min={todayIso()}
                   onChange={(e) => setStartDate(e.target.value)} />
          </div>
          <div className="field">
            <label>วันที่สิ้นสุด</label>
            <input type="date" className="input" value={endDate} min={startDate || todayIso()}
                   onChange={(e) => setEndDate(e.target.value)} />
          </div>
        </div>
      </div>

      {deptName && (
        <div className="card">
          <div className="toolbar">
            <h2 style={{ margin: 0 }}>2. เลือกพนักงาน ({selected.size}/{employees.length})</h2>
            <button className="btn btn-outline btn-sm" onClick={selectAll} disabled={!employees.length}>
              {selected.size === employees.length && employees.length ? 'ยกเลิกทั้งหมด' : 'เลือกทั้งหมด'}
            </button>
          </div>
          <div className="emp-list">
            {employees.length === 0 && <div className="empty-state">ไม่พบพนักงานในแผนกนี้ (หรือทุกคนติดคิวช่วงวันที่นี้แล้ว)</div>}
            {employees.map((e) => (
              <label key={e.emp_code} className="emp-item">
                <input type="checkbox" checked={selected.has(e.emp_code)} onChange={() => toggleSelect(e.emp_code)} />
                <div>
                  <div>{e.emp_name} <span className="meta">({e.emp_code})</span></div>
                  <div className="meta">{e.position} · {e.section}</div>
                </div>
              </label>
            ))}
          </div>

          <div className="field" style={{ marginTop: 16 }}>
            <label>หมายเหตุ</label>
            <textarea className="input" rows={3} value={remark} onChange={(e) => setRemark(e.target.value)} />
          </div>

          <button className="btn btn-primary" onClick={handleSubmit} disabled={submitting}>
            {submitting ? 'กำลังบันทึก...' : 'บันทึกการโอนย้าย'}
          </button>
        </div>
      )}

      <div className="card">
        <h2>รายการโอนย้ายที่กำลังดำเนินการอยู่วันนี้ ({todayList.length})</h2>
        {todayList.length === 0 && <div className="empty-state">ไม่มีรายการ</div>}
        {todayList.length > 0 && (
          <table className="list">
            <thead>
              <tr>
                <th>รหัส/ชื่อ</th><th>ปลายทาง</th><th>ช่วงวันที่</th><th>สถานะ</th><th></th>
              </tr>
            </thead>
            <tbody>
              {todayList.map((r) => (
                <tr key={r.row_id}>
                  <td>{r.name}<br /><span className="meta" style={{color:'#64748b',fontSize:12}}>{r.code}</span></td>
                  <td>{r.dept}</td>
                  <td>{isoToDisplay(r.start_date)} - {isoToDisplay(r.end_date)}</td>
                  <td><StatusBadge status={r.answer} /></td>
                  <td>
                    <button className="btn btn-outline btn-sm" onClick={() => setEditing({
                      row_id: r.row_id, dept: r.dept, start_date: r.start_date, end_date: r.end_date, editRemark: '',
                    })}>แก้ไข</button>{' '}
                    <button className="btn btn-danger btn-sm" onClick={() => setDeleting(r)}>ลบ</button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>

      {editing && (
        <div className="modal-overlay" onClick={() => setEditing(null)}>
          <div className="modal-box" onClick={(e) => e.stopPropagation()}>
            <h3>แก้ไขรายการ</h3>
            <div className="field">
              <label>แผนกปลายทาง</label>
              <select className="input" value={editing.dept} onChange={(e) => setEditing({ ...editing, dept: e.target.value })}>
                {departments.map((d) => <option key={d.id} value={d.name}>{d.name}</option>)}
              </select>
            </div>
            <div className="row">
              <div className="field">
                <label>วันที่เริ่มต้น</label>
                <input type="date" className="input" value={editing.start_date}
                       onChange={(e) => setEditing({ ...editing, start_date: e.target.value })} />
              </div>
              <div className="field">
                <label>วันที่สิ้นสุด</label>
                <input type="date" className="input" value={editing.end_date}
                       onChange={(e) => setEditing({ ...editing, end_date: e.target.value })} />
              </div>
            </div>
            <div className="field">
              <label>หมายเหตุการแก้ไข</label>
              <textarea className="input" rows={2} value={editing.editRemark}
                        onChange={(e) => setEditing({ ...editing, editRemark: e.target.value })} />
            </div>
            <div className="modal-actions">
              <button className="btn btn-outline" onClick={() => setEditing(null)}>ยกเลิก</button>
              <button className="btn btn-primary" onClick={saveEdit}>บันทึก</button>
            </div>
          </div>
        </div>
      )}

      {deleting && (
        <div className="modal-overlay" onClick={() => setDeleting(null)}>
          <div className="modal-box" onClick={(e) => e.stopPropagation()}>
            <h3>ยืนยันการลบ</h3>
            <p>ต้องการลบรายการของ <b>{deleting.name}</b> ({deleting.code}) ใช่หรือไม่?</p>
            <div className="modal-actions">
              <button className="btn btn-outline" onClick={() => setDeleting(null)}>ยกเลิก</button>
              <button className="btn btn-danger" onClick={confirmDelete}>ลบรายการ</button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

function StatusBadge({ status }) {
  const map = {
    'รอดำเนินการ': 'pending',
    'ตกลง': 'approved',
    'ปฏิเสธ': 'rejected',
    'คืนแล้ว': 'returned',
  };
  const cls = map[status] || 'pending';
  return <span className={`badge badge-${cls}`}>{status}</span>;
}
