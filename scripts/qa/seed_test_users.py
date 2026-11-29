#!/usr/bin/env python3
"""Crée / remet à niveau les COMPTES DE TEST QA — base LOCALE UNIQUEMENT.

Ces comptes sont fictifs et servent à tous les tests E2E (voir
docs/tests/e2e-colocation-2026-11/BRIEF.md). Ils sont marqués
`user_metadata.qa_test_account = true`. Idempotent : relançable après un
`supabase db reset` (qui efface les utilisateurs).

Garde : refuse toute URL autre que http://127.0.0.1:* / http://localhost:*.

  eval "$(supabase status -o env | grep -E '^(API_URL|SERVICE_ROLE_KEY)=' \
    | sed -E 's/^API_URL/export SUPABASE_URL/; s/^SERVICE_ROLE_KEY/export SUPABASE_SERVICE_KEY/')"
  python3 -I scripts/qa/seed_test_users.py                    # super admin + propriétaire
  python3 -I scripts/qa/seed_test_users.py --with-locataires  # + Lucas et Sofia
"""
import json, os, sys, urllib.error, urllib.request

def _load_dotenv(path=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".env")):
    """Lit .env à la racine (ignoré par git) : KEY=VALUE, sans interpolation."""
    try:
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    k, v = line.split("=", 1)
                    os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))
    except FileNotFoundError:
        pass


def _pw(name):
    """Mot de passe d'un compte QA, lu dans l'environnement / .env (jamais en dur)."""
    _load_dotenv()
    v = os.environ.get(name, "")
    if not v:
        sys.exit(f"{name} manquant : à définir dans .env (voir .env.example). Aucun mot de passe en dur dans le dépôt.")
    return v


ACCOUNTS = [  # email, mot de passe, nom, code de type, téléphone, locataire ?
    ("qa-admin@habitafrance.local", _pw("QA_PASSWORD_ADMIN"), "QA Super Admin", "super_admin", None, False),
    ("camille.dubois.qa@habitafrance.local", _pw("QA_PASSWORD_PROPRIETAIRE"), "Camille Dubois", "proprietaire", "+33612000001", False),
    ("lucas.martin.qa@habitafrance.local", _pw("QA_PASSWORD_LOCATAIRE_1"), "Lucas Martin", "locataire", "+33612000002", True),
    ("sofia.bernard.qa@habitafrance.local", _pw("QA_PASSWORD_LOCATAIRE_2"), "Sofia Bernard", "locataire", "+33612000003", True),
]

def call(method, url, key, body=None, extra=None):
    h = {"apikey": key, "Authorization": f"Bearer {key}", "Content-Type": "application/json"}
    h.update(extra or {})
    req = urllib.request.Request(url, data=json.dumps(body).encode() if body is not None else None, method=method, headers=h)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            raw = r.read(); return r.status, (json.loads(raw) if raw else None)
    except urllib.error.HTTPError as e:
        raw = e.read()
        try: return e.code, json.loads(raw)
        except ValueError: return e.code, raw.decode(errors="replace")

def main():
    base = os.environ.get("SUPABASE_URL", "").rstrip("/")
    key = os.environ.get("SUPABASE_SERVICE_KEY", "")
    if not (base.startswith("http://127.0.0.1:") or base.startswith("http://localhost:")):
        sys.exit(f"REFUS : cible non locale ({base!r}). Ce script ne tourne que sur la base locale.")
    if not key:
        sys.exit("SUPABASE_SERVICE_KEY requis (supabase status -o env).")
    with_loc = "--with-locataires" in sys.argv
    rest = f"{base}/rest/v1"
    st, types = call("GET", f"{rest}/User_Types_Reference?select=id,code", key)
    ids = {t["code"]: t["id"] for t in types}
    for email, pwd, name, code, phone, is_loc in ACCOUNTS:
        if is_loc and not with_loc:
            continue
        meta = {"full_name": name, "type_code": code if code != "super_admin" else "super_admin",
                "qa_test_account": True}
        if phone: meta["phone"] = phone
        st, u = call("POST", f"{base}/auth/v1/admin/users", key,
                     {"email": email, "password": pwd, "email_confirm": True, "user_metadata": meta})
        if st in (200, 201):
            uid, verb = u["id"], "créé"
        else:
            st2, f = call("GET", f"{rest}/Users_Client?select=id&email=eq.{email}", key)
            if not f: print(f"✘ {email} : {st} {u}"); continue
            uid = f[0]["id"]
            call("PUT", f"{base}/auth/v1/admin/users/{uid}", key, {"user_metadata": meta})  # marque + garde le mot de passe actuel
            verb = "déjà présent (marqué qa_test_account)"
        patch = {"type_user_id": ids[code], "active": True}
        if verb == "créé" and code == "proprietaire":
            patch["active"] = False  # le parcours réel exige l'activation par un admin
        if code == "super_admin":
            call("PATCH", f"{rest}/Users_Client?id=eq.{uid}", key, patch)
        print(f"✔ {email} — {verb}")
    print("Terminé. Rappel : comptes FICTIFS, base locale uniquement.")

if __name__ == "__main__":
    main()
