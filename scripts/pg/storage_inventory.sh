#!/bin/bash
# E5 -> E8: inventario (so contagens/prefixos de 1o nivel, nunca nomes completos) do que o dump referencia em
# storage.buckets/objects. Os BYTES nao estao no dump (ficam no volume do Storage); a E8 os copia.
#   sg docker -c "scripts/pg/storage_inventory.sh"
set -euo pipefail
cd "$(dirname "$0")/../.."
. scripts/pg/lib_dump_reader.sh
reader_start; trap reader_stop EXIT
reader_psql -c "\pset footer off" -c "select id bucket, public, file_size_limit, allowed_mime_types from storage.buckets order by 1" </dev/null
reader_psql -c "\pset footer off" -c "select bucket_id, split_part(name,'/',1) prefixo, count(*) objetos, pg_size_pretty(sum((metadata->>'size')::bigint)) tamanho_declarado, count(distinct split_part(name,'/',2)) subpastas_nivel2 from storage.objects group by 1,2 order by 1,2" </dev/null
reader_psql -tA -c "select 'total objetos='||count(*)||' soma_bytes='||coalesce(sum((metadata->>'size')::bigint),0) from storage.objects" </dev/null
reader_psql -tA -c "select 'referencias em tabelas (public): '||(select count(*) from public.\"Documents_Locataire\")||' Documents_Locataire.storage_path, '||(select count(*) from public.user_signatures)||' user_signatures' " </dev/null
