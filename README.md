# ระบบโอนย้ายพนักงาน — Supabase + React

ย้ายจาก Google Apps Script (2 เว็บแอป: ฝั่งต้นทาง / ฝั่งปลายทาง PD1) มาเป็น Supabase (Postgres + RPC functions) และ React (Vite)

## โครงสร้างโปรเจกต์

```
supabase/
  01_schema.sql        ← ตาราง + view + RLS (รันก่อน)
  02_functions.sql      ← ฟังก์ชัน business logic ทั้งหมด (รันหลัง schema)
  03_seed_example.sql   ← ตัวอย่างข้อมูลตั้งต้น + คำแนะนำย้ายข้อมูลจาก Google Sheet
src/
  supabaseClient.js
  pages/
    Home.jsx            ← หน้าเลือกว่าจะเข้าฝั่งไหน
    Sender.jsx           ← แทน Sender-Code.gs + Sender-Index.html
    Receiver.jsx          ← แทน receivce-Code.gs + Receivce-Index.html
  utils/date.js
```

## ขั้นตอนติดตั้ง

### 1. สร้างโปรเจกต์ Supabase
ไปที่ https://supabase.com/dashboard สร้างโปรเจกต์ใหม่ (ฟรีได้)

### 2. รัน SQL
เปิด **SQL Editor** ในโปรเจกต์ Supabase แล้วรันตามลำดับ:
1. `supabase/01_schema.sql`
2. `supabase/02_functions.sql`
3. `supabase/03_seed_example.sql` (แก้ให้เป็นข้อมูลจริงก่อน หรือ import จาก CSV ตามที่แนะนำในไฟล์)

### 3. ตั้งค่า environment
```bash
cp .env.example .env
```
แล้วใส่ค่า `VITE_SUPABASE_URL` และ `VITE_SUPABASE_ANON_KEY` (ดูได้จาก Supabase Dashboard > Project Settings > API)

### 4. ติดตั้งและรัน
```bash
npm install
npm run dev
```
เปิด `http://localhost:5173` → จะเห็นหน้าเลือก "ฝั่งต้นทาง" / "ฝั่งปลายทาง (PD1)"

### 5. Deploy
```bash
npm run build
```
แล้วอัปโหลดโฟลเดอร์ `dist/` ขึ้น Vercel, Netlify หรือ static hosting ใดก็ได้ (อย่าลืมตั้งค่า environment variables บน hosting ด้วย)

## สิ่งที่เปลี่ยนไปจากเวอร์ชันเดิม (ควรรู้)

- **ไม่มี Auth** ตามที่ตกลงกัน — ทุกคนที่มีลิงก์เข้าได้เหมือนเดิม แต่การเขียนข้อมูลทุกอย่างต้องผ่าน RPC function เท่านั้น (ตารางถูกล็อกด้วย Row Level Security ไม่ให้ insert/update/delete ตรง) ปลอดภัยกว่าของเดิมเล็กน้อย
- **PIN ลบข้อมูล** ยังเป็น `1234` แบบ hardcode เหมือนเดิม (ดูใน `02_functions.sql` ฟังก์ชัน `_check_delete_pin`) — แนะนำเปลี่ยนเมื่อพร้อมเพิ่ม Auth จริง
- **เลข "ลำดับ/rowId"** เปลี่ยนจากเลขแถวใน Google Sheet มาเป็น `id` (serial) ของตาราง `transfers` — ไม่ต้องมีฟังก์ชัน `reorderSeq()` อีกต่อไป
- **`return_requests` sheet เดิมไม่ได้ใช้งานจริง** ในโค้ด .gs ที่ให้มา จึงไม่ได้สร้างตารางนี้ใน schema ใหม่ (แจ้งได้ถ้าจริง ๆ ต้องใช้)
- Business logic ที่เคยอยู่ใน `code.gs` (submitOT, setAnswer, setAnswerBatch, returnEmployee, deleteRow ฯลฯ) ทั้งหมดถูกย้ายไปเป็น **Postgres RPC functions** (`supabase/02_functions.sql`) แทนที่จะเป็น Edge Functions เพราะเป็น logic ที่ทำงานกับข้อมูลในฐานข้อมูลล้วน ๆ ไม่ได้เรียก API ภายนอก — ทำให้เร็วกว่า, atomic กว่า (transaction ในตัว), และไม่ต้อง deploy แยก

## ขั้นตอนถัดไปที่แนะนำ (ยังไม่ได้ทำ)
- เพิ่ม Supabase Auth แยกสิทธิ์ต้นทาง/PD1 เมื่อพร้อม (ตอนนี้ยังไม่มีตามที่เลือกไว้)
- Modal เลือกแผนก/หน่วยงานแบบค้นหาได้ (ของเดิมมี `srcDeptSearch`) — เวอร์ชันนี้ทำเป็น dropdown ธรรมดาไปก่อนเพื่อความเร็ว ถ้าต้องการค้นหาบอกได้
- Realtime: ใช้ `supabase.channel()` ให้ตารางอัปเดตสดโดยไม่ต้อง refresh (Supabase รองรับในตัว)
