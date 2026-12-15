-- ============================================================================
-- ANAHADIR - School Attendance System (PostgreSQL / Supabase Schema)
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- 1. Trigger otomatis untuk kolom updated_at
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER AS $$ BEGIN NEW.updated_at = NOW(); RETURN NEW; END; $$ LANGUAGE plpgsql;

-- 2. Tabel Profil Sekolah & Konfigurasi Jam Kerja
CREATE TABLE IF NOT EXISTS public.school_settings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  school_name TEXT NOT NULL DEFAULT 'SMK Negeri 1 Rangkasbitung',
  npsn TEXT DEFAULT '20601872',
  address TEXT DEFAULT 'Jl. Dewi Sartika No. 45, Rangkasbitung',
  headmaster TEXT DEFAULT 'Drs. H. Ahmad Fauzi, M.Pd.',
  student_in TIME NOT NULL DEFAULT '07:00',
  student_out TIME NOT NULL DEFAULT '15:00',
  teacher_in TIME NOT NULL DEFAULT '06:45',
  teacher_out TIME NOT NULL DEFAULT '16:00',
  staff_in TIME NOT NULL DEFAULT '06:45',
  staff_out TIME NOT NULL DEFAULT '16:00',
  geofence_radius_m INTEGER NOT NULL DEFAULT 100,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 3. Tabel Kelas & Jurusan
CREATE TABLE IF NOT EXISTS public.classes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  grade TEXT NOT NULL CHECK (grade IN ('10', '11', '12', 'Non-Siswa')),
  department TEXT NOT NULL,
  class_name TEXT NOT NULL UNIQUE,
  homeroom_teacher TEXT,
  capacity INTEGER NOT NULL DEFAULT 36,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 4. Tabel Akun Pengguna (Siswa, Guru, Karyawan)
