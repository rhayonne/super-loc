-- Roles do cluster (executar UMA vez por cluster).
create role anon          nologin noinherit;
create role authenticated nologin noinherit;
create role service_role  nologin noinherit bypassrls;
create role authenticator login noinherit nocreatedb nocreaterole nosuperuser password :'authenticator_pw';
grant anon, authenticated, service_role to authenticator;
alter role anon          set statement_timeout = '3s';
alter role authenticated set statement_timeout = '8s';


-- E2: roles do schema privado app_auth ---------------------------------------------------
-- app_auth_owner : dono (NOLOGIN) do schema/tabelas/funcoes de app_auth; ninguem faz login com ele.
-- app_api        : login do backend de auth; SEM BYPASSRLS, SEM DML em public; so EXECUTE em app_auth.
create role app_auth_owner nologin noinherit;
create role app_api login noinherit nocreatedb nocreaterole nosuperuser nobypassrls password :'app_api_pw';
alter role app_api set statement_timeout = '8s';
