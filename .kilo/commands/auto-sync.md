---
description: Sinkronisasi otomatis skema SQL Supabase, injeksi .env ke build, dan deploy ke Vercel
agent: code
---

# Workflow Auto-Sync Supabase + Vercel

Jalankan langkah berikut secara berurutan. Hentikan dan laporkan ke pengguna jika ada langkah yang gagal; jangan lanjut ke deploy dengan build yang salah.

## 1. Verifikasi environment

- Pastikan ada file `.env` di root proyek dan berisi nilai tidak kosong untuk `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `APP_LOGIN_EMAIL`, dan `APP_LOGIN_PASSWORD`.
- `SUPABASE_ACCESS_TOKEN` tidak ada di `.env`; token dibaca dari environment user Windows.
- Pastikan `.env` tercantum di `.gitignore`.
- Jika ada nilai yang kosong, hentikan proses dan minta pengguna mengisi `.env`. Jangan mengarang kredensial.

## 2. Sinkronisasi database Supabase

- Gunakan MCP server `supabase`. Jika tool MCP tidak tersedia atau gagal autentikasi, hentikan dan minta pengguna memastikan `SUPABASE_ACCESS_TOKEN` ada di environment user (`setx SUPABASE_ACCESS_TOKEN <token>`) lalu mulai ulang sesi Kilo.
- Pilih proyek Supabase yang benar dengan `list_projects` (tanyakan ke pengguna jika ada lebih dari satu).
- Baca isi `supabase/schema.sql`, lalu terapkan sebagai migrasi dengan `apply_migration` (nama migrasi: `smart_school_schema`). File sudah idempoten (`create table if not exists`, `drop policy if exists`, `on conflict do nothing`), jadi aman dijalankan ulang.
- Verifikasi dengan `list_tables` bahwa 11 tabel tersedia: `school_settings`, `students`, `staff`, `announcements`, `materials`, `permissions`, `journals`, `scan_history`, `violations`, `piket_logs`, `chat_messages`.
- Jika RLS atau policy gagal dibuat, tampilkan error persisnya dan berhenti.

## 3. Build produksi dengan kredensial tersuntik

Jalankan di PowerShell dari root proyek:

```powershell
$envMap = @{}
Get-Content -LiteralPath .env | ForEach-Object {
  if ($_ -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$') {
    $envMap[$matches[1]] = $matches[2].Trim('"').Trim("'")
  }
}
$url = $envMap['SUPABASE_URL']
$key = $envMap['SUPABASE_ANON_KEY']
if (-not $url -or -not $key) { throw 'SUPABASE_URL / SUPABASE_ANON_KEY kosong di .env' }

New-Item -ItemType Directory -Path dist -Force | Out-Null
$html = Get-Content -LiteralPath index.html -Raw
$html = [regex]::Replace($html, '(<meta\s+name="supabase-url"\s+content=")[^"]*(")', { param($m) $m.Groups[1].Value + $url + $m.Groups[2].Value })
$html = [regex]::Replace($html, '(<meta\s+name="supabase-anon-key"\s+content=")[^"]*(")', { param($m) $m.Groups[1].Value + $key + $m.Groups[2].Value })
[System.IO.File]::WriteAllText((Join-Path (Get-Location) 'dist/index.html'), $html, (New-Object System.Text.UTF8Encoding($false)))
```

- Verifikasi `dist/index.html` memuat nilai `SUPABASE_URL` dan anon key yang benar pada kedua tag `<meta>`.
- Jangan menyalin balik kredensial ke `index.html` di root.

## 4. Deploy ke Vercel

```powershell
$env:VERCEL_TOKEN = (Get-Content -LiteralPath .env | Where-Object { $_ -match '^\s*VERCEL_TOKEN\s*=' } | ForEach-Object { ($_ -replace '^\s*VERCEL_TOKEN\s*=\s*', '').Trim('"').Trim("'") })
npx vercel deploy --prod --yes --project anahadir --scope eduportal2
```

- Deploy dari root proyek, bukan dari `dist`. `vercel.json` sudah mengatur `outputDirectory: "dist"` dan `buildCommand: ""`; men-deploy `dist` langsung akan memicu build lama dan gagal.
- Jika CLI belum login, jalankan `npx vercel login` lebih dulu.
- Laporkan kepada pengguna: URL produksi terbaru, jumlah tabel yang terverifikasi, dan sisa item antrean offline jika ada.
