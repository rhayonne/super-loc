
-- ─────────────────────────────────────────────────────────────────────────────
-- Grupos de usuários + permissões de grupo + permissões efetivas
-- ─────────────────────────────────────────────────────────────────────────────

-- 1. Tabela de grupos
create table if not exists public."User_Groups" (
  id          bigint generated always as identity primary key,
  code        text unique not null,
  name        text not null,
  description text,
  type_user_id bigint references public."User_Types_Reference"(id) on delete set null,
  created_at  timestamptz not null default now()
);

-- 2. Permissões de cada grupo (N:N)
create table if not exists public."User_Group_Permissions" (
  group_id      bigint  not null references public."User_Groups"(id) on delete cascade,
  permission_id integer not null references public."Permissions_Reference"(id) on delete cascade,
  granted_at    timestamptz not null default now(),
  primary key (group_id, permission_id)
);

-- 3. Vínculo do usuário a um grupo (membership simples: 1 grupo por usuário)
alter table public."Users_Client"
  add column if not exists group_id bigint references public."User_Groups"(id) on delete set null;

create index if not exists idx_users_client_group on public."Users_Client"(group_id);

-- ─── Funções de permissão efetiva (com enforcement de inativo = 0 permissões) ──

-- IDs de permissão efetivos de um usuário: grupo ∪ individuais.
-- Usuário inativo → conjunto vazio (regra central, no banco).
create or replace function public.user_effective_permission_ids(p_user uuid)
returns setof integer
language sql
stable
security definer
set search_path = public
as $$
  select distinct pid
  from (
    -- permissões individuais
    select up.permission_id as pid
    from public."User_Permissions" up
    where up.user_id = p_user
    union
    -- permissões herdadas do grupo
    select gp.permission_id as pid
    from public."Users_Client" uc
    join public."User_Group_Permissions" gp on gp.group_id = uc.group_id
    where uc.id = p_user
  ) src
  where exists (
    select 1 from public."Users_Client" u
    where u.id = p_user and u.active = true
  );
$$;

-- Booleano por chave de permissão. Inativo → sempre false.
create or replace function public.has_permission(p_user uuid, p_key text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.user_effective_permission_ids(p_user) eff
    join public."Permissions_Reference" pr on pr.id = eff
    where pr.key = p_key
  );
$$;

-- Atalho para o usuário autenticado
create or replace function public.current_user_has_permission(p_key text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.has_permission((select auth.uid()), p_key);
$$;

revoke execute on function public.user_effective_permission_ids(uuid) from anon;

-- ─── RLS das novas tabelas ────────────────────────────────────────────────────

alter table public."User_Groups" enable row level security;
alter table public."User_Group_Permissions" enable row level security;

-- Qualquer autenticado pode ler os grupos e suas permissões
drop policy if exists user_groups_read on public."User_Groups";
create policy user_groups_read on public."User_Groups"
  for select to authenticated using (true);

drop policy if exists user_group_permissions_read on public."User_Group_Permissions";
create policy user_group_permissions_read on public."User_Group_Permissions"
  for select to authenticated using (true);

-- Só super admin cria/edita/exclui grupos
drop policy if exists user_groups_write on public."User_Groups";
create policy user_groups_write on public."User_Groups"
  for all to authenticated using (public.is_super_admin()) with check (public.is_super_admin());

drop policy if exists user_group_permissions_write on public."User_Group_Permissions";
create policy user_group_permissions_write on public."User_Group_Permissions"
  for all to authenticated using (public.is_super_admin()) with check (public.is_super_admin());
