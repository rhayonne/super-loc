#!/usr/bin/env python3
"""Harness do tempo real (E9a): smoke e medição. Só biblioteca padrão. NUNCA imprime token, segredo, e-mail ou UUID.

  realtime_harness.py smoke
  realtime_harness.py measure --stages 0,100,500 --users 100 --events 120

Ambiente (passado por NOME pelos wrappers .sh): AUTH_JWT_SECRET (obrigatório), GATEWAY_URL (padrão http://127.0.0.1:54431),
PG_CONTAINER (padrão habitafrance_pg_db), API_CONTAINER, GATEWAY_CONTAINER.

Banco: UMA sessão psql persistente (`docker exec -i ... psql`) como superusuário do SANDBOX — só para criar atores
descartáveis e provocar os eventos; o backend em teste continua sem DML.
"""
import argparse
import asyncio
import base64
import hashlib
import hmac
import json
import os
import subprocess
import sys
import time
import uuid
from urllib.parse import urlparse

SECRET = os.environ.get("AUTH_JWT_SECRET", "")
GATEWAY = urlparse(os.environ.get("GATEWAY_URL", "http://127.0.0.1:54431"))
PG = os.environ.get("PG_CONTAINER", "habitafrance_pg_db")
API = os.environ.get("API_CONTAINER", "habitafrance_pg_api")
GW = os.environ.get("GATEWAY_CONTAINER", "habitafrance_pg_gateway")
HASH = "$argon2id$v=19$m=19456,t=4,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g"


def b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def mint(user: str, session: str, ttl: int = 900) -> str:
    """JWT HS256 no contrato do backend (aud, role, sub, session_id, exp). O segredo nunca sai do processo."""
    now = int(time.time())
    head = b64(json.dumps({"alg": "HS256", "typ": "JWT"}, separators=(",", ":")).encode())
    body = b64(json.dumps({"sub": user, "aud": ["authenticated"], "role": "authenticated", "session_id": session,
                           "iat": now, "exp": now + ttl}, separators=(",", ":")).encode())
    sig = hmac.new(SECRET.encode(), f"{head}.{body}".encode(), hashlib.sha256).digest()
    return f"{head}.{body}.{b64(sig)}"


class Db:
    """psql persistente: `await q(sql)` devolve as linhas (-At) da consulta."""

    async def start(self):
        self.p = await asyncio.create_subprocess_exec(
            "docker", "exec", "-i", PG, "psql", "-U", "postgres", "-d", "postgres", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1",
            stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL)
        self.lock = asyncio.Lock()

    async def q(self, sql: str):
        async with self.lock:
            self.p.stdin.write((sql.rstrip().rstrip(";") + ";\nselect '<<FIM>>';\n").encode())
            await self.p.stdin.drain()
            rows = []
            while True:
                line = (await self.p.stdout.readline()).decode().rstrip("\n")
                if line == "<<FIM>>":
                    return rows
                if line == "" and self.p.stdout.at_eof():
                    raise RuntimeError("psql encerrou (erro de SQL?)")
                rows.append(line)

    async def stop(self):
        try:
            self.p.stdin.close()
            await asyncio.wait_for(self.p.wait(), 5)
        except Exception:
            self.p.kill()


class Actor:
    def __init__(self, uid, session, token):
        self.uid, self.session, self.token = uid, session, token


async def make_actors(db: Db, n: int, tag: str):
    """n usuários (com sessão normal) em uma só consulta; devolve a lista de Actor."""
    rows = await db.q(
        f"select u, app_auth.session_create(u, 'password', 3600, sha256(convert_to(u::text, 'UTF8')), null, null) "
        f"from (select app_auth.create_user(format('zz.rt.{tag}.%s@habitafrance.test', g), '{HASH}', '{{}}'::jsonb, false, true) u "
        f"from generate_series(1, {n}) g) t")
    return [Actor(r.split("|")[0], r.split("|")[1], mint(r.split("|")[0], r.split("|")[1])) for r in rows]


async def drop_actors(db: Db, actors):
    if not actors:
        return
    ids = ",".join(f"'{a.uid}'" for a in actors)
    await db.q(f"delete from public.\"Notifications\" where recipient_id in ({ids}) or proprietaire_id in ({ids})")
    await db.q(f"delete from public.\"Messages\" where sender_id in ({ids}) or recipient_id in ({ids})")
    await db.q(f"delete from public.\"Demandes_Contact\" where locataire_id in ({ids})")
    await db.q(f"delete from public.\"Immeubles\" where owner_id in ({ids})")
    await db.q(f"select count(app_auth.user_delete(id)) from app_auth.users where id in ({ids})")


