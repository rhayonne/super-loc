#!/bin/bash
# E8a — bootstrap IDEMPOTENTE do Garage (pode rodar quantas vezes quiser; só cria o que falta):
#   layout de nó único · chave de acesso do api (importada com o par FIXO do .env: sem « chave gerada » para copiar)
#   · buckets photos (website = leitura pública), documents (privado), incoming (privado, staging dos uploads)
#   · CORS (incoming: PUT; documents: GET/HEAD; origens = ALLOWED_ORIGINS) · expiração de 1 dia em `incoming`.
# A imagem do Garage não tem shell: a CLI roda por `docker exec … /garage`; CORS/expiração pela API S3 (curl --aws-sigv4)
# no porto de ADMINISTRAÇÃO publicado só em loopback (GARAGE_S3_PORT). NENHUM segredo é impresso.
# ATENÇÃO: o par de chaves vai como argumento do `docker exec` (visível por instantes no `ps` DESTA máquina); em produção
# (Coolify) importe a chave pela API de administração do Garage (token no .env), não por este script.
set -euo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a
C=${GARAGE_CONTAINER:-habitafrance_pg_garage}
case "$C" in habitafrance_pg_*) ;; *) echo "recusado: só contêineres habitafrance_pg_*"; exit 2;; esac
: "${S3_ACCESS_KEY:?}" "${S3_SECRET_KEY:?}"
case "$S3_ACCESS_KEY" in GK????????????????????????) ;; *) echo "S3_ACCESS_KEY deve ser 'GK' + 24 hex"; exit 2;; esac
G() { docker exec -e RUST_LOG=warn "$C" /garage "$@"; }
PHOTOS=${S3_BUCKET_PHOTOS:-photos}; DOCS=${S3_BUCKET_DOCUMENTS:-documents}; INC=${S3_BUCKET_INCOMING:-incoming}
PORT=${GARAGE_S3_PORT:-54432}

echo "[1/5] layout (nó único)"
if G status 2>/dev/null | grep -q "NO ROLE ASSIGNED"; then
  NODE=$(G status 2>/dev/null | awk '/NO ROLE ASSIGNED/ {print $1; exit}')
  G layout assign -z dc1 -c "${GARAGE_CAPACITY:-10G}" "$NODE" >/dev/null
  VER=$(G layout show 2>/dev/null | awk '/Current cluster layout version/ {print $NF}')
  G layout apply --version "$(( ${VER:-0} + 1 ))" >/dev/null
  echo "      layout aplicado"
else
  echo "      já existe"
fi

echo "[2/5] chave do api"
if G key info "$S3_ACCESS_KEY" >/dev/null 2>&1; then
  echo "      já existe"
else
  G key import --yes -n habitafrance-api "$S3_ACCESS_KEY" "$S3_SECRET_KEY" >/dev/null
  echo "      importada"
fi

echo "[3/5] buckets"
for b in "$PHOTOS" "$DOCS" "$INC"; do
  G bucket info "$b" >/dev/null 2>&1 || G bucket create "$b" >/dev/null
  G bucket allow --read --write --owner "$b" --key "$S3_ACCESS_KEY" >/dev/null
done
G bucket website --allow "$PHOTOS" >/dev/null           # ÚNICO bucket de leitura anônima (via gateway)
G bucket website --deny "$DOCS" >/dev/null
G bucket website --deny "$INC" >/dev/null
echo "      $PHOTOS (website) · $DOCS · $INC"

echo "[4/5] CORS e expiração (API S3, loopback:$PORT)"
S3="http://127.0.0.1:$PORT"
s3put() { # s3put <path?query> <arquivo-xml>
  local sha; sha=$(sha256sum "$2" | cut -d' ' -f1)
  curl -s -o /dev/null -w "%{http_code}" --aws-sigv4 "aws:amz:${S3_REGION:-garage}:s3" --user "$S3_ACCESS_KEY:$S3_SECRET_KEY" \
    -X PUT -H "x-amz-content-sha256: $sha" -H "Content-Type: application/xml" --data-binary @"$2" "$S3/$1"
}
TMP=$(mktemp -d); chmod 700 "$TMP"; trap 'rm -rf "$TMP"' EXIT
ORIGINS=""
IFS=',' read -ra OR <<< "${ALLOWED_ORIGINS:-http://localhost:44785,http://127.0.0.1:44785}"
for o in "${OR[@]}"; do o=$(echo "$o" | xargs); [ -n "$o" ] && ORIGINS+="<AllowedOrigin>$o</AllowedOrigin>"; done
cors() { echo "<CORSConfiguration><CORSRule>$ORIGINS$1<AllowedHeader>*</AllowedHeader><ExposeHeader>ETag</ExposeHeader><MaxAgeSeconds>3600</MaxAgeSeconds></CORSRule></CORSConfiguration>" > "$TMP/c.xml"; }
cors "<AllowedMethod>PUT</AllowedMethod>";                          [ "$(s3put "$INC?cors" "$TMP/c.xml")" = 200 ] || { echo "CORS $INC falhou"; exit 1; }
cors "<AllowedMethod>GET</AllowedMethod><AllowedMethod>HEAD</AllowedMethod>"; [ "$(s3put "$DOCS?cors" "$TMP/c.xml")" = 200 ] || { echo "CORS $DOCS falhou"; exit 1; }
echo '<LifecycleConfiguration><Rule><ID>expire-incoming</ID><Status>Enabled</Status><Filter><Prefix></Prefix></Filter><Expiration><Days>1</Days></Expiration><AbortIncompleteMultipartUpload><DaysAfterInitiation>1</DaysAfterInitiation></AbortIncompleteMultipartUpload></Rule></LifecycleConfiguration>' > "$TMP/l.xml"
[ "$(s3put "$INC?lifecycle" "$TMP/l.xml")" = 200 ] || { echo "expiração de $INC falhou"; exit 1; }
echo "      CORS ($INC: PUT · $DOCS: GET/HEAD) · expiração 1 dia em $INC"

echo "[5/5] verificação"
G bucket info "$PHOTOS" 2>/dev/null | grep -E "Website access" | sed 's/^/      /'
G bucket info "$DOCS" 2>/dev/null | grep -E "Website access" | sed 's/^/      /'
echo "garage pronto."
