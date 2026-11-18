#!/usr/bin/env python3
"""plan.json -> artifact/rapport.html (page sans <html>/<head>/<body>). Vert = fait, jaune = en cours, neutre = à faire."""
import json, os, html, datetime
HERE=os.path.dirname(os.path.abspath(__file__)); ROOT=os.path.join(HERE,"..")
plan=json.load(open(os.path.join(ROOT,"plan.json")))
e=html.escape
items=plan["items"]
cnt={"done":0,"doing":0,"todo":0}
for i in items: cnt[i["status"]]+=1
tot=len(items); pct=round(100*cnt["done"]/tot) if tot else 0
def lt(i): return f'<a class="tk" href="https://lean.nov-aon.com/#/tickets/showTicket/{i["leantime"]}" target="_blank" rel="noopener">#{i["leantime"]}</a>' if i.get("leantime") else ""
LBL={"done":"Feito","doing":"Em andamento","todo":"A fazer"}
KIND={"bug":"Correção","improvement":"Melhoria","feature":"Funcionalidade"}
def row(i):
    ver=' · verificado' if i.get("verified") and i["status"]=="done" else ""
    dep=f' · depende de {e(i["depends"])}' if i.get("depends") else ""
    return (f'<li class="it {i["status"]}" id="{e(i["id"])}">'
            f'<div class="it-main"><span class="idc">{e(i["id"])}</span><div class="txt"><strong>{e(i["pt"])}</strong>'
            f'<span class="fr">{e(i["fr"])}</span></div></div>'
            f'<div class="it-meta"><span class="chip sev {i["severity"]}">{i["severity"]}</span><span class="chip">{KIND[i["kind"]]}</span>'
            f'<span class="chip st {i["status"]}">{LBL[i["status"]]}{ver}</span>{lt(i)}<span class="dep">{dep}</span></div></li>')
def wave_status(its):
    s={i["status"] for i in its}
    if s=={"done"}: return "done"
    if "doing" in s or ("done" in s and "todo" in s): return "doing"
    return "todo"
waves=""
for w,wd in plan["waves"].items():
    its=[i for i in items if str(i["wave"])==w]
    if not its: continue
    d=sum(1 for i in its if i["status"]=="done")
    waves+=(f'<section class="wave {wave_status(its)}"><header><h3>{e(wd["pt"])}</h3><span class="wc">{d}/{len(its)} feitos</span></header>'
            f'<ul>{"".join(row(i) for i in its)}</ul></section>')
