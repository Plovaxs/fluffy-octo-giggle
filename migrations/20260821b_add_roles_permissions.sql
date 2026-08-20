-- ============================================================================
-- ROLES & PERMISSIONS (Core service #2 -- modular platform expansion)
-- ============================================================================
-- Purely additive. Does NOT touch is_supervisor()/is_team_lead()/
-- current_user_role() or any RLS policy already protecting the ~10 existing
-- tables (profiles, tasks, attendance, leave_requests, contributions,
-- contribution_replies, performance_evaluations, notifications, faces,
-- helpdesk tickets, etc). Supervisors keep their existing blanket power
-- everywhere unconditionally -- this only adds a way for FUTURE modules
-- (Wiki editors, Forum moderators, Community admins, ...) to define their
-- own scoped roles/permissions without hand-rolling a new SQL function
-- per feature forever, the way is_team_lead() had to be for its one
-- narrow capability.
--
-- Grants are optionally scoped to a department (public.departments, see
-- 20260821_add_org_structure.sql) -- a null department_id on a grant means
-- an org-wide permission.

create table if not exists public.permissions (
  id uuid primary key default gen_random_uuid(),
  key text not null unique, -- e.g. 'wiki:editor', 'files:admin'
  description text,
  created_at timestamptz not null default now()
);

create table if not exists public.module_roles (
  id uuid primary key default gen_random_uuid(),
  key text not null unique, -- e.g. 'wiki_editor'
  name text not null,
  module text not null, -- e.g. 'wiki'
  created_at timestamptz not null default now()
);

create table if not exists public.module_role_permissions (
  module_role_id uuid not null references public.module_roles(id) on delete cascade,
  permission_id uuid not null references public.permissions(id) on delete cascade,
  primary key (module_role_id, permission_id)
);

create table if not exists public.user_module_roles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  module_role_id uuid not null references public.module_roles(id) on delete cascade,
  department_id uuid references public.departments(id) on delete cascade, -- null = org-wide grant
  granted_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  unique (user_id, module_role_id, department_id)
);

create index if not exists user_module_roles_user_idx on public.user_module_roles(user_id);

-- SECURITY DEFINER -- same pattern as is_supervisor()/is_team_lead() in
-- 20260712_add_rls_policies.sql / 20260810_add_team_lead_hierarchy.sql --
-- querying these tables from inside a policy that also protects them would
-- otherwise recurse through RLS itself. Supervisors always pass, same as
-- every other permission check in this app.
create or replace function public.has_permission(p_permission_key text, p_department_id uuid default null)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select public.is_supervisor() or exists (
    select 1
    from public.user_module_roles umr
    join public.module_role_permissions mrp on mrp.module_role_id = umr.module_role_id
    join public.permissions perm on perm.id = mrp.permission_id
    where umr.user_id = auth.uid()
      and perm.key = p_permission_key
      and (p_department_id is null or umr.department_id is null or umr.department_id = p_department_id)
  );
$$;

grant execute on function public.has_permission(text, uuid) to authenticated;

alter table public.permissions enable row level security;
alter table public.module_roles enable row level security;
alter table public.module_role_permissions enable row level security;
alter table public.user_module_roles enable row level security;

drop policy if exists permissions_select_all on public.permissions;
create policy permissions_select_all
  on public.permissions
  for select
  to authenticated
  using (true);

drop policy if exists permissions_insert_supervisor_only on public.permissions;
create policy permissions_insert_supervisor_only
  on public.permissions
  for insert
  with check (public.is_supervisor());

drop policy if exists permissions_update_supervisor_only on public.permissions;
create policy permissions_update_supervisor_only
  on public.permissions
  for update
  using (public.is_supervisor())
  with check (public.is_supervisor());

drop policy if exists permissions_delete_supervisor_only on public.permissions;
create policy permissions_delete_supervisor_only
  on public.permissions
  for delete
  using (public.is_supervisor());

drop policy if exists module_roles_select_all on public.module_roles;
create policy module_roles_select_all
  on public.module_roles
  for select
  to authenticated
  using (true);

drop policy if exists module_roles_insert_supervisor_only on public.module_roles;
create policy module_roles_insert_supervisor_only
  on public.module_roles
  for insert
  with check (public.is_supervisor());

drop policy if exists module_roles_update_supervisor_only on public.module_roles;
create policy module_roles_update_supervisor_only
  on public.module_roles
  for update
  using (public.is_supervisor())
  with check (public.is_supervisor());

drop policy if exists module_roles_delete_supervisor_only on public.module_roles;
create policy module_roles_delete_supervisor_only
  on public.module_roles
  for delete
  using (public.is_supervisor());

drop policy if exists module_role_permissions_select_all on public.module_role_permissions;
create policy module_role_permissions_select_all
  on public.module_role_permissions
  for select
  to authenticated
  using (true);

drop policy if exists module_role_permissions_insert_supervisor_only on public.module_role_permissions;
create policy module_role_permissions_insert_supervisor_only
  on public.module_role_permissions
  for insert
  with check (public.is_supervisor());

drop policy if exists module_role_permissions_update_supervisor_only on public.module_role_permissions;
create policy module_role_permissions_update_supervisor_only
  on public.module_role_permissions
  for update
  using (public.is_supervisor())
  with check (public.is_supervisor());

drop policy if exists module_role_permissions_delete_supervisor_only on public.module_role_permissions;
create policy module_role_permissions_delete_supervisor_only
  on public.module_role_permissions
  for delete
  using (public.is_supervisor());

drop policy if exists user_module_roles_select_own_or_supervisor on public.user_module_roles;
create policy user_module_roles_select_own_or_supervisor
  on public.user_module_roles
  for select
  using (user_id = auth.uid() or public.is_supervisor());

drop policy if exists user_module_roles_insert_supervisor_only on public.user_module_roles;
create policy user_module_roles_insert_supervisor_only
  on public.user_module_roles
  for insert
  with check (public.is_supervisor());

drop policy if exists user_module_roles_update_supervisor_only on public.user_module_roles;
create policy user_module_roles_update_supervisor_only
  on public.user_module_roles
  for update
  using (public.is_supervisor())
  with check (public.is_supervisor());

drop policy if exists user_module_roles_delete_supervisor_only on public.user_module_roles;
create policy user_module_roles_delete_supervisor_only
  on public.user_module_roles
  for delete
  using (public.is_supervisor());