class Stream:
    """Cliente SSE sobre asyncio (HTTP/1.1 + chunked). Guarda os quadros e o instante de chegada."""

    def __init__(self, actor: Actor, on_frame=None, last_event_id=None):
        self.actor, self.on_frame, self.last_event_id = actor, on_frame, last_event_id
        self.frames = []
        self.status = None
        self.ready = asyncio.Event()
        self.done = asyncio.Event()
        self.task = None

    async def open(self):
        self.r, self.w = await asyncio.open_connection(GATEWAY.hostname, GATEWAY.port)
        lei = f"Last-Event-ID: {self.last_event_id}\r\n" if self.last_event_id else ""
        self.w.write((f"GET /realtime/v1/stream HTTP/1.1\r\nHost: {GATEWAY.hostname}:{GATEWAY.port}\r\n"
                      f"Accept: text/event-stream\r\nAuthorization: Bearer {self.actor.token}\r\n{lei}\r\n").encode())
        await self.w.drain()
        head = await asyncio.wait_for(self.r.readuntil(b"\r\n\r\n"), 15)
        self.status = int(head.split(b" ", 2)[1])
        if self.status != 200:
            self.done.set()
            return self
        self.task = asyncio.create_task(self._read())
        return self

    async def _read(self):
        buf = ""
        try:
            while True:
                size_line = await self.r.readline()
                if not size_line:
                    break
                size = int(size_line.strip() or b"0", 16)
                if size == 0:
                    break
                data = await self.r.readexactly(size + 2)
                buf += data[:-2].decode()
                while "\n\n" in buf:
                    frame, buf = buf.split("\n\n", 1)
                    t = time.time()
                    self.frames.append(frame)
                    if frame.startswith("retry:") and "event: ready" in frame:
                        self.ready.set()
                    if self.on_frame:
                        self.on_frame(self, frame, t)
        except (asyncio.IncompleteReadError, ConnectionError, ValueError):
            pass
        finally:
            self.done.set()

    def changes(self):
        return [f for f in self.frames if "event: change" in f]

    async def close(self):
        try:
            self.w.close()
        except Exception:
            pass
        if self.task:
            self.task.cancel()


def check(ok: bool, msg: str, bad: list):
    print(f"  {'ok  ' if ok else 'FAIL'} {msg}")
    if not ok:
        bad.append(msg)


