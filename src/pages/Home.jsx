import { Link } from 'react-router-dom';

export default function Home() {
  return (
    <div className="landing">
      <Link to="/sender">
        <span className="emoji">📤</span>
        <div style={{ fontWeight: 700, marginBottom: 4 }}>ฝั่งต้นทาง</div>
        <div style={{ fontSize: 13, color: '#64748b' }}>ส่งคำขอโอนย้ายพนักงาน</div>
      </Link>
      <Link to="/receiver">
        <span className="emoji">📥</span>
        <div style={{ fontWeight: 700, marginBottom: 4 }}>ฝั่งปลายทาง (PD1)</div>
        <div style={{ fontSize: 13, color: '#64748b' }}>อนุมัติ / ปฏิเสธ / คืนพนักงาน</div>
      </Link>
    </div>
  );
}
