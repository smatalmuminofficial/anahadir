Otomasi Auto-Sync Supabase + Vercel dengan AI Agent (Kilo Code)

Sekarang sistem Auto-Sync Anda berjalan secara menyeluruh pada dua lapisan:

Runtime Auto-Sync (Di dalam index.html): Setiap aktivitas guru dan siswa (absensi, scan QR, jurnal, nilai, chat) otomatis tersimpan di antrean lokal (Offline Queue) lalu langsung disinkronkan secara otomatis (background sync tiap 15 detik, saat koneksi kembali online, dan melalui Supabase Realtime WebSocket).

DevOps & Database Auto-Sync (Dijalankan oleh AI Agent Kilo Code): Dengan konfigurasi di bawah ini, Anda cukup mengetik perintah /auto-sync di Kilo Code (VS Code atau CLI) agar agen AI otomatis menyinkronkan skema SQL ke Supabase, menyuntikkan .env ke build produksi, dan men-deploy pembaruan ke Vercel secara mandiri.

1. Struktur Folder Proyek untuk Kilo Code

Simpan file index.html Anda di dalam satu folder proyek (misalnya smart-school-app/), lalu biarkan Kilo Code (atau Anda) membuat struktur berikut:

smart-school-app/
├── .env                          # Menyimpan SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_ACCESS_TOKEN
├── .gitignore                    # Mengabaikan .env agar kunci rahasia tidak bocor ke GitHub
├── AGENTS.md                     # Aturan kerja proyek untuk AI Agent Kilo Code
├── index.html                    # Aplikasi utama (sudah mendukung injeksi <meta> & Auto-Sync)
├── supabase/
│   └── schema.sql                # Skema 11 tabel database + RLS + data awal
└── .kilo/
    ├── kilo.jsonc                # Konfigurasi MCP Server Supabase untuk Kilo Code
    └── commands/
        └── auto-sync.md          # Slash command /auto-sync untuk menjalankan sinkronisasi otomatis

2. Konfigurasi File Otomasi Kilo Code

A. .kilo/kilo.jsonc (Menghubungkan Kilo Code ke Supabase MCP)

Dengan file ini, agen AI Kilo Code dapat menjalankan kueri SQL, membuat tabel, dan memverifikasi isi database Supabase secara langsung dari chat:

{
  "$schema": "https://kilo.ai/config.schema.json",
  "mcp": {
    "supabase": {
      "type": "local",
      "command": [
        "npx",
        "-y",
        "@supabase/mcp-server-supabase@latest",
        "--access-token",
        "{env:SUPABASE_ACCESS_TOKEN}"
      ],
      "enabled": true,
      "timeout": 15000
    }
  }
}

B. AGENTS.md (Panduan Konteks Proyek untuk Kilo Code)

Letakkan di root proyek agar Kilo Code memahami cara menyinkronkan aplikasi tanpa merusak kode:

# Project Instructions — Aplikasi Administrasi Guru & Siswa

- **Arsitektur:** Single-file web app (`index.html`) menggunakan Tailwind CSS CDN dan Supabase JS Client v2.
- **Konfigurasi Supabase:** `index.html` membaca kredensial dari tag `<meta name="supabase-url">` dan `<meta name="supabase-anon-key">`, serta menggunakan mesin Auto-Sync (`localStorage` offline queue + Supabase Realtime).
- **Aturan Keamanan:** Jangan pernah melakukan `git commit` file `.env` yang berisi `SUPABASE_ACCESS_TOKEN` atau `VERCEL_TOKEN`.
- **Alur Auto-Sync:** Setiap perubahan pada `supabase/schema.sql` atau `index.html` harus disinkronkan menggunakan workflow `/auto-sync`.

C. .kilo/commands/auto-sync.md (Workflow /auto-sync Kilo Code)

Simpan file ini di .kilo/commands/auto-sync.md. Setelah tersimpan, Anda cukup mengetik /auto-sync di chat Kilo Code:

---
description: Sinkronisasi otomatis skema SQL Supabase, injeksi .env ke build, dan deploy ke Vercel
agent: code
---

# Workflow Auto-Sync Supabase + Vercel

Jalankan langkah-langkah berikut secara berurutan dan otomatis:

1. **Verifikasi Environment (`.env`):**
   - Pastikan file `.env` memiliki `SUPABASE_URL` dan `SUPABASE_ANON_KEY`. Pastikan `.env` sudah tercantum di `.gitignore`.
2. **Sinkronisasi Database Supabase:**
   - Jika MCP server `supabase` aktif, jalankan/verifikasi skema dari `supabase/schema.sql` pada proyek Supabase yang terhubung agar seluruh 11 tabel (`school_settings`, `students`, `staff`, `announcements`, `materials`, `permissions`, `journals`, `scan_history`, `violations`, `piket_logs`, `chat_messages`) tersedia dan aktif.
3. **Injeksi Kredensial ke Build Produksi (`dist/index.html`):**
   - Buat folder `dist/` jika belum ada, salin `index.html` ke `dist/index.html`, lalu ganti nilai kosong pada `<meta name="supabase-url" content="" />` dan `<meta name="supabase-anon-key" content="" />` di `dist/index.html` menggunakan nilai dari `.env` (biarkan `index.html` utama tetap bersih dari kunci).
4. **Auto-Deploy ke Vercel:**
   - Jalankan perintah terminal: `npx vercel deploy dist --prod --yes`
   - Laporkan URL produksi Vercel terbaru beserta status sinkronisasi database kepada pengguna.

3. Prompt Master (Salin & Tempel ke Chat Kilo Code)

Buka folder proyek Anda di VS Code, buka panel Kilo Code, pilih mode Code (atau Orchestrator), lalu tempelkan perintah berikut agar Kilo Code menyiapkan seluruh file di atas secara otomatis:

Tolong siapkan struktur otomatisasi Auto-Sync Supabase + Vercel untuk proyek ini berdasarkan index.html yang sudah ada:
1. Buat file `.gitignore` yang mengabaikan `.env` dan `dist/`.
2. Buat file `.env.example` dan `.env` dengan variabel `SUPABASE_URL`, `SUPABASE_ANON_KEY`, dan `SUPABASE_ACCESS_TOKEN`.
3. Ekstrak struktur 11 tabel SQL (`school_settings`, `students`, `staff`, `announcements`, `materials`, `permissions`, `journals`, `scan_history`, `violations`, `piket_logs`, `chat_messages`) beserta RLS policy-nya ke dalam `supabase/schema.sql`.
4. Buat konfigurasi MCP Supabase di `.kilo/kilo.jsonc`, panduan `AGENTS.md`, dan workflow slash command di `.kilo/commands/auto-sync.md` yang menyalin `index.html` ke `dist/index.html`, menyuntikkan `SUPABASE_URL` & `SUPABASE_ANON_KEY` dari `.env` ke tag `<meta>` di `dist/index.html`, lalu men-deploy folder `dist` ke Vercel menggunakan `npx vercel deploy dist --prod --yes`.
5. Setelah semua file dibuat, tanyakan kredensial `.env` saya atau langsung jalankan `/auto-sync` jika sudah terisi.

4. Menjalankan Auto-Sync Secara Otomatis via Terminal / CLI

Jika Anda menginstal Kilo CLI (npm install -g @kilocode/cli), Anda bahkan bisa memicu agen AI Kilo Code secara otomatis dari terminal atau Git hook (post-commit) setiap kali ada pembaruan kode:

# Jalankan workflow /auto-sync secara otomatis lewat Kilo Code CLI
kilo run "/auto-sync"