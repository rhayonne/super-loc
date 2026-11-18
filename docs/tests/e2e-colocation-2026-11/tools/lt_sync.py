#!/usr/bin/env python3
"""Synchronise plan.json -> Leantime (projet 4). Idempotent.
Usage : LT_KEY_FILE=<fichier contenant la clé API> python3 -I lt_sync.py [--create]
 --create : crée jalon + tickets manquants ; sans option : met à jour statut/tags/description.
La clé n'est JAMAIS écrite dans le dépôt (fichier hors dépôt, détruit après usage)."""
import json, os, subprocess, sys, html, datetime
HERE=os.path.dirname(os.path.abspath(__file__)); PLAN=os.path.join(HERE,"..","plan.json")
KEY=open(os.environ["LT_KEY_FILE"]).read().strip()
URL="https://lean.nov-aon.com/api/jsonrpc"
STATUS={"todo":3,"doing":4,"done":0}; PROJECT=4
def rpc(m,p):
    body=json.dumps({"jsonrpc":"2.0","method":m,"params":p,"id":1})
    o=subprocess.run(["curl","-s","-X","POST",URL,"-H","Content-Type: application/json","-H","x-api-key: "+KEY,"-d",body],capture_output=True,text=True).stdout
    return json.loads(o)
def tickets(): return {t["id"]:t for t in rpc("leantime.rpc.tickets.getAll",{"searchCriteria":{"currentProject":PROJECT}})["result"]}
KEEP=["headline","description","projectId","type","dependingTicketId","milestoneid","status","priority","tags","editorId","storypoints","planHours","sprint","dateToFinish","editFrom","editTo"]
def update(tid,**ch):
    t=tickets()[tid]; v={k:t[k] for k in KEEP if k in t}
    for k in ("dateToFinish","editFrom","editTo"):
        if str(v.get(k,"")).startswith("0000"): v.pop(k,None)
    v.update(ch); v["id"]=tid
    return rpc("leantime.rpc.tickets.updateTicket",{"values":v})
def esc(s): return html.escape(s)
KIND={"bug":"bug","improvement":"amelioration","feature":"nouveau"}
def desc(it,plan):
    files="".join(f"<li><code>{esc(f)}</code></li>" for f in it["files"])
    dep=f"<p><b>Dépend de</b> : {it['depends']} (voir ticket parent)</p>" if it.get("depends") else ""
    done=""
    if it["status"]=="done": done=f"<p>✅ <b>Fait</b>{' — vérifié' if it.get('verified') else ''} ({datetime.date.today().isoformat()}).</p>"
    elif it["status"]=="doing": done="<p>🟡 <b>En cours</b>.</p>"
    return (f"<p><b>[{it['id']}] {esc(it['fr'])}</b> — gravité {it['severity']}, type {KIND[it['kind']]}.</p>"
            f"<p><b>Correction / objectif</b> : {esc(it['fix'])}</p><p><b>Fichiers concernés</b> :</p><ul>{files}</ul>{dep}{done}"
            f"<p><b>Branche</b> : <code>{plan['branch']}</code> (aucun commit pour l'instant). Source : test E2E « colocation » du 15/11/2026 (docs/tests/e2e-colocation-2026-11/RAPPORT.md).</p>")
def tags(it,plan): return f"{plan['branch']},vague-{it['wave']},{KIND[it['kind']]},{it['severity']}"
def main():
    create="--create" in sys.argv
    plan=json.load(open(PLAN)); T=tickets()
    if plan["milestone"]["leantime"] is None and create:
        r=rpc("leantime.rpc.tickets.addTicket",{"values":{"headline":plan["milestone"]["fr"],"projectId":PROJECT,"type":"milestone","status":3,"priority":3,"editorId":1,"tags":"#e46c6c","editFrom":"2026-11-16 00:00:00","editTo":"2027-03-31 00:00:00","description":"<p>Corrections issues du test E2E « colocation » et nouvelles fonctionnalités (documents, candidature, historique par pièce). Source de vérité : <code>docs/tests/e2e-colocation-2026-11/plan.json</code>.</p>"}})
        print("milestone ->",r); plan["milestone"]["leantime"]=r.get("result")
    ms=plan["milestone"]["leantime"]
    for w,wd in plan["waves"].items():
        if wd["leantime"] is None and create and int(w)<5:
            items=[i for i in plan["items"] if str(i["wave"])==w]
            body=f"<p>Regroupe les tickets de la {wd['fr']}. {len(items)} sous-tâches. Branche <code>{plan['branch']}</code>.</p>"
            r=rpc("leantime.rpc.tickets.addTicket",{"values":{"headline":wd["fr"],"projectId":PROJECT,"type":"task","milestoneid":ms,"status":3,"priority":2,"editorId":1,"tags":f"{plan['branch']},vague-{w}","description":body}})
            wd["leantime"]=r.get("result"); print("vague",w,"->",r)
    byid={i["id"]:i for i in plan["items"]}
    for it in plan["items"]:
        w=str(it["wave"])
        parent = plan["waves"][w]["leantime"] if int(w)<5 else 0
        typ="subtask" if parent else "task"
        if it.get("depends"):
            p=byid[it["depends"]]["leantime"]
            if p: parent,typ=p,"subtask"
        if it["leantime"] is None and create:
            r=rpc("leantime.rpc.tickets.addTicket",{"values":{"headline":f"[{it['id']}] {it['fr']}","projectId":PROJECT,"type":typ,"dependingTicketId":parent or 0,"milestoneid":ms,"status":STATUS[it["status"]],"priority":{"P0":1,"P1":2,"P2":3}[it["severity"]],"editorId":1,"tags":tags(it,plan),"description":desc(it,plan)}})
            it["leantime"]=r.get("result"); print(it["id"],"->",r.get("result"))
        elif it["leantime"] is not None and (not [a for a in sys.argv if a.startswith("--only=")] or it["id"] in [a.split("=")[1] for a in sys.argv if a.startswith("--only=")]):
            t=T.get(it["leantime"])
            if t and (t["status"]!=STATUS[it["status"]] or "--force" in sys.argv):
                r=update(it["leantime"],status=STATUS[it["status"]],description=desc(it,plan),tags=tags(it,plan)); print("maj",it["id"],it["status"],r.get("result"))
    plan["updated"]=datetime.datetime.now().astimezone().isoformat(timespec="seconds")
    json.dump(plan,open(PLAN,"w"),ensure_ascii=False,indent=1)
main()
