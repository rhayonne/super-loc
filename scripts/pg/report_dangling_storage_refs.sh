#!/bin/bash
# E8a — referências do NEGÓCIO a arquivos que NÃO existem no armazenamento (Garage). SOMENTE LEITURA por padrão.
#   sg docker -c "scripts/pg/report_dangling_storage_refs.sh"
# Contexto: os 28 arquivos do Storage antigo foram perdidos com o disco do Docker Desktop; o banco continua apontando para
# eles. Este relatório diz, SÓ POR CONTAGEM e por tabela.coluna, quantas referências existem e quantas apontam para um
# objeto inexistente (HEAD no Garage). Nunca imprime caminho, URL, nome de arquivo, uid nem chave.
#
# Reconhece: `doc:<caminho>` (bucket documents), URL absoluta `…/storage/v1/object/public/photos/<caminho>` (bucket photos)
# e Documents_Locataire.storage_path (documents). Textos livres e URLs externas (ex.: YouTube) são ignorados.
# Colunas: Immeubles/Chambres (main_photo, common_photos, room_photos), Pieces.photos, Inventaire.photos (JSONB, qualquer
# profundidade), etat_de_lieux.observations e etat_de_lieux_observations.photos (JSONB), as 4 colunas de assinatura do EDL/bail,
# user_signatures.signature_url, Documents_Locataire.storage_path, Admin_Messages/Notifications.media_url.
#
# Modos de escrita (NENHUM roda sem a variável; o relatório não escreve nada):
#   LIMPAR_REFS_ENSAIO=sim   -> faz a limpeza numa transação e a DESFAZ (rollback): mostra o que mudaria.
#   CONFIRMA_LIMPAR_REFS=sim -> ANULA as referências inexistentes (COMMIT). DECISÃO DO USUÁRIO — não rode sem ordem expressa.
# A limpeza: texto nulo-ável -> NULL; array de texto -> remove o elemento; JSONB -> remove o elemento (ou a chave) que
# aponta ao objeto inexistente. Tudo numa transação, cada coluna num savepoint: gatilhos de imutabilidade (EDL arquivado,
# Contrat_Archives) RECUSAM e a coluna é reportada como « recusado », sem abortar as demais. `user_signatures.signature_url`
# e `Documents_Locataire.storage_path` são NOT NULL/UNIQUE: nunca anuladas — o relatório só conta (apagar a linha é decisão sua).
set -euo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a
C=${PG_CONTAINER:-habitafrance_pg_db}
case "$C" in habitafrance_pg_*) ;; *) echo "recusado: só contêineres habitafrance_pg_*"; exit 2;; esac
psq() { docker exec -i "$C" psql -U postgres -d postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
T=$(mktemp -d); chmod 700 "$T"; trap 'rm -rf "$T"' EXIT
chmod 755 "$T"   # o psql roda no contêiner: os arquivos vão por stdin, nunca por bind-mount

# kind: text | textarr | jsonb | fixed (NOT NULL: só conta)
SPEC='Immeubles|main_photo|text
Immeubles|common_photos|textarr
Chambres|main_photo|text
Chambres|room_photos|textarr
Pieces|photos|jsonb
Inventaire|photos|jsonb
etat_de_lieux|observations|jsonb
etat_de_lieux_observations|photos|jsonb
etat_de_lieux|proprietaire_signature_url|text
etat_de_lieux|locataire_signature_url|text
etat_de_lieux|bail_proprietaire_signature_url|text
etat_de_lieux|bail_locataire_signature_url|text
user_signatures|signature_url|fixed
Documents_Locataire|storage_path|fixed
Admin_Messages|media_url|text
Notifications|media_url|text'

# ---- 1. extrai (src, ref, obj) — só do que parece referência ao armazenamento ----
{
echo "create temp table refs(src text, ref text);"
while IFS='|' read -r t c k; do
  case "$k" in
    text|fixed) echo "insert into refs select '$t.$c', \"$c\" from public.\"$t\" where \"$c\" is not null;";;
    textarr)    echo "insert into refs select '$t.$c', x from public.\"$t\", unnest(\"$c\") x;";;
    jsonb)      echo "insert into refs select '$t.$c', jsonb_path_query(\"$c\", 'strict \$.** ? (@.type() == \"string\")') #>> '{}' from public.\"$t\";";;
  esac
