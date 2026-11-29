#!/usr/bin/env python3
"""Publie les edge functions (backend/supabase/functions/*/index.ts) sur le Supabase
self-hosted de Coolify (service « supabase-habitafrance »).

Idempotent : à relancer après chaque modification d'une fonction.

    python3 scripts/deploy_functions_coolify.py --dry-run   # montre ce qui changerait
    python3 scripts/deploy_functions_coolify.py             # publie + redémarre + smoke test
    python3 scripts/deploy_functions_coolify.py smoke --base-url http://127.0.0.1:54321

Comment c'est monté (Coolify v4.7.x)
------------------------------------
* Le conteneur `supabase-edge-functions` monte `./volumes/functions` sur
  `/home/deno/functions`. Chaque fonction y est déclarée comme **bind de fichier**
  (`type: bind` + `content:`) dans le `docker_compose_raw` du service.
* ⚠️ Coolify ne lit `content:` qu'à la **création** du « file storage » : s'il
  existe déjà pour ce `target`, le contenu stocké en base gagne sur celui du
  compose (parsers.php, branche « array volume »). Le compose ne porte donc qu'un
  contenu bouche-trou, et le **vrai contenu** est poussé ensuite par
  `PATCH /services/{uuid}/storages` (type `file`), qui fait foi et réécrit le
  fichier sur le serveur (ServerStorageSaveJob). Ça évite aussi de faire passer
  le TypeScript (plein de `${...}`) par le YAML et l'interpolation de Compose.
  Ne jamais marquer ces binds `:ro`/`read_only` : l'API refuserait le contenu.
* `main/index.ts` (le routeur du edge-runtime, file storage déjà fourni par le
  template Supabase de Coolify) est remplacé de la même façon par MAIN_TEMPLATE
  ci-dessous : liste blanche des fonctions + `verify_jwt` **par fonction**
  (miroir du cloud) au lieu du `VERIFY_JWT` global.
* Variables lues par les fonctions : ajoutées à `environment:` du conteneur en
  référence à des variables du service Coolify (`${SMTP_HOST}`…), créées via
  l'API si absentes. Une valeur déjà renseignée n'est **jamais** écrasée.
  `SMTP_HOST/PORT/USER/PASS` sont les **mêmes** variables que le SMTP de l'Auth
  (GoTrue) : un seul réglage sert aux deux.
* Redémarrage : l'API Coolify ne redémarre qu'un service entier
  (`/restart` = stop + `compose up --force-recreate`, `/start` est refusé sur un
  service en marche). C'est fait seulement si quelque chose a changé.
  Si le service ne redevient pas sain, le compose et `main/index.ts` d'origine
  sont restaurés depuis la sauvegarde.

Secrets : jeton Coolify `~/.config/coolify/token`, clés Supabase
`~/.config/coolify/supabase-habitafrance.env`. Rien n'est jamais affiché.
"""

from __future__ import annotations

import argparse
import base64
import datetime as dt
import difflib
import hashlib
import json
import os
import re
import sys
import time
from pathlib import Path

import requests
import yaml

REPO = Path(__file__).resolve().parent.parent
FUNCTIONS_DIR = REPO / "backend" / "supabase" / "functions"

API = os.environ.get("COOLIFY_API", "https://nov-aon.com/api/v1")
TOKEN_FILE = Path.home() / ".config" / "coolify" / "token"
SUPABASE_ENV_FILE = Path.home() / ".config" / "coolify" / "supabase-habitafrance.env"
SERVICE_UUID = os.environ.get("COOLIFY_SERVICE_UUID", "cdunt9h2uwm6xa4thutzlco5")
EDGE_SERVICE = "supabase-edge-functions"
FUNCTIONS_MOUNT = "/home/deno/functions"
MAIN_MOUNT = f"{FUNCTIONS_MOUNT}/main/index.ts"
PLACEHOLDER = "// managed by scripts/deploy_functions_coolify.py"
ENV_MARKER = "      # habitafrance: variables des edge functions (scripts/deploy_functions_coolify.py)"
VOL_MARKER = "      # habitafrance: edge functions (contenu poussé par scripts/deploy_functions_coolify.py)"

