# Project Instructions — Aplikasi Administrasi Guru & Siswa

## Arsitektur

- Single-file web app: `index.html` (Tailwind CSS CDN + Supabase JS Client v2 dari CDN).
- Tidak ada build tool, bundler, atau framework. Semua state aplikasi ada di `localStorage`.
- `index.html` membaca kredensial Supabase dari `<meta name="supabase-url">` dan `<meta name="supabase-anon-key">`.
- Mesin Auto-Sync (bagian 9 di `index.html`) memakai antrean `localStorage` (`smart_school_sync_queue_v2`), flush tiap 15 detik, saat `online`, saat tab kembali terlihat, dan subscribe Supabase Realtime.
- Semua penulisan ke Supabase memakai `upsert` dengan primary key `id` bertipe `text`.

## Database

- Skema lengkap ada di `supabase/schema.sql`: 11 tabel (`school_settings`, `students`, `staff`, `announcements`, `materials`, `permissions`, `journals`, `scan_history`, `violations`, `piket_logs`, `chat_messages`), kebijakan RLS, index, publikasi Realtime, dan data awal.
- Kolom mengikuti payload `enqueueSync` di `index.html`. Nama kolom snake_case (`class_name`, `date_label`, `scan_time`, `msg_time`, `text`, dan seterusnya). Jangan ganti nama kolom tanpa memperbarui payload di `index.html`.
- RLS aktif. Role `anon` tidak memiliki hak apa pun pada tabel aplikasi; hanya role `authenticated` dari login Supabase yang diberi `SELECT`, `INSERT`, dan `UPDATE`. Aplikasi memaksa login sebelum sinkronisasi cloud aktif. Peran (`admin`/`guru`/`siswa`) belum dipisah per pengguna; semua user terautentikasi punya akses setara.

## Environment

- `.env` berisi `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `APP_LOGIN_EMAIL`, `APP_LOGIN_PASSWORD`.
- `SUPABASE_ACCESS_TOKEN` tidak disimpan di proyek; token disimpan di environment user Windows dan dibaca MCP lewat `{env:SUPABASE_ACCESS_TOKEN}`.
- Login aplikasi memakai Supabase Auth (email/kata sandi). Kredensial akun admin ada di `.env` (`APP_LOGIN_EMAIL` / `APP_LOGIN_PASSWORD`); ganti kata sandinya dari dashboard Supabase secara berkala.
- `.env` dan `dist/` sudah diabaikan `.gitignore`. Jangan pernah commit `.env` atau token apa pun.
- Kredensial hanya disuntikkan ke `dist/index.html` saat deploy. `index.html` di root harus tetap memiliki `<meta ... content="" />` yang kosong.
- MCP server `supabase` mengambil token dari `{env:SUPABASE_ACCESS_TOKEN}`. Variabel itu harus tersedia di environment proses Kilo (set di shell atau OS). Jika MCP gagal autentikasi, minta pengguna mengekspor token lalu mulai ulang sesi; jangan menulis token ke `kilo.jsonc`.

## Alur Auto-Sync

Setiap perubahan pada `supabase/schema.sql` atau `index.html` disinkronkan lewat workflow `/auto-sync`:

1. Verifikasi `.env` lengkap.
2. Terapkan `supabase/schema.sql` ke proyek Supabase lewat MCP `supabase`.
3. Salin `index.html` ke `dist/index.html` dan suntikkan `SUPABASE_URL` serta `SUPABASE_ANON_KEY` ke tag `<meta>`.
4. Deploy dari root proyek ke Vercel produksi (`vercel.json` menyajikan `dist`) dan laporkan URL-nya.

## Aturan Kerja

- Jangan mengubah `index.html` kecuali diminta; workflow auto-sync hanya menyalin dan menyuntik kredensial.
- Jangan menjalankan `git commit`, `git push`, atau membuat PR tanpa permintaan eksplisit.
- Jangan menambahkan tool build baru (npm, Vite, dan sejenisnya) tanpa persetujuan; proyek ini sengaja tanpa build step.
