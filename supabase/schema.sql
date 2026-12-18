begin;

create extension if not exists pgcrypto;

create table if not exists public.school_settings (
  id text primary key,
  school_name text,
  academic_year text,
  semester text,
  address text,
  updated_at timestamptz not null default now()
);

create table if not exists public.students (
  id text primary key,
  name text,
  nis text,
  nisn text,
  gender text,
  class_name text,
  initials text,
  attendance text default 'Hadir',
  sholat text default 'Hadir',
  points integer default 100,
  score numeric default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.staff (
  id text primary key,
  name text,
  nip text,
  role text,
  subject text,
  phone text,
  initials text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.announcements (
  id text primary key,
  author text,
  author_initial text,
  timestamp_label text,
  category text,
  "text" text,
  poster jsonb,
  member_id uuid default auth.uid(),
  created_at timestamptz not null default now()
);

create table if not exists public.materials (
  id text primary key,
  title text,
  subject text,
  teacher text,
  date_label text,
  summary text,
  member_id uuid default auth.uid(),
  created_at timestamptz not null default now()
);

create table if not exists public.permissions (
  id text primary key,
  applicant text,
  role text,
  type text,
  date_label text,
  reason text,
  status text default 'Menunggu',
  member_id uuid default auth.uid(),
  created_at timestamptz not null default now()
);

create table if not exists public.journals (
  id text primary key,
  date_label text,
  class_name text,
  subject text,
  topic text,
  present_count integer default 0,
  total_count integer default 0,
  notes text,
  created_at timestamptz not null default now()
);

create table if not exists public.scan_history (
  id text primary key,
  student_name text,
  nis text,
  class_name text,
  scan_time text,
  scan_type text,
  created_at timestamptz not null default now()
);

create table if not exists public.violations (
  id text primary key,
  student_name text,
  class_name text,
  type text,
  points integer default 0,
  date_label text,
  created_at timestamptz not null default now()
);

create table if not exists public.piket_logs (
  id text primary key,
  log_time text,
  officer text,
  note text,
  created_at timestamptz not null default now()
);

create table if not exists public.chat_messages (
  id text primary key,
  sender text,
  role text,
  msg_time text,
  "text" text,
  member_id uuid default auth.uid(),
  created_at timestamptz not null default now()
);

create index if not exists students_class_name_idx on public.students (class_name);
create index if not exists permissions_status_idx on public.permissions (status);
create index if not exists scan_history_nis_idx on public.scan_history (nis);
create index if not exists chat_messages_created_at_idx on public.chat_messages (created_at desc);

create table if not exists public.app_members (
  id uuid primary key default gen_random_uuid(),
  auth_user_id uuid not null unique,
  display_name text,
  role text not null default 'siswa' check (role in ('admin', 'guru', 'siswa')),
  created_at timestamptz not null default now()
);

create or replace function public.current_member_role()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select role from public.app_members where auth_user_id = auth.uid() limit 1;
$$;

create or replace function public.is_school_staff()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(public.current_member_role() in ('admin', 'guru'), false);
$$;

create or replace function public.ensure_member()
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
begin
  if auth.uid() is null then
    raise exception 'Harus login terlebih dahulu';
  end if;
  select role into v_role from public.app_members where auth_user_id = auth.uid();
  if v_role is not null then
    return v_role;
  end if;
  insert into public.app_members (auth_user_id, display_name, role)
  select u.id,
         coalesce(nullif(trim(u.raw_user_meta_data->>'name'), ''), split_part(u.email, '@', 1)),
         'siswa'
  from auth.users u
  where u.id = auth.uid();
  if not found then
    raise exception 'Pengguna tidak ditemukan di auth';
  end if;
  return 'siswa';
end;
$$;

create or replace function public.enforce_write_rate()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_limit integer;
  v_recent integer;
begin
  v_limit := case tg_table_name
    when 'chat_messages' then 10
    when 'permissions' then 10
    when 'announcements' then 5
    when 'materials' then 5
    else 20
  end;
  execute format('select count(*) from public.%I where member_id = $1 and created_at > now() - interval ''1 minute''', tg_table_name)
    into v_recent
    using coalesce(auth.uid(), new.member_id);
  if v_recent >= v_limit then
    raise exception 'Terlalu banyak penulisan, coba lagi nanti';
  end if;
  return new;
end;
$$;

alter table public.app_members enable row level security;

create policy app_members_read on public.app_members
  for select to authenticated
  using (auth_user_id = auth.uid());

grant execute on function public.current_member_role() to authenticated, anon;
grant execute on function public.is_school_staff() to authenticated, anon;
grant execute on function public.ensure_member() to authenticated;
revoke execute on function public.ensure_member() from anon;

alter table public.school_settings enable row level security;
alter table public.students enable row level security;
alter table public.staff enable row level security;
alter table public.announcements enable row level security;
alter table public.materials enable row level security;
alter table public.permissions enable row level security;
alter table public.journals enable row level security;
alter table public.scan_history enable row level security;
alter table public.violations enable row level security;
alter table public.piket_logs enable row level security;
alter table public.chat_messages enable row level security;

drop policy if exists school_settings_read on public.school_settings;
drop policy if exists school_settings_write on public.school_settings;
drop policy if exists school_settings_insert on public.school_settings;
drop policy if exists school_settings_update on public.school_settings;
create policy school_settings_read on public.school_settings for select to authenticated using (true);
create policy school_settings_insert on public.school_settings for insert to authenticated with check (public.is_school_staff());
create policy school_settings_update on public.school_settings for update to authenticated using (public.is_school_staff()) with check (public.is_school_staff());

drop policy if exists students_read on public.students;
drop policy if exists students_write on public.students;
drop policy if exists students_insert on public.students;
drop policy if exists students_update on public.students;
create policy students_read on public.students for select to authenticated using (true);
create policy students_insert on public.students for insert to authenticated with check (public.is_school_staff());
create policy students_update on public.students for update to authenticated using (public.is_school_staff()) with check (public.is_school_staff());

drop policy if exists staff_read on public.staff;
drop policy if exists staff_write on public.staff;
drop policy if exists staff_insert on public.staff;
drop policy if exists staff_update on public.staff;
create policy staff_read on public.staff for select to authenticated using (true);
create policy staff_insert on public.staff for insert to authenticated with check (public.is_school_staff());
create policy staff_update on public.staff for update to authenticated using (public.is_school_staff()) with check (public.is_school_staff());

drop policy if exists announcements_read on public.announcements;
drop policy if exists announcements_write on public.announcements;
drop policy if exists announcements_insert on public.announcements;
drop policy if exists announcements_update on public.announcements;
create policy announcements_read on public.announcements for select to authenticated using (true);
create policy announcements_insert on public.announcements for insert to authenticated with check (public.is_school_staff());
create policy announcements_update on public.announcements for update to authenticated using (public.is_school_staff()) with check (public.is_school_staff());

drop policy if exists materials_read on public.materials;
drop policy if exists materials_write on public.materials;
drop policy if exists materials_insert on public.materials;
drop policy if exists materials_update on public.materials;
create policy materials_read on public.materials for select to authenticated using (true);
create policy materials_insert on public.materials for insert to authenticated with check (public.is_school_staff());
create policy materials_update on public.materials for update to authenticated using (public.is_school_staff()) with check (public.is_school_staff());

drop policy if exists permissions_read on public.permissions;
drop policy if exists permissions_write on public.permissions;
drop policy if exists permissions_insert on public.permissions;
drop policy if exists permissions_update on public.permissions;
create policy permissions_read on public.permissions for select to authenticated using (true);
create policy permissions_insert on public.permissions for insert to authenticated with check (true);
create policy permissions_update on public.permissions for update to authenticated using (public.is_school_staff()) with check (public.is_school_staff());

drop policy if exists journals_read on public.journals;
drop policy if exists journals_write on public.journals;
drop policy if exists journals_insert on public.journals;
drop policy if exists journals_update on public.journals;
create policy journals_read on public.journals for select to authenticated using (true);
create policy journals_insert on public.journals for insert to authenticated with check (public.is_school_staff());
create policy journals_update on public.journals for update to authenticated using (public.is_school_staff()) with check (public.is_school_staff());

drop policy if exists scan_history_read on public.scan_history;
drop policy if exists scan_history_write on public.scan_history;
drop policy if exists scan_history_insert on public.scan_history;
drop policy if exists scan_history_update on public.scan_history;
create policy scan_history_read on public.scan_history for select to authenticated using (true);
create policy scan_history_insert on public.scan_history for insert to authenticated with check (public.is_school_staff());
create policy scan_history_update on public.scan_history for update to authenticated using (public.is_school_staff()) with check (public.is_school_staff());

drop policy if exists violations_read on public.violations;
drop policy if exists violations_write on public.violations;
drop policy if exists violations_insert on public.violations;
drop policy if exists violations_update on public.violations;
create policy violations_read on public.violations for select to authenticated using (true);
create policy violations_insert on public.violations for insert to authenticated with check (public.is_school_staff());
create policy violations_update on public.violations for update to authenticated using (public.is_school_staff()) with check (public.is_school_staff());

drop policy if exists piket_logs_read on public.piket_logs;
drop policy if exists piket_logs_write on public.piket_logs;
drop policy if exists piket_logs_insert on public.piket_logs;
drop policy if exists piket_logs_update on public.piket_logs;
create policy piket_logs_read on public.piket_logs for select to authenticated using (true);
create policy piket_logs_insert on public.piket_logs for insert to authenticated with check (public.is_school_staff());
create policy piket_logs_update on public.piket_logs for update to authenticated using (public.is_school_staff()) with check (public.is_school_staff());

drop policy if exists chat_messages_read on public.chat_messages;
drop policy if exists chat_messages_write on public.chat_messages;
drop policy if exists chat_messages_insert on public.chat_messages;
drop policy if exists chat_messages_update on public.chat_messages;
create policy chat_messages_read on public.chat_messages for select to authenticated using (true);
create policy chat_messages_insert on public.chat_messages for insert to authenticated with check (true);
create policy chat_messages_update on public.chat_messages for update to authenticated using (public.is_school_staff()) with check (public.is_school_staff());

grant usage on schema public to anon, authenticated;
grant select, insert, update on
  public.school_settings,
  public.students,
  public.staff,
  public.announcements,
  public.materials,
  public.permissions,
  public.journals,
  public.scan_history,
  public.violations,
  public.piket_logs,
  public.chat_messages
to authenticated;

revoke all on
  public.school_settings,
  public.students,
  public.staff,
  public.announcements,
  public.materials,
  public.permissions,
  public.journals,
  public.scan_history,
  public.violations,
  public.piket_logs,
  public.chat_messages
from anon;

alter table public.school_settings replica identity full;
alter table public.students replica identity full;
alter table public.staff replica identity full;
alter table public.announcements replica identity full;
alter table public.materials replica identity full;
alter table public.permissions replica identity full;
alter table public.journals replica identity full;
alter table public.scan_history replica identity full;
alter table public.violations replica identity full;
alter table public.piket_logs replica identity full;
alter table public.chat_messages replica identity full;

alter table public.chat_messages add column if not exists member_id uuid;
alter table public.chat_messages alter column member_id set default auth.uid();
alter table public.announcements add column if not exists member_id uuid;
alter table public.announcements alter column member_id set default auth.uid();
alter table public.materials add column if not exists member_id uuid;
alter table public.materials alter column member_id set default auth.uid();
alter table public.permissions add column if not exists member_id uuid;
alter table public.permissions alter column member_id set default auth.uid();

do $$
declare
  t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array[
      'school_settings', 'students', 'staff', 'announcements', 'materials',
      'permissions', 'journals', 'scan_history', 'violations', 'piket_logs', 'chat_messages'
    ]
    loop
      begin
        execute format('alter publication supabase_realtime add table public.%I', t);
      exception
        when duplicate_object then null;
        when undefined_object then null;
      end;
    end loop;
  end if;
end;
$$;

insert into public.school_settings (id, school_name, academic_year, semester, address)
values ('main', 'MTS NEGERI 2 BANDUNG', '2026 / 2027', 'Ganjil', 'Kabupaten Bandung, Jawa Barat')
on conflict (id) do nothing;

insert into public.students (id, name, nis, nisn, gender, class_name, initials, attendance, sholat, points, score) values
  ('S01', 'ADITYA PRATAMA', '20260801', '0099000001', 'Laki-laki', 'FASE D 8F', 'AA', 'Hadir', 'Hadir', 100, 88),
  ('S02', 'BELLA SAFIRA', '20260802', '0099000002', 'Perempuan', 'FASE D 8F', 'AN', 'Hadir', 'Hadir', 100, 92),
  ('S03', 'CANDRA WIJAYA', '20260803', '0099000003', 'Laki-laki', 'FASE D 8F', 'AB', 'Hadir', 'Hadir', 95, 85),
  ('S04', 'DIAN APRILIA', '20260804', '0099000004', 'Perempuan', 'FASE D 8F', 'NP', 'Sakit', 'Udzur', 100, 90),
  ('S05', 'EGA MAHENDRA', '20260814', '0099000005', 'Laki-laki', 'FASE D 8F', 'RA', 'Hadir', 'Hadir', 100, 91),
  ('S06', 'FITRI AMALIA', '20260815', '0099000006', 'Perempuan', 'FASE D 8F', 'SZ', 'Hadir', 'Hadir', 100, 94),
  ('S07', 'GHIFARI RAMADHAN', '20260816', '0099000007', 'Laki-laki', 'FASE D 8F', 'MF', 'Izin', 'Hadir', 98, 84),
  ('S08', 'HALIMAH ZAHRA', '20260817', '0099000008', 'Perempuan', 'FASE D 8F', 'SA', 'Hadir', 'Udzur', 100, 89)
on conflict (id) do nothing;

insert into public.staff (id, name, nip, role, subject, phone, initials) values
  ('G01', 'HJ. LATIFAH ZAHRA, S.Pd', '198005152006042001', 'Guru', 'Bahasa Arab', '0812-0000-0101', 'HS'),
  ('G02', 'AHMAD SYAFIQ, S.Pd', '198302202010011002', 'Guru', 'Matematika', '0813-0000-0202', 'AS'),
  ('G03', 'AGUS PRASETYO, S.Pd', '197904112005011003', 'Guru', 'IPA Terpadu', '0812-0000-0303', 'AG'),
  ('G04', 'ABDUL HAKIM, S.Ag', '197608212007011004', 'Guru', 'Akidah Akhlak', '0857-0000-0404', 'AO'),
  ('G05', 'YAYAT RUHIYAT, S.Pd.I', '198506212011011005', 'Guru', 'SKI & Wali Kelas 8F', '0821-0000-0505', 'AY'),
  ('T01', 'DONI PRASETYO, S.Kom', '199105052019031006', 'TU', 'Operator & Administrasi', '0812-0000-0606', 'DK'),
  ('T02', 'RATNA KUMALA, S.E', '198909142015032007', 'TU', 'Bendahara & Kepegawaian', '0813-0000-0707', 'RM')
on conflict (id) do nothing;

insert into public.materials (id, title, subject, teacher, date_label, summary) values
  ('M01', 'Hiwar (Percakapan) Sehari-hari di Madrasah', 'B. ARAB', 'HJ. LATIFAH ZAHRA, S.Pd', '16 Des 2026', 'Kosakata dan dialog bahasa Arab seputar aktivitas belajar di kelas dan perpustakaan.'),
  ('M02', 'Meneladani Akhlak Terpuji kepada Sesama', 'AKIDAH AKHLAK', 'ABDUL HAKIM, S.Ag', '15 Des 2026', 'Pengertian husnuzan, tawadhu, tasamuh, dan taawun beserta contoh penerapan di sekolah.'),
  ('M03', 'Sistem Persamaan Linear Dua Variabel (SPLDV)', 'MATEMATIKA', 'AHMAD SYAFIQ, S.Pd', '14 Des 2026', 'Metode substitusi dan eliminasi untuk menyelesaikan soal cerita SPLDV.')
on conflict (id) do nothing;

insert into public.permissions (id, applicant, role, type, date_label, reason, status) values
  ('P01', 'DIAN APRILIA', 'Siswa • FASE D 8F', 'Sakit', '18 Des 2026', 'Demam dan surat keterangan dokter terlampir.', 'Disetujui'),
  ('P02', 'GHIFARI RAMADHAN', 'Siswa • FASE D 8F', 'Izin', '18 Des 2026', 'Menghadiri acara pernikahan kakak kandung.', 'Menunggu')
on conflict (id) do nothing;

insert into public.journals (id, date_label, class_name, subject, topic, present_count, total_count, notes) values
  ('J01', '18 Des 2026', 'FASE D 8F', 'Bahasa Arab', 'Bab 3: Al-Hiwar fil Madrasah', 30, 32, 'Siswa aktif mempraktikkan percakapan berpasangan.'),
  ('J02', '17 Des 2026', 'FASE D 8E', 'Bahasa Arab', 'Qawaid: Fiil Mudhari', 31, 31, 'Latihan soal tashrif fiil mudhari selesai dengan baik.')
on conflict (id) do nothing;

insert into public.scan_history (id, student_name, nis, class_name, scan_time, scan_type) values
  ('SC01', 'EGA MAHENDRA', '20260814', 'FASE D 8F', '06:52 WIB', 'Scan QR Kartu Pelajar')
on conflict (id) do nothing;

insert into public.violations (id, student_name, class_name, type, points, date_label) values
  ('V01', 'CANDRA WIJAYA', 'FASE D 8F', 'Terlambat masuk gerbang 10 menit', -5, '16 Des 2026')
on conflict (id) do nothing;

insert into public.piket_logs (id, log_time, officer, note) values
  ('PK01', '07:05 WIB', 'HJ. LATIFAH ZAHRA, S.Pd', 'Penyambutan siswa di gerbang utama berjalan tertib dan kondusif.')
on conflict (id) do nothing;

insert into public.chat_messages (id, sender, role, msg_time, "text") values
  ('C01', 'YAYAT RUHIYAT, S.Pd.I', 'Wali Kelas 8F', '07:30', 'Assalamualaikum Bapak/Ibu guru, mohon info kehadiran jam pertama kelas 8F.'),
  ('C02', 'HJ. LATIFAH ZAHRA, S.Pd', 'Guru Mapel', '07:35', 'Waalaikumsalam Pak Ayi, kelas 8F sudah siap belajar. 2 siswa izin/sakit sudah tercatat di sistem.')
on conflict (id) do nothing;

insert into public.announcements (id, author, author_initial, timestamp_label, category, "text", poster) values
  ('1', 'YAYAT RUHIYAT, S.Pd.I', 'A', '28 Oct 2026, 07:47', 'Prestasi & Pramuka', 'Selamat kepada Ananda Rahmat Hidayat menjadi salah satu perwakilan dari Kecamatan Pasir Jambu dalam kegiatan JOTA-JOTI tingkat Kabupaten Bandung.', '{"badge":"GERAKAN PRAMUKA • WORLD SCOUT","title":"JOTA-JOTI 2026","subtitle":"Jamboree on the Air – Jamboree on the Internet","highlights":["Radio Amatir","Internet","Persahabatan Dunia","Berbagi Pengalaman"]}'::jsonb),
  ('2', 'HJ. LATIFAH ZAHRA, S.Pd', 'H', '17 Des 2026, 08:15', 'Akademik', 'Diinformasikan kepada seluruh siswa kelas FASE D 8F agar membawa Kartu Pelajar Digital (QR Code) untuk presensi masuk kelas dan kegiatan Sholat Dzuhur berjamaah.', null)
on conflict (id) do nothing;

drop trigger if exists chat_messages_rate_guard on public.chat_messages;
create trigger chat_messages_rate_guard
  before insert on public.chat_messages
  for each row execute function public.enforce_write_rate();

drop trigger if exists permissions_rate_guard on public.permissions;
create trigger permissions_rate_guard
  before insert on public.permissions
  for each row execute function public.enforce_write_rate();

drop trigger if exists announcements_rate_guard on public.announcements;
create trigger announcements_rate_guard
  before insert on public.announcements
  for each row execute function public.enforce_write_rate();

drop trigger if exists materials_rate_guard on public.materials
;
create trigger materials_rate_guard
  before insert on public.materials
  for each row execute function public.enforce_write_rate();

insert into public.app_members (auth_user_id, display_name, role)
select id, coalesce(nullif(trim(raw_user_meta_data->>'name'), ''), 'Administrator'), 'admin'
from auth.users
where email = 'admin@anahadir.app'
on conflict (auth_user_id) do nothing;

commit;
