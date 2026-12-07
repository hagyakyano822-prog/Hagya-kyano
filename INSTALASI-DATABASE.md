# INSTALASI DATABASE SUPABASE — CV HAGYA KYANO (v2.1)

Panduan resmi pemasangan database, autentikasi, dan storage untuk website
CV HAGYA KYANO. Waktu pengerjaan: ± 15 menit.

**Satu berkas SQL untuk semuanya:** `DATABASE_SUPABASE.sql` (di folder yang sama
dengan panduan ini). Tidak perlu berkas SQL lain.

---

## Bagian A — Buat Project Supabase (lewati bila sudah ada)

1. Buka <https://supabase.com> → **Sign up** (boleh memakai akun GitHub).
2. **New project**:
   - Name: `cv-hagya-kyano` (bebas)
   - Database Password: buat kuat, **simpan di pengelola kata sandi** (dipakai
     hanya untuk akses DB langsung — TIDAK dipakai website)
   - Region: **Singapore** (terdekat dari Indonesia)
3. Tunggu provisioning ± 2 menit.

## Bagian B — Jalankan DATABASE_SUPABASE.sql (WAJIB)

1. Dashboard Supabase → **SQL Editor** → **New query**.
2. Buka berkas `DATABASE_SUPABASE.sql` dengan teks editor, **salin seluruh isinya**,
   tempel ke kotak SQL Editor, klik **Run**.
3. Hasil yang benar: **"Success. No rows returned"** — tanpa error.
4. Skrip ini membuat seluruh kebutuhan aplikasi:

| Komponen | Detail |
|---|---|
| Tabel | `profiles`, `projects`, `experiences`, `project_documents`, `company_documents`, `project_finances`, `project_progress`, `activity_logs`, `site_settings`, `pages`, `news`, `gallery`, `messages` |
| Indeks | 15 indeks (tahun, status, proyek FK, kategori, pesan, dst.) |
| Trigger otomatis | `updated_at` di semua tabel ber-timestamp; profil pengguna dibuat otomatis saat ada user baru di Authentication |
| Trigger keamanan | Anti-eskalasi peran (UPDATE + INSERT), proteksi Super Admin terakhir, validasi pesan kontak publik |
| RLS | **Aktif di seluruh 13 tabel** — anon hanya boleh INSERT pesan kontak & membaca konten yang dipublikasikan |
| Storage | Bucket **privat** `arsip-perusahaan` + 4 kebijakan yang memeriksa identitas & peran pengguna aktif |

5. Skrip **idempoten** — aman dijalankan ulang kapan pun (mis. setelah update aplikasi).

## Bagian C — Buat Administrator Pertama

1. Dashboard → **Authentication → Users → Add user**.
   - Email: email Anda yang sebenarnya (dipakai untuk reset password).
   - Password: buat sendiri (disarankan 10+ karakter, campuran huruf besar/kecil/angka —
     sama seperti kebijakan aplikasi). **Tidak ada password bawaan dari sistem.**
   - Centang **Auto Confirm User**.
2. Profil pengguna dibuat **otomatis** oleh trigger dengan peran awal `staf`.
3. Angkat menjadi **Super Admin** — dua cara:
   - **Cara SQL:** di bagian 10 `DATABASE_SUPABASE.sql` ada blok SEED. Ganti email
     di dalamnya menjadi email Anda, hapus tanda `--` pada perintah `update`,
     lalu Run di SQL Editor.
   - **Cara aplikasi:** login ke dashboard dengan akun lain yang sudah admin →
     **Pengguna & Hak Akses → Muat Pengguna dari Cloud** → ubah peran.
     (Untuk akun pertama, gunakan Cara SQL.)

## Bagian D — Ambil Kredensial untuk Website

1. Dashboard → **Project Settings → API**.
2. Salin dua hal ini:
   - **Project URL** — bentuknya `https://xxxxxxxxxxxx.supabase.co`
   - **anon public key** — token panjang berawalan `eyJ...`
3. **JANGAN** salin `service_role` key — aplikasi menolaknya secara otomatis dan
   menampilkan peringatan. service_role hanya untuk alat server/backup.

## Bagian E — Sambungkan Website ke Supabase

1. Buka website → `#/login` → masuk sebagai administrator.
2. Dashboard Admin → **Supabase (Cloud)**.
3. Isi **Project URL** dan **Anon public key** → centang **Aktifkan mode Supabase** → **Simpan**.
4. Klik **Uji Koneksi**. Hasil yang benar:
   > `OK: Koneksi Supabase OK — tabel & bucket privat "arsip-perusahaan" siap.`
