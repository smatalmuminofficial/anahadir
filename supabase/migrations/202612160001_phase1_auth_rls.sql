-- ============================================================================
-- AnaHadir Phase 1: Auth, RLS ketat, presensi server-side
-- Jalankan di Supabase SQL Editor atau via Management API.
-- ============================================================================

-- 1. Kolom lokasi sekolah untuk validasi geofence
ALTER TABLE public.school_settings ADD COLUMN IF NOT EXISTS school_lat DOUBLE PRECISION;
ALTER TABLE public.school_settings ADD COLUMN IF NOT EXISTS school_lng DOUBLE PRECISION;

-- 2. Helper: identitas & peran pengguna yang sedang login
CREATE OR REPLACE FUNCTION public.current_member_id()
RETURNS UUID
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT id FROM public.members WHERE auth_user_id = auth.uid() LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.current_member_role()
RETURNS TEXT
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT role FROM public.members WHERE auth_user_id = auth.uid() LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT COALESCE(public.current_member_role() = 'admin', FALSE);
$$;

CREATE OR REPLACE FUNCTION public.is_staff()
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT COALESCE(public.current_member_role() IN ('admin', 'guru', 'karyawan'), FALSE);
$$;

REVOKE ALL ON FUNCTION public.current_member_id() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.current_member_role() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_admin() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_staff() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_member_id() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_member_role() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_staff() TO authenticated;

-- 3. Klaim data anggota saat pertama kali login (email harus cocok)
CREATE OR REPLACE FUNCTION public.claim_member()
RETURNS public.members
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_member public.members;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sesi login tidak ditemukan.';
  END IF;

  SELECT * INTO v_member FROM public.members WHERE auth_user_id = auth.uid() AND is_active LIMIT 1;
  IF v_member.id IS NOT NULL THEN
    RETURN v_member;
  END IF;

  UPDATE public.members
     SET auth_user_id = auth.uid(), updated_at = NOW()
   WHERE auth_user_id IS NULL
     AND is_active
     AND LOWER(email) = LOWER(COALESCE(auth.jwt() ->> 'email', ''))
  RETURNING * INTO v_member;

  RETURN v_member;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_member() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_member() TO authenticated;

