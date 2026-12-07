# CV HAGYA KYANO — Source Code Final (v2.1.0 build `hostinger-final`)

Website resmi **CV HAGYA KYANO** — badan usaha pekerjaan konstruksi kualifikasi Kecil,
subklasifikasi **BG006 Konstruksi Gedung Pendidikan (KBLI 41016)** — kontraktor dan leveransir.

Versi ini adalah hasil **audit final** atas build 2.0.0: seluruh temuan diperbaiki langsung pada
berkas, diuji di peramban nyata (desktop & mobile), dan didokumentasikan pada
`dokumen/LAPORAN-AUDIT-FINAL.md`. Tidak ada fitur yang dihapus; tidak ada desain yang diubah;
tidak ada password atau API key tertanam.

## Struktur Paket

```
CV-HAGYA-KYANO-SOURCE-CODE-FINAL.zip
├── situs/                        ← SELURUH website (siap upload ke public_html)
│   ├── index.html                ← aplikasi lengkap (HTML+CSS+JS, 1 berkas)
│   ├── .htaccess                 ← konfigurasi Apache/Hostinger
│   ├── 404.html                  ← halaman 404 berbrand
│   ├── robots.txt                ← aturan indeks + Sitemap
│   ├── sitemap.xml               ← peta situs (ganti domain placeholder)
│   └── public/
│       ├── logo/logo.svg         ← logo resmi
│       └── img/ (13 berkas)      ← hero, galeri, layanan (teroptimasi)
├── supabase/
│   ├── DATABASE_SUPABASE.sql     ← instalasi DB resmi (13 tabel + RLS + trigger)
│   └── VERIFIKASI-RLS.sql        ← pemeriksaan pasca-instalasi (read-only)
├── dokumen/
│   ├── LAPORAN-AUDIT-FINAL.md    ← laporan audit final (v2.1.0)
│   ├── CHANGELOG.md              ← riwayat perubahan
│   ├── LAPORAN_AUDIT.md          ← riwayat audit sebelumnya (v2.0.0)
│   ├── LAPORAN_PENGUJIAN.md      ← riwayat pengujian sebelumnya
│   ├── PANDUAN-UPLOAD-HOSTINGER.pdf ← panduan instalasi sampai online
│   ├── PANDUAN_SUPABASE.md       ← DB, Auth, Storage
│   ├── PANDUAN_UPLOAD_HOSTINGER.md
│   ├── PANDUAN_SSL_HTTPS.md
│   ├── PANDUAN_DOMAIN.md
│   └── PANDUAN_LOGIN_PERTAMA.md
└── README.md                     ← berkas ini
```

## Cara Menjalankan untuk Pengembangan Lokal

Cukup server statis apa pun — **tidak butuh Node.js, tidak butuh npm install/build**:

```bash
# contoh dengan Python
cd situs && python3 -m http.server 8080
# lalu buka http://localhost:8080
```

Atau buka `situs/index.html` langsung dari browser (sebagian fitur unggah berkas lebih baik
lewat server lokal karena batasan `file://`).

## Perbedaan Paket Deployment vs Source

- **Deployment** (`HOSTINGER-CV-HAGYA-KYANO-FINAL.zip`) = isi folder `situs/` saja, flat,
  tanpa dokumentasi/SQL — itulah satu-satunya paket yang diekstrak ke `public_html`.
- **Source** (paket ini) = untuk pemeliharaan: seluruh kode + SQL Supabase + seluruh dokumentasi.
- Tidak ada `server.js`/`package.json` di paket final: versi lama memakai server Node hanya
  untuk pengembangan lokal; build 2.x sepenuhnya statis dan tidak membutuhkannya (lihat
  CHANGELOG).

## Keamanan (Ringkas)

- Tidak ada password bawaan; akun admin pertama dibuat lewat `#/setup` (PBKDF2-SHA256, 150k iterasi).
- Frontend hanya boleh memegang **Project URL + anon key** Supabase; `service_role` tidak pernah dipakai aplikasi.
- Dokumen tersimpan di bucket **privat** `arsip-perusahaan` + signed URL 10 menit.
- RLS + trigger anti-eskalasi peran di database; akun nonaktif langsung kehilangan akses data.

Lisensi konten milik CV HAGYA KYANO. Kode aplikasi dapat dimodifikasi bebas untuk kebutuhan
perusahaan.
