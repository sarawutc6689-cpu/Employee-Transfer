import { useEffect, useState, useCallback, useMemo } from 'react';
import { Link } from 'react-router-dom';
import { supabase } from '../supabaseClient.js';
import { isoToDisplay } from '../utils/date.js';

export default function Receiver() {
  const [units, setUnits] = useState([]);
  const [unit, setUnit] = useState('');
  const [list, setList] = useState([]);
  const [filter, setFilter] = useState('all');
  const [selected, setSelected] = useState(new Set());
  const [alert, setAlert] = useState(null);

  const [returning, setReturning] = useState(null);   // row for return modal
  const [returnDate, setReturnDate] = useState('');
  const [returnReason, setReturnReason] = useState('');

  const [deleting, setDeleting] = useState(null);      // row for delete modal
  const [pin, setPin] = useState('');
  const [pinError, setPinError] = useState('');

  const load = useCallback(() => {
    supabase.from('v_transfer_list').select('*').then(({ data, error }) => {
      if (!error) setList(data || []);
    });
  }, []);

  useEffect(() => {
    supabase.from('units').select('*').order('unitsname').then(({ data, error }) => {
      if (!error) setUnits(data || []);
    });
    load();
  }, [load]);

  const counts = useMemo(() => ({
    all: list.length,
    pending: list.filter((r) => r.answer === 'รอดำเนินการ').length,
    approved: list.filter((r) => r.answer === 'ตกลง').length,
    rejected: list.filter((r) => r.answer === 'ปฏิเสธ').length,
    returned: list.filter((r) => r.answer === 'คืนแล้ว').length,
  }), [list]);

  const filtered = useMemo(() => {
    const map = { pending: 'รอดำเนินการ', approved: 'ตกลง', rejected: 'ปฏิเสธ', returned: 'คืนแล้ว' };
    if (filter === 'all') return list;
    return list.filter((r) => r.answer === map[filter]);
  }, [list, filter]);

  function toggleSelect(rowId) {
    setSelected((prev) => {
      const next = new Set(prev);
      if (next.has(rowId)) next.delete(rowId);
      else next.add(rowId);
      return next;
    });
  }

  async function handleAnswer(row, answer) {
    setAlert(null);
    if (answer === 'ตกลง' && !unit) {
      setAlert({ type: 'err', text: 'กรุณาเลือกหน่วยงานผู้อนุมัติก่อน' });
      return;
    }
    const { data, error } = await supabase.rpc('set_answer', {
      p_row_id: row.row_id, p_answer: answer, p_remark: '', p_unit: unit,
    });
    if (error || !data.success) return setAlert({ type: 'err', text: error?.message || data.message });
    setAlert({ type: 'ok', text: data.message });
    load();
  }

  async function handleBatchApprove() {
    setAlert(null);
    if (!unit) return setAlert({ type: 'err', text: 'กรุณาเลือกหน่วยงานผู้อนุมัติก่อน' });
    if (selected.size === 0) return setAlert({ type: 'err', text: 'กรุณาเลือกพนักงานอย่างน้อย 1 คน' });

    const { data, error } = await supabase.rpc('set_answer_batch', {
      p_row_ids: Array.from(selected), p_unit: unit,
    });
    if (error) return setAlert({ type: 'err', text: error.message });
    setAlert({ type: data.success ? 'ok' : 'err', text: data.message });
    setSelected(new Set());
    load();
  }

  async function confirmReturn() {
    if (!returning || !returnDate) return;
    const { data, error } = await supabase.rpc('return_employee', {
      p_row_id: returning.row_id, p_actual_end_date: returnDate, p_reason: returnReason,
    });
    if (error || !data.success) {
      setAlert({ type: 'err', text: error?.message || data.message });
      return;
    }
    setReturning(null);
    setReturnDate('');
    setReturnReason('');
    load();
  }

  async function confirmDelete() {
    if (!deleting) return;
    setPinError('');
    const { data, error } = await supabase.rpc('delete_transfer', { p_row_id: deleting.row_id, p_pin: pin });
    if (error) return setPinError(error.message);
    if (!data.success) return setPinError(data.message);
    setDeleting(null);
    setPin('');
    load();
  }

  return (
    <div className="container">
      <div className="page-header">
        <h1>📥 ฝั่งปลายทาง (PD1) — อนุมัติการโอนย้าย</h1>
        <Link className="back-link" to="/">← กลับหน้าหลัก</Link>
      </div>

      {alert && <div className={`alert alert-${alert.type}`}>{alert.text}</div>}

      <div className="stats">
        <StatBtn label="ทั้งหมด" num={counts.all} active={filter === 'all'} onClick={() => setFilter('all')} />
        <StatBtn label="รอดำเนินการ" num={counts.pending} active={filter === 'pending'} onClick={() => setFilter('pending')} />
        <StatBtn label="อนุมัติแล้ว" num={counts.approved} active={filter === 'approved'} onClick={() => setFilter('approved')} />
        <StatBtn label="ปฏิเสธ" num={counts.rejected} active={filter === 'rejected'} onClick={() => setFilter('rejected')} />
        <StatBtn label="คืนแล้ว" num={counts.returned} active={filter === 'returned'} onClick={() => setFilter('returned')} />
      </div>

      <div className="card">
        <div className="toolbar">
          <div className="field" style={{ margin: 0, minWidth: 220 }}>
            <label>หน่วยงานผู้อนุมัติ (ใช้ตอนอนุมัติ)</label>
            <select className="input" value={unit} onChange={(e) => setUnit(e.target.value)}>
              <option value="">-- เลือกหน่วยงาน --</option>
              {units.map((u) => <option key={u.id} value={u.unitsname}>{u.unitsname}</option>)}
            </select>
          </div>
          <button className="btn btn-success" onClick={handleBatchApprove} disabled={selected.size === 0}>
            อนุมัติที่เลือก ({selected.size})
          </button>
        </div>

        {filtered.length === 0 && <div className="empty-state">ไม่มีรายการ</div>}
        {filtered.length > 0 && (
          <table className="list">
            <thead>
              <tr>
                <th></th><th>รหัส/ชื่อ</th><th>ต้นทาง → ปลายทาง</th><th>ช่วงวันที่</th><th>สถานะ</th><th>จัดการ</th>
              </tr>
            </thead>
            <tbody>
              {filtered.map((r) => (
                <tr key={r.row_id}>
                  <td>
                    {r.answer === 'รอดำเนินการ' && (
                      <input type="checkbox" checked={selected.has(r.row_id)} onChange={() => toggleSelect(r.row_id)} />
                    )}
                  </td>
                  <td>{r.name}<br /><span style={{ color: '#64748b', fontSize: 12 }}>{r.code}</span></td>
                  <td>{r.src_dept} → {r.dept}</td>
                  <td>{isoToDisplay(r.start_date)} - {isoToDisplay(r.end_date)}</td>
                  <td><StatusBadge status={r.answer} /></td>
                  <td>
                    {r.answer === 'รอดำเนินการ' && (
                      <>
                        <button className="btn btn-success btn-sm" onClick={() => handleAnswer(r, 'ตกลง')}>อนุมัติ</button>{' '}
                        <button className="btn btn-danger btn-sm" onClick={() => handleAnswer(r, 'ปฏิเสธ')}>ปฏิเสธ</button>{' '}
                      </>
                    )}
                    {r.answer === 'ตกลง' && (
                      <button className="btn btn-outline btn-sm" onClick={() => { setReturning(r); setReturnDate(''); setReturnReason(''); }}>
                        คืนพนักงาน
                      </button>
                    )}{' '}
                    <button className="btn btn-outline btn-sm" onClick={() => { setDeleting(r); setPin(''); setPinError(''); }}>ลบ</button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>

      {returning && (
        <div className="modal-overlay" onClick={() => setReturning(null)}>
          <div className="modal-box" onClick={(e) => e.stopPropagation()}>
            <h3>คืนพนักงานก่อนกำหนด</h3>
            <p>{returning.name} ({returning.code})</p>
            <div className="field">
              <label>วันที่คืนจริง</label>
              <input type="date" className="input" value={returnDate}
                     min={returning.start_date} max={returning.end_date}
                     onChange={(e) => setReturnDate(e.target.value)} />
            </div>
            <div className="field">
              <label>เหตุผล</label>
              <textarea className="input" rows={2} value={returnReason} onChange={(e) => setReturnReason(e.target.value)} />
            </div>
            <div className="modal-actions">
              <button className="btn btn-outline" onClick={() => setReturning(null)}>ยกเลิก</button>
              <button className="btn btn-primary" onClick={confirmReturn} disabled={!returnDate}>ยืนยันคืนพนักงาน</button>
            </div>
          </div>
        </div>
      )}

      {deleting && (
        <div className="modal-overlay" onClick={() => setDeleting(null)}>
          <div className="modal-box" onClick={(e) => e.stopPropagation()}>
            <h3>ยืนยันการลบ (ต้องใส่ PIN)</h3>
            <p>{deleting.name} ({deleting.code})</p>
            <div className="field">
              <label>รหัสยืนยัน (PIN)</label>
              <input type="password" className="input" value={pin} onChange={(e) => setPin(e.target.value)} />
              {pinError && <div style={{ color: '#dc2626', fontSize: 12.5, marginTop: 4 }}>{pinError}</div>}
            </div>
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

function StatBtn({ label, num, active, onClick }) {
  return (
    <button className="stat" style={{ cursor: 'pointer', borderColor: active ? '#2563eb' : undefined }} onClick={onClick}>
      <div className="num">{num}</div>
      <div className="lbl">{label}</div>
    </button>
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
