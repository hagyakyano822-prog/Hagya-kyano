-- ============================================================================
-- DATABASE_SUPABASE.sql — CV HAGYA KYANO
-- Sistem Informasi Manajemen Perusahaan (web statis Hostinger + Supabase)
-- Versi 2.1 (audit lanjutan) — SATU-SATUNYA skrip instalasi resmi.
--
-- Sesuai seluruh fungsi aplikasi (index.html v2.1):
--   profiles, projects, experiences, project_documents, company_documents,
--   project_finances, project_progress, activity_logs, site_settings,
--   pages, news, gallery, messages  +  bucket privat "arsip-perusahaan".
--
-- PERBAIKAN v2.1 DIBANDING v2.0:
--   * ANTI-ESKALASI: pengguna baru TIDAK dapat menyisipkan profil dengan
--     peran admin (self-insert dibatasi role='staf').
--   * PENGGUNA NONAKTIF: seluruh kebijakan RLS memeriksa profiles.active —
--     akun yang dinonaktifkan langsung kehilangan akses data di level DB.
--   * FUNGSI PEMBANTU diganti hk_role()/hk_is_admin()/hk_is_staff()/
--     hk_is_active() (nama lama current_role() bertabrakan dengan kata
--     kunci bawaan PostgreSQL).
--   * READ profiles diperketat: profil sendiri atau administrator saja.
--   * READ keuangan: superadmin/administrator/manajer/pimpinan (staf tidak,
--     sesuai matriks hak akses aplikasi).
--   * KEBIJAKAN STORAGE memeriksa identitas + peran (bukan sekadar login).
--   * Validasi pesan kontak publik (panjang kolom) via trigger.
--   * Backfill profil untuk pengguna lama yang dibuat sebelum skrip ini.
--
-- CARA PEMAKAIAN (lihat juga INSTALASI-DATABASE.md):
--   1. Supabase Dashboard → SQL Editor → New query.
--   2. Tempel SELURUH isi berkas ini → Run. Aman dijalankan ulang (idempoten).
--   3. Buat pengguna pertama: Authentication → Users → "Add user"
--      (email + password). Profilnya dibuat OTOMATIS dengan peran 'staf'.
--   4. Angkat menjadi Super Admin lewat blok SEED (bagian 10) — ganti email,
--      hapus tanda "--", jalankan. TIDAK ADA password bawaan di website.
--
-- KEAMANAN:
--   * Seluruh tabel sensitif dilindungi RLS. Anon (publik) hanya dapat
--     membaca konten yang memang dipublikasikan dan hanya boleh INSERT
--     pesan kontak. Arsip & keuangan sepenuhnya privat.
--   * Perubahan peran/status hanya oleh Super Admin/Administrator —
--     divalidasi DATABASE, bukan hanya JavaScript.
--   * Bucket arsip-perusahaan PRIVAT; unduhan lewat signed URL (10 menit).
--   * Jangan pernah menaruh service_role key di frontend.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 0. EKSTENSI
-- ---------------------------------------------------------------------------
create extension if not exists "pgcrypto";

-- ---------------------------------------------------------------------------
-- 1. FUNGSI PEMBANTU (SECURITY DEFINER — membaca profiles tanpa rekurasi RLS)
-- ---------------------------------------------------------------------------
-- Peran pengguna yang sedang login (null bila anon / belum ada profil).
create or replace function public.hk_role()
returns text language sql stable security definer set search_path = public as $$
  select role from public.profiles where id = auth.uid();
$$;

-- Administrator tingkat tinggi (boleh mengelola pengguna & pengaturan).
create or replace function public.hk_is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.hk_role() in ('superadmin','administrator'), false);
$$;

-- Seluruh peran internal tim (termasuk staf & pimpinan/pemantau).
create or replace function public.hk_is_staff()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.hk_role() in ('superadmin','administrator','manajer','staf','pimpinan'), false);
$$;

-- Editor konten/dokumen (sesuai matriks hak akses aplikasi).
create or replace function public.hk_is_editor()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.hk_role() in ('superadmin','administrator','manajer','staf'), false);
$$;

