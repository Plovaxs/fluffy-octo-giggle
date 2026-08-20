-- ============================================================================
-- SEARCH INFRASTRUCTURE (Core service #3 -- modular platform expansion)
-- ============================================================================
-- One shared `search_documents` registration table, not per-module tsvector
-- columns unioned by a central RPC. A union RPC would mean this shared
-- search module has to be edited every single time a new module (Wiki,
-- Files, Social, ...) ships new searchable content -- exactly the kind of
-- per-feature coupling the RBAC generalization above exists to avoid.
-- Instead, each future module pushes its own rows into search_documents
-- from its own write path/trigger via the two RPCs below; this table never
-- needs to know those modules exist.
--
-- Same "no client INSERT/UPDATE policy, writes only through a SECURITY
-- DEFINER RPC" pattern already established by public.notifications /
-- public.notify() in 20260712_add_rls_policies.sql.

create table if not exists public.search_documents (
  id uuid primary key default gen_random_uuid(),
  source_type text not null, -- e.g. 'task', 'contribution', 'wiki_page'
  source_id text not null,
  title text not null,
  body text,
  department_id uuid references public.departments(id) on delete set null,
  owner_id uuid references public.profiles(id) on delete set null,
  is_public boolean not null default true,
  search_vector tsvector generated always as (
    setweight(to_tsvector('english', coalesce(title, '')), 'A') ||
    setweight(to_tsvector('english', coalesce(body, '')), 'B')
  ) stored,
  updated_at timestamptz not null default now(),
  unique (source_type, source_id)
);

create index if not exists search_documents_vector_idx on public.search_documents using gin (search_vector);
create index if not exists search_documents_department_idx on public.search_documents (department_id);

alter table public.search_documents enable row level security;

drop policy if exists search_documents_select_scoped on public.search_documents;
create policy search_documents_select_scoped
  on public.search_documents
  for select
  using (
    is_public
    or owner_id = auth.uid()
    or public.is_supervisor()
    or (
      department_id is not null
      and department_id = (select department_id from public.profiles where id = auth.uid())
    )
  );

-- Deliberately no insert/update/delete policy for `authenticated` here --
-- every write goes through the SECURITY DEFINER RPCs below instead.

create or replace function public.upsert_search_document(
  p_source_type text,
  p_source_id text,
  p_title text,
  p_body text,
  p_department_id uuid,
  p_owner_id uuid,
  p_is_public boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Prevent a client from registering a document that claims someone
  -- else's ownership (a supervisor may register on anyone's behalf --
  -- e.g. importing content authored before this system existed).
  if p_owner_id is not null and p_owner_id <> auth.uid() and not public.is_supervisor() then
    raise exception 'Cannot register a search document owned by another user';
  end if;

  insert into public.search_documents (source_type, source_id, title, body, department_id, owner_id, is_public, updated_at)
  values (p_source_type, p_source_id, p_title, p_body, p_department_id, p_owner_id, p_is_public, now())
  on conflict (source_type, source_id) do update set
    title = excluded.title,
    body = excluded.body,
    department_id = excluded.department_id,
    owner_id = excluded.owner_id,
    is_public = excluded.is_public,
    updated_at = now();
end;
$$;

grant execute on function public.upsert_search_document(text, text, text, text, uuid, uuid, boolean) to authenticated;

create or replace function public.delete_search_document(p_source_type text, p_source_id text)
returns void
language sql
security definer
set search_path = public
as $$
  delete from public.search_documents where source_type = p_source_type and source_id = p_source_id;
$$;

grant execute on function public.delete_search_document(text, text) to authenticated;

create or replace function public.search_all(p_query text, p_limit int default 20)
returns setof public.search_documents
language sql
security definer
set search_path = public
stable
as $$
  select *
  from public.search_documents
  where search_vector @@ websearch_to_tsquery('english', p_query)
    and (
      is_public
      or owner_id = auth.uid()
      or public.is_supervisor()
      or (
        department_id is not null
        and department_id = (select department_id from public.profiles where id = auth.uid())
      )
    )
  order by ts_rank(search_vector, websearch_to_tsquery('english', p_query)) desc
  limit p_limit;
$$;

grant execute on function public.search_all(text, int) to authenticated;