async def smoke(restart_pg=False):
    if len(SECRET) < 32:
        print("AUTH_JWT_SECRET ausente (carregue o .env)")
        return 2
    bad = []
    db = Db()
    await db.start()
    actors = []
    try:
        a, b, c = await make_actors(db, 3, uuid.uuid4().hex[:8])
        actors = [a, b, c]
        imm = int((await db.q(f"insert into public.\"Immeubles\" (owner_id, type_id, name, address) values ('{b.uid}', 1, 'RT imm', '1 rue X') returning id"))[0])
        dem = int((await db.q(f"insert into public.\"Demandes_Contact\" (locataire_id, immeuble_id) values ('{a.uid}', {imm}) returning id"))[0])
        sa, sb, sc = await asyncio.gather(*[Stream(x).open() for x in (a, b, c)])
        check(all(s.status == 200 for s in (sa, sb, sc)), "3 streams abertos (200) pelo gateway", bad)
        await asyncio.wait_for(asyncio.gather(sa.ready.wait(), sb.ready.wait(), sc.ready.wait()), 10)
        check(True, "ready recebido pelos 3", bad)

        msg = int((await db.q(f"insert into public.\"Messages\" (demande_id, sender_id, recipient_id, body) "
                              f"values ({dem}, '{a.uid}', '{b.uid}', 'CORPO-SECRETO-SMOKE') returning id"))[0])
        await asyncio.sleep(1.5)
        got = lambda s, needle: any(needle in f for f in s.changes())
        check(got(sb, f'"table":"Messages","op":"INSERT","id":{msg}'), "Messages: o DESTINATÁRIO (B) recebeu o evento", bad)
        check(got(sa, f'"id":{msg}'), "Messages: o REMETENTE (A) recebeu o evento", bad)
        check(not sc.changes(), "Messages: o terceiro (C) NÃO recebeu nada", bad)

        nid = int((await db.q(f"insert into public.\"Notifications\" (proprietaire_id, recipient_id, type, title, body) "
                              f"values ('{a.uid}', '{c.uid}', 'x', 'TITULO-SECRETO-SMOKE', 'b') returning id"))[0])
        await asyncio.sleep(1.5)
        check(got(sc, f'"table":"Notifications","op":"INSERT","id":{nid}'), "Notifications: C (destinatário) recebeu", bad)
        check(not got(sa, f'"id":{nid}') and not got(sb, f'"id":{nid}'), "Notifications: A e B NÃO receberam", bad)

        d2 = int((await db.q(f"insert into public.\"Demandes_Contact\" (locataire_id, immeuble_id) values ('{c.uid}', {imm}) returning id"))[0])
        await asyncio.sleep(1.5)
        check(got(sb, f'"table":"Demandes_Contact","op":"INSERT","id":{d2}') and got(sc, f'"id":{d2}'),
              "Demandes_Contact: o locatário (C) e o DONO do imóvel (B) receberam", bad)
        check(not got(sa, f'"id":{d2}'), "Demandes_Contact: A (outro locatário) NÃO recebeu", bad)

        wire = "\n".join(f for s in (sa, sb, sc) for f in s.frames)
        check("SECRET" not in wire and "SECRETO" not in wire and a.uid not in wire and b.uid not in wire and c.uid not in wire,
              "nada de conteúdo/identificador no fio (corpo, título, UUID)", bad)

        # logout derruba o stream (a revalidação em lote roda a cada REALTIME_REVALIDATE_SECONDS)
        await db.q(f"select app_auth.revoke_sessions('{c.uid}', null, 'global', 'smoke')")
        try:
            await asyncio.wait_for(sc.done.wait(), 40)
            check("session_ended" in (sc.frames[-1] if sc.frames else ""), "logout (sessão revogada) fecha o stream com bye/session_ended", bad)
        except asyncio.TimeoutError:
            check(False, "logout NÃO fechou o stream em 40 s", bad)
        if restart_pg:
            # queda REAL do Postgres: a escuta tem de voltar sozinha, avisar os clientes (resync) e voltar a entregar
            print("  ... reiniciando o contêiner do Postgres (docker restart)")
            c_antes = len(sc.changes())
            await db.stop()
            subprocess.run(["docker", "restart", PG], capture_output=True, check=True)
            for _ in range(60):
                h = subprocess.run(["docker", "inspect", "-f", "{{.State.Health.Status}}", PG], capture_output=True, text=True).stdout.strip()
                if h == "healthy":
                    break
                await asyncio.sleep(1)
            db = Db()
            await db.start()
            t0 = time.time()
            while time.time() - t0 < 60 and not any("source_lost" in f for f in sa.frames):
                await asyncio.sleep(0.2)
            check(any("event: resync" in f and "source_lost" in f for f in sa.frames) and any("source_lost" in f for f in sb.frames),
                  f"depois do restart do Postgres os clientes receberam resync/source_lost (em {time.time() - t0:.1f} s)", bad)
            msg2 = int((await db.q(f"insert into public.\"Messages\" (demande_id, sender_id, recipient_id, body) "
                                   f"values ({dem}, '{a.uid}', '{b.uid}', 'DEPOIS-DO-RESTART') returning id"))[0])
            await asyncio.sleep(2)
            check(got(sb, f'"id":{msg2}'), "depois do restart, o evento novo chega ao destinatário (a escuta voltou)", bad)
            check(len(sc.changes()) == c_antes, "e continua sem vazar para quem não é destinatário (C não recebeu o evento de A->B)", bad)
        for s in (sa, sb, sc):
            await s.close()
    finally:
        await drop_actors(db, actors)
        await db.stop()
    print("smoke_realtime : " + ("OK" if not bad else f"FALHOU ({len(bad)})"))
    return 0 if not bad else 1


def docker_mem(container: str):
    out = subprocess.run(["docker", "stats", "--no-stream", "--format", "{{.MemUsage}}", container], capture_output=True, text=True).stdout.strip()
    used = out.split("/")[0].strip()  # ex.: 123.4MiB
    num = float("".join(ch for ch in used if ch in "0123456789."))
    return num * (1024 if used.endswith("GiB") else 1 if used.endswith("MiB") else 1 / 1024)


def proc_status(container: str):
    out = subprocess.run(["docker", "exec", container, "sh", "-c", "grep -E '^(VmRSS|VmHWM|Threads)' /proc/1/status"],
                         capture_output=True, text=True).stdout
    vals = {}
    for line in out.splitlines():
        k, v = line.split(":", 1)
        vals[k] = int(v.split()[0])
    return vals


