# Relatório — Teste E2E « colocation » (HabitaFrance)

**Data:** 15/11/2026 · **Base:** Supabase **local** (Docker) · **Build:** árvore de trabalho não commitada (compila) · **Método:** 3 personas operando a UI real em Chrome (Camille, Lucas, Sofia), sem SQL nem DevTools; eu verifiquei os achados críticos no banco e no código.

---

## 1. Veredito em 30 segundos

O fluxo de ponta a ponta **funciona na mecânica** (cadastro → anúncio → contato → EDL → assinaturas → bail), e vários detalhes são **bem acima da média** (fiche de visibilidade RGPD, assinatura reutilizada, PDF do EDL, confidencialidade entre colocataires). Mas o sistema **ainda não está pronto para uso real**, por 5 razões:

1. **Dinheiro:** as échéances (aluguéis) **não são geradas** quando o locatário assina o bail por último, e a Camille não tem **nenhum caminho pela UI** para gerá-las. Quando são geradas, saem **11 aluguéis em vez de 12** (um erro silencioso de 450 €).
2. **Bail PDF juridicamente incompleto:** sem endereço do bailleur, sem data de fim, sem IBAN, caução do garant sem valor/assinatura, anexas citadas mas não anexadas.
3. **Aquisição quebrada:** o botão « Entrer en contact » **não faz nada** para quem ainda não tem conta; e **nenhum anúncio mostra o aluguel**.
4. **Privacidade:** o proprietário lê **notificações destinadas aos admins** (e a Camille leu uma destinada à Sofia).
5. **Recuperação de conta:** **não existe « mot de passe oublié »**, e o e-mail de convite expõe a **senha temporária em claro** (e na URL).

**Facilidade de uso (média das notas 1–5 dos agentes, síntese minha):** proprietário **≈ 2,7/5** · locatário **≈ 3,1/5**. O parcours do locatário **convidado** (Sofia) é o mais simples (10–15 min); o do proprietário na parte EDL + Finances é o mais penoso (nota 1 a 2 em vários passos).

> Resultado do contrato de 1 ano por chambre: **assinados e válidos nas duas**, mas só a Chambre Rue tem échéances (e com 1 faltando). Ver §3.

---

## 2. O que foi testado

| Item | Detalhe |
|---|---|
| Cenário | Colocation meublée de 2 chambres em Caen, bail individuel, 12 meses, dépôt 1 mois |
| Proprietária | Camille Dubois — cadastro público, ativação pelo super admin (pela UI), perfil, assinatura, IBAN, imóvel, 2 chambres, inventário, EDL ×2, bail ×2, Finances |
| Locatário 1 | Lucas Martin — **cadastro sozinho**, procura o anúncio, contato, mensagens, garant, EDL, bail (assina **por último**) |
| Locatária 2 | Sofia Bernard — **convidada por e-mail** (Mailpit), ativação, EDL, bail (assina **primeiro**; Camille por último) |
| Ordem das assinaturas | Testada nos dois sentidos de propósito (ver §3) |
| Volume | ~**146 constatos** em `findings-*.md` (86 proprietário, 50 Lucas, 10 Sofia) |
| Skills instaladas (projeto) | `webapp-testing` (Playwright) e `web-design-guidelines` (UI/a11y) — revisadas antes do uso |

---

## 3. Resultado por chambre (verificado no banco)

| | Chambre Jardin (Lucas) | Chambre Rue (Sofia) |
|---|---|---|
| EDL d'entrée finalisé + aceito | ✅ | ✅ |
| Bail assinado pelas duas partes | ✅ (Camille 1ª, Lucas última) | ✅ (Sofia 1ª, Camille última) |
| Período do bail | 01/12/2026 → 30/11/2027 (12 meses) | idem |
| `est_loue` | ✅ true | ✅ true (marcada ao finalizar o EDL, **antes** da Sofia assinar) |
| Garant | Marc Martin (com garant) | sem garant |
| Échéances | ❌ **0** — bloqueado (ver abaixo) | ⚠️ **12 linhas = 1 dépôt + 11 loyers** (esperado 13: falta nov/2027) |
| Auditoria de assinaturas | 2 EDL + 2 bail | idem |

**Por que a Jardin ficou sem échéances:** `setBailSignature` só gera as échéances quando quem assina é o *proprietaire* (`etat_de_lieux.dart` l.1422); a RLS impede o locatário de inserir. O "rattrapage" só roda ao abrir a ficha do EDL — e essa ficha **está inacessível** para um EDL já assinado (spinner infinito no olho « Visualiser », botão « Voir bail » abre só o PDF). **Não contornei** esse bloqueio (decisão sua, ver §9).

