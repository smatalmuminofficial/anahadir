# AnaHadir

Sistem presensi dan monitoring kehadiran sekolah. Satu halaman statis (`index.html`) dengan Supabase sebagai basis data, autentikasi, dan aturan akses.

## Isi aplikasi

- Login email dan kata sandi lewat Supabase Auth.
- Peran pengguna: `admin`, `guru`, `karyawan`, `siswa`.
- Siswa memakai portal mobile: presensi masuk/pulang, pengajuan izin, jadwal, kalender, notifikasi, riwayat.
- Admin dan staf memakai konsol desktop: dashboard, manajemen akun, presensi harian, verifikasi izin, jadwal, kalender, informasi sekolah.
- Waktu presensi memakai jam server (`Asia/Jakarta`), bukan jam perangkat.
- Validasi lokasi memakai GPS dan radius sekolah (opsional, diatur admin).
- RLS ketat: siswa hanya bisa membaca data miliknya; staf membaca data sekolah; penulisan data induk hanya admin.

## Struktur berkas

| Berkas | Fungsi |
| --- | --- |
| `index.html` | Seluruh tampilan dan logika aplikasi |
| `schema.sql` | Skema tabel, indeks, dan seed awal |
| `supabase/migrations/202612160001_phase1_auth_rls.sql` | Fungsi auth, RPC presensi, dan policy RLS produksi |
| `scripts/build-env.mjs` | Menyisipkan URL dan anon key Supabase saat build |
| `vercel.json` | Konfigurasi deploy Vercel (`dist`) |

## Menyiapkan database

1. Buat project Supabase.
2. Jalankan `schema.sql` di SQL Editor.
3. Jalankan `supabase/migrations/202612160001_phase1_auth_rls.sql` di SQL Editor. Migrasi ini aman dijalankan ulang.
4. Pastikan satu baris `school_settings` sudah ada (seed di `schema.sql`).

Migrasi menambahkan fungsi `claim_member`, `submit_attendance`, `review_leave`, policy RLS per peran, dan kolom `school_lat` / `school_lng`.

## Membuat akun admin pertama

Akun auth dan data anggota adalah dua hal terpisah. Alur yang dipakai:

1. Admin sekolah membuat baris anggota dengan email yang akan dipakai:

   ```sql
   insert into public.members (role, full_name, email)
   values ('admin', 'Nama Admin', 'admin@sekolah.sch.id');
   ```

2. Buka aplikasi, pilih **Daftar**, lalu daftar dengan email tersebut.
3. Konfirmasi email jika project Supabase mewajibkan konfirmasi.
4. Masuk. Fungsi `claim_member` akan menautkan akun auth ke baris anggota berdasarkan email.

Jika akun auth sudah ada lebih dulu, tautkan manual:

```sql
update public.members
set auth_user_id = (select id from auth.users where email = 'admin@sekolah.sch.id')
where email = 'admin@sekolah.sch.id';
```

Setelah admin pertama bisa masuk, akun siswa, guru, dan karyawan ditambahkan dari menu **Manajemen Akun**. Pengguna kemudian mendaftar sendiri dengan email yang sudah didaftarkan admin.

Penting: siapa pun yang mendaftar dengan email anggota lebih dulu akan menautkan akun ke data anggota tersebut. Daftarkan hanya email orang yang tepat, atau buat akun auth langsung dari dashboard Supabase lalu tautkan dengan SQL di atas.

## Menjalankan lokal

```bash
npm install
```

Buat `.env` (tidak ikut ter-commit):

```env
SUPABASE_URL=https://xxxx.supabase.co
SUPABASE_ANON_KEY=anon-key-dari-dashboard-supabase
```

Build lalu buka `dist/index.html` lewat server statis:

```bash
npm run build
npx serve dist
```

Build wajib lewat `npm run build` karena URL dan anon key disisipkan ke `dist/index.html`.

## Deploy ke Vercel

1. Set environment variable di Vercel untuk Production dan Preview:
   - `SUPABASE_URL`
   - `SUPABASE_ANON_KEY`
2. Build command: `npm run build`
3. Output directory: `dist`

Jangan pernah memakai `service_role` key di aplikasi ini. Hanya anon key yang boleh berada di browser.

## Aturan presensi

- Jam masuk/keluar per peran diatur di menu **Kalender** (admin).
- Presensi masuk setelah jam masuk dihitung `Terlambat`.
- Presensi ganda pada hari yang sama ditolak server.
- Presensi pulang hanya bisa setelah presensi masuk.
- Jika latitude/longitude sekolah diisi, presensi di luar radius ditolak.
- Jika koordinat sekolah dikosongkan, validasi lokasi nonaktif; waktu server tetap dipakai.
- Izin yang disetujui mengisi status harian tanpa menimpa presensi yang sudah tercatat.

## Batasan yang diketahui

- Reset kata sandi dilakukan lewat dashboard Supabase Auth (belum ada halaman lupa kata sandi).
- Konfirmasi email mengikuti pengaturan project Supabase.
- Belum ada penandaan alpa otomatis; status alpa hanya dari data yang tercatat.
- Data presensi yang dimuat untuk rekap dibatasi 1000 catatan terbaru.
