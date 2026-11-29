#!/usr/bin/env bash
# Supabase LOCAL « léger » — économise ~640 Mo de RAM (studio + pg_meta + imgproxy).
#   scripts/supabase_light.sh          → arrête puis relance sans studio/pg_meta/imgproxy
#   scripts/supabase_light.sh --studio → relance AVEC studio (pour inspecter la base)
# Les DONNÉES sont conservées (volumes Docker intacts ; jamais de `db reset` ici).
# Sans imgproxy les miniatures échouent → `PublicPhoto` retombe sur l'original.
set -euo pipefail
cd "$(dirname "$0")/.."
EXCLUDE="studio,postgres-meta,imgproxy"
[[ "${1:-}" == "--studio" ]] && EXCLUDE="imgproxy"
supabase --workdir backend stop
supabase --workdir backend start -x "$EXCLUDE"
docker stats --no-stream --format 'table {{.Name}}\t{{.MemUsage}}'
