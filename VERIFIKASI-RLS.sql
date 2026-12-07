-- ============================================================================
-- VERIFIKASI-RLS.sql — CV HAGYA KYANO v2.1
-- Jalankan di Supabase SQL Editor SETELAH DATABASE_SUPABASE.sql.
-- Semua kueri bersifat baca (SELECT) — tidak mengubah apa pun.
-- Semua hasil yang benar dicantumkan sebagai komentar di tiap kueri.
-- ============================================================================

-- 1) Seluruh tabel sensitif harus rowsecurity = true (harus 13 baris, semua "t")
select tablename, rowsecurity
from pg_tables
where schemaname = 'public'
order by tablename;
-- Diharapkan: activity_logs, company_documents, experiences, gallery, messages,
-- news, pages, profiles, project_documents, project_finances, project_progress,
-- projects, site_settings  → rowsecurity = t (semua)

-- 2) Jumlah kebijakan RLS per tabel (total harus 33)
select tablename, count(*) as jumlah_kebijakan
from pg_policies
where schemaname = 'public'
group by tablename
order by tablename;

-- 3) Bucket arsip-perusahaan harus PRIVAT (public = f)
select id, public, created_at
from storage.buckets
where id = 'arsip-perusahaan';
-- Diharapkan: 1 baris, public = f

-- 4) Kebijakan Storage (harus 4: select/insert/update/delete berbasis peran aktif)
select policyname, cmd, roles
from pg_policies
where schemaname = 'storage' and tablename = 'objects'
order by policyname;
-- Diharapkan: hk_arsip_select (SELECT, authenticated), hk_arsip_insert (INSERT),
--              hk_arsip_update (UPDATE), hk_arsip_delete (DELETE)
-- Definisinya harus memuat hk_is_active() dan hk_is_staff()/hk_is_editor()

-- 5) Trigger keamanan pada tabel profiles (harus 2)
select tgname from pg_trigger
where tgrelid = 'public.profiles'::regclass and not tgisinternal;
-- Diharapkan: trg_profiles_guard (UPDATE), trg_profiles_insert_guard (INSERT)

-- 6) Trigger validasi pesan kontak (harus 1)
select tgname from pg_trigger
where tgrelid = 'public.messages'::regclass and not tgisinternal;
-- Diharapkan: trg_messages_guard

-- 7) Trigger pembuatan profil otomatis pada auth.users (harus 1)
select tgname from pg_trigger
where tgrelid = 'auth.users'::regclass and not tgisinternal;
-- Diharapkan: on_auth_user_created

-- 8) Fungsi pembantu (harus 7)
select proname from pg_proc
where pronamespace = 'public'::regnamespace
  and proname in ('hk_role','hk_is_admin','hk_is_staff','hk_is_editor','hk_is_active',
                  'hk_unique_username','guard_profiles_update','guard_profiles_insert',
                  'guard_messages_insert','handle_new_user','set_updated_at')
order by proname;
-- Diharapkan: 10 fungsi tercantum

-- 9) Profil pengguna & peran (audit manual — periksa peran admin Anda di sini)
select email, username, role, active, created_at
from public.profiles
order by created_at;

-- 10) Pengguna yang TIDAK memiliki profil (harus 0 baris — backfill bekerja)
select u.id, u.email
from auth.users u
left join public.profiles p on p.id = u.id
where p.id is null;
-- Diharapkan: 0 baris