# verify_jwt du cloud (`list_edge_functions`, 10/11/2026). Une fonction absente
# de cette table est traitée comme verify_jwt=true (le plus sûr) avec un avertissement.
VERIFY_JWT = {
    "invite-locataire": True,
    "delete-account": True,
    "log-connection": True,
    "record-signature-audit": True,
    "manage-user-auth": False,  # valide le JWT elle-même (preflight CORS)
    "notify-edl": False,
    "notify-proprietaire": False,  # appelée juste après signUp, sans session
    "notify-rendezvous": False,
    "notify-activation": False,
    "send-quittance": False,  # valide le JWT elle-même (cf. config.toml)
}

# Variables du service Coolify référencées par le conteneur. Valeur par défaut
# posée seulement si la variable est absente ou vide. SMTP_* (hors FROM) existent
# déjà (SMTP de l'Auth) : on les réutilise sans y toucher.
ENV_DEFAULTS = {
    "SMTP_HOST": "",
    "SMTP_PORT": "",
    "SMTP_USER": "",
    "SMTP_PASS": "",
    "SMTP_FROM": "",
    "DEV_TEST_EMAIL": "",
    "FORM_NEW_PROPRIETAIRE": "",
    "ALLOWED_REDIRECT_ORIGINS": "https://rhayonne.github.io,http://localhost:44785",
    "APP_URL": "https://rhayonne.github.io/super-loc/",
}

MAIN_TEMPLATE = r"""// HabitaFrance — routeur principal du edge-runtime (Supabase self-hosted, Coolify).
// GÉNÉRÉ par scripts/deploy_functions_coolify.py : toute modification faite ici
// dans Coolify sera écrasée au prochain déploiement.
//
// Différences avec le main/index.ts du template Coolify :
//  * liste blanche des fonctions publiées (404 sinon, avant toute vérification) ;
//  * verify_jwt PAR FONCTION, miroir du cloud (JWT_REQUIRED) — la variable
//    VERIFY_JWT (FUNCTIONS_VERIFY_JWT du service) à 'true' force la vérification
//    pour toutes ;
//  * OPTIONS (preflight CORS) n'est jamais soumis au JWT ;
//  * JWT_SECRET / VERIFY_JWT ne sont pas transmis aux workers.
import * as jose from 'https://deno.land/x/jose@v4.14.4/index.ts'

const FUNCTIONS = new Set<string>(__FUNCTIONS__)
const JWT_REQUIRED = new Set<string>(__JWT_REQUIRED__)

const JWT_SECRET = Deno.env.get('JWT_SECRET')
const SUPABASE_URL = Deno.env.get('SUPABASE_URL')
const VERIFY_JWT_ALL = Deno.env.get('VERIFY_JWT') === 'true'
const WORKER_ENV_EXCLUDED = new Set(['JWT_SECRET', 'VERIFY_JWT'])

console.log('main function started', { functions: [...FUNCTIONS], jwtRequired: [...JWT_REQUIRED] })

let SUPABASE_JWT_KEYS: ReturnType<typeof jose.createRemoteJWKSet> | null = null
if (SUPABASE_URL) {
  try {
    SUPABASE_JWT_KEYS = jose.createRemoteJWKSet(new URL('/auth/v1/.well-known/jwks.json', SUPABASE_URL))
  } catch (e) {
    console.error('Failed to fetch JWKS from SUPABASE_URL:', e)
  }
}

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  })
}

function getAuthToken(req: Request): string {
  const authHeader = req.headers.get('authorization')
  if (!authHeader) throw new Error('Missing authorization header')
  const [bearer, token] = authHeader.split(' ')
  if (bearer !== 'Bearer' || !token) throw new Error(`Auth header is not 'Bearer {token}'`)
  return token
}

async function isValidJWT(jwt: string): Promise<boolean> {
  let alg: string | undefined
  try {
    alg = jose.decodeProtectedHeader(jwt).alg
  } catch {
    return false
  }
  try {
    if (alg === 'HS256') {
      if (!JWT_SECRET) return false
      await jose.jwtVerify(jwt, new TextEncoder().encode(JWT_SECRET))
      return true
    }
    if ((alg === 'ES256' || alg === 'RS256') && SUPABASE_JWT_KEYS) {
      await jose.jwtVerify(jwt, SUPABASE_JWT_KEYS)
      return true
    }
  } catch (e) {
    console.error('JWT verification error', e)
  }
  return false
}

Deno.serve(async (req: Request) => {
  const { pathname } = new URL(req.url)
  const service_name = pathname.split('/')[1] ?? ''

  if (!service_name) return json(400, { msg: 'missing function name in request' })
  if (!FUNCTIONS.has(service_name)) return json(404, { msg: 'Function not found' })

  if (req.method !== 'OPTIONS' && (VERIFY_JWT_ALL || JWT_REQUIRED.has(service_name))) {
    try {
      if (!(await isValidJWT(getAuthToken(req)))) return json(401, { msg: 'Invalid JWT' })
    } catch (e) {
      return json(401, { msg: String(e) })
    }
  }

  const servicePath = `/home/deno/functions/${service_name}`
  const envVars = Object.entries(Deno.env.toObject()).filter(([k]) => !WORKER_ENV_EXCLUDED.has(k))

  try {
    const worker = await EdgeRuntime.userWorkers.create({
      servicePath,
      memoryLimitMb: 150,
      workerTimeoutMs: 60 * 1000,
      noModuleCache: false,
      importMapPath: null,
      envVars,
    })
    return await worker.fetch(req)
  } catch (e) {
    console.error(`worker error for ${service_name}`, e)
    return json(500, { msg: String(e) })
  }
})
"""


