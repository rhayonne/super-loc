-- Shim MINIMO do contêiner leitor descartável (habitafrance_pg_reader): so o suficiente para o pg_restore do dump do
-- Supabase aplicar `-n public -n auth -n storage` sem erro. NAO e o sandbox; nada daqui vai para o banco real.
create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
create role authenticator nologin; create role supabase_admin nologin;
create schema auth; create schema storage; create schema extensions;
create extension pgcrypto schema extensions; create extension "uuid-ossp" schema extensions;
alter database postgres set search_path = "$user", public, extensions;
create publication supabase_realtime;