CREATE TABLE IF NOT EXISTS public.members (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  auth_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  role TEXT NOT NULL DEFAULT 'siswa' CHECK (role IN ('siswa', 'guru', 'karyawan', 'admin')),
  full_name TEXT NOT NULL,
  nisn TEXT UNIQUE,
  nik TEXT,
  nip TEXT,
  class_id UUID REFERENCES public.classes(id) ON DELETE SET NULL,
  class_name TEXT,
  department TEXT,
  email TEXT,
  phone TEXT,
  religion TEXT DEFAULT 'Islam',
  address TEXT,
  avatar_url TEXT,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 5. Tabel Jadwal Pelajaran & Kegiatan Harian
CREATE TABLE IF NOT EXISTS public.daily_schedules (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  day_name TEXT NOT NULL CHECK (day_name IN ('Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu')),
  start_time TIME NOT NULL,
  end_time TIME,
  title TEXT NOT NULL,
  audience TEXT NOT NULL DEFAULT 'Seluruh Siswa',
  sort_order INTEGER NOT NULL DEFAULT 1,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 6. Tabel Log Presensi Harian
CREATE TABLE IF NOT EXISTS public.attendance_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  member_id UUID NOT NULL REFERENCES public.members(id) ON DELETE CASCADE,
  attendance_date DATE NOT NULL DEFAULT CURRENT_DATE,
  check_in_time TIME,
  check_out_time TIME,
  status TEXT NOT NULL CHECK (status IN ('Hadir', 'Terlambat', 'Izin', 'Sakit', 'Alpa')),
  verification_method TEXT DEFAULT 'GPS + Biometrik',
  location_note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (member_id, attendance_date)
);

-- 7. Tabel Pengajuan Izin / Sakit dari Aplikasi Mobile
CREATE TABLE IF NOT EXISTS public.leave_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  member_id UUID NOT NULL REFERENCES public.members(id) ON DELETE CASCADE,
  leave_date DATE NOT NULL DEFAULT CURRENT_DATE,
  leave_type TEXT NOT NULL CHECK (leave_type IN ('Izin', 'Sakit')),
  reason TEXT NOT NULL,
  approval_status TEXT NOT NULL DEFAULT 'Menunggu' CHECK (approval_status IN ('Menunggu', 'Disetujui', 'Ditolak')),
  reviewed_by TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 8. Tabel Kalender Akademik Sekolah
CREATE TABLE IF NOT EXISTS public.academic_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  event_date DATE NOT NULL,
  title TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT 'Kegiatan Sekolah',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 9. Tabel Notifikasi Siswa
CREATE TABLE IF NOT EXISTS public.notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  member_id UUID NOT NULL REFERENCES public.members(id) ON DELETE CASCADE,
  category TEXT NOT NULL DEFAULT 'Semua' CHECK (category IN ('Semua', 'Izin', 'Tanpa Keterangan', 'Terlambat')),
  title TEXT NOT NULL,
  message TEXT NOT NULL,
  is_read BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Indeks performa untuk filter & pencarian cepat
CREATE INDEX IF NOT EXISTS idx_members_role ON public.members(role);
CREATE INDEX IF NOT EXISTS idx_members_class ON public.members(class_name);
CREATE INDEX IF NOT EXISTS idx_members_nisn ON public.members(nisn);
CREATE INDEX IF NOT EXISTS idx_attendance_date ON public.attendance_logs(attendance_date);
CREATE INDEX IF NOT EXISTS idx_attendance_member ON public.attendance_logs(member_id);
CREATE INDEX IF NOT EXISTS idx_leave_status ON public.leave_requests(approval_status);
CREATE INDEX IF NOT EXISTS idx_notifications_member ON public.notifications(member_id, created_at DESC);

-- Pasang trigger updated_at
DROP TRIGGER IF EXISTS trg_school_settings_updated ON public.school_settings;
CREATE TRIGGER trg_school_settings_updated BEFORE UPDATE ON public.school_settings
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_classes_updated ON public.classes;
CREATE TRIGGER trg_classes_updated BEFORE UPDATE ON public.classes
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_members_updated ON public.members;
CREATE TRIGGER trg_members_updated BEFORE UPDATE ON public.members
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_attendance_updated ON public.attendance_logs;
CREATE TRIGGER trg_attendance_updated BEFORE UPDATE ON public.attendance_logs
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_leave_updated ON public.leave_requests;
CREATE TRIGGER trg_leave_updated BEFORE UPDATE ON public.leave_requests
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- ============================================================================
-- ROW LEVEL SECURITY (RLS)
-- ============================================================================
ALTER TABLE public.school_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.classes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.daily_schedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leave_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.academic_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

-- Kebijakan akses untuk klien aplikasi (anon & authenticated).
-- Catatan Produksi: Perketat kebijakan ini berdasarkan auth.uid() jika mewajibkan login wajib.
CREATE POLICY "Allow full access school_settings" ON public.school_settings FOR ALL USING (true) WITH CHECK (true);
CREATE POLICY "Allow full access classes" ON public.classes FOR ALL USING (true) WITH CHECK (true);
CREATE POLICY "Allow full access members" ON public.members FOR ALL USING (true) WITH CHECK (true);
CREATE POLICY "Allow full access daily_schedules" ON public.daily_schedules FOR ALL USING (true) WITH CHECK (true);
CREATE POLICY "Allow full access attendance_logs" ON public.attendance_logs FOR ALL USING (true) WITH CHECK (true);
CREATE POLICY "Allow full access leave_requests" ON public.leave_requests FOR ALL USING (true) WITH CHECK (true);
CREATE POLICY "Allow full access academic_events" ON public.academic_events FOR ALL USING (true) WITH CHECK (true);
CREATE POLICY "Allow full access notifications" ON public.notifications FOR ALL USING (true) WITH CHECK (true);

-- Seed konfigurasi awal sekolah
INSERT INTO public.school_settings (school_name, npsn, address, headmaster)
SELECT 'SMK Negeri 1 Rangkasbitung', '20601872', 'Jl. Dewi Sartika No. 45, Rangkasbitung', 'Drs. H. Ahmad Fauzi, M.Pd.'
WHERE NOT EXISTS (SELECT 1 FROM public.school_settings);