def cgroup_peak_mib(container: str):
    out = subprocess.run(["docker", "exec", container, "sh", "-c", "cat /sys/fs/cgroup/memory.peak"], capture_output=True, text=True).stdout.strip()
    return int(out) / 1048576 if out.isdigit() else float("nan")


def pct(xs, p):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(round(p / 100 * (len(xs) - 1))))]


async def measure(stages, n_users, n_events):
    if len(SECRET) < 32:
        print("AUTH_JWT_SECRET ausente (carregue o .env)")
        return 2
    db = Db()
    await db.start()
    actors = await make_actors(db, n_users, "m" + uuid.uuid4().hex[:6])
    streams = []
    arrivals = {}  # id da notificação -> instante da 1ª chegada

    def on_frame(stream, frame, t):
        if "event: change" in frame and '"table":"Notifications"' in frame:
            nid = int(frame.split('"id":')[1].split("}")[0])
            arrivals.setdefault(nid, t)

    print(f"{'conexões':>9} {'api MiB(stats)':>15} {'api RSS MiB':>12} {'api HWM MiB':>12} {'threads':>8} {'gateway MiB':>12} {'cgroup pico MiB':>16}   latência evento→cliente ms (p50/p95/p99/max, n)")
    rc = 0
    try:
        for target in stages:
            while len(streams) < target:
                lote = []
                for i in range(len(streams), min(target, len(streams) + 25)):
                    a = actors[i % n_users]
                    lote.append(Stream(a, on_frame).open())
                abertos = await asyncio.gather(*lote)
                bad = [s for s in abertos if s.status != 200]
                if bad:
                    print(f"  conexão recusada: status {bad[0].status} (limites?)")
                    return 1
                streams.extend(abertos)
            reduziu = len(streams) > target
            while len(streams) > target:
                await streams.pop().close()
            if streams:
                await asyncio.wait_for(asyncio.gather(*[s.ready.wait() for s in streams]), 60)
            # assenta (JIT/GC) antes de medir; ao REDUZIR espera o heartbeat (15 s) revelar as conexões fechadas
            await asyncio.sleep(20 if reduziu else 6)
            mems = []
            for _ in range(3):
                mems.append(docker_mem(API))
                await asyncio.sleep(1)
            st, gw = proc_status(API), docker_mem(GW)
            lat = []
            if streams:
                # eventos para destinatários CONECTADOS (estágio >= 1 conexão): um insert a cada ~40 ms
                arrivals.clear()
                sent = {}
                abertos_users = {s.actor.uid for s in streams}
                alvo = [a for a in actors if a.uid in abertos_users]
                for i in range(n_events):
                    r = alvo[i % len(alvo)]
                    row = (await db.q(f"insert into public.\"Notifications\" (proprietaire_id, recipient_id, type, title) values "
                                      f"('{r.uid}', '{r.uid}', 'x', 'lat') returning id, extract(epoch from clock_timestamp())"))[0]
                    nid, t0 = row.split("|")
                    sent[int(nid)] = float(t0)
                    await asyncio.sleep(0.04)
                await asyncio.sleep(2)
                lat = [(arrivals[i] - sent[i]) * 1000 for i in sent if i in arrivals]
                perdidos = len(sent) - len(lat)
            cell = (f"{pct(lat, 50):.1f}/{pct(lat, 95):.1f}/{pct(lat, 99):.1f}/{max(lat):.1f} (n={len(lat)}, perdidos={perdidos})") if lat else "—"
            print(f"{len(streams):>9} {max(mems):>15.1f} {st['VmRSS'] / 1024:>12.1f} {st['VmHWM'] / 1024:>12.1f} {st['Threads']:>8} {gw:>12.1f} {cgroup_peak_mib(API):>16.1f}   {cell}")
            if lat and perdidos:
                rc = 1
    finally:
        for s in streams:
            await s.close()
        await drop_actors(db, actors)
        await db.stop()
    return rc


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=["smoke", "measure"])
    ap.add_argument("--restart-pg", action="store_true", help="smoke: reinicia o contêiner do Postgres no meio (queda real)")
    ap.add_argument("--stages", default="0,100,500")
    ap.add_argument("--users", type=int, default=100)
    ap.add_argument("--events", type=int, default=120)
    args = ap.parse_args()
    if args.mode == "smoke":
        sys.exit(asyncio.run(smoke(args.restart_pg)))
    sys.exit(asyncio.run(measure([int(x) for x in args.stages.split(",")], args.users, args.events)))


if __name__ == "__main__":
    main()
