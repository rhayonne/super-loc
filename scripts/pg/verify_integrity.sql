-- Integridade pos-carga (E5). So imprime contagens/nomes de restricao — nunca valores de linhas.
-- Roda no sandbox como postgres.
\set ON_ERROR_STOP on
\pset tuples_only on
\pset format unaligned
-- 1) FKs sem orfaos (public + app_auth), generico: multi-coluna, ignora linhas com alguma coluna NULL (semantica MATCH SIMPLE)
do $$
declare r record; n bigint; total int := 0; bad int := 0; q text;
begin
  for r in
    select c.oid, c.conname, c.conrelid::regclass child, c.confrelid::regclass parent,
           (select string_agg(format('c.%I = p.%I', ca.attname, pa.attname), ' and ' order by k.ord)
              from unnest(c.conkey, c.confkey) with ordinality k(ck, fk, ord)
              join pg_attribute ca on ca.attrelid = c.conrelid and ca.attnum = k.ck
              join pg_attribute pa on pa.attrelid = c.confrelid and pa.attnum = k.fk) joincond,
           (select string_agg(format('c.%I is not null', ca.attname), ' and ')
              from unnest(c.conkey) k(ck) join pg_attribute ca on ca.attrelid = c.conrelid and ca.attnum = k.ck) nn
      from pg_constraint c join pg_namespace n on n.oid = c.connamespace
     where c.contype = 'f' and n.nspname in ('public', 'app_auth') order by 2
  loop
    total := total + 1;
    q := format('select count(*) from %s c where %s and not exists (select 1 from %s p where %s)', r.child, r.nn, r.parent, r.joincond);
    execute q into n;
    if n > 0 then bad := bad + 1; raise notice 'ORFAOS: % (%) -> % : % linhas', r.conname, r.child, r.parent, n; end if;
  end loop;
  raise notice 'FKs verificadas: %  com orfaos: %  -> %', total, bad, case when bad = 0 then 'OK' else 'FALHA' end;
end $$;
-- 2) Users_Client <-> app_auth.users 1:1 entre contas CONFIRMADAS (E4d: o perfil so nasce na confirmacao do e-mail;
--    contas pendentes, sem perfil, sao legitimas e so informadas)
select 'users 1:1: users_client='||(select count(*) from public."Users_Client")||' app_auth.users='||(select count(*) from app_auth.users)
  ||' confirmadas='||(select count(*) from app_auth.users where email_confirmed_at is not null)
  ||' pendentes_sem_perfil='||(select count(*) from app_auth.users a where a.email_confirmed_at is null and not exists (select 1 from public."Users_Client" u where u.id = a.id))
  ||' sem_auth='||(select count(*) from public."Users_Client" u where not exists (select 1 from app_auth.users a where a.id = u.id))
  ||' sem_client='||(select count(*) from app_auth.users a where a.email_confirmed_at is not null and not exists (select 1 from public."Users_Client" u where u.id = a.id))
  ||' emails_divergentes='||(select count(*) from public."Users_Client" u join app_auth.users a on a.id = u.id where lower(u.email) <> a.email)
  ||' -> '||case when not exists (select 1 from public."Users_Client" u where not exists (select 1 from app_auth.users a where a.id = u.id))
        and not exists (select 1 from app_auth.users a where a.email_confirmed_at is not null and not exists (select 1 from public."Users_Client" u where u.id = a.id)) then 'OK' else 'FALHA' end;
-- 3) campos que o login exige
select 'login: sem_email_confirmed_at='||count(*) filter (where email_confirmed_at is null)
  ||' sem_hash='||count(*) filter (where password_hash is null)
  ||' hash_bcrypt_2a10_60car='||count(*) filter (where password_hash ~ '^\$2a\$10\$' and length(password_hash) = 60)
  ||' banidos='||count(*) filter (where banned_until is not null)||' apagados='||count(*) filter (where deleted_at is not null)
  ||' needs_completion='||count(*) filter (where needs_completion)||' falhas_acumuladas='||count(*) filter (where failed_attempts > 0 or locked_until is not null)
  from app_auth.users;
-- 4) unicidade/indices: tudo valido e pronto (as chaves unicas valeram durante o COPY; indices nao sao desligados por replica)
select 'indices invalidos (public+app_auth): '||count(*) from pg_index i join pg_class c on c.oid = i.indrelid join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in ('public','app_auth') and (not i.indisvalid or not i.indisready);
select 'constraints nao validadas: '||count(*) from pg_constraint c join pg_namespace n on n.oid = c.connamespace
  where n.nspname in ('public','app_auth') and not c.convalidated;
-- 5) gatilhos
select 'gatilhos de usuario por tgenabled: '||coalesce(string_agg(tgenabled::text||'='||c, ' '), '(nenhum)') from (select tgenabled, count(*) c from pg_trigger where not tgisinternal group by 1 order by 1) x;
select 'gatilhos de usuario com tgenabled=D: '||count(*) from pg_trigger where tgenabled = 'D' and not tgisinternal;
select 'gatilhos INTERNOS (FK) desabilitados: '||count(*) from pg_trigger where tgenabled = 'D' and tgisinternal;
-- 6) RLS
select 'RLS public: '||count(*) filter (where relrowsecurity)||'/'||count(*) from pg_class where relnamespace = 'public'::regnamespace and relkind in ('r','p');
-- 7) sequences nao ficaram atras do max
do $$
declare r record; mx bigint; lv bigint; ic boolean; atras int := 0; n int := 0;
begin
  for r in select format('%I.%I', sn.nspname, s.relname) seq, format('%I.%I', tn.nspname, t.relname) tbl, a.attname col
             from pg_class s join pg_namespace sn on sn.oid = s.relnamespace
             join pg_depend d on d.objid = s.oid and d.classid = 'pg_class'::regclass and d.deptype in ('a','i')
             join pg_class t on t.oid = d.refobjid join pg_namespace tn on tn.oid = t.relnamespace
             join pg_attribute a on a.attrelid = t.oid and a.attnum = d.refobjsubid
            where s.relkind = 'S' and tn.nspname in ('public','app_auth') loop
    n := n + 1;
    execute format('select max(%I)::bigint from %s', r.col, r.tbl) into mx;
    execute format('select last_value, is_called from %s', r.seq) into lv, ic;
    if mx is not null and (not ic or lv < mx) then atras := atras + 1; raise notice 'sequence atrasada: % (%<%)', r.seq, lv, mx; end if;
  end loop;
  raise notice 'sequences verificadas: % atrasadas: % -> %', n, atras, case when atras = 0 then 'OK' else 'FALHA' end;
end $$;
