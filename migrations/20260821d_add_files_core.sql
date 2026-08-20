-- ============================================================================
-- GENERIC FILE / STORAGE CORE (Core service #4 -- modular platform expansion)
-- ============================================================================
-- A new 'files' Storage bucket + a shared metadata table, distinct from and
-- NOT modifying the 3 existing purpose-built buckets (loa_documents,
-- task_submission, avatars). Future modules (Wiki attachments, Files
-- module, ...) upload into this bucket and register metadata here instead
-- of each hand-rolling its own bucket/table, the way task_submission/
-- avatars/loa_documents each did before this Core layer existed.
--
-- Upload path convention: '{owner_id}/{uuid}.{ext}' -- single folder level,
-- same shape as the existing 'avatars' bucket (see 20260805_add_storage_
-- object_rls.sql), so storage.foldername(name)[1] is always the owner.

insert into storage.buckets (id, name, public)
values ('files', 'files', false)
on conflict (id) do nothing;

update storage.buckets set
  file_size_limit = 20971520,
  allowed_mime_types = array[
    'image/jpeg', 'image/png', 'image/webp', 'image/gif',
    'application/pdf',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.ms-powerpoint',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'application/zip',
    'text/plain', 'text/csv', 'text/markdown'
  ]
where id = 'files';

create table if not exists public.files (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  storage_path text not null unique, -- '{owner_id}/{uuid}.{ext}' inside the 'files' bucket
  original_name text not null,
  mime_type text,
  size_bytes bigint,
  resource_type text, -- e.g. 'wiki_page'; null = unattached general upload
  resource_id text,
  department_id uuid references public.departments(id) on delete set null,
  visibility text not null default 'private' check (visibility in ('private', 'department', 'public')),
  created_at timestamptz not null default now()
);

create index if not exists files_owner_idx on public.files (owner_id);
create index if not exists files_resource_idx on public.files (resource_type, resource_id);

alter table public.files enable row level security;

drop policy if exists files_select_scoped on public.files;
create policy files_select_scoped
  on public.files
  for select
  using (
    visibility = 'public'
    or owner_id = auth.uid()
    or public.is_supervisor()
    or (
      visibility = 'department'
      and department_id is not null
      and department_id = (select department_id from public.profiles where id = auth.uid())
    )
  );

drop policy if exists files_insert_own on public.files;
create policy files_insert_own
  on public.files
  for insert
  with check (owner_id = auth.uid());

drop policy if exists files_update_own_or_supervisor on public.files;
create policy files_update_own_or_supervisor
  on public.files
  for update
  using (public.is_supervisor() or owner_id = auth.uid())
  with check (public.is_supervisor() or owner_id = auth.uid());

drop policy if exists files_delete_own_or_supervisor on public.files;
create policy files_delete_own_or_supervisor
  on public.files
  for delete
  using (public.is_supervisor() or owner_id = auth.uid());

-- ============================================================================
-- FILES bucket: private by default. storage.objects RLS -- own-folder
-- convention, same shape as the existing avatars/task_submission policies.
-- ============================================================================

drop policy if exists files_bucket_insert_own_folder on storage.objects;
create policy files_bucket_insert_own_folder
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'files'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists files_bucket_select on storage.objects;
create policy files_bucket_select
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'files'
    and (
      public.is_supervisor()
      or (storage.foldername(name))[1] = auth.uid()::text
      or exists (
        select 1 from public.files f
        where f.storage_path = name
          and (
            f.visibility = 'public'
            or (
              f.visibility = 'department'
              and f.department_id is not null
              and f.department_id = (select department_id from public.profiles where id = auth.uid())
            )
          )
      )
    )
  );

drop policy if exists files_bucket_update_own_folder on storage.objects;
create policy files_bucket_update_own_folder
  on storage.objects
  for update
  to authenticated
  using (bucket_id = 'files' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'files' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists files_bucket_delete on storage.objects;
create policy files_bucket_delete
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'files'
    and (public.is_supervisor() or (storage.foldername(name))[1] = auth.uid()::text)
  );
