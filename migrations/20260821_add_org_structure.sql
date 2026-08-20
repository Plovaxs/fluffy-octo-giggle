-- ============================================================================
-- ORGANIZATION STRUCTURE (Core service #1 -- modular platform expansion)
-- ============================================================================
-- A single self-referencing `departments` table (adjacency list via nullable
-- parent_id) instead of 5 fixed levels (org/directorate/division/department/
-- team) -- with a handful of people today, hard-coding 5 concrete levels is
-- pure ceremony; a self-referencing table supports arbitrary depth later
-- (a sub-team is just another row with parent_id set) by adding rows, not
-- migrations. This is the foundation future modules (Wiki spaces,
-- Communities, RBAC department-scoped grants, department-scoped search/
-- files) will attach to.
--
-- `profiles.department` (free text, existing) is kept and kept IN SYNC with
-- the new `profiles.department_id` (FK) via two triggers below, so every
-- existing read (TeamView.jsx, DashboardView.jsx, BadgeScannerView.jsx,
-- IdBadgeView.jsx, SettingsView.jsx, OnboardingTrackerView.jsx,
-- ContractExpiryView.jsx, domain/onboardingCompletionTracker.js) and both
-- existing raw-text write paths (LoginPage.jsx's self-registration insert,
-- useStaffAssignmentEditor.js's supervisor edit) keep working completely
-- untouched. public.my_department() (used by the existing team-lead RLS
-- policies in 20260810_add_team_lead_hierarchy.sql) also keeps working
-- unchanged, since it reads the text column. A cutover to department_id-only
-- is a deliberate FUTURE round once every UI read site is migrated in one
-- pass -- not this one.

create table if not exists public.departments (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  parent_id uuid references public.departments(id) on delete restrict,
  lead_id uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  constraint departments_parent_not_self check (parent_id is distinct from id)
);

create index if not exists departments_parent_idx on public.departments(parent_id);

alter table public.profiles add column if not exists department_id uuid references public.departments(id) on delete set null;

-- Backfill: one department row per distinct existing free-text value.
insert into public.departments (name, slug)
select distinct trim(department), lower(regexp_replace(trim(department), '\s+', '-', 'g'))
from public.profiles
where department is not null and trim(department) <> ''
on conflict (slug) do nothing;

update public.profiles p
set department_id = d.id
from public.departments d
where p.department = d.name and p.department_id is null;

-- Forward sync: whenever legacy code writes profiles.department (TEXT) --
-- LoginPage.jsx's self-registration insert, useStaffAssignmentEditor.js's
-- supervisor edit -- resolve or auto-create the matching departments row
-- and keep department_id in lockstep, so neither call site needs to change.
create or replace function public.sync_profile_department_from_text()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_dept_id uuid;
  v_slug text;
begin
  if new.department is null or trim(new.department) = '' then
    new.department_id := null;
    return new;
  end if;

  select id into v_dept_id from public.departments where name = trim(new.department);

  if v_dept_id is null then
    v_slug := lower(regexp_replace(trim(new.department), '\s+', '-', 'g'));
    insert into public.departments (name, slug)
    values (trim(new.department), v_slug)
    on conflict (slug) do update set name = excluded.name
    returning id into v_dept_id;
  end if;

  new.department_id := v_dept_id;
  return new;
end;
$$;

drop trigger if exists sync_profile_department_from_text on public.profiles;
create trigger sync_profile_department_from_text
  before insert or update of department on public.profiles
  for each row execute function public.sync_profile_department_from_text();

-- Reverse sync: whenever a NEW caller (departmentsRepository-based, future
-- modules) sets department_id directly, keep the legacy TEXT column --
-- still read by my_department()/existing RLS/~10 view call sites -- from
-- silently drifting out of sync.
create or replace function public.sync_profile_department_from_id()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.department_id is distinct from old.department_id then
    select name into new.department from public.departments where id = new.department_id;
  end if;
  return new;
end;
$$;

drop trigger if exists sync_profile_department_from_id on public.profiles;
create trigger sync_profile_department_from_id
  before update of department_id on public.profiles
  for each row execute function public.sync_profile_department_from_id();

alter table public.departments enable row level security;

drop policy if exists departments_select_all on public.departments;
create policy departments_select_all
  on public.departments
  for select
  to authenticated
  using (true);

drop policy if exists departments_insert_supervisor_only on public.departments;
create policy departments_insert_supervisor_only
  on public.departments
  for insert
  with check (public.is_supervisor());

drop policy if exists departments_update_supervisor_only on public.departments;
create policy departments_update_supervisor_only
  on public.departments
  for update
  using (public.is_supervisor())
  with check (public.is_supervisor());

drop policy if exists departments_delete_supervisor_only on public.departments;
create policy departments_delete_supervisor_only
  on public.departments
  for delete
  using (public.is_supervisor());
