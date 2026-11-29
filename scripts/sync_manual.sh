#!/usr/bin/env bash
# Sincroniza o manual do utilizador: docs/manual/ (FONTE ÚNICA, editada à mão)
# → web/manual/ (cópia servida pela app: `Uri.base.resolve('manual/index.html')`
# no botão « Manuel » da sidebar; `flutter build web` empacota tudo o que está
# em web/).
#
# ⚠️ Nunca edite web/manual/ diretamente: o próximo sync apaga a alteração.
# Rode este script depois de QUALQUER mudança em docs/manual/ e antes do build web.
# Os screenshots de depuração (`_dbg*`, `_debug*`) não são publicados.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/docs/manual"
DST="$ROOT/frontend/web/manual"

[ -d "$SRC" ] || { echo "Fonte ausente: $SRC" >&2; exit 1; }

# Espelho exato (arquivos órfãos do destino são removidos).
rm -rf "$DST"
mkdir -p "$DST/screenshots"
cp "$SRC"/*.html "$DST"/
if [ -d "$SRC/screenshots" ]; then
  for f in "$SRC"/screenshots/*; do
    case "$(basename "$f")" in _d*) continue ;; esac
    cp "$f" "$DST/screenshots/"
  done
fi

echo "Manual sincronizado: docs/manual → frontend/web/manual ($(ls "$DST"/*.html | wc -l) guias)."
echo "Lembrete: frontend/web/manual é GERADO — edite sempre docs/manual e rode este script."