**Por que faltam 11 vs 12:** `recettes.dart` l.186-193 calcula `(fin.year−início.year)×12 + (fin.month−início.month)` = 11 para 01/12→30/11, e `date_fin_bail` tem prioridade sobre `duree_bail_mois`. O bug **só some quando a data de fim vem errada** (01/12/2027, o padrão do diálogo).

---

## 4. Bloqueantes e erros graves — com correção proposta

> Legenda: ✅ = confirmado por mim em SQL/código. Arquivos/linhas são do código atual; nada foi alterado.

### P0 — corrigir antes de qualquer uso real
| # | Problema | Evidência | Como corrigir |
|---|---|---|---|
| 1 ✅ | **Échéances não geradas** quando o locatário assina por último; sem caminho pela UI | 0 `Recettes` para a Jardin | Trigger `AFTER UPDATE` em `etat_de_lieux` (ou RPC `SECURITY DEFINER generate_bail_echeances(edl_id)`) quando as 2 `bail_*_signature_url` ficam preenchidas; no mínimo, chamar `ensureBailEcheances` ao carregar Finances |
| 2 ✅ | **11 aluguéis em vez de 12** | Rue: 12 linhas | `recettes.dart` l.186-193: usar `duree_bail_mois` quando existir, ou meses de `fim + 1 dia`; teste unitário 01/12→30/11 = 12 |
| 3 ✅ | **Olho « Visualiser » = spinner infinito** (100 % reproduzível) | 4 tentativas; sem erro no console | `etat_de_lieux_page.dart` l.501: `_detailVueDetaillee = false` (ou chamar `_setDetailVue(true)` em `onVisualiser`, l.1366); botão « Fermer » + `timeout` |
| 4 ✅ | **« Entrer en contact » morto** para visitante | `pushNamed('/login')` e `/login` não existe | `chambre_detail_page.dart:449`, `immeuble_public_detail_page.dart:112`: abrir o diálogo de login/inscrição e voltar à anúncio |
| 5 ✅ | **Vazamento de notificações** (admin → proprietário; locataire → proprietário) | policy legacy `notifications_select` (`proprietaire_id = auth.uid()`) coexiste com `recipient_*`; 2 notifs de admin com `proprietaire_id` = Camille | Remover/restringir as policies legacy a `recipient_id IS NULL AND proprietaire_id = auth.uid()`; `listByOwner` → `listForRecipient` |
| 6 ✅ | **Aluguel não aparece** em cartas/fichas | `grep` em `chambre_card/detail/immeuble_public_detail`: só charges | Mostrar loyer, dépôt, durée, « Meublé » e disponibilidade no rodapé da carta e na ficha |
| 7 ✅ | **Bail PDF** usa `edl.dateEtatLieux` (ignora `date_debut_bail`/`date_fin_bail`); sem data de fim | `bail_pdf_builder.dart` l.130/229 | Usar `dateDebutBail`/`dateFinBail`: « Prend effet le … pour 12 mois, jusqu'au … » |
| 8 | Bail sem **endereço do bailleur/locatário**, **IBAN**, caução do garant **sem valor/duração/assinatura**, anexas **não anexadas**, sem DPE | PDF lido por Lucas/Camille (C3-07…11, B3-07) | Campo « Adresse » no perfil + checklist; IBAN via RPC limitada ao locatário do bail; acte de caution do garant; anexar de fato ou « annexes remises le… » |
| 9 ✅ | **Sem « mot de passe oublié »** | `resetPasswordForEmail` ausente | Link em `login_dialog.dart` + troca de senha em Mon Profil |
| 10 ✅ | **E-mail de convite com senha temporária em claro** e em `?temp=` na URL; sem nome do bailleur/imóvel; link nunca expira | Mailpit | `invite-locataire/index.ts`: link de token de uso único (`auth.admin.generateLink`), remover a senha do corpo, citar bailleur + imóvel |
| 11 ✅ | **Horário em UTC / no futuro** (mensagens −1 h; `bail_proprietaire_signed_at` +1 h) | `etat_de_lieux.dart` ~l.1411/594, `message.dart:41`, `conversation_view.dart:377` | `.toUtc()` ao gravar, `.toLocal()` ao exibir (ou `now()` no servidor) |