done <<< "$SPEC"
cat <<'SQL'
create temp table norm as
select src, ref,
  case
    when src = 'Documents_Locataire.storage_path' then 'documents/' || ref
    when ref like 'doc:%' then 'documents/' || substr(ref, 5)
    when ref ~ '/storage/v1/object/public/photos/' then
         'photos/' || split_part(substring(ref from '/storage/v1/object/public/photos/(.*)$'), '?', 1)
  end as obj
from refs;
delete from norm where obj is null;
\copy (select distinct obj from norm) to stdout
SQL
} | psq -t -A > "$T/objs.txt"

# ---- 2. existência no Garage (HEAD assinado pela porta de administração em loopback) ----
PORT=${GARAGE_S3_PORT:-54432}; S3="http://127.0.0.1:$PORT"
EMPTY=e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
: > "$T/missing.txt"; checked=1
[ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$S3/" || true)" = 000 ] && checked=0
if [ "$checked" = 1 ]; then
  while IFS= read -r obj; do
    [ -n "$obj" ] || continue
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 -I --aws-sigv4 "aws:amz:${S3_REGION:-garage}:s3" \
           --user "$S3_ACCESS_KEY:$S3_SECRET_KEY" -H "x-amz-content-sha256: $EMPTY" "$S3/${obj%%/*}/$(python3 -c 'import sys,urllib.parse as u; print(u.quote(sys.argv[1], safe="/"))' "${obj#*/}")")
    [ "$code" = 200 ] || echo "$obj" >> "$T/missing.txt"
  done < "$T/objs.txt"
fi
n_objs=$(grep -c . "$T/objs.txt" || true); n_missing=$(grep -c . "$T/missing.txt" || true)

# ---- 3. relatório (e, se pedido, limpeza) ----
MODE=relatorio
[ "${LIMPAR_REFS_ENSAIO:-}" = sim ] && MODE=ensaio
[ "${CONFIRMA_LIMPAR_REFS:-}" = sim ] && MODE=limpar
if [ "$checked" = 0 ] && [ "$MODE" != relatorio ]; then echo "recusado: o Garage não responde em $S3 (suba-o: scripts/pg/garage_up.sh); sem verificar a existência não se limpa nada."; exit 2; fi
echo "armazenamento: $([ "$checked" = 1 ] && echo "Garage verificado" || echo "NÃO VERIFICADO (Garage inacessível) — só totais")  ·  objetos distintos referenciados: $n_objs  ·  inexistentes: $n_missing"
{
  echo "create temp table norm(src text, ref text, obj text);"
  echo "create temp table missing(obj text);"
  # as refs voltam como dados: re-extrai na mesma sessão
  while IFS='|' read -r t c k; do
    case "$k" in
      text|fixed) echo "insert into norm select '$t.$c', \"$c\", null from public.\"$t\" where \"$c\" is not null;";;
      textarr)    echo "insert into norm select '$t.$c', x, null from public.\"$t\", unnest(\"$c\") x;";;
      jsonb)      echo "insert into norm select '$t.$c', jsonb_path_query(\"$c\", 'strict \$.** ? (@.type() == \"string\")') #>> '{}', null from public.\"$t\";";;
    esac
  done <<< "$SPEC"
  cat <<'SQL'
update norm set obj = case
    when src = 'Documents_Locataire.storage_path' then 'documents/' || ref
    when ref like 'doc:%' then 'documents/' || substr(ref, 5)
    when ref ~ '/storage/v1/object/public/photos/' then
         'photos/' || split_part(substring(ref from '/storage/v1/object/public/photos/(.*)$'), '?', 1) end;
