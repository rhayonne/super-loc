
create table public.connection_logs (
  id            bigserial primary key,
  user_id       uuid references auth.users(id) on delete set null,
  user_email    text,
  user_name     text,
  user_type     text,
  ip_address    text,
  user_agent    text,
  device        text,
  browser       text,
  timezone      text,
  created_at    timestamptz default now() not null
);

alter table public.connection_logs enable row level security;

create policy "super_admin_select_connection_logs"
  on public.connection_logs for select
  to authenticated
  using (
    exists (
      select 1
      from public."Users_Client" uc
      join public."User_Types_Reference" utr on utr.id = uc.type_user_id
      where uc.id = auth.uid() and utr.code = 'super_admin'
    )
  );

create index idx_connection_logs_created_at on public.connection_logs(created_at desc);
create index idx_connection_logs_user_id    on public.connection_logs(user_id);
create index idx_connection_logs_user_type  on public.connection_logs(user_type);