### P1 — alto impacto na usabilidade
- **Datas padrão erradas** no diálogo « Finaliser » (início = hoje; fim sem −1 dia; EDL e remise des clés também em hoje) — `etat_de_lieux_page.dart` ~l.11664-11681 ✅.
- **« Signer EDL » = finaliza** sem confirmação, e o pad **ignora a assinatura salva** (e sobrescreve a principal) — ~l.9732/9955; o bail, ao contrário, a reutiliza.
- **Nenhum aviso/notificação/e-mail** quando alguém assina o bail (`bail_a_signer` / `bail_signe`) e feedback fugaz ao assinar.
- **Locatário assina um EDL com pièces communes todas « — »** (juridicamente frágil) e **não vê relevés/clés** nem o **loyer/dépôt** na aba Bail.
- **Locatário não consegue** adicionar observação num mur antes de assinar; vocabulário « Avenant / Additions / Divers / comodo (PT)» confuso.
- **Checklist do locatário** exige garant mesmo com bail « sans garant »; tableau de bord diz « Vous êtes à jour ✓ » com tarefas pendentes.
- **Recettes**: 2 linhas idênticas (dépôt + 1º loyer) sem coluna « Nature »; « Marquer reçu » com 1 clique sem data/modo/valor; sem quittance, sem relance, « En retard » 100 % manual; botão « Ajouter » = « à venir ».
- **Convite da Sofia** sem confirmação de envio; 2 e-mails fora de ordem; 2º e-mail sem link.
- Erro RLS silencioso em `vetuste_bareme` quando o locatário lê o bail (`VetusteDatasource._seedDefaults`).

### P2 — polimento
Validações em inglês (« This field cannot be empty. ») · sessão já aberta após cadastro do proprietário (diverge do CLAUDE.md) · calendário sem digitação (≈ 20 cliques para 1999) · numeração do bail 4.1→4.3 · endereço duplicado « …14000 Caen, 14000, Caen » · libellés inconsistentes (« Signer EDL / Accepter et signer / Signer et accepter ») · gráficos/cartes de chambre sem prix/statut · carte abre na Europa e não volta após filtro · inventário com 117 linhas e ~14 cliques por móvel · fontes via `gstatic.com` (RGPD).

---

## 5. Lado proprietário — facilidade e dicas

| Etapa | Nota | Comentário |
|---|---|---|
| 1º ecrã / checklist « Conditions pour louer » | **5** | Clara, com links de ação; some ao completar |
| Perfil, visibilidade, IBAN, assinatura | **4** | Fiche de visibilité excelente (defaults RGPD, aperçu ao vivo) |
| Novo imóvel | **3** | Boas ajudas legais; dépôt 3 meses aceito sem erro; duração fica 36 após « meublé » |
| Chambres + inventário | **2** | Após « Créer la chambre » a página fica vazia/bloqueada; ~14 cliques por móvel |
| Criar/finalizar um EDL | **2** | 75–85 cliques e ~25 min piloto (10–15 min real); sem « Tout en Bon état » |
| Configuration du bail | **2–4** | Obrigatórios bem sinalizados; loyer/caution/datas **invisíveis** na aba |
| Finances / échéances | **1–2** | O ponto mais fraco do produto |

**Dicas de usabilidade (priorizadas):**
1. **Um assistente « Du contact au bail »** com frise de etapas (Contato → EDL → Bail → Échéances) e um estado claro por locatário; hoje a informação está espalhada em 4 menus.
2. **Pré-preencher a partir do imóvel/chambre** (data de entrada = « 1º do mês seguinte », duração, fim = início + duração − 1 dia, garant/caução/avenant da chambre anterior).
3. **Ações em lote no EDL** (« Tout en Bon état » por pièce, copiar état da 1ª chambre) e **« Ajouter et continuer »** no inventário.
4. **Resumo antes de ações irreversíveis** (« Finaliser et signer » mostrando loyer, caution, datas, o que trava e quem será notificado).
5. **Feedback persistente** (diálogo/banner e não snackbar de 3 s) em assinatura de bail, convite, geração de échéances.
6. **Finances de verdade:** coluna Nature, tri crescente, quittance PDF, relances e « en retard » automático, indexação IRL.

---

## 6. Lado locatário — facilidade e dicas

| Etapa | Lucas (cadastro próprio) | Sofia (convidada) |
|---|---|---|
| Descobrir/entrar | 3 / **1** (contact morto) | — |
| Cadastro / ativação | 3 | 4 (1 e-mail → 1 clique → 1 formulário) |
| Perfil + assinatura + garant | 3 | 4 (garant incoerente: 2) |
| Ler e assinar EDL | 3–4 | 3–4 |
| Observação própria | **2** (travada antes de assinar) | — |
| Ler e assinar bail | 3–4 | 3–4 |
| Ver échéances / saber como pagar | **1** | 2 |

**Dicas:**
1. **Mostrar « Conditions du bail »** (loyer, dépôt, charges, duração, datas, IBAN do bailleur) **antes** de assinar EDL/bail e na aba Bail.
2. **Notificar e enviar e-mail com link** em cada passo (EDL à signer, bail à signer/signé, échéances créées).
3. **« Comment payer ? »** com IBAN copiável e referência (RPC segura limitada ao locatário do bail).
4. **Guia pós-assinatura** (dépôt, assurance habitation, APL/CAF, Visale, remise des clés) gerado das datas do bail.
5. **Dossiê do locatário** com documentos (identidade, rendas) e suporte a **Visale/DossierFacile**.