delete from norm where obj is null;
SQL
  echo "copy missing(obj) from stdin;"; cat "$T/missing.txt"; echo '\.'
  cat <<'SQL'
create temp table dang as select distinct n.ref from norm n join missing m using (obj);
\pset tuples_only on
\pset format unaligned
\echo
\echo 'tabela.coluna                                   refs  inexistentes'
select format('%-44s %5s %8s', src, count(*), count(*) filter (where obj in (select obj from missing)))
  from norm group by src order by src;
select format('%-44s %5s %8s', 'TOTAL', count(*), count(*) filter (where obj in (select obj from missing))) from norm;
SQL
  if [ "$MODE" != relatorio ]; then
    cat <<'SQL'
create function pg_temp.strip(j jsonb, d text[]) returns jsonb language plpgsql as $f$
declare k text; v jsonb; o jsonb; e jsonb;
begin
  if jsonb_typeof(j) = 'array' then
    o := '[]'::jsonb;
    for e in select * from jsonb_array_elements(j) loop
      if jsonb_typeof(e) = 'string' and (e #>> '{}') = any(d) then continue; end if;
      if jsonb_typeof(e) = 'object' and exists (select 1 from jsonb_each(e) x
            where jsonb_typeof(x.value) = 'string' and (x.value #>> '{}') = any(d)) then continue; end if;
      o := o || jsonb_build_array(pg_temp.strip(e, d));
    end loop;
    return o;
  elsif jsonb_typeof(j) = 'object' then
    o := '{}'::jsonb;
    for k, v in select * from jsonb_each(j) loop
      if jsonb_typeof(v) = 'string' and (v #>> '{}') = any(d) then continue; end if;
      o := o || jsonb_build_object(k, pg_temp.strip(v, d));
    end loop;
    return o;
  end if;
  return j;
end $f$;
\echo
\echo 'limpeza (uma transação; cada coluna num savepoint)'
begin;
SQL
    while IFS='|' read -r t c k; do
      case "$k" in
        text)    sql="update public.\"$t\" set \"$c\" = null where \"$c\" = any(d)";;
        textarr) sql="update public.\"$t\" set \"$c\" = (select coalesce(array_agg(x), '{}') from unnest(\"$c\") x where x <> all(d)) where \"$c\" && d";;
        jsonb)   sql="update public.\"$t\" set \"$c\" = pg_temp.strip(\"$c\", d) where pg_temp.strip(\"$c\", d) is distinct from \"$c\"";;
        fixed)   echo "do \$\$ begin raise notice '%', format('%-44s a decidir pelo usuário (NOT NULL/UNIQUE): %s linha(s)', '$t.$c', (select count(*) from norm n join dang using (ref) where n.src = '$t.$c')); end \$\$;"; continue;;
      esac
      cat <<SQL
do \$\$ declare d text[] := (select coalesce(array_agg(ref), '{}') from dang); n bigint;
begin
  begin
    $sql;
    get diagnostics n = row_count;
    raise notice '%', format('%-44s %s linha(s) %s', '$t.$c', n, '$( [ "$MODE" = limpar ] && echo ajustada\(s\) || echo "ajustaria(m) (ensaio)" )');
  exception when others then
    raise notice '%', format('%-44s RECUSADO (%s)', '$t.$c', sqlstate);
  end;
end \$\$;
SQL
    done <<< "$SPEC"
    if [ "$MODE" = limpar ]; then echo "commit;"; echo '\echo CONFIRMA_LIMPAR_REFS: alterações gravadas (COMMIT).'
    else echo "rollback;"; echo '\echo ENSAIO: nada foi gravado (ROLLBACK).'; fi
  fi
} | psq 2>&1 | grep -v "^SET$" | sed -e 's/^psql:.*NOTICE:  //' -e 's/^NOTICE:  //'
