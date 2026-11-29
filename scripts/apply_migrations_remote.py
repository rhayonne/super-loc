#!/usr/bin/env python3
"""Applique `backend/supabase/migrations/*.sql` (puis, au besoin, `backend/supabase/seed.sql`)
sur une instance Supabase **self-hosted** (ex. Coolify) via l'API pg-meta
exposée par Kong (`POST /pg/query`, protégée par la clé service_role).

Pourquoi pas `supabase db push` ? L'instance Coolify n'expose pas Postgres
publiquement ; seul Kong (HTTP) est joignable. pg-meta permet d'exécuter du SQL
avec la clé service_role, sans ouvrir de port.

Chaque migration :
  - est exécutée en `set role postgres` (comme la CLI en local et le cloud),
    pour que propriétaires d'objets et privilèges par défaut soient identiques ;
  - est enregistrée dans `supabase_migrations.schema_migrations`
    (version, name, statements) — même format que la CLI ;
  - n'est appliquée qu'une fois (les versions déjà enregistrées sont sautées).
Arrêt au premier échec.

Variables d'environnement : SUPABASE_URL, SUPABASE_SERVICE_KEY.
Option : --seed  → exécute aussi backend/supabase/seed.sql (qui refuse de tourner si
`Users_Client` contient déjà des lignes).

Exemple (Coolify) :
  set -a; . ~/.config/coolify/supabase-habitafrance.env; set +a
  python3 scripts/apply_migrations_remote.py --seed
"""

import json
import os
import pathlib
import sys
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
MIGRATIONS = ROOT / "backend" / "supabase" / "migrations"
SEED = ROOT / "backend" / "supabase" / "seed.sql"


def pg(base, key, sql):
    req = urllib.request.Request(
        f"{base}/pg/query",
        data=json.dumps({"query": sql}).encode(),
        method="POST",
        headers={"apikey": key, "Authorization": f"Bearer {key}",
                 "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=300) as r:
            return json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e:
        body = e.read().decode(errors="replace")
        raise RuntimeError(f"HTTP {e.code}: {body[:2000]}") from None


def lit(s):
    return "'" + s.replace("'", "''") + "'"


def main():
    base = os.environ.get("SUPABASE_URL", "").rstrip("/")
    key = os.environ.get("SUPABASE_SERVICE_KEY", "")
    if not base or not key:
        sys.exit("SUPABASE_URL et SUPABASE_SERVICE_KEY sont requis.")

    pg(base, key, """
      create schema if not exists supabase_migrations;
      create table if not exists supabase_migrations.schema_migrations (
        version text primary key, statements text[], name text);
    """)
    done = {r["version"] for r in pg(base, key,
            "select version from supabase_migrations.schema_migrations") or []}

    files = sorted(MIGRATIONS.glob("*.sql"))
    todo = [f for f in files if f.name.split("_", 1)[0] not in done]
    print(f"{len(files)} migrations, {len(done)} déjà appliquées, {len(todo)} à appliquer")

    for f in todo:
        version, name = f.stem.split("_", 1)
        sql = f.read_text(encoding="utf-8")
        record = (f"insert into supabase_migrations.schema_migrations(version, name, statements) "
                  f"values ({lit(version)}, {lit(name)}, array[{lit(sql)}]);")
        try:
            # Une seule requête = une seule transaction : la migration et son
            # enregistrement réussissent ou échouent ensemble.
            pg(base, key, f"begin;\nset local role postgres;\n{sql}\n;\nreset role;\n{record}\ncommit;")
        except RuntimeError as e:
            sys.exit(f"✘ {f.name}\n{e}")
        print(f"✔ {f.name}")

    if "--seed" in sys.argv:
        try:
            pg(base, key, f"begin;\nset local role postgres;\n{SEED.read_text(encoding='utf-8')}\n;\ncommit;")
            print("✔ seed.sql")
        except RuntimeError as e:
            sys.exit(f"✘ seed.sql\n{e}")


if __name__ == "__main__":
    main()
