#!/usr/bin/env python3
"""Crée (ou met à jour) le compte super admin sur une instance Supabase.

Fonctionne sur n'importe quelle cible — Supabase local (Docker) ou Supabase
self-hosted sur Coolify — via l'API admin de GoTrue (clé service_role).
Rien n'est écrit sur disque : la clé et le mot de passe viennent de
l'environnement (ou d'une saisie masquée).

Variables d'environnement :
  SUPABASE_URL           ex. http://127.0.0.1:54321
  SUPABASE_SERVICE_KEY   clé service_role (secrète — jamais dans le dépôt)
  SUPABASE_ANON_KEY      clé publique (sert au test de connexion final)
  SUPERADMIN_EMAIL       défaut : superadmin@habitafrance.local
  SUPERADMIN_PASSWORD    sinon demandé de façon masquée

Exemple (local) :
  eval "$(supabase status -o env | grep -E '^(API_URL|SERVICE_ROLE_KEY|ANON_KEY)=' \
    | sed -E 's/^API_URL/export SUPABASE_URL/; s/^SERVICE_ROLE_KEY/export SUPABASE_SERVICE_KEY/; s/^ANON_KEY/export SUPABASE_ANON_KEY/')"
  python3 scripts/create_superadmin.py

Étapes :
  1. crée l'utilisateur (e-mail confirmé) avec `type_code=super_admin` dans les
     métadonnées — le trigger `handle_new_auth_user` crée la ligne
     `Users_Client` ; si l'utilisateur existe déjà, son mot de passe est
     redéfini ;
  2. force `Users_Client.type_user_id` = super_admin et `active = true`
     (appel service_role : `auth.uid()` est nul, les gardes de rôle laissent
     passer — c'est le chemin d'administration prévu) ;
  3. teste une vraie connexion e-mail/mot de passe avec la clé anon.
"""

import getpass
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request


def call(method, url, key, body=None, extra_headers=None):
    headers = {
        "apikey": key,
        "Authorization": f"Bearer {key}",
        "Content-Type": "application/json",
    }
    headers.update(extra_headers or {})
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else None)
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw)
        except ValueError:
            return e.code, raw.decode(errors="replace")


def main():
    base = os.environ.get("SUPABASE_URL", "").rstrip("/")
    service = os.environ.get("SUPABASE_SERVICE_KEY", "")
    anon = os.environ.get("SUPABASE_ANON_KEY", "")
    email = os.environ.get("SUPERADMIN_EMAIL", "superadmin@habitafrance.local")
    if not base or not service or not anon:
        sys.exit("SUPABASE_URL, SUPABASE_SERVICE_KEY et SUPABASE_ANON_KEY sont requis.")
    password = os.environ.get("SUPERADMIN_PASSWORD") or getpass.getpass("Mot de passe super admin : ")

    rest = f"{base}/rest/v1"
    st, types = call("GET", f"{rest}/User_Types_Reference?select=id,code&code=eq.super_admin", service)
    if st != 200 or not types:
        sys.exit(f"Type super_admin introuvable dans User_Types_Reference ({st}: {types}). Seed manquant ?")
    super_id = types[0]["id"]

    meta = {"full_name": "Super Admin", "type_code": "super_admin"}
    st, user = call("POST", f"{base}/auth/v1/admin/users", service, {
        "email": email, "password": password, "email_confirm": True, "user_metadata": meta,
    })
    if st in (200, 201):
        uid = user["id"]
        print(f"✔ utilisateur créé : {email}")
    elif st == 422 or (isinstance(user, dict) and "already" in json.dumps(user).lower()):
        q = urllib.parse.quote(email)
        st2, found = call("GET", f"{rest}/Users_Client?select=id&email=eq.{q}", service)
        if st2 != 200 or not found:
            sys.exit(f"Utilisateur déjà existant mais introuvable dans Users_Client ({st2}: {found}).")
        uid = found[0]["id"]
        st3, res = call("PUT", f"{base}/auth/v1/admin/users/{uid}", service,
                        {"password": password, "email_confirm": True, "user_metadata": meta})
        if st3 != 200:
            sys.exit(f"Échec de la mise à jour du mot de passe ({st3}: {res}).")
        print(f"✔ utilisateur existant, mot de passe redéfini : {email}")
    else:
        sys.exit(f"Échec de la création ({st}: {user}).")

    st, res = call("PATCH", f"{rest}/Users_Client?id=eq.{uid}", service,
                   {"type_user_id": super_id, "active": True, "full_name": "Super Admin"},
                   {"Prefer": "return=representation"})
    if st != 200 or not res:
        sys.exit(f"Échec de la promotion super_admin ({st}: {res}).")
    print(f"✔ Users_Client.type_user_id = {super_id} (super_admin), active = true")

    st, tok = call("POST", f"{base}/auth/v1/token?grant_type=password", anon,
                   {"email": email, "password": password})
    if st != 200 or "access_token" not in (tok or {}):
        sys.exit(f"✘ test de connexion échoué ({st}: {tok}).")
    jwt = tok["access_token"]
    st, me = call("GET", f"{rest}/Users_Client?select=email,active,type:User_Types_Reference!type_user_id(code)&id=eq.{uid}",
                  anon, extra_headers={"Authorization": f"Bearer {jwt}"})
    print(f"✔ connexion OK — profil vu par l'utilisateur lui-même : {me}")


if __name__ == "__main__":
    main()
