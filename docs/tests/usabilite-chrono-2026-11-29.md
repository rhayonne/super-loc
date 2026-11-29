# Teste de usabilidade cronometrado — 29/11/2026

Build release de hoje em `http://localhost:44785` (proprietário, Camille) e `http://127.0.0.1:44785` (locataire, Lucas), Supabase LOCAL (confirmado: só chamadas a `127.0.0.1:54321`). Bem descartável « QA-Chrono 2026-11-29 ». Nenhum EDL de sortie foi finalizado. Nenhuma contorno por SQL (SQL apenas de leitura, depois da execução, para listar ids).

## 0. Limites do ambiente (leia antes dos números)
- **Viewport travado em 862 px CSS** (`resize_window` sem efeito; já registrado no LOG). Abaixo dos 1280 px exigidos: tudo foi visto no layout « tablet » (sidebar + 1 coluna). Os tempos refletem esse layout.
- **Seletor de arquivos nativo inacessível ao `file_upload`**: para enviar fotos/documento instalei, via JS, um gancho que expõe o `<input type=file>` criado pelo Flutter. É limitação da ferramenta, **não fricção do app**: os cliques de upload (2 por foto) estão contados, o tempo de envio foi tratado como normal.
- **Os tempos são os de um agente automatizado** (cliques/digitação instantâneos, `wait` fixos de 2 a 4 s incluídos, hesitações de leitura de captura incluídas). Servem como **medida relativa entre etapas**, não como tempo de um humano (um humano levaria 2 a 4 vezes mais). Esperas de build/e-mail: nenhuma (Mailpit só consultado no fim).
- Sem baseline de duração anterior (o LOG só tem notas de facilidade) e nenhuma fonte externa consultada: comparação de mercado = **« não comparado »**.
- Fotos de teste geradas (JPG sintéticos); o `photos/` do BRIEF não existe mais.

## 1. Tabela por etapa

Tempo = relógio de parede (`date +%s`). Ações = cliques + campos digitados (aproximação honesta).

### Parcours A — Colocar um bem em locação (proprietário Camille)
| Etapa | Duração | Ações | Erros | Fricção (1 frase) |
|---|---|---|---|---|
| A1 Conexão | 12 s | 6 | 0 | Sem problema; sessão da Sofia estava aberta no origin (logout prévio, não contado). |
| A2 Criar o immeuble | 89 s | ~22 (+4 reformulações da busca de endereço) | 0 | A BAN não propõe « 24 rue Saint-Pierre » (só ruas homônimas de outras cidades): 4 tentativas, depois selecionei « Rue Saint-Pierre 14000 Caen » e **precisei digitar o número à mão** na frente do campo. |
| A3 Pièces communes + inventário | 8 s | 3 (só verificação) | 0 | Já gerados no A2 (4 pièces, 117 artigos) com um clique de « Enregistrer »: ótimo, mas « Entrée et Placard » aparecia desmarcada apesar do texto « déjà cochées ». |
| A4 Criar a chambre | 31 s | ~14 | 0 | Imóvel pré-selecionado, dépôt 1 mês e duração 12 já herdados; snackbar « Ajouter une chambre » leva direto ao formulário (bom). |
| A5 Anúncio no acueil público | 16 s | 3 | 0 | Visível em 1º lugar com selo « Disponible », mas a ficha diz « Aucun équipement renseigné » (inventário só existe nas pièces, nada pede o mobiliário da chambre). |
| **Total A** | **156 s (2 min 36)** | **~48** | **0** | |

### Parcours B — Alugar a chambre
| Etapa | Duração | Ações | Telas | Erros | Fricção |
|---|---|---|---|---|---|
| B1 Locataire acha o anúncio (login + busca « Chrono » + mapa + pin + detalhes) | 25 s | ~12 | 6 | 0 | Mapa e busca funcionam; ao buscar, a lista passa de 4 a 1 e o mapa centra no pin; o locataire cai no Tableau de bord (não no catálogo). |
| B2 « Entrer en contact » + candidatura com dossier | 38 s | ~8 (+ upload de 1 documento) | 3 | 0 | Dossier vazio (Lucas 0/7): « Ajouter des documents » abre o cofre **dentro do diálogo** e volta ao formulário com o texto preservado (excelente); opt-in OFF por padrão e mensagem adaptada aos documentos. |
| B3 Proprietário responde (Messages) | 27 s | ~9 | 5 | 0 | Interactions abre a lista direto; o fio não mostra o dossier — é preciso abrir a ficha de perfil (ícone) para ver « Dossier partagé (1) »; a mensagem diz « pièces jointes » sem sinal visual no fio. |
| B4 EDL d'entrée criado e finalizado | 72 s | ~16 | 8 | 1 | Chip « Candidat pour cette chambre : Lucas Martin » = 1 clique (ótimo); « Finaliser » falha com mensagem clara (3 campos: fenêtre d'avenant, garant, caution) e leva à aba Bail; diálogo avisa « 117 lignes sans état » (não bloqueante) → o PDF assinado tem todos os estados em « — ». |
| B5 Locataire assina o EDL | 38 s | ~5 | 4 | 0 | CTA do Tableau de bord leva direto; « Accepter et signer » aparece 2× (cartão e prévia do PDF). |
| B6 Bail: garant + 2 assinaturas | 103 s | ~22 | ~12 | **1 bloqueio** | **Locataire sem endereço → « Confirmer ma signature » desabilitado** (banner « Adresse manquante… à compléter dans Mon Profil » sem link); desvio por Mon Profil (« Mon adresse » no fim da página, BAN de novo sem o número), retorno e nova tentativa. Garant « Marc Martin » ligado automaticamente. Cada assinatura = 3 cliques (« Signer le bail » → « Signer » → « Confirmer »). |
| B7 Échéances | 18 s | ~7 | 3 | 0 | **13 linhas** exatas (dépôt + 12 loyers, 13 × 420 € = 5 460 €); mas o 1º loyer e o dépôt vencem em **01/11/2026**, antes do início do bail (29/11) → « Échéances du mois en cours 840 € » imediato, sem prorata. |
| **Total B** | **321 s (5 min 21)** | **~79** | **~41 telas/diálogos** (contagem aproximada, ~25 distintas) | 2 | |