upd=plan.get("updated") or datetime.datetime.now().astimezone().isoformat(timespec="minutes")
HTML=f'''<title>Relatório E2E Colocation</title>
<meta name="claude:viewport-fit-sides" content="cover">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600&family=Space+Grotesk:wght@500;700&display=swap">
<style>
/* Layout: relatório de leitura + painel de acompanhamento; fundo do texto de cada pedido = estado (verde feito, amarelo em andamento, neutro a fazer). */
:root {{
  --bg:#f6f7f5; --surface:#ffffff; --fg:#1d2420; --muted:#5c665f; --line:#dde2dc; --accent:#1f6f5c;
  --done-bg:#d8f0dc; --done-fg:#14532d; --done-line:#9bd3a6;
  --doing-bg:#fdf0b8; --doing-fg:#6b4e00; --doing-line:#e8cf63;
  --p0:#b42318; --p1:#b25e09; --p2:#4a5a52;
  --font-body:"Inter",system-ui,-apple-system,"Segoe UI",sans-serif; --font-head:"Space Grotesk","Inter",system-ui,sans-serif;
}}
@media (prefers-color-scheme: dark) {{ :root:not([data-theme="light"]) {{
  --bg:#121815; --surface:#1a221e; --fg:#e8ede9; --muted:#a2aea6; --line:#2c3832; --accent:#58c4a6;
  --done-bg:#1d3a28; --done-fg:#b9ebc4; --done-line:#2f6b43;
  --doing-bg:#473a0a; --doing-fg:#fbe58a; --doing-line:#8a7314;
  --p0:#ff8a80; --p1:#f5b45c; --p2:#a2aea6; color-scheme:dark; }} }}
:root[data-theme="dark"] {{
  --bg:#121815; --surface:#1a221e; --fg:#e8ede9; --muted:#a2aea6; --line:#2c3832; --accent:#58c4a6;
  --done-bg:#1d3a28; --done-fg:#b9ebc4; --done-line:#2f6b43;
  --doing-bg:#473a0a; --doing-fg:#fbe58a; --doing-line:#8a7314;
  --p0:#ff8a80; --p1:#f5b45c; --p2:#a2aea6; color-scheme:dark; }}
* {{ box-sizing:border-box }}
body {{ background:var(--bg); color:var(--fg); font:15px/1.55 var(--font-body); margin:0;
  padding-block:24px; padding-left:max(16px,env(safe-area-inset-left,0px)); padding-right:max(16px,env(safe-area-inset-right,0px)); }}
.wrap {{ max-width:980px; margin:0 auto; display:flex; flex-direction:column; gap:28px }}
h1,h2,h3 {{ font-family:var(--font-head); line-height:1.2; margin:0; text-wrap:balance }}
h1 {{ font-size:clamp(26px,5vw,38px) }} h2 {{ font-size:22px }} h3 {{ font-size:17px }}
p {{ margin:0 }} a {{ color:var(--accent) }}
.sub {{ color:var(--muted); margin-top:6px; max-width:68ch }}
.legend {{ display:flex; flex-wrap:wrap; gap:8px; align-items:center }}
.sw {{ padding:3px 10px; border-radius:6px; border:1px solid var(--line); font-size:13px; font-weight:500 }}
.sw.done {{ background:var(--done-bg); color:var(--done-fg); border-color:var(--done-line) }}
.sw.doing {{ background:var(--doing-bg); color:var(--doing-fg); border-color:var(--doing-line) }}
.sw.todo {{ background:var(--surface) }}
.progress {{ background:var(--surface); border:1px solid var(--line); border-radius:12px; padding:16px; display:grid; gap:10px }}
.bar {{ height:12px; border-radius:6px; background:var(--line); overflow:hidden; display:flex }}
.bar i {{ display:block; height:100% }} .bar .d {{ background:#2e9e57 }} .bar .g {{ background:#e0b800 }}
.nums {{ display:flex; flex-wrap:wrap; gap:18px; font-variant-numeric:tabular-nums }}
.nums b {{ font-family:var(--font-head); font-size:22px }}
.card {{ background:var(--surface); border:1px solid var(--line); border-radius:12px; padding:18px; display:grid; gap:12px }}
ul.plain {{ margin:0; padding-left:20px; display:grid; gap:6px }}
.tablewrap {{ overflow-x:auto }} table {{ border-collapse:collapse; width:100%; font-size:14px; min-width:520px }}
th,td {{ text-align:left; padding:8px 10px; border-bottom:1px solid var(--line); vertical-align:top }}
th {{ font-weight:600; color:var(--muted); font-size:12px; letter-spacing:.04em; text-transform:uppercase }}
.wave {{ background:var(--surface); border:1px solid var(--line); border-radius:12px; overflow:hidden }}
.wave > header {{ display:flex; justify-content:space-between; gap:12px; align-items:baseline; padding:12px 16px; border-bottom:1px solid var(--line) }}
.wave.done > header {{ background:var(--done-bg); color:var(--done-fg) }} .wave.doing > header {{ background:var(--doing-bg); color:var(--doing-fg) }}
.wc {{ font-size:13px; font-variant-numeric:tabular-nums }}
.wave ul {{ list-style:none; margin:0; padding:0 }}
.it {{ display:flex; flex-wrap:wrap; justify-content:space-between; gap:8px 16px; padding:10px 16px; border-bottom:1px solid var(--line) }}
.it:last-child {{ border-bottom:0 }}
.it.done {{ background:var(--done-bg); color:var(--done-fg) }} .it.doing {{ background:var(--doing-bg); color:var(--doing-fg) }}
.it-main {{ display:flex; gap:10px; min-width:0; flex:1 1 320px }} .txt {{ display:grid; min-width:0 }}
.idc {{ font-family:var(--font-head); font-weight:700; font-size:13px; min-width:44px; padding-top:2px }}
.fr {{ font-size:13px; opacity:.8 }}
.it-meta {{ display:flex; flex-wrap:wrap; gap:6px; align-items:center }}
.chip {{ font-size:12px; padding:1px 8px; border-radius:999px; border:1px solid currentColor; opacity:.85; white-space:nowrap }}
.sev.P0 {{ color:var(--p0) }} .sev.P1 {{ color:var(--p1) }} .sev.P2 {{ color:var(--p2) }}
.it.done .chip,.it.doing .chip {{ color:inherit }}
.tk {{ font-size:12px; font-weight:600 }} .dep {{ font-size:12px; opacity:.8 }}
.good {{ color:var(--accent); font-weight:600 }}
footer {{ color:var(--muted); font-size:13px }}
@media (prefers-reduced-motion: no-preference) {{ .bar i {{ transition:width .4s }} }}
</style>
<div class="wrap">
<header>
  <h1>Relatório E2E — colocation</h1>
  <p class="sub">Teste real com 3 personas (Camille, Lucas e Sofia) em 15/11/2026, base local. Abaixo, o plano de correção e o andamento de cada pedido, ligado aos tickets do Leantime.</p>
</header>

<div class="legend" aria-label="Legenda"><span class="sw done">Verde: já feito</span><span class="sw doing">Amarelo: em andamento</span><span class="sw todo">Sem cor: a fazer</span></div>

<section class="progress" aria-label="Andamento">
  <div class="nums"><div><b>{cnt["done"]}</b> feitos</div><div><b>{cnt["doing"]}</b> em andamento</div><div><b>{cnt["todo"]}</b> a fazer</div><div><b>{pct}%</b> concluído</div></div>
  <div class="bar"><i class="d" style="width:{100*cnt["done"]/tot if tot else 0:.1f}%"></i><i class="g" style="width:{100*cnt["doing"]/tot if tot else 0:.1f}%"></i></div>
</section>

<section class="card"><h2>Veredito</h2>
  <p>O fluxo funciona de ponta a ponta, mas o sistema ainda não está pronto para uso real. Cinco áreas pesam mais:</p>
  <ul class="plain">
    <li><strong>Dinheiro:</strong> as échéances não são geradas se o locatário assina por último, e saem 11 aluguéis em vez de 12.</li>
    <li><strong>Bail em PDF:</strong> faltam endereço das partes, data de fim, coordenadas de pagamento e detalhes da caução do garant.</li>
    <li><strong>Aquisição:</strong> o botão « Entrer en contact » não responde para visitante, e nenhum anúncio mostra o aluguel.</li>
    <li><strong>Segurança e privacidade:</strong> acesso às notificações e convites de locatário precisam ser reforçados.</li>
    <li><strong>Conta:</strong> não existe « mot de passe oublié ».</li>
  </ul>
  <p>Facilidade de uso (média das notas 1 a 5): proprietário <b>≈ 2,7</b>, locatário <b>≈ 3,1</b>. O parcours do locatário convidado é o mais simples.</p>
</section>

<section class="card"><h2>Resultado por chambre</h2>
  <div class="tablewrap"><table>
    <thead><tr><th></th><th>Chambre Jardin (Lucas)</th><th>Chambre Rue (Sofia)</th></tr></thead>
    <tbody>
      <tr><td>EDL finalisé e aceito</td><td>Sim</td><td>Sim</td></tr>
      <tr><td>Bail assinado pelas duas partes</td><td>Sim (Camille primeiro)</td><td>Sim (Sofia primeiro)</td></tr>
      <tr><td>Período</td><td colspan="2">01/12/2026 a 30/11/2027 (12 meses), nas duas</td></tr>
      <tr><td>Échéances</td><td>0 (bloqueado)</td><td>1 dépôt + 11 loyers (esperado 13)</td></tr>
    </tbody></table></div>
</section>

<section style="display:flex;flex-direction:column;gap:14px"><h2>Plano de correção e melhorias</h2>
  <p class="sub">Cada linha é um pedido. O fundo da linha mostra o estado; o número leva ao ticket no Leantime. Os detalhes de segurança ficam só no relatório interno.</p>
  {waves}
</section>

<section class="card"><h2>Facilidade de uso</h2>
  <div class="tablewrap"><table>
    <thead><tr><th>Etapa</th><th>Proprietário</th><th>Locatário</th></tr></thead>
    <tbody>
      <tr><td>Primeira tela e cadastro</td><td>5 (checklist « Conditions pour louer »)</td><td>3 a 4</td></tr>
      <tr><td>Criar imóvel, chambres e inventário</td><td>2 a 3</td><td>—</td></tr>
      <tr><td>Criar e finalizar um EDL</td><td>2 (75 a 85 cliques)</td><td>3 a 4 (ler e assinar)</td></tr>
      <tr><td>Bail e assinaturas</td><td>2 a 4</td><td>3 a 4</td></tr>
      <tr><td>Finances e échéances</td><td>1 a 2</td><td>1 a 2</td></tr>
    </tbody></table></div>
</section>

<section class="card"><h2>O que já funciona bem</h2>
  <ul class="plain">
    <li>Checklist inicial com links de ação.</li>
    <li>Fiche de visibilité RGPD com aperçu ao vivo.</li>
    <li>Assinatura salva e reutilizada no bail.</li>
    <li>PDF do EDL com escopos Complet, Parties communes e Chambre.</li>
    <li>Confidencialidade entre colocataires (nada do Lucas aparece para a Sofia).</li>
    <li>Mensagerie com um fil por demanda e trilha de auditoria SHA-256.</li>
  </ul>
</section>

<section class="card"><h2>Benchmark (fontes confirmadas)</h2>
  <div class="tablewrap"><table>
    <thead><tr><th>Plataforma</th><th>Oferece</th><th>HabitaFrance hoje</th></tr></thead>
    <tbody>
      <tr><td>Rentila</td><td>Quittances automáticas, indexação, dossiê online, bail ALUR com assinatura eletrônica</td><td>Tem bail e assinatura; sem quittance; IRL é só um campo</td></tr>
      <tr><td>DossierFacile</td><td>Dossiê público e gratuito, reutilizável em qualquer plataforma</td><td>Não integrado</td></tr>
      <tr><td>Visale</td><td>Garantia gratuita, de 18 a 30 anos</td><td>Ausente</td></tr>
      <tr><td>SmartColiving</td><td>Gestão locativa especializada em colocation</td><td>Mesmo nicho</td></tr>
    </tbody></table></div>
</section>

<section class="card"><h2>Decisões já tomadas</h2>
  <ul class="plain">
    <li><strong>Documentos do locatário:</strong> um locatário nunca vê nem usa os documentos de outro locatário (colocataires, pais e garants diferentes). Quando ele aluga uma chambre, os documentos necessários são compartilhados com o proprietário dessa chambre (ele estará no EDL e no bail). Quando o contrato é finalizado (o locatário deixa a chambre), esse acesso termina e o contrato fica guardado, imutável e consultável pelas duas partes (o locatário e o proprietário). O proprietário só volta a receber documentos se o locatário alugar outra chambre dele.</li>
    <li><strong>Relances e « en retard » automáticos:</strong> vêm ligados por padrão, e o proprietário pode desligar nas configurações.</li>
    <li><strong>Renovação do bail:</strong> fica para depois; primeiro resolvemos o bail.</li>
    <li><strong>Chambre Jardin:</strong> será corrigida de verdade, gerando as échéances no banco, sem contornos manuais.</li>
  </ul>
</section>

<footer>Atualizado em {e(upd)}. Fonte: plan.json (branch {e(plan["branch"])}, sem commits). Relatório completo no repositório: docs/tests/e2e-colocation-2026-11/RAPPORT.md.</footer>
</div>
'''
os.makedirs(os.path.join(ROOT,"artifact"),exist_ok=True)
open(os.path.join(ROOT,"artifact","rapport.html"),"w").write(HTML)
print("ok",len(HTML),"bytes",cnt)