-- 4. Presensi server-side (waktu WIB, validasi geofence, status otomatis)
CREATE OR REPLACE FUNCTION public.submit_attendance(
  p_direction TEXT,
  p_lat DOUBLE PRECISION DEFAULT NULL,
  p_lng DOUBLE PRECISION DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_member public.members;
  v_now TIMESTAMPTZ := NOW();
  v_date DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::DATE;
  v_time TIME := (NOW() AT TIME ZONE 'Asia/Jakarta')::TIME;
  v_in TIME;
  v_out TIME;
  v_status TEXT;
  v_log public.attendance_logs;
  v_radius INTEGER;
  v_lat DOUBLE PRECISION;
  v_lng DOUBLE PRECISION;
  v_distance DOUBLE PRECISION;
BEGIN
  SELECT * INTO v_member FROM public.members WHERE auth_user_id = auth.uid() AND is_active;
  IF v_member.id IS NULL THEN
    RAISE EXCEPTION 'Akun ini belum terhubung ke data anggota sekolah yang aktif.';
  END IF;

  IF p_direction NOT IN ('in', 'out') THEN
    RAISE EXCEPTION 'Arah presensi tidak valid.';
  END IF;

  SELECT
    CASE v_member.role
      WHEN 'siswa' THEN student_in
      WHEN 'guru' THEN teacher_in
      ELSE staff_in
    END,
    CASE v_member.role
      WHEN 'siswa' THEN student_out
      WHEN 'guru' THEN teacher_out
      ELSE staff_out
    END,
    geofence_radius_m, school_lat, school_lng
  INTO v_in, v_out, v_radius, v_lat, v_lng
  FROM public.school_settings LIMIT 1;

  IF v_lat IS NOT NULL AND v_lng IS NOT NULL THEN
    IF p_lat IS NULL OR p_lng IS NULL THEN
      RAISE EXCEPTION 'Lokasi GPS tidak terdeteksi. Aktifkan izin lokasi lalu coba lagi.';
    END IF;
    v_distance := 6371000 * 2 * ASIN(SQRT(
      POWER(SIN(RADIANS(p_lat - v_lat) / 2), 2) +
      COS(RADIANS(v_lat)) * COS(RADIANS(p_lat)) *
      POWER(SIN(RADIANS(p_lng - v_lng) / 2), 2)
    ));
    IF v_distance > COALESCE(v_radius, 100) THEN
      RAISE EXCEPTION 'Anda berada di luar area sekolah (jarak % meter, batas % meter).',
        ROUND(v_distance::numeric, 0), COALESCE(v_radius, 100);
    END IF;
  END IF;

  IF p_direction = 'in' THEN
    SELECT * INTO v_log FROM public.attendance_logs
     WHERE member_id = v_member.id AND attendance_date = v_date;

    IF v_log.id IS NOT NULL AND v_log.check_in_time IS NOT NULL THEN
      RAISE EXCEPTION 'Presensi masuk hari ini sudah tercatat pukul %.', TO_CHAR(v_log.check_in_time, 'HH24:MI');
    END IF;

    v_status := CASE WHEN v_time > v_in THEN 'Terlambat' ELSE 'Hadir' END;

    INSERT INTO public.attendance_logs
      (member_id, attendance_date, check_in_time, status, verification_method, location_note)
    VALUES
      (v_member.id, v_date, v_time, v_status,
       CASE WHEN p_lat IS NOT NULL THEN 'GPS + waktu server' ELSE 'Waktu server' END,
       CASE WHEN p_lat IS NOT NULL THEN FORMAT('Lokasi %s, %s', ROUND(p_lat::numeric, 5), ROUND(p_lng::numeric, 5)) ELSE NULL END)
    ON CONFLICT (member_id, attendance_date) DO UPDATE
      SET check_in_time = EXCLUDED.check_in_time,
          status = EXCLUDED.status,
          verification_method = EXCLUDED.verification_method,
          location_note = EXCLUDED.location_note,
          updated_at = NOW()
    RETURNING * INTO v_log;

    IF v_status = 'Terlambat' THEN
      INSERT INTO public.notifications (member_id, category, title, message)
      VALUES (
        v_member.id,
        'Terlambat',
        'Presensi Tercatat Terlambat',
        'Presensi masuk tercatat pukul ' || TO_CHAR(v_time, 'HH24:MI') ||
        ', melewati batas ' || TO_CHAR(v_in, 'HH24:MI') || ' WIB.'
      );
    END IF;
  ELSE
    SELECT * INTO v_log FROM public.attendance_logs
     WHERE member_id = v_member.id AND attendance_date = v_date;

    IF v_log.id IS NULL OR v_log.check_in_time IS NULL THEN
      RAISE EXCEPTION 'Belum ada presensi masuk hari ini.';
    END IF;
    IF v_log.check_out_time IS NOT NULL THEN
      RAISE EXCEPTION 'Presensi pulang hari ini sudah tercatat pukul %.', TO_CHAR(v_log.check_out_time, 'HH24:MI');
    END IF;

    UPDATE public.attendance_logs
       SET check_out_time = v_time, updated_at = NOW()
     WHERE id = v_log.id
    RETURNING * INTO v_log;
  END IF;

  RETURN TO_JSONB(v_log);
END;
$$;

REVOKE ALL ON FUNCTION public.submit_attendance(TEXT, DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_attendance(TEXT, DOUBLE PRECISION, DOUBLE PRECISION) TO authenticated;

-- 5. Verifikasi izin oleh staf, sekaligus menulis status presensi
CREATE OR REPLACE FUNCTION public.review_leave(p_id UUID, p_status TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_leave public.leave_requests;
BEGIN
  IF NOT public.is_staff() THEN
    RAISE EXCEPTION 'Hanya staf sekolah yang boleh memverifikasi izin.';
  END IF;
  IF p_status NOT IN ('Disetujui', 'Ditolak') THEN
    RAISE EXCEPTION 'Status verifikasi tidak valid.';
  END IF;

  UPDATE public.leave_requests
     SET approval_status = p_status,
         reviewed_by = (SELECT full_name FROM public.members WHERE auth_user_id = auth.uid() LIMIT 1),
         updated_at = NOW()
   WHERE id = p_id
   RETURNING * INTO v_leave;

  IF v_leave.id IS NULL THEN
    RAISE EXCEPTION 'Pengajuan izin tidak ditemukan.';
  END IF;

  IF p_status = 'Disetujui' THEN
    INSERT INTO public.attendance_logs
      (member_id, attendance_date, status, verification_method)
    VALUES
      (v_leave.member_id, v_leave.leave_date, v_leave.leave_type, 'Izin disetujui')
    ON CONFLICT (member_id, attendance_date) DO UPDATE
      SET status = EXCLUDED.status,
          verification_method = EXCLUDED.verification_method,
          updated_at = NOW()
      WHERE public.attendance_logs.check_in_time IS NULL;
  END IF;

  INSERT INTO public.notifications (member_id, category, title, message)
  VALUES (
    v_leave.member_id,
    'Izin',
    'Pengajuan ' || v_leave.leave_type || ' ' || p_status,
    'Pengajuan ' || LOWER(v_leave.leave_type) || ' tanggal ' || TO_CHAR(v_leave.leave_date, 'DD-MM-YYYY') || ' telah ' || LOWER(p_status) || ' oleh sekolah.'
  );

  RETURN TO_JSONB(v_leave);
END;
$$;

REVOKE ALL ON FUNCTION public.review_leave(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_leave(UUID, TEXT) TO authenticated;

-- 6. Hapus policy demo lama
DROP POLICY IF EXISTS "Allow full access school_settings" ON public.school_settings;
DROP POLICY IF EXISTS "Allow full access classes" ON public.classes;
DROP POLICY IF EXISTS "Allow full access members" ON public.members;
DROP POLICY IF EXISTS "Allow full access daily_schedules" ON public.daily_schedules;
DROP POLICY IF EXISTS "Allow full access attendance_logs" ON public.attendance_logs;
DROP POLICY IF EXISTS "Allow full access leave_requests" ON public.leave_requests;
DROP POLICY IF EXISTS "Allow full access academic_events" ON public.academic_events;
DROP POLICY IF EXISTS "Allow full access notifications" ON public.notifications;

-- 7. Policy ketat (hanya authenticated, sesuai peran)
DROP POLICY IF EXISTS "settings_read" ON public.school_settings;
DROP POLICY IF EXISTS "settings_admin_write" ON public.school_settings;
DROP POLICY IF EXISTS "classes_read" ON public.classes;
DROP POLICY IF EXISTS "classes_admin_write" ON public.classes;
DROP POLICY IF EXISTS "members_read_self_or_staff" ON public.members;
DROP POLICY IF EXISTS "members_admin_insert" ON public.members;
DROP POLICY IF EXISTS "members_admin_update" ON public.members;
DROP POLICY IF EXISTS "members_admin_delete" ON public.members;
DROP POLICY IF EXISTS "schedules_read" ON public.daily_schedules;
DROP POLICY IF EXISTS "schedules_admin_write" ON public.daily_schedules;
DROP POLICY IF EXISTS "attendance_read_self_or_staff" ON public.attendance_logs;
DROP POLICY IF EXISTS "attendance_admin_update" ON public.attendance_logs;
DROP POLICY IF EXISTS "leave_read_self_or_staff" ON public.leave_requests;
DROP POLICY IF EXISTS "leave_insert_self" ON public.leave_requests;
DROP POLICY IF EXISTS "leave_staff_update" ON public.leave_requests;
DROP POLICY IF EXISTS "events_read" ON public.academic_events;
DROP POLICY IF EXISTS "events_admin_write" ON public.academic_events;
DROP POLICY IF EXISTS "notifications_read_self" ON public.notifications;
DROP POLICY IF EXISTS "notifications_update_self" ON public.notifications;

CREATE POLICY "settings_read" ON public.school_settings
  FOR SELECT TO authenticated USING (TRUE);
CREATE POLICY "settings_admin_write" ON public.school_settings
  FOR UPDATE TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());

CREATE POLICY "classes_read" ON public.classes
  FOR SELECT TO authenticated USING (TRUE);
CREATE POLICY "classes_admin_write" ON public.classes
  FOR ALL TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());

CREATE POLICY "members_read_self_or_staff" ON public.members
  FOR SELECT TO authenticated
  USING (auth_user_id = auth.uid() OR public.is_staff());
CREATE POLICY "members_admin_insert" ON public.members
  FOR INSERT TO authenticated WITH CHECK (public.is_admin());
CREATE POLICY "members_admin_update" ON public.members
  FOR UPDATE TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());
CREATE POLICY "members_admin_delete" ON public.members
  FOR DELETE TO authenticated USING (public.is_admin());

CREATE POLICY "schedules_read" ON public.daily_schedules
  FOR SELECT TO authenticated USING (TRUE);
CREATE POLICY "schedules_admin_write" ON public.daily_schedules
  FOR ALL TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());