Mudanças de origem do navegador (localhost ↔ 127.0.0.1) contam como 4 navegações extras e não como telas do app.

## 2. Totais e comparação
- **Total A = 156 s, ~48 ações. Total B = 321 s, ~79 ações, ~41 telas/diálogos atravessados.** Jornada completa (publicar → bail assinado → 13 échéances) em **~8 min de automação**, 0 intervenção de SQL.
- **Comparação (a) — notas anteriores do LOG (notas de facilidade, não durações; sem baseline de tempo):** proprietário 3,2 → 4,0 e locataire ≈ 3,5. Hoje: **A = 4,0** e **B = 4,0** (ver §5). O proprietário se mantém em 4,0 (A1–A5 sem erro); o locataire sobe de ≈ 3,5 para 4,0 nos trechos medidos (contato/candidatura, assinatura de EDL), mas o bloqueio de endereço na assinatura do bail o segura.
- **Comparação (b) — durações de mercado:** **não comparado** (nenhuma fonte consultada).

## 3. Top 5 das fricções (por ganho de tempo estimado)
1. **Assinatura do bail bloqueada por endereço do locataire ausente (B6, ~60–100 s + abandono provável de um usuário real).** O bloqueio só aparece na última tela, sem link; o campo está no fim de Mon Profil e o autocomplete BAN descarta o número. *Correção:* exigir/propor o endereço antes (no candidature ou ao vincular o preneur ao EDL — o Tableau de bord já tem « Renseigner mon adresse » mas não é ligado a esse bloqueio) e pôr no banner um botão « Compléter mon adresse » (diálogo inline). Pontos de código: `bail_signature_flow.dart` / banner de endereço do aperçu do bail, `MonProfil…` seção « Mon adresse ».
2. **Autocomplete BAN não acha o número e perde o endereço (A2 ≈ 35–40 s; repete em B6).** Sugestões trazem ruas de outras cidades mesmo com « Caen 14000 »; o número digitado some quando se escolhe a sugestão da rua. *Correção:* manter o número digitado e re-geocodificar (já previsto para `type=housenumber`, aparentemente sem efeito com ruas homônimas), priorizar a cidade/CP digitados (`AddressSearchService.buildUri`, filtros `postcode`/`citycode`), aceitar endereço livre com aviso. (Mesmo problema listado no LOG de 19/11.)
3. **Finalizar o EDL com 117 linhas « sem estado » (B4).** O aviso é correto mas o fluxo normal produz um documento assinado quase todo em « — »; para preencher de verdade seria preciso editar 117 linhas. *Correção:* ação em massa « Tout marquer « Bon état » » por pièce/chambre, e/ou não gerar linhas de itens estruturais sem informação (`edl_pdf_builder`, `EdlLignesTable`). Ganho potencial **muito alto para um humano** (minutos), não medível aqui.
4. **Passos de confirmação redundantes (B5/B6, ~10 s por assinatura).** EDL: « Accepter et signer » no cartão e de novo na prévia; bail: « Signer le bail » → diálogo « Bail non signé » → « Signer » → prévia → « Confirmer ma signature » (3 cliques por parte). *Correção:* fundir o diálogo intermediário com a prévia (o clique em « Signer le bail » já abre a prévia com o botão de confirmação) (`bail_signature_flow.dart`, `edl_signature_flow.dart`).
5. **Mobiliário da chambre e datas financeiras (A5/B7).** A ficha pública diz « Aucun équipement renseigné » porque o inventário gerado em A3 é só das pièces; o snackbar « Ensuite : ajoutez des photos et l'inventaire » não leva ao inventário da chambre. Além disso o 1º loyer e o dépôt vencem em 01/11 (antes do início em 29/11, sem prorata) e já aparecem como « Échéances du mois en cours 840 € ». *Correção:* ação « Ajouter l'inventaire » no snackbar/ficha da chambre; para as échéances, vencimento do dépôt no início do bail e 1º loyer pro-rata ou no 1º do mês seguinte (`generate_bail_echeances_core`, migration `20261116010000`) — **decisão de produto**.