# ---------------------------------------------------------------- utilitaires

def log(msg: str) -> None:
    print(msg, flush=True)


def sha(s: str) -> str:
    return hashlib.sha256(s.strip().encode()).hexdigest()[:12]


def same_content(a: str | None, b: str | None) -> bool:
    """Coolify (middleware TrimStrings de Laravel) retire les blancs en début et
    fin de `content` : on compare donc sans eux, sinon chaque relance
    re-pousserait tout et redémarrerait le service pour rien."""
    return (a or "").strip() == (b or "").strip()


def load_env_file(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    if not path.exists():
        return out
    for line in path.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        out[k.strip().removeprefix("export ").strip()] = v.strip().strip("'\"")
    return out


class Coolify:
    def __init__(self) -> None:
        token = TOKEN_FILE.read_text().strip()
        self.s = requests.Session()
        self.s.headers.update({"Authorization": f"Bearer {token}", "Accept": "application/json"})

    def req(self, method: str, path: str, **kw):
        r = self.s.request(method, f"{API}{path}", timeout=60, **kw)
        if r.status_code >= 400:
            raise RuntimeError(f"{method} {path} → {r.status_code}: {r.text[:500]}")
        return r.json() if r.content else None

    def service(self):
        return self.req("GET", f"/services/{SERVICE_UUID}")

    def storages(self):
        return self.req("GET", f"/services/{SERVICE_UUID}/storages")["file_storages"]

    def envs(self):
        return self.req("GET", f"/services/{SERVICE_UUID}/envs")


# ----------------------------------------------------------------- fonctions

def discover_functions() -> dict[str, str]:
    funcs = {}
    for p in sorted(FUNCTIONS_DIR.glob("*/index.ts")):
        slug = p.parent.name
        if slug.startswith((".", "_")) or slug in ("main", "hello"):
            continue
        funcs[slug] = p.read_text()
    if not funcs:
        sys.exit("Aucune fonction trouvée dans backend/supabase/functions/*/index.ts")
    for slug in funcs:
        if slug not in VERIFY_JWT:
            log(f"⚠️  {slug} absente de VERIFY_JWT → traitée comme verify_jwt=true")
    return funcs


def render_main(slugs: list[str]) -> str:
    required = [s for s in slugs if VERIFY_JWT.get(s, True)]
    return (MAIN_TEMPLATE
            .replace("__FUNCTIONS__", json.dumps(slugs))
            .replace("__JWT_REQUIRED__", json.dumps(required)))


# ------------------------------------------------------------ édition compose

def _block_bounds(lines: list[str], start: int, indent: int) -> int:
    """Fin (exclue) du bloc qui commence à `start` : prochaine ligne non vide
    d'indentation <= indent (hors commentaires plus indentés)."""
    for i in range(start + 1, len(lines)):
        line = lines[i]
        if not line.strip():
            continue
        cur = len(line) - len(line.lstrip(" "))
        if cur <= indent:
            return i
    return len(lines)


def edit_compose(raw: str, slugs: list[str]) -> str:
    lines = raw.split("\n")
    try:
        svc = lines.index(f"  {EDGE_SERVICE}:")
    except ValueError:
        sys.exit(f"Service {EDGE_SERVICE} introuvable dans le compose.")
    svc_end = _block_bounds(lines, svc, 2)
    block = lines[svc:svc_end]

    def section(name: str) -> tuple[int, int]:
        idx = block.index(f"    {name}:")
        return idx, _block_bounds(block, idx, 4)

    # --- environment : retire nos lignes puis les ré-ajoute à la fin
    e0, e1 = section("environment")
    keep = []
    for line in block[e0 + 1:e1]:
        if line == ENV_MARKER:
            continue
        m = re.match(r"^      - ['\"]?([A-Z0-9_]+)=", line)
        if m and m.group(1) in ENV_DEFAULTS:
            continue
        keep.append(line)
    env_new = keep + [ENV_MARKER] + [f"      - '{k}=${{{k}}}'" for k in ENV_DEFAULTS]
    block = block[:e0 + 1] + env_new + block[e1:]

    # --- volumes : retire les binds de fonctions (hors main/hello) puis ré-ajoute
    v0, v1 = section("volumes")
    items: list[list[str]] = []
    for line in block[v0 + 1:v1]:
        if line == VOL_MARKER:
            continue
        if re.match(r"^      -( |$)", line) or not items:
            items.append([line])
        else:
            items[-1].append(line)
    pat = re.compile(re.escape(FUNCTIONS_MOUNT) + r"/([A-Za-z0-9_.-]+)/index\.ts")
    kept_items = []
    for it in items:
        m = pat.search("\n".join(it))
        if m and m.group(1) not in ("main", "hello"):
            continue
        kept_items.append(it)
    vol_new = [l for it in kept_items for l in it] + [VOL_MARKER]
    for slug in slugs:
        vol_new += [
            "      -",
            "        type: bind",
            f"        source: ./volumes/functions/{slug}/index.ts",
            f"        target: {FUNCTIONS_MOUNT}/{slug}/index.ts",
            f"        content: '{PLACEHOLDER}'",
        ]
    block = block[:v0 + 1] + vol_new + block[v1:]

    new = "\n".join(lines[:svc] + block + lines[svc_end:])
    _check_compose(raw, new, slugs)
    return new


def normalize_compose(raw: str) -> str:
    """Après chaque parse, Coolify retire de `docker_compose_raw` les `content:`
    et nos commentaires-repères : on les ignore pour décider s'il faut PATCHer
    (sinon chaque relance redémarrerait le service pour rien)."""
    drop = {ENV_MARKER, VOL_MARKER, f"        content: '{PLACEHOLDER}'"}
    return "\n".join(l for l in raw.split("\n") if l not in drop).strip()


def _strip_content(v):
    if isinstance(v, dict):
        return {k: _strip_content(x) for k, x in v.items() if k != "content"}
    if isinstance(v, list):
        return [_strip_content(x) for x in v]
    return v


def _check_compose(old: str, new: str, slugs: list[str]) -> None:
    a, b = yaml.safe_load(old), yaml.safe_load(new)
    for name in set(a["services"]) | set(b["services"]):
        if name != EDGE_SERVICE and a["services"].get(name) != b["services"].get(name):
            sys.exit(f"Contrôle : le service {name} a changé — abandon.")
    if {k: v for k, v in a.items() if k != "services"} != {k: v for k, v in b.items() if k != "services"}:
        sys.exit("Contrôle : une section hors `services` a changé — abandon.")
    edge = b["services"][EDGE_SERVICE]
    env_keys = {e.split("=", 1)[0] for e in edge["environment"]}
    missing = set(ENV_DEFAULTS) - env_keys
    targets = {v["target"] for v in edge["volumes"] if isinstance(v, dict)}
    missing |= {s for s in slugs if f"{FUNCTIONS_MOUNT}/{s}/index.ts" not in targets}
    if missing or MAIN_MOUNT not in targets:
        sys.exit(f"Contrôle : éléments manquants dans le compose généré : {missing or MAIN_MOUNT}")
    old_edge = a["services"][EDGE_SERVICE]
    for k in set(old_edge) | set(edge):
        if k not in ("environment", "volumes") and old_edge.get(k) != edge.get(k):
            sys.exit(f"Contrôle : la clé {k} de {EDGE_SERVICE} a changé — abandon.")


# ------------------------------------------------------------------ étapes

def ensure_envs(c: Coolify, dry: bool) -> bool:
    existing = {e["key"]: e for e in c.envs()}
    changed = False
    for key, default in ENV_DEFAULTS.items():
        e = existing.get(key)
        if e is None:
            log(f"  env {key} : création ({'valeur par défaut' if default else 'vide'})")
            if not dry:
                c.req("POST", f"/services/{SERVICE_UUID}/envs",
                      json={"key": key, "value": default, "is_literal": True})
            changed = True
        elif not (e.get("value") or "") and default:
            log(f"  env {key} : vide → valeur par défaut")
            if not dry:
                c.req("PATCH", f"/services/{SERVICE_UUID}/envs",
                      json={"key": key, "value": default, "is_literal": True})
            changed = True
        else:
            log(f"  env {key} : {'renseignée' if e.get('value') else 'vide'} (inchangée)")
    return changed


def push_contents(c: Coolify, wanted: dict[str, str], dry: bool) -> list[str]:
    """wanted = {mount_path: contenu}. Retourne les mount_paths mis à jour."""
    by_mount = {s["mount_path"]: s for s in c.storages()}
    updated = []
    for mount, content in wanted.items():
        s = by_mount.get(mount)
        if s is None:
            if dry:
                log(f"  {mount} : sera créé par le compose puis rempli ({sha(content)})")
                updated.append(mount)
                continue
            raise RuntimeError(f"file storage absent après PATCH du compose : {mount}")
        if s.get("is_directory"):
            raise RuntimeError(f"{mount} est enregistré comme RÉPERTOIRE dans Coolify — à corriger à la main")
        if same_content(s.get("content"), content):
            log(f"  {mount} : à jour ({sha(content)})")
            continue
        log(f"  {mount} : {sha(s.get('content') or '')} → {sha(content)}")
        if not dry:
            c.req("PATCH", f"/services/{SERVICE_UUID}/storages",
                  json={"uuid": s["uuid"], "type": "file", "content": content})
        updated.append(mount)
    return updated


def verify_contents(c: Coolify, wanted: dict[str, str]) -> None:
    by_mount = {s["mount_path"]: s for s in c.storages()}
    bad = [m for m, content in wanted.items()
           if not same_content((by_mount.get(m) or {}).get("content"), content)]
    if bad:
        raise RuntimeError(f"contenu Coolify différent du dépôt après déploiement : {bad}")
    log(f"  {len(wanted)} fichiers vérifiés (identiques au dépôt, aux blancs de fin près)")


def wait_healthy(c: Coolify, base_url: str, timeout: int = 600) -> bool:
    """Attend que Coolify voie le service sain ET que le nouveau main réponde
    (slug inconnu → 404 « Function not found », l'ancien main répondait 500)."""
    started = time.time()
    deadline = started + timeout
    last = ""
    seen_restart = False  # /restart est mis en file : ne pas conclure avant qu'il ait démarré
    time.sleep(10)
    while time.time() < deadline:
        try:
            svc = c.service()
            apps = [a for a in svc.get("applications", []) if a.get("name") != "minio-createbucket"]
            unhealthy = [a["name"] for a in apps if "excluded" not in (a.get("status") or "")
                         and not (a.get("status") or "").startswith("running")]
            r = requests.post(f"{base_url}/functions/v1/__nope__", timeout=15)
            main_ok = r.status_code == 404 and "Function not found" in r.text
            last = f"service={svc.get('status')} pas prêts={unhealthy} main={r.status_code}"
            if not svc.get("status", "").startswith("running") or unhealthy:
                seen_restart = True
            if ((seen_restart or time.time() - started > 120)
                    and svc.get("status", "").startswith("running") and not unhealthy and main_ok):
                log(f"  sain : {last}")
                return True
        except Exception as e:  # pendant le redémarrage, Kong peut ne pas répondre
            last = f"erreur transitoire : {type(e).__name__}"
        log(f"  … {last}")
        time.sleep(15)
    log(f"  délai dépassé : {last}")
    return False


# -------------------------------------------------------------- smoke tests

# Fonctions publiques par conception : sans e-mail dans le corps, elles répondent
# 200 avec ce motif (aucun e-mail envoyé).
PUBLIC_EXPECTED = {"notify-proprietaire": "missing_email"}

def smoke(base_url: str, anon_key: str | None, slugs: list[str]) -> bool:
    """Sans créer de compte ni envoyer d'e-mail. Attendu pour chaque fonction :
    OPTIONS → 2xx ; POST sans Authorization → 4xx (jamais 404/5xx) ;
    POST avec la clé anon et `{}` → 4xx (la fonction elle-même refuse :
    pas d'utilisateur, ou paramètres manquants). Slug inconnu → 404."""
    ok_all = True
    rows = []
    h_anon = {"Authorization": f"Bearer {anon_key}", "apikey": anon_key} if anon_key else None
    for slug in slugs + ["__nope__"]:
        url = f"{base_url}/functions/v1/{slug}"
        res = {}
        try:
            r = requests.options(url, timeout=60, headers={
                "Origin": "http://localhost:44785",
                "Access-Control-Request-Method": "POST",
                "Access-Control-Request-Headers": "authorization,content-type,apikey"})
            res["OPTIONS"] = r.status_code
            r = requests.post(url, json={}, timeout=60)
            res["POST"] = (r.status_code, r.text[:80].replace("\n", " "))
            if h_anon:
                r = requests.post(url, json={}, headers=h_anon, timeout=60)
                res["ANON"] = (r.status_code, r.text[:80].replace("\n", " "))
        except Exception as e:
            res["error"] = type(e).__name__
        def refused(code_body) -> bool:
            code, body = code_body
            if slug in PUBLIC_EXPECTED:  # publique par conception : 200 + refus fonctionnel
                return code == 200 and PUBLIC_EXPECTED[slug] in body
            return 400 <= code < 500 and code != 404

        if slug == "__nope__":
            good = res.get("POST", (0,))[0] == 404
        else:
            good = ("error" not in res and 200 <= res["OPTIONS"] < 300
                    and refused(res["POST"]) and (not h_anon or refused(res["ANON"])))
        ok_all &= good
        rows.append((slug, res, good))
    for slug, res, good in rows:
        log(f"  {'OK ' if good else 'KO '} {slug:24} OPTIONS={res.get('OPTIONS')} "
            f"POST={res.get('POST', ('-',))[0]} {res.get('POST', ('', ''))[1]!r} "
            f"ANON={res.get('ANON', ('-',))[0]} {res.get('ANON', ('', ''))[1]!r} {res.get('error', '')}")
    return ok_all


# ------------------------------------------------------------------- main

def deploy(args) -> int:
    c = Coolify()
    funcs = discover_functions()
    slugs = list(funcs)
    sb = load_env_file(SUPABASE_ENV_FILE)
    base_url = (sb.get("SUPABASE_URL") or "").rstrip("/")
    log(f"Fonctions : {', '.join(slugs)}")
    log(f"verify_jwt=true : {', '.join(s for s in slugs if VERIFY_JWT.get(s, True))}")

    svc = c.service()
    raw = svc["docker_compose_raw"]
    main_storage = next((s for s in c.storages() if s["mount_path"] == MAIN_MOUNT), None)
    if main_storage is None:
        sys.exit(f"File storage {MAIN_MOUNT} introuvable.")

    if not args.dry_run:
        bdir = Path(args.backup_dir).expanduser()
        bdir.mkdir(parents=True, exist_ok=True, mode=0o700)
        stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
        (bdir / f"compose_backup_{stamp}.yml").write_text(raw)
        (bdir / f"main_index_backup_{stamp}.ts").write_text(main_storage.get("content") or "")
        log(f"Sauvegarde : {bdir}/compose_backup_{stamp}.yml (+ main_index_backup_{stamp}.ts)")

    log("1. Variables du service")
    env_changed = ensure_envs(c, args.dry_run)

    log("2. docker_compose_raw")
    new_raw = edit_compose(raw, slugs)
    compose_changed = normalize_compose(new_raw) != normalize_compose(raw)
    if compose_changed:
        diff = difflib.unified_diff(raw.splitlines(), new_raw.splitlines(), "actuel", "nouveau", lineterm="", n=1)
        for line in diff:
            log("  " + line)
        if not args.dry_run:
            c.req("PATCH", f"/services/{SERVICE_UUID}",
                  json={"docker_compose_raw": base64.b64encode(new_raw.encode()).decode()})
            log("  compose mis à jour")
    else:
        log("  inchangé")

    log("3. Contenu des fichiers (API storages)")
    wanted = {f"{FUNCTIONS_MOUNT}/{s}/index.ts": funcs[s] for s in slugs}
    wanted[MAIN_MOUNT] = render_main(slugs)
    updated = push_contents(c, wanted, args.dry_run)

    if args.dry_run:
        log("Dry-run : rien n'a été modifié.")
        return 0

    if not (env_changed or compose_changed or updated or args.force_restart):
        log("4. Rien n'a changé : pas de redémarrage.")
    else:
        log("4. Redémarrage du service (POST /restart)")
        c.req("POST", f"/services/{SERVICE_UUID}/restart")
        if not wait_healthy(c, base_url):
            if args.no_rollback:
                log("❌ Service pas sain — rollback désactivé (--no-rollback).")
                return 2
            log("❌ Service pas sain — restauration du compose et de main/index.ts d'origine")
            c.req("PATCH", f"/services/{SERVICE_UUID}",
                  json={"docker_compose_raw": base64.b64encode(raw.encode()).decode()})
            c.req("PATCH", f"/services/{SERVICE_UUID}/storages",
                  json={"uuid": main_storage["uuid"], "type": "file",
                        "content": main_storage.get("content") or ""})
            c.req("POST", f"/services/{SERVICE_UUID}/restart")
            return 2

    log("5. Vérification du contenu publié")
    verify_contents(c, wanted)

    log("6. Smoke test")
    ok = smoke(base_url, sb.get("SUPABASE_ANON_KEY"), slugs)
    log("✅ Terminé." if ok else "⚠️  Smoke test en échec (voir ci-dessus).")
    return 0 if ok else 1


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd")
    ap.add_argument("--dry-run", action="store_true", help="n'écrit rien, montre les changements")
    ap.add_argument("--force-restart", action="store_true", help="redémarre même sans changement")
    ap.add_argument("--no-rollback", action="store_true")
    ap.add_argument("--backup-dir", default="~/.cache/habitafrance/coolify-backups")
    sp = sub.add_parser("smoke", help="smoke test seul (local ou Coolify)")
    sp.add_argument("--base-url", help="ex. http://127.0.0.1:54321 (défaut : Coolify)")
    sp.add_argument("--anon-key-env", default="SUPABASE_ANON_KEY",
                    help="variable d'environnement contenant la clé anon (défaut : fichier Coolify)")
    args = ap.parse_args()
    if args.cmd == "smoke":
        sb = load_env_file(SUPABASE_ENV_FILE)
        base = (args.base_url or sb.get("SUPABASE_URL") or "").rstrip("/")
        key = os.environ.get(args.anon_key_env) or (None if args.base_url else sb.get("SUPABASE_ANON_KEY"))
        return 0 if smoke(base, key, list(discover_functions())) else 1
    return deploy(args)


if __name__ == "__main__":
    sys.exit(main())
