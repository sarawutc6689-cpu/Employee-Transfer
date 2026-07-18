// แปลงวันที่ระหว่างรูปแบบ input[type=date] (YYYY-MM-DD) กับรูปแบบแสดงผล dd/mm/yyyy

export function isoToDisplay(iso) {
  if (!iso) return '';
  const [y, m, d] = iso.split('-');
  if (!y || !m || !d) return iso;
  return `${d}/${m}/${y}`;
}

export function displayToIso(display) {
  if (!display) return '';
  const [d, m, y] = display.split('/');
  if (!d || !m || !y) return display;
  return `${y}-${m.padStart(2, '0')}-${d.padStart(2, '0')}`;
}

export function todayIso() {
  return new Date().toISOString().slice(0, 10);
}
