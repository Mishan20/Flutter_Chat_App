-- ============================================================================
-- MI Chat - Private In-App Updates (Supabase Storage + app_versions table)
-- Run in: Supabase Dashboard -> SQL Editor -> New Query -> Run
-- ============================================================================

-- 1. PRIVATE STORAGE BUCKET FOR APK FILES (public = false!)
insert into storage.buckets (id, name, public)
values ('app-releases', 'app-releases', false)
on conflict (id) do nothing;

-- Only LOGGED-IN app users can download APKs via signed URLs
drop policy if exists "Authenticated users can download app releases" on storage.objects;
create policy "Authenticated users can download app releases"
  on storage.objects for select
  to authenticated
  using (bucket_id = 'app-releases');

-- 2. APP VERSIONS TABLE
create table if not exists public.app_versions (
  id uuid primary key default gen_random_uuid(),
  version text not null,
  build_number int not null default 1,
  storage_path text not null,
  file_name text not null,
  release_notes text not null default 'Bug fixes and improvements.',
  file_size_bytes bigint not null default 0,
  created_at timestamptz not null default now()
);

create index if not exists idx_app_versions_created on public.app_versions (created_at desc);

alter table public.app_versions enable row level security;

-- Only logged-in app users can check the latest version
drop policy if exists "Authenticated users can read app versions" on public.app_versions;
create policy "Authenticated users can read app versions"
  on public.app_versions for select
  to authenticated
  using (true);

-- Note: GitHub Actions inserts new versions & uploads APKs using the
-- SUPABASE_SECRET_KEY (service_role) stored safely in GitHub Repository Secrets.