5. Klik **Dorong ke Supabase** untuk mengirim data lokal (proyek, pengalaman,
   keuangan, berita, galeri, halaman, konten situs) ke cloud, lalu **Sinkron Sekarang**.

## Bagian F — Verifikasi Keamanan (checklist)

Jalankan di **SQL Editor** dan pastikan hasilnya sesuai:

```sql
-- 1. Semua tabel sensitif sudah RLS aktif (13 baris, semua rowsecurity = true)
select tablename, rowsecurity from pg_tables
 where schemaname = 'public' order by tablename;

-- 2. Daftar kebijakan RLS (harus ada 33 kebijakan)
select tablename, count(*) from pg_policies
 where schemaname = 'public' group by tablename order by tablename;

-- 3. Bucket privat (public = f)
select id, public from storage.buckets where id = 'arsip-perusahaan';

-- 4. Trigger profil otomatis terpasang
select tgname from pg_trigger where tgrelid = 'auth.users'::regclass and not tgisinternal;

-- 5. Peran Anda sendiri
select email, role, active from public.profiles;
```

**Uji penolakan akses (RLS bekerja):**
- Tanpa login, aplikasi publik hanya menampilkan konten yang dipublikasikan.
- `GET {PROJECT_URL}/rest/v1/project_documents` tanpa token → **kosong/401**.
- `GET {PROJECT_URL}/storage/v1/object/public/arsip-perusahaan/test.txt` → **404/400**
  (bucket privat tidak punya jalur publik).
- Pengguna baru tanpa peran admin mencoba mengubah perannya sendiri via API → **error
  dari trigger** `Hanya Super Admin/Administrator yang dapat mengubah peran...`.
- Pengguna yang dinonaktifkan (kolom `active = false`) → seluruh kebijakan RLS
  menolak datanya meskipun masih menyimpan token sesi lama.

## Bagian G — Peran & Hak Akses

| Peran | Nilai di DB | Ringkasan hak |
|---|---|---|
| Super Admin | `superadmin` | Semua modul + pengguna + pengaturan + Supabase |
| Administrator | `administrator` | Semua modul kecuali menonaktifkan Super Admin |
| Manajer Proyek | `manajer` | Proyek, pengalaman, keuangan, dokumen, berita, galeri, pesan |
| Staf Dokumen | `staf` | Dokumen (proyek & perusahaan), pengalaman, galeri, pesan — **tanpa keuangan** |
| Pimpinan/Pemantau | `pimpinan` | Lihat proyek, dokumen, keuangan, laporan (read-only) |

Perubahan peran/status hanya mungkin oleh Super Admin/Administrator dan
**divalidasi di database** (trigger + RLS), bukan hanya JavaScript.

## Bagian H — Storage Arsip

- Bucket `arsip-perusahaan` bersifat **privat** (tanpa akses publik sama sekali).
- Dokumen proyek: `projects/<id-proyek>/<id-dokumen>-<nama-berkas>`.
- Dokumen perusahaan: `perusahaan/<id-dokumen>-<nama-berkas>`.
- Unduhan memakai **signed URL berlaku 10 menit** yang dibuat aplikasi untuk
  pengguna yang login dan berwenang.
- Menghapus dokumen di dashboard akan menghapus objek Storage + baris tabelnya.

## Bantuan Cepat

| Gejala | Penyebab umum | Solusi |
|---|---|---|
| Uji koneksi: gagal di tabel | SQL belum dijalankan | Jalankan `DATABASE_SUPABASE.sql` |
| Uji koneksi: tabel OK tapi bucket gagal | Bucket belum ada | Jalankan ulang seluruh SQL (idempoten) |
| Sinkronisasi gagal `new row violates row-level security` | Peran Anda bukan editor / akun nonaktif | Periksa peran di `profiles`, aktifkan akun |
| Login: "Akun Anda dinonaktifkan" | `profiles.active = false` | Aktifkan lewat halaman Pengguna (admin lain) atau SQL |
| Lupa password admin | — | Halaman login → **Lupa password?** (email reset dikirim Supabase) |
| Email reset tidak masuk | Project baru: SMTP default terbatas | Supabase Dashboard → Authentication →SMTP / cek folder spam |

---
*Paket v2.1 · `DATABASE_SUPABASE.sql` adalah satu-satunya skrip instalasi resmi —
berkas di folder `supabase/` (schema.sql, storage.sql) hanya penunjuk ke berkas ini.*
