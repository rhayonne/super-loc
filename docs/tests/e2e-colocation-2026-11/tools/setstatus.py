#!/usr/bin/env python3
"""Usage: setstatus.py <id> <todo|doing|done> [verified] — met à jour plan.json, HEARTBEAT (STATE.md) et la liste de fichiers modifiés (diff vs baseline)."""
import json, sys, os, subprocess, datetime, re
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),"..")
plan=json.load(open(os.path.join(ROOT,"plan.json")))
for it in plan["items"]:
    if it["id"]==sys.argv[1]:
        it["status"]=sys.argv[2]
        if len(sys.argv)>3 and sys.argv[3]=="verified": it["verified"]=True
        print(it["id"],it["status"],it["verified"])
json.dump(plan,open(os.path.join(ROOT,"plan.json"),"w"),ensure_ascii=False,indent=1)
now=datetime.datetime.now().astimezone().isoformat(timespec="seconds")
p=os.path.join(ROOT,"STATE.md"); s=open(p).read()
s=re.sub(r"HEARTBEAT: .*",f"HEARTBEAT: {now}",s,count=1); open(p,"w").write(s)
