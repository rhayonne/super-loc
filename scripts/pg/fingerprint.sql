-- Impressao digital por tabela de public: contagem + md5 do conteudo (linhas como texto, ordenadas). So imprime
-- `tabela|n|md5`. Mesma consulta no leitor (dump) e no sandbox => comparacao exata sem expor dados.
set timezone = 'UTC'; set datestyle = 'ISO, YMD'; set extra_float_digits = 1; set intervalstyle = 'postgres'; set bytea_output = 'hex';
create function pg_temp.fp() returns table(tabela text, n bigint, h text) language plpgsql as $f$
declare r record;
begin
  for r in select tablename t from pg_tables where schemaname = 'public' order by 1 loop
    return query execute format('select %L::text, count(*), md5(coalesce(string_agg(x::text, ''|'' order by x::text), '''')) from public.%I x', r.t, r.t);
  end loop;
end $f$;
\pset tuples_only on
\pset format unaligned
\pset fieldsep '|'
select * from pg_temp.fp();