**Confidencialidade entre colocataires: OK** (Sofia não vê nome, EDL, observação nem avenant do Lucas). Reserva: uma addition do Lucas nas pièces communes não aparece para a Sofia, que assina as mesmas pièces.

---

## 7. Benchmark (só o que foi confirmado em fonte)

| Plataforma | O que oferece (fonte) | HabitaFrance hoje |
|---|---|---|
| **Rentila** | quittances automáticas, indexação de aluguéis, dossier locataire online, bail ALUR + assinatura eletrônica; EDL digital (fontes divergem); plano gratuito limitado | ✅ bail + assinatura + EDL (diferencial); ❌ **0 quittance** no código; IRL = só campo de texto |
| **DossierFacile** (serviço público gratuito) | dossiê reutilizável em qualquer plataforma; garant com seção própria | ❌ não integrado; garant sem justificativos |
| **Visale** | garantia gratuita (locatário e bailleur), 18–30 anos | ❌ ausente |
| **SmartColiving** | gestão locativa **especializada em colocation** | HabitaFrance mira o mesmo nicho (bail individuel, EDL commun/privatif) |
| **PAP / La Carte des Colocs** | PAP: dossiê online; La Carte des Colocs: telefone do anunciante após cadastro, sem messagerie interna descrita | ✅ messagerie interna + carte + itinéraire (diferencial) |

**Pontos fortes reais:** messagerie interna com fil por demanda, EDL + bail + assinatura + trilha de auditoria SHA-256, visibilidade de perfil por campo (RGPD), carte com itinéraire e POI, PDF do EDL com escopos.
**Lacunas competitivas:** quittances, relances/en retard automático, IRL, dossiê do locatário/DossierFacile/Visale, favoris/alertas, demande de visite a partir do anúncio, e-mails transacionais completos.

---

## 8. Limitações do teste (honestidade)
- Os agentes navegaram por captura de tela/coordenadas; um dedo real traçaria assinaturas mais naturais. O upload de fotos exigiu um truque de ferramenta (não é falha do produto).
- Os achados de **código** (causas e linhas) são leitura estática; os marcados ✅ foram **confirmados por mim** em SQL/código. Os demais são plausíveis, mas não reproduzidos por mim.
- Fotos de teste são imagens sólidas, o que não permite avaliar a qualidade da galeria.
- Teste em **desktop** (2048×1190); responsivo/mobile não foi percorrido.
- Os e-mails vão para o **Mailpit** local; entrega real (SMTP) não foi testada.

---

## 9. Decisão pendente (sua)
**Chambre Jardin sem échéances.** Para fechar o contrato de 1 ano do Lucas com seus 13 lançamentos, existem duas saídas — **ambas fora da UI**:
- **(a)** contorno **só no banco local** (gerar as linhas por SQL/RPC), para completar o cenário; ou
- **(b)** deixar como está (o bug fica documentado como bloqueante).

Não executei nenhuma delas sem sua autorização.

---

## 10. Dados de teste deixados (base local — nada em Coolify/cloud)
- **Usuários QA** (`qa_test_account = true`): `qa-admin@…`, `camille.dubois.qa@…`, `lucas.martin.qa@…`, `sofia.bernard.qa@…` (@habitafrance.local). Os 3 usuários pré-existentes não foram tocados.
- **Imóvel** id 4 « Résidence Les Tilleuls » + **chambres** 1 (Jardin, 420 €) e 2 (Rue, 450 €), 4 pièces communes, **119 itens de inventário**, fotos de teste.
- **EDL** 3 (collectif interne), 4 (Jardin), 5 (Rue); **demande de contato** id 1 + mensagens; **garant** Marc Martin; assinaturas e **8 linhas de `signature_audit`**.
- **Recettes**: 12 (Chambre Rue; dépôt marcado « reçu » em 15/11); Jardin: 0.
- Mailpit com ~8 e-mails; Docker/Supabase local e servidor web (porta 44785) **ainda rodando** (consomem RAM): `supabase stop` e fechar o servidor quando quiser.
- No projeto: `docs/tests/e2e-colocation-2026-11/` (BRIEF, LOG, STATE, findings, este relatório), `scripts/qa/seed_test_users.py`, `.claude/agents/qa-*.md`, `.claude/skills/{webapp-testing,web-design-guidelines}`, `skills-lock.json` (modificado). **Nada foi commitado.**
