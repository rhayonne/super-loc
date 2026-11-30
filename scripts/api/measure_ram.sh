#!/usr/bin/env bash
# Mede a RAM do contêiner `api` (imagem habitafrance-api:e3) em variantes de flags da JVM: ocioso (30 s após o
# start) e sob carga leve (4 threads, 30 s: login argon2id + GET /user). Mede com `docker stats` (uso do cgroup),
# VmRSS do processo e o PICO do cgroup (memory.peak). Só toca `habitafrance_pg_api*` e o sandbox `habitafrance-pg`.
# Uso: sg docker -c "scripts/api/measure_ram.sh [numeros das variantes, ex.: 6 7 8]"      (um processo pesado por vez: pare o resto antes)
set -uo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a
NET=habitafrance-pg_default; IMG=habitafrance-api:e3; C=habitafrance_pg_api_measure
MEM=${MEM:-320m}
docker stop habitafrance_pg_api >/dev/null 2>&1
trap 'docker rm -f $C >/dev/null 2>&1; docker start habitafrance_pg_api >/dev/null 2>&1' EXIT
BASE="-XX:+UseSerialGC -Xss512k -XX:ReservedCodeCacheSize=32m -XX:MaxMetaspaceSize=96m"
declare -A V
V[1_padrao_sem_ajuste]=""
V[2_serial_xmx128]="$BASE -Xmx128m"
V[3_serial_xmx128_AOT]="$BASE -Xmx128m -XX:AOTCache=/app/api.aot"
V[4_serial_xmx64_AOT]="$BASE -Xmx64m -XX:AOTCache=/app/api.aot"
V[5_serial_xmx96_AOT_C1]="$BASE -Xmx96m -XX:TieredStopAtLevel=1 -XX:AOTCache=/app/api.aot"
V[6_serial_xmx96_AOT]="$BASE -Xmx96m -XX:AOTCache=/app/api.aot"
V[7_serial_xmx96_AOT_lazy]="$BASE -Xmx96m -XX:-UsePerfData -Dspring.main.lazy-initialization=true -XX:AOTCache=/app/api.aot"
V[8_serial_xmx96_AOT_C1_lazy]="$BASE -Xmx96m -XX:-UsePerfData -XX:TieredStopAtLevel=1 -Dspring.main.lazy-initialization=true -XX:AOTCache=/app/api.aot"
V[9_padrao_sem_limite_2g]=""
EMAIL="ram-$(date +%s)@example.fr"; PW="Sup3rSecret!ram1"
printf '%-26s %9s %9s %9s %9s %9s %8s\n' variante "ocioso_MiB" "ociosoRSS" "carga_MiB" "cargaRSS" "pico_MiB" "partida_s"
for k in $(printf '%s\n' "${!V[@]}" | sort); do
  if [ $# -gt 0 ] && [[ ! " $* " =~ " ${k%%_*} " ]]; then continue; fi
  M=$MEM; [ "${k%%_*}" = 9 ] && M=2g
  docker rm -f $C >/dev/null 2>&1
  t0=$(date +%s.%N)
  docker run -d --name $C --network $NET --memory $M -p 127.0.0.1:54439:8080 \
    -e DB_URL=jdbc:postgresql://db:5432/postgres -e DB_USER=app_api -e DB_PASSWORD="$APP_API_PASSWORD" -e AUTH_JWT_SECRET \
    -e SMTP_HOST=mailpit -e API_RATELIMIT_AUTHPER5MIN=1000000 -e API_RATELIMIT_REFRESHPER5MIN=1000000 -e JAVA_OPTS="${V[$k]}" $IMG >/dev/null
  for i in $(seq 1 120); do curl -sf -o /dev/null http://127.0.0.1:54439/auth/v1/health && break; sleep 0.25; done
  t1=$(date +%s.%N); start=$(awk -v a="$t0" -v b="$t1" 'BEGIN{printf "%.1f", b-a}')
  sleep 30
  st() { docker stats --no-stream --format '{{.MemUsage}}' $C | sed 's/ \/.*//; s/MiB//'; }
  rss() { docker exec $C sh -c "awk '/VmRSS/{printf \"%.0f\", \$2/1024}' /proc/1/status"; }
  idle=$(st); idlerss=$(rss)
  python3 - "$EMAIL" "$PW" <<'PY'
import sys, json, threading, time, urllib.request
base="http://127.0.0.1:54439/auth/v1"; email,pw=sys.argv[1],sys.argv[2]
def call(path, body=None, tok=None):
    req=urllib.request.Request(base+path, data=json.dumps(body).encode() if body is not None else None,
        headers={"Content-Type":"application/json","apikey":"x", **({"Authorization":"Bearer "+tok} if tok else {})}, method="POST" if body is not None else "GET")
    try:
        with urllib.request.urlopen(req, timeout=10) as r: return r.status, r.read()
    except urllib.error.HTTPError as e: return e.code, e.read()
call("/signup",{"email":email,"password":pw})
# E4b: o e-mail precisa ser confirmado antes do 1o login: pega o link no Mailpit e resgata
time.sleep(2)
mp="http://127.0.0.1:54425/api/v1"
msgs=json.load(urllib.request.urlopen(mp+"/search?query=to:"+email))["messages"]
if msgs:
    import re
    txt=json.load(urllib.request.urlopen(mp+"/message/"+msgs[0]["ID"]))["Text"]
    m=re.search(r"ott=([A-Za-z0-9_-]+)&k=([a-z]+)",txt)
    if m: call("/redeem",{"token":m.group(1),"kind":m.group(2)})
stop=time.time()+30; n=[0]
def work():
    while time.time()<stop:
        s,b=call("/token?grant_type=password",{"email":email,"password":pw})
        if s==200:
            call("/user",None,json.loads(b)["access_token"]); n[0]+=2
ts=[threading.Thread(target=work) for _ in range(4)]
[t.start() for t in ts]; [t.join() for t in ts]
print(f"  requisicoes na carga: {n[0]} em 30 s", file=sys.stderr)
PY
  load=$(st); loadrss=$(rss)
  peak=$(docker exec $C sh -c 'cat /sys/fs/cgroup/memory.peak' | awk '{printf "%.0f", $1/1048576}')
  printf '%-26s %9s %9s %9s %9s %9s %8s\n' "$k" "$idle" "$idlerss" "$load" "$loadrss" "$peak" "$start"
  docker rm -f $C >/dev/null 2>&1
done
docker exec habitafrance_pg_db psql -U postgres -d postgres -X -q -c "delete from app_auth.users where email like 'ram-%@example.fr'" >/dev/null
