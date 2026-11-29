#!/usr/bin/env bash
# Mede a RAM do contêiner NATIVO (habitafrance-api:native, ver backend/api/Dockerfile.native) na mesma carga de
# measure_ram.sh (4 threads, 30 s de login argon2id + GET /user). Pré-requisito: o contêiner `habitafrance_pg_api_native`
# de pé (porta 54438). Uso: sg docker -c "scripts/api/measure_native.sh"
set -uo pipefail
C=habitafrance_pg_api_native
st() { docker stats --no-stream --format '{{.MemUsage}}' $C | sed 's/ \/.*//'; }
echo "NATIVO ocioso (cgroup): $(st)"
python3 - <<'PY'
import json, threading, time, urllib.request
base="http://127.0.0.1:54438/auth/v1"; email=f"ram-nat-{int(time.time())}@example.fr"; pw="Sup3rSecret!ram1"
def call(path, body=None, tok=None):
    req=urllib.request.Request(base+path, data=json.dumps(body).encode() if body is not None else None,
        headers={"Content-Type":"application/json","apikey":"x", **({"Authorization":"Bearer "+tok} if tok else {})}, method="POST" if body is not None else "GET")
    try:
        with urllib.request.urlopen(req, timeout=10) as r: return r.status, r.read()
    except urllib.error.HTTPError as e: return e.code, e.read()
call("/signup",{"email":email,"password":pw})
stop=time.time()+30; n=[0]
def work():
    while time.time()<stop:
        s,b=call("/token?grant_type=password",{"email":email,"password":pw})
        if s==200:
            call("/user",None,json.loads(b)["access_token"]); n[0]+=2
ts=[threading.Thread(target=work) for _ in range(4)]
[t.start() for t in ts]; [t.join() for t in ts]
print("requisicoes na carga:", n[0], "em 30 s")
ts=[]
for i in range(15):
    t=time.perf_counter(); call("/token?grant_type=password",{"email":email,"password":pw}); ts.append((time.perf_counter()-t)*1000)
ts.sort(); print("login sequencial: mediana %.0f ms" % ts[7])
PY
echo "NATIVO apos carga (cgroup): $(st)"
docker exec $C cat /sys/fs/cgroup/memory.peak | awk '{printf "NATIVO pico cgroup: %.0f MiB\n", $1/1048576}'
docker exec habitafrance_pg_db psql -U postgres -d postgres -X -q -c "delete from app_auth.users where email like 'ram-nat-%@example.fr'"