Outras observações menores: o novo contrato aparece **por último** na Vision générale (ordem não cronológica); depois de finalizar, a aba Bail do EDL mostra « Début/Fin du bail : Non renseigné » até as assinaturas (as datas 29/11/2026 → 28/11/2027 estão gravadas); a ficha pública exibiu « Libre à partir du 29/11/2026 » entre a finalização do EDL e a assinatura do bail (questão de produto já aberta: selo antes de o bail estar assinado); o aviso « DPE non renseignée » reaparece ao proprietário na prévia do bail (não bloqueante, correto).

Pontos fortes a preservar: erros de campo obrigatório com mensagem única que lista os 3 itens e leva à aba certa; chip « Candidat pour cette chambre »; diálogo de contato que retoma o estado após adicionar documentos; CTA do Tableau de bord do locataire para « Relire et signer »; mensagem final « dépôt de garantie + 12 loyers créés ».

## 4. Dados criados (a limpar) — base LOCAL
Ids obtidos por leitura SQL posterior (não houve SQL de contorno).
- `Immeubles` **20** « QA-Chrono 2026-11-29 » (foto principal no bucket `photos`).
- `Chambres` **9** « Chambre Chrono » (foto no bucket `photos`; `est_loue = true`).
- `Pieces` **17–20** (4: Séjour, Cuisine, Salle de bain, WC).
- `Inventaire` **483–599** (117 artigos, nível immeuble/pièce).
- `etat_de_lieux` **85** (collectif interne, `commune`, entrée, `en_cours`) e **86** (privatif, entrée, `finalise`; bail assinado pelas duas partes; contrato « #85 »); filhos: `etat_de_lieux_preneurs`, `etat_de_lieux_sections/lignes`, `etat_de_lieux_garants` (Marc Martin ligado), `etat_de_lieux_releves/cles` se existirem; assinaturas materializadas em `documents/etat_de_lieux/85|86/signatures/…`; `signature_audit` (4 linhas recentes).
- `Recettes` **922–934** (13 linhas, todas `a_recevoir`; **atenção: o job pg_cron `echeances-relances-auto` passará as 2 linhas de 01/11 a `en_retard` e criará notificações na próxima rodada das 07 h Paris**).
- `Demandes_Contact` **39** (`repondu`), `Messages` **2**, `Candidature_Documents` **57** (documento 204, não revogado).
- `Documents_Locataire` **204** (Lucas, `piece_identite`, objeto de storage `documents/coffre/<id Lucas>/1795951666057000.jpg`).
- `Notifications` ~6 (EDL à signer/aceito, bail à signer/signé, échéances, demande) ; **4 e-mails no Mailpit** (EDL à signer, EDL accepté, bail à signer, bail signé).
- **Estado alterado fora do bem:** `Users_Client` do Lucas passou a ter endereço « 5 Rue Saint-Jean 14000 Caen » (antes vazio) — a restaurar se o baseline exigir « sem endereço ».
- **Atenção à limpeza:** o EDL finalizado/bail assinado não é apagável pela UI; remover como `postgres` em ordem (recettes → notifications/signature_audit → EDL 86 → 85 → demanda/mensagens/candidature → documento 204 + objeto → inventário/pièces → chambre → immeuble) e conferir que nenhum `Contrat_Archives` foi criado (0 hoje).
- Fotos de teste sintéticas: `/tmp/claude-1000/-home-rhay-GitHub-la-coloc-lacoloc-front/4f1569e8-3c83-4ed0-a983-a1b8790c5c0c/scratchpad/photos/` (fora do repo).

## 5. Veredito (facilidade de uso, 1–5)
- **Parcours A: 4,0/5.** Rápido (2 min 36, 0 erro, formulários pré-preenchidos, geração automática de pièces/inventário, snackbars com ação). Perde pontos pelo endereço (BAN, número perdido) e pelo anúncio sem mobiliário da chambre.
- **Parcours B: 4,0/5.** Guia muito bom (CTAs, mensagens de erro acionáveis, retomada de diálogo, chip de candidato, 13 échéances corretas), mas o bloqueio de endereço no último passo, as confirmações duplicadas e a base de EDL com 117 estados vazios impedem 4,5. Nota: o teste não cobre EDL de sortie nem preenchimento real do EDL.

Observação de método: viewport 862 px, tempos de agente (ver §0). Números de telas/ações são aproximações honestas.