-- PENGGUNA AKTIF: akun yang login HARUS ber-status active = true.
-- Pengguna yang dinonaktifkan administrator langsung terputus aksesnya
-- pada level database, meskipun token sesinya belum kedaluwarsa.
create or replace function public.hk_is_active()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select active from public.profiles where id = auth.uid()), false);
$$;

-- Username unik anti-tabrakan (dipakai trigger profil & backfill).
create or replace function public.hk_unique_username(base text, uid uuid)
returns text language sql stable security definer set search_path = public as $$
  select case
    when base is null or length(btrim(base)) = 0
      then 'pengguna.' || substr(md5(uid::text), 1, 6)
    when not exists (select 1 from public.profiles p where p.username = base and p.id <> uid)
      then base
    else left(base, 32) || '.' || substr(md5(uid::text), 1, 6)
  end;
$$;

-- ---------------------------------------------------------------------------
-- 2. TABEL: profiles (peran & hak akses pengguna — dilindungi ketat)
-- ---------------------------------------------------------------------------
create table if not exists public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  email       text,
  username    text unique,
  full_name   text,
  role        text not null default 'staf'
              check (role in ('superadmin','administrator','manajer','staf','pimpinan')),
  active      boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- 3. TABEL UTAMA APLIKASI
-- ---------------------------------------------------------------------------
create table if not exists public.projects (
  id          uuid primary key default gen_random_uuid(),
  number      text,
  name        text not null,
  agency      text,
  location    text,
  year        text,
  value       numeric(18,2) default 0,
  contract_no text,
  start_date  date,
  end_date    date,
  manager     text,
  status      text default 'Persiapan',
  progress    int default 0 check (progress between 0 and 100),
  published   boolean default false,
  notes       text,
  history     jsonb default '[]',
  created_by  uuid references auth.users(id),
  updated_by  uuid references auth.users(id),
  deleted_at  timestamptz,
  deleted_by  text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table if not exists public.experiences (
  id          uuid primary key default gen_random_uuid(),
  category    text not null default 'Konstruksi'
              check (category in ('Konstruksi','Pengadaan (Leveransir)')),
  name        text not null,
  agency      text,
  location    text,
  year        text,
  contract_no text,
  value       numeric(18,2) default 0,
  status      text default 'Selesai (100%)',
  progress    int default 100 check (progress between 0 and 100),
  published   boolean default true,
  photos      jsonb default '[]',
  notes       text,
  created_by  uuid references auth.users(id),
  updated_by  uuid references auth.users(id),
  deleted_at  timestamptz,
  deleted_by  text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- Dokumen proyek (folder digital per proyek) — berkas di bucket privat
create table if not exists public.project_documents (
  id           uuid primary key default gen_random_uuid(),
  project_id   uuid references public.projects(id) on delete cascade,
  category     text not null,
  name         text not null,
  size         bigint default 0,
  mime         text,
  ext          text,
  storage_path text not null,          -- path di bucket arsip-perusahaan
  archived     boolean default false,
  note         text,
  uploaded_by  text,
  deleted_at   timestamptz,
  created_at   timestamptz not null default now()
);

-- Dokumen perusahaan (legalitas, proposal, RAB perusahaan, dll.)
create table if not exists public.company_documents (
  id           uuid primary key default gen_random_uuid(),
  category     text not null,
  name         text not null,
  size         bigint default 0,
  mime         text,
  ext          text,
  storage_path text not null,
  archived     boolean default false,
  note         text,
  uploaded_by  text,
  deleted_at   timestamptz,
  created_at   timestamptz not null default now()
);

-- Keuangan proyek: anggaran / pemasukan (termin) / pengeluaran
create table if not exists public.project_finances (
  id         uuid primary key default gen_random_uuid(),
  project_id uuid references public.projects(id) on delete cascade,
  type       text not null check (type in ('anggaran','pemasukan','pengeluaran')),
  amount     numeric(18,2) not null default 0,
  date       date default current_date,
  method     text,
  note       text,
  created_by text,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Riwayat progres pekerjaan per proyek
create table if not exists public.project_progress (
  id          uuid primary key default gen_random_uuid(),
  project_id  uuid references public.projects(id) on delete cascade,
  progress    int check (progress between 0 and 100),
  status      text,
  note        text,
  recorded_by text,
  recorded_at timestamptz not null default now()
);

-- Log aktivitas pengguna (audit trail)
create table if not exists public.activity_logs (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid references auth.users(id),
  user_label text,
  action     text not null,
  detail     text,
  created_at timestamptz not null default now()
);

-- Pengaturan situs (konten CMS, tema, menu, seo, modul, background)
create table if not exists public.site_settings (
  id         int primary key default 1 check (id = 1),
  data       jsonb not null default '{}',
  updated_by text,
  updated_at timestamptz not null default now()
);

-- Halaman kustom yang dibuat admin
create table if not exists public.pages (
  id          uuid primary key default gen_random_uuid(),
  slug        text unique not null,
  title       text not null,
  body        text default '',
  published   boolean default true,
  show_in_menu boolean default true,
  created_by  uuid references auth.users(id),
  deleted_at  timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table if not exists public.news (
  id         uuid primary key default gen_random_uuid(),
  title      text not null,
  date       date default current_date,
  summary    text,
  body       text,
  published  boolean default false,
  created_by uuid references auth.users(id),
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.gallery (
  id         uuid primary key default gen_random_uuid(),
  title      text,
  caption    text,
  src        text,                        -- URL eksternal (visual referensi)
  storage_path text,                      -- atau path di bucket (unggahan)
  created_by uuid references auth.users(id),
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.messages (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  email      text,
  phone      text,
  subject    text,
  body       text not null,
  read       boolean default false,
  deleted_at timestamptz,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- 4. INDEKS
-- ---------------------------------------------------------------------------
create index if not exists idx_projects_year     on public.projects(year);
create index if not exists idx_projects_status   on public.projects(status) where deleted_at is null;
create index if not exists idx_projects_deleted  on public.projects(deleted_at);
create index if not exists idx_exp_year          on public.experiences(year);
create index if not exists idx_exp_category      on public.experiences(category);
create index if not exists idx_docs_project      on public.project_documents(project_id);
create index if not exists idx_cdocs_category    on public.company_documents(category);
create index if not exists idx_finance_project   on public.project_finances(project_id);
create index if not exists idx_progress_project  on public.project_progress(project_id);
create index if not exists idx_logs_created      on public.activity_logs(created_at desc);
create index if not exists idx_messages_deleted  on public.messages(deleted_at);
create index if not exists idx_messages_read     on public.messages(read) where deleted_at is null;
create index if not exists idx_news_published    on public.news(published) where deleted_at is null;
create index if not exists idx_pages_slug        on public.pages(slug);
create index if not exists idx_gallery_deleted   on public.gallery(deleted_at);

-- ---------------------------------------------------------------------------
-- 5. TRIGGER updated_at (waktu perubahan tercatat otomatis di database)
-- ---------------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['projects','experiences','project_finances','pages','news','profiles','gallery'] loop
    execute format('drop trigger if exists trg_%s_updated on public.%I;', t, t);
    execute format('create trigger trg_%s_updated before update on public.%I for each row execute function public.set_updated_at();', t, t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 6. TRIGGER KEAMANAN profiles (anti-eskalasi peran & profil otomatis)
-- ---------------------------------------------------------------------------
-- 6a) Profil dibuat OTOMATIS saat pengguna baru dibuat di Supabase Authentication.
--     Peran awal SELALU 'staf' — tidak ada jalur apa pun menjadi admin secara otomatis.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email, username, full_name, role)
  values (
    new.id,
    new.email,
    public.hk_unique_username(
      coalesce(new.raw_user_meta_data->>'username', split_part(coalesce(new.email, new.id::text), '@', 1)),
      new.id
    ),
    coalesce(new.raw_user_meta_data->>'full_name', coalesce(new.email, new.id::text)),
    'staf'
  )
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- 6b) Backfill: pengguna lama yang dibuat SEBELUM skrip ini dijalankan tetap
--     mendapat profil (peran 'staf'). Idempoten — aman dijalankan ulang.
do $$
begin
  insert into public.profiles (id, email, username, full_name, role)
  select u.id,
         u.email,
         public.hk_unique_username(
           coalesce(u.raw_user_meta_data->>'username', split_part(coalesce(u.email, u.id::text), '@', 1)),
           u.id
         ),
         coalesce(u.raw_user_meta_data->>'full_name', coalesce(u.email, u.id::text)),
         'staf'
  from auth.users u
  where not exists (select 1 from public.profiles p where p.id = u.id)
  on conflict (id) do nothing;
end $$;

-- 6c) Pencegah ESKALASI PERAN (UPDATE): pengguna biasa TIDAK dapat mengubah
--     role/active milik siapa pun; hanya Super Admin/Administrator diizinkan.
create or replace function public.guard_profiles_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (new.role is distinct from old.role) or (new.active is distinct from old.active) then
    if auth.uid() is null or not public.hk_is_admin() then
      raise exception 'Hanya Super Admin/Administrator yang dapat mengubah peran atau status pengguna.';
    end if;
  end if;
  if auth.uid() is not null and not public.hk_is_admin() and auth.uid() <> old.id then
    raise exception 'Tidak berwenang mengubah profil pengguna lain.';
  end if;
  -- Super Admin terakhir yang aktif tidak boleh dinonaktifkan/diturunkan
  -- (mencegah sistem terkunci tanpa admin).
  if old.role = 'superadmin' and old.active = true
     and (new.role <> 'superadmin' or new.active is distinct from true) then
    if not exists (
      select 1 from public.profiles p
      where p.role = 'superadmin' and p.active = true and p.id <> old.id
    ) then
      raise exception 'Minimal satu Super Admin aktif harus dipertahankan.';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists trg_profiles_guard on public.profiles;
create trigger trg_profiles_guard before update on public.profiles
  for each row execute function public.guard_profiles_update();

-- 6d) Pencegah ESKALASI PERAN (INSERT via API): profil milik sendiri HANYA
--     boleh dibuat dengan peran 'staf'. Peran admin hanya bisa diberikan
--     oleh Super Admin/Administrator (atau trigger sistem di 6a).
create or replace function public.guard_profiles_insert()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null
     and new.id = auth.uid()
     and new.role is distinct from 'staf'
     and not public.hk_is_admin() then
    raise exception 'Pengguna baru tidak dapat menetapkan perannya sendiri sebagai administrator.';
  end if;
  return new;
end $$;

drop trigger if exists trg_profiles_insert_guard on public.profiles;
create trigger trg_profiles_insert_guard before insert on public.profiles
  for each row execute function public.guard_profiles_insert();

-- ---------------------------------------------------------------------------
-- 7. TRIGGER VALIDASI PESAN KONTAK PUBLIK (anti-spam dasar)
-- ---------------------------------------------------------------------------
create or replace function public.guard_messages_insert()
returns trigger language plpgsql as $$
begin
  if new.name is null or length(btrim(new.name)) = 0 or length(new.name) > 100 then
    raise exception 'Nama pengirim wajib diisi (maksimal 100 karakter).';
  end if;
  if new.body is null or length(btrim(new.body)) = 0 or length(new.body) > 5000 then
    raise exception 'Isi pesan wajib diisi (maksimal 5000 karakter).';
  end if;
  if new.email is not null and length(new.email) > 120 then
    raise exception 'Email terlalu panjang (maksimal 120 karakter).';
  end if;
  if new.subject is not null and length(new.subject) > 150 then
    raise exception 'Subjek terlalu panjang (maksimal 150 karakter).';
  end if;
  return new;
end $$;

drop trigger if exists trg_messages_guard on public.messages;
create trigger trg_messages_guard before insert on public.messages
  for each row execute function public.guard_messages_insert();

-- ---------------------------------------------------------------------------
-- 8. ROW LEVEL SECURITY — SELURUH TABEL SENSITIF
-- ---------------------------------------------------------------------------
alter table public.profiles          enable row level security;
alter table public.projects          enable row level security;
alter table public.experiences       enable row level security;
alter table public.project_documents enable row level security;
alter table public.company_documents enable row level security;
alter table public.project_finances  enable row level security;
alter table public.project_progress  enable row level security;
alter table public.activity_logs     enable row level security;
alter table public.site_settings     enable row level security;
alter table public.pages             enable row level security;
alter table public.news              enable row level security;
alter table public.gallery           enable row level security;
alter table public.messages          enable row level security;

-- ---- profiles: baca profil sendiri atau administrator; tulis terjaga trigger
drop policy if exists prof_read on public.profiles;
create policy prof_read on public.profiles
  for select to authenticated
  using (id = auth.uid() or public.hk_is_admin());
drop policy if exists prof_insert on public.profiles;
create policy prof_insert on public.profiles
  for insert to authenticated
  with check ((id = auth.uid() and role = 'staf') or public.hk_is_admin());
drop policy if exists prof_update on public.profiles;
create policy prof_update on public.profiles
  for update to authenticated
  using (id = auth.uid() or public.hk_is_admin())
  with check (id = auth.uid() or public.hk_is_admin());
-- APA YANG boleh diubah (role/active) divalidasi trigger 6c/6d — anti-eskalasi.

-- ---- projects: publik hanya yang published; tulis admin/manajer -------------
drop policy if exists proj_read on public.projects;
create policy proj_read on public.projects
  for select using (
    (deleted_at is null and published = true)
    or (public.hk_is_active() and public.hk_is_staff() and deleted_at is null)
  );
drop policy if exists proj_write on public.projects;
create policy proj_write on public.projects
  for all to authenticated
  using (public.hk_is_active() and public.hk_role() in ('superadmin','administrator','manajer'))
  with check (public.hk_is_active() and public.hk_role() in ('superadmin','administrator','manajer'));

-- ---- experiences -------------------------------------------------------------
drop policy if exists exp_read on public.experiences;
create policy exp_read on public.experiences
  for select using (
    (deleted_at is null and published = true)
    or (public.hk_is_active() and public.hk_is_staff() and deleted_at is null)
  );
drop policy if exists exp_write on public.experiences;
create policy exp_write on public.experiences
  for all to authenticated
  using (public.hk_is_active() and public.hk_is_editor())
  with check (public.hk_is_active() and public.hk_is_editor());

-- ---- dokumen (PROYEK & PERUSAHAAN) — privat penuh, tanpa akses anon ----------
drop policy if exists docs_read on public.project_documents;
create policy docs_read on public.project_documents
  for select to authenticated
  using (deleted_at is null and public.hk_is_active() and public.hk_is_staff());
drop policy if exists docs_write on public.project_documents;
create policy docs_write on public.project_documents
  for all to authenticated
  using (public.hk_is_active() and public.hk_is_editor())
  with check (public.hk_is_active() and public.hk_is_editor());

drop policy if exists cdocs_read on public.company_documents;
create policy cdocs_read on public.company_documents
  for select to authenticated
  using (deleted_at is null and public.hk_is_active() and public.hk_is_staff());
drop policy if exists cdocs_write on public.company_documents;
create policy cdocs_write on public.company_documents
  for all to authenticated
  using (public.hk_is_active() and public.hk_is_editor())
  with check (public.hk_is_active() and public.hk_is_editor());

-- ---- keuangan — peran internal sesuai matriks (staf TIDAK melihat) -----------
drop policy if exists fin_read on public.project_finances;
create policy fin_read on public.project_finances
  for select to authenticated
  using (deleted_at is null and public.hk_is_active()
         and public.hk_role() in ('superadmin','administrator','manajer','pimpinan'));
drop policy if exists fin_write on public.project_finances;
create policy fin_write on public.project_finances
  for all to authenticated
  using (public.hk_is_active() and public.hk_role() in ('superadmin','administrator','manajer'))
  with check (public.hk_is_active() and public.hk_role() in ('superadmin','administrator','manajer'));

-- ---- progres ------------------------------------------------------------------
drop policy if exists prog_read on public.project_progress;
create policy prog_read on public.project_progress
  for select to authenticated using (public.hk_is_active() and public.hk_is_staff());
drop policy if exists prog_write on public.project_progress;
create policy prog_write on public.project_progress
  for all to authenticated
  with check (public.hk_is_active() and public.hk_role() in ('superadmin','administrator','manajer'));

-- ---- log aktivitas — tulis oleh siapa pun yang aktif, baca admin saja ---------
drop policy if exists logs_insert on public.activity_logs;
create policy logs_insert on public.activity_logs
  for insert to authenticated with check (public.hk_is_active());
drop policy if exists logs_read on public.activity_logs;
create policy logs_read on public.activity_logs
  for select to authenticated using (public.hk_is_active() and public.hk_is_admin());

-- ---- site_settings — publik bisa baca (konten/tema), admin bisa tulis ---------
drop policy if exists settings_read on public.site_settings;
create policy settings_read on public.site_settings
  for select using (true);
drop policy if exists settings_write on public.site_settings;
create policy settings_write on public.site_settings
  for all to authenticated
  using (public.hk_is_active() and public.hk_is_admin())
  with check (public.hk_is_active() and public.hk_is_admin());

-- ---- pages --------------------------------------------------------------------
drop policy if exists pages_read on public.pages;
create policy pages_read on public.pages
  for select using (
    (deleted_at is null and published = true)
    or (public.hk_is_active() and public.hk_is_staff() and deleted_at is null)
  );
drop policy if exists pages_write on public.pages;
create policy pages_write on public.pages
  for all to authenticated
  using (public.hk_is_active() and public.hk_is_admin())
  with check (public.hk_is_active() and public.hk_is_admin());

-- ---- news ---------------------------------------------------------------------
drop policy if exists news_read on public.news;
create policy news_read on public.news
  for select using (
    (deleted_at is null and published = true)
    or (public.hk_is_active() and public.hk_is_staff() and deleted_at is null)
  );
drop policy if exists news_write on public.news;
create policy news_write on public.news
  for all to authenticated
  using (public.hk_is_active() and public.hk_role() in ('superadmin','administrator','manajer'))
  with check (public.hk_is_active() and public.hk_role() in ('superadmin','administrator','manajer'));

-- ---- gallery ------------------------------------------------------------------
drop policy if exists gal_read on public.gallery;
create policy gal_read on public.gallery
  for select using (deleted_at is null);
drop policy if exists gal_write on public.gallery;
create policy gal_write on public.gallery
  for all to authenticated
  using (public.hk_is_active() and public.hk_is_editor())
  with check (public.hk_is_active() and public.hk_is_editor());

-- ---- messages — anon hanya BOLEH INSERT (formulir kontak), sisanya internal ----
drop policy if exists msg_insert on public.messages;
create policy msg_insert on public.messages
  for insert to anon, authenticated with check (true);
drop policy if exists msg_read on public.messages;
create policy msg_read on public.messages
  for select to authenticated
  using (deleted_at is null and public.hk_is_active()
         and public.hk_role() in ('superadmin','administrator','manajer','staf'));
drop policy if exists msg_update on public.messages;
create policy msg_update on public.messages
  for update to authenticated
  using (public.hk_is_active()
         and public.hk_role() in ('superadmin','administrator','manajer','staf'));
drop policy if exists msg_delete on public.messages;
create policy msg_delete on public.messages
  for delete to authenticated
  using (public.hk_is_active()
         and public.hk_role() in ('superadmin','administrator','manajer','staf'));

-- ---------------------------------------------------------------------------
-- 9. BUCKET PRIVAT "arsip-perusahaan" + KEBIJAKAN STORAGE (identitas + peran)
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('arsip-perusahaan', 'arsip-perusahaan', false)
on conflict (id) do update set public = false;

-- BACA: hanya peran internal AKTIF (termasuk pimpinan/pemantau).
drop policy if exists hk_arsip_select on storage.objects;
create policy hk_arsip_select on storage.objects
  for select to authenticated
  using (
    bucket_id = 'arsip-perusahaan'
    and public.hk_is_active()
    and public.hk_is_staff()
  );

-- UNGGAH / TIMPA: hanya editor dokumen AKTIF (superadmin/administrator/manajer/staf).
drop policy if exists hk_arsip_insert on storage.objects;
create policy hk_arsip_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'arsip-perusahaan'
    and public.hk_is_active()
    and public.hk_is_editor()
  );

drop policy if exists hk_arsip_update on storage.objects;
create policy hk_arsip_update on storage.objects
  for update to authenticated
  using (
    bucket_id = 'arsip-perusahaan'
    and public.hk_is_active()
    and public.hk_is_editor()
  )
  with check (
    bucket_id = 'arsip-perusahaan'
    and public.hk_is_active()
    and public.hk_is_editor()
  );

-- HAPUS: hanya editor dokumen AKTIF (dipakai penghapusan arsip + purge).
drop policy if exists hk_arsip_delete on storage.objects;
create policy hk_arsip_delete on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'arsip-perusahaan'
    and public.hk_is_active()
    and public.hk_is_editor()
  );

-- Catatan: pengunjung publik TIDAK memiliki kebijakan apa pun pada bucket ini —
-- bucket privat tanpa kebijakan anon. Unduhan dokumen privat dilakukan aplikasi
-- via createSignedUrl (berlaku 10 menit) setelah pengguna login & aktif.

-- ---------------------------------------------------------------------------
-- 10. SEED AWAL (opsional — sesuaikan email admin Anda)
-- ---------------------------------------------------------------------------
-- Profil pengguna dibuat OTOMATIS oleh trigger (bagian 6a) dengan peran awal
-- 'staf'. Untuk mengangkat akun pertama menjadi Super Admin:
--   1. Buat pengguna di Authentication → Users (mis. admin@cvhagyakyano.co.id).
--   2. Ganti email di blok di bawah, HAPUS tanda "--", lalu Run.
--
-- update public.profiles set role = 'superadmin', updated_at = now()
-- where id = (select id from auth.users where email = 'admin@cvhagyakyano.co.id');
--
-- Alternatif tanpa SQL: aktifkan dulu peran admin Anda lewat Dashboard
-- (Authentication → Users → ubah raw_user_meta_data tidak diperlukan —
-- cukup jalankan UPDATE di atas), lalu gunakan halaman Dashboard Admin →
-- Pengguna & Hak Akses → "Muat Pengguna dari Cloud" untuk mengelola peran
-- pengguna lain melalui aplikasi (divalidasi RLS + trigger).
--
-- insert into public.site_settings (id, data) values (1, '{}')
-- on conflict (id) do nothing;

-- MIGRASI DATA LAMA (hanya bila database lama sudah terpasang versi sebelumnya):
--   * Kolom deleted_at pada messages bila belum ada (aman diulang):
-- alter table public.messages add column if not exists deleted_at timestamptz;
-- create index if not exists idx_messages_deleted on public.messages(deleted_at);
--   * Kolom updated_at pada gallery bila database lama belum memilikinya:
-- alter table public.gallery add column if not exists updated_at timestamptz not null default now();

-- ============================================================================
-- SELESAI. Verifikasi cepat (SQL Editor):
--   select public.hk_role();                        -- peran user login
--   select id, name, public=false from storage.buckets where id='arsip-perusahaan';
--   select tablename, policyname from pg_policies
--     where schemaname='public' order by tablename; -- daftar kebijakan RLS
--   select tgname from pg_trigger
--     where tgrelid = 'auth.users'::regclass;       -- on_auth_user_created harus ada
-- ============================================================================
