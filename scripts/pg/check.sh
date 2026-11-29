#!/bin/bash
# Contagens do sandbox: tabelas public, relrowsecurity, migrations aplicadas.
C=${PG_CONTAINER:-habitafrance_pg_db}; case $C in supabase_*) echo "recusado: $C"; exit 2;; esac
docker exec -i $C psql -U postgres -d postgres -X -tA -F ' | ' -c "
select 'tables_public='||count(*)||'  rls_on='||count(*) filter (where relrowsecurity)||'  migrations='||(select count(*) from bootstrap_meta.applied_migrations)
  from pg_class where relnamespace='public'::regnamespace and relkind in ('r','p')"