CREATE POLICY "attendance_read_self_or_staff" ON public.attendance_logs
  FOR SELECT TO authenticated
  USING (member_id = public.current_member_id() OR public.is_staff());
CREATE POLICY "attendance_admin_update" ON public.attendance_logs
  FOR UPDATE TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());

CREATE POLICY "leave_read_self_or_staff" ON public.leave_requests
  FOR SELECT TO authenticated
  USING (member_id = public.current_member_id() OR public.is_staff());
CREATE POLICY "leave_insert_self" ON public.leave_requests
  FOR INSERT TO authenticated
  WITH CHECK (member_id = public.current_member_id());
CREATE POLICY "leave_staff_update" ON public.leave_requests
  FOR UPDATE TO authenticated USING (public.is_staff()) WITH CHECK (public.is_staff());

CREATE POLICY "events_read" ON public.academic_events
  FOR SELECT TO authenticated USING (TRUE);
CREATE POLICY "events_admin_write" ON public.academic_events
  FOR ALL TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());

CREATE POLICY "notifications_read_self" ON public.notifications
  FOR SELECT TO authenticated
  USING (member_id = public.current_member_id());
CREATE POLICY "notifications_update_self" ON public.notifications
  FOR UPDATE TO authenticated
  USING (member_id = public.current_member_id())
  WITH CHECK (member_id = public.current_member_id());

-- 8. Satu email hanya boleh dipakai satu anggota
CREATE UNIQUE INDEX IF NOT EXISTS idx_members_email_unique ON public.members (LOWER(email)) WHERE email IS NOT NULL;
