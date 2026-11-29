# Guia de padrões — HabitaFrance

> Redigido em 18/11/2026, ao fim da campanha E2E « colocation » (branch `fix/e2e-colocation-2026-11`).
> Decisão do projeto: **antes de qualquer funcionalidade nova, consolidar o que existe e seguir um padrão**.
> Este guia só descreve o que **existe no código** e foi **decidido** na campanha. Onde o código ainda
> não cumpre a regra, isso está dito no próprio texto e listado no fim, em **« Incoerências conhecidas »**.
>
> Idioma: prosa em português; termos de UI e mensagens ao utilizador em **francês** (idioma da app).
> Referências complementares (o `CLAUDE.md` é gitignorado — pode não existir no seu clone):
> [`../diagrams/`](../diagrams/README.md) · [`openapi.yaml`](openapi.yaml) · [`infra/DEV_LOCAL.md`](infra/DEV_LOCAL.md) ·
> [`infra/FLUTTER_UPGRADE.md`](infra/FLUTTER_UPGRADE.md) · [`infra/SECURITY_AUDIT_2026-11.md`](infra/SECURITY_AUDIT_2026-11.md) ·
> [`infra/WEB_RESSOURCES_LOCALES.md`](infra/WEB_RESSOURCES_LOCALES.md) ·
> [`tests/e2e-colocation-2026-11/`](tests/e2e-colocation-2026-11/) (plano, log, relatório).

**Índice** — 1 Fluxo por correção · 2 Banco · 3 Datasources · 4 Edge functions · 5 UI · 6 Estados vazios/erros ·
7 PDFs · 8 RGPD e segurança · 9 Navegação · 10 Testes · 11 Dados de teste · 12 Armadilhas ·
Checklist de revisão · Incoerências conhecidas.

---

## 1. Fluxo de trabalho por correção

**Regra.** Nenhum item do plano é marcado « feito/verde » sem esta sequência completa, **nesta ordem**:

1. `fvm flutter analyze lib test` — zero erros.
2. Testes Flutter **completos** (`fvm flutter test --concurrency=2`), não só os do arquivo tocado.
3. Se houve migration: testes SQL de `backend/supabase/tests/` (seção 2) **e** reexecução dos testes das migrations vizinhas
   (regressão — várias funções são redefinidas por migrations posteriores).
4. Build web (`fvm flutter build web --dart-define=ENV=dev --dart-define=DB_TARGET=local`) — a verificação em UI
   é feita sobre o **build novo**, nunca sobre um build antigo (S2-17/W4-17: cache de versão antiga já enganou testes).
5. **Verificação em UI pelos agentes QA** (`qa-proprietaire`, `qa-locataire-1`, `qa-locataire-2`; um de cada vez, base **local**).
   Edge functions e telas só vistas em teste unitário ficam como « não verificado na UI » — escreva isso, não invente.
6. Só então: `docs/tests/e2e-colocation-2026-11/tools/setstatus.py <id> done verified` (atualiza `plan.json` e o `HEARTBEAT`
   do `STATE.md`), linha em `LOG.md`, ticket Leantime (`tools/lt_sync.py`) e Artifact (`tools/build_artifact.py`:
   verde = feito, amarelo = em andamento). Tickets de **segurança**: redação **genérica** no Leantime/Artifact (são públicos).

**Por quê.** A campanha mostrou que « compila e passa nos testes » escondeu bugs de UI reais: frise de parcours invisível
com dados completos (F5), perda de preneur ao apagar um EDL (F3), `Enregistrer` que não gravava. Cada um só apareceu no navegador.

**Exemplo.** `plan.json` guarda `status` (`todo/doing/done`) e `verified` por item; `LOG.md` registra a data/hora e o que foi visto
(« VÉRIF UI : PASS … / FAIL … »). Um item pode estar `done` sem `verified` — ex.: W4-14 até a revalidação final.

**Checklist**
- [ ] analyze (lib + test) limpo · [ ] suíte Flutter completa · [ ] testes SQL (se migration) · [ ] build web novo
- [ ] QA em UI com as contas de teste (seção 11) · [ ] `setstatus.py` + LOG + Leantime/Artifact · [ ] doc atualizada (seção Checklist, item 14)

**Recursos da máquina.** A RAM é limitada (um build já morreu por OOM). Comando documentado em
[`infra/FLUTTER_UPGRADE.md`](infra/FLUTTER_UPGRADE.md): `systemd-run --user --scope -E DART_VM_OPTIONS=--old_gen_heap_size=2600 -p MemoryMax=4G -p MemorySwapMax=512M -- fvm flutter build web …`.
No máximo 2 agentes em paralelo, em **arquivos disjuntos**; serializar edições de `etat_de_lieux_page.dart`, `recettes.dart`, `bail_pdf_builder.dart`.
(Os valores 3G / 4G / 6G aparecem em fontes diferentes — ver Incoerências.)

---

## 2. Banco de dados (Postgres / Supabase)

### 2.1 Toda tabela nova nasce com RLS **e** teste SQL

**Regra.** Na mesma migration: `enable row level security`, `revoke all … from anon`, `grant` mínimo a `authenticated`, políticas
nomeadas e um arquivo `backend/supabase/tests/<tema>.sql`.
**Por quê.** Tabela sem RLS é legível por qualquer cliente com a chave anon. O teste fixa a regra de privacidade (« o locataire A nunca vê B »)
para que uma migration futura não a quebre sem aviso.
**Exemplo.** [`20261117000300_coffre_documents.sql`](../backend/supabase/migrations/20261117000300_coffre_documents.sql) +
[`coffre_documents_rls.sql`](../backend/supabase/tests/coffre_documents_rls.sql); tabela sem nenhuma política (só `service_role`):
`Recettes_Email_Quittance` ([`20261117000800_…`](../backend/supabase/migrations/20261117000800_recettes_email_quittance.sql)).

**Esqueleto de teste** (todos os de `backend/supabase/tests/` seguem isto): `begin; do $$ … $$; rollback;` — nada é conservado.
Cada caso muda de identidade assim:
```sql
perform set_config('request.jwt.claims', json_build_object('sub', v_luc, 'role', 'authenticated')::text, true);
set local role authenticated;   -- … asserts …
reset role;
```
Acumule falhas em `failures text[]` e termine com `raise exception` se houver alguma (`T0` = privilégios de `anon`/`authenticated`).
Execução (base **local**):
```bash
docker exec -i supabase_db_habitafrance psql -U postgres -d postgres -v ON_ERROR_STOP=1 < backend/supabase/tests/coffre_documents_rls.sql
```

### 2.2 Funções `SECURITY DEFINER`

**Regra.** Sempre `set search_path = public` (fixo), `revoke all/execute … from public, anon` (+ `authenticated` se for interna/trigger),
**guarda interna** (`auth.uid()` não nulo + papel/vínculo) e retorno **mínimo** (um booleano, ou só os campos permitidos).
**Por quê.** Sem `search_path` fixo a função pode ser sequestrada; sem guarda interna ela vira porta dos fundos da RLS.
**Exemplo.** `can_read_candidature_document` ([`…000600`](../backend/supabase/migrations/20261117000600_candidature_dossier.sql)) — o vínculo
**mais estreito** (`Immeubles.owner_id`; nem super admin, nem entreprise). Predicados de RLS (`can_access_edl`, `is_super_admin`…) **mantêm** `EXECUTE`
para `authenticated`: são avaliados dentro das políticas.
**Checklist:** [ ] `search_path` · [ ] revoke · [ ] guarda · [ ] retorno mínimo · [ ] caso `T0` no teste.

### 2.3 Triggers de guarda

**Regra.** Um trigger `BEFORE` que protege colunas/estados deixa passar `auth.uid() is null` (service role, GoTrue, cron — nunca dados vindos do cliente)
e levanta erro **em francês** com `errcode '42501'` (ou `23505` p/ unicidade).
**Exceção deliberada:** `trg_contrat_archives_immutable` (+ `_no_truncate`) **não** deixa passar `auth.uid() is null` — recusa até `service_role`;
a única saída é `archive_maintenance_delete(p_id, p_reason)`, executável só por SQL direto como `postgres`
([`…000400`](../backend/supabase/migrations/20261117000400_archive_contrat.sql)).
**Exemplo.** `candidature_documents_guard` (só `revoked_at` muda num UPDATE; carimbos de data do **servidor**).
**Armadilha de nome:** `trg_zz_guard_archived_edl` usa o prefixo `zz` para correr **depois** dos outros BEFORE e ver o `NEW` final.

### 2.4 RPC em vez de ampliar a RLS

**Regra.** Quando uma tela precisa de **um dado** de outra pessoa, crie uma RPC que devolve só esse dado; **não** abra a linha inteira por política.
**Por quê.** Uma política SELECT abre **todas** as colunas. Foi assim que a ficha do contraparte expunha telefone/e-mail a qualquer demanda.
**Exemplos.** `demande_counterpart_profiles` (nome + só os campos que a pessoa aceita mostrar) · `bail_parties_adresses(p_edl_id)` (morada só depois de
estar ligado ao EDL) · `bailleur_payment_methods(p_edl_id)` (a tabela `User_Payment_Methods` continua **owner-only**) ·
`edl_candidats_historique` (só metadados: nenhum nome, nenhuma foto) · `email_exists`/`phone_exists` (só booleano).
**Busca de locataire:** `search_locataires` acha por nome/e-mail **parcial** (≥ 3 caracteres, sem acento/caixa, por palavras) só os locataires **ligados** ao chamador — convidados por ele (`invited_by_proprietaire_id`), contrato, demanda, entreprise; qualquer outro, só por e-mail **exato**. `invitation_en_attente` (selo « Invité(e) — compte non activé ») nunca é verdadeiro para o convidado de outro bailleur ([`20261118000100`](../backend/supabase/migrations/20261118000100_search_locataires_invites.sql) + [teste](../backend/supabase/tests/search_locataires_invites.sql)).

### 2.5 Privacidade por desenho

- **Cofre** (`Documents_Locataire`): um locataire nunca vê documentos de outro. O bailleur só lê **depois de o locataire assinar**
  (linha de `signature_audit`, sem política de INSERT → o bailleur não a falsifica) e **até** a sortie finalisé (`can_read_locataire_document`).
- **Candidature** (`Candidature_Documents`): consentimento **por documento e por demanda**, revogável (`revoked_at`); recusar a demanda corta o acesso.
- **Arquivo imutável** (`Contrat_Archives`): criado por trigger na finalização da sortie; sem FKs; EDL arquivados ficam congelados por políticas `RESTRICTIVE`.
- **Notificações**: texto montado no servidor com **escape de Markdown**; a notificação de candidatura leva só o **número** de documentos.

### 2.6 Migrations idempotentes e como aplicar

**Regra.** `create … if not exists`, `drop policy if exists` + `create policy`, `create or replace function`, `insert … on conflict do nothing`.
Ao **redefinir** uma função existente, parta da **última** versão (`notify_nouvelle_demande` foi redefinida em 3 migrations; partir de uma antiga apaga a correção posterior).
Cabeçalho do arquivo: contexto, regras de produto, e o comando de aplicação.
**Aplicar em LOCAL** (nunca `supabase db reset` — apaga os utilizadores QA):
```bash
docker exec -i supabase_db_habitafrance psql -U postgres -d postgres -1 -v ON_ERROR_STOP=1 < backend/supabase/migrations/<arquivo>.sql
```
Ordem estrita por nome de arquivo (várias dependem de anteriores — tabela em [`infra/DEV_LOCAL.md`](infra/DEV_LOCAL.md) § « Migrations E2E 11/2026 »).
Coolify: `python3 scripts/apply_migrations_remote.py`; cloud só com aval explícito. **Nada foi aplicado fora do local nesta campanha.**
**Checklist:** [ ] idempotente (rodar 2× sem erro) · [ ] teste SQL · [ ] regressão dos testes vizinhos · [ ] linha em DEV_LOCAL se for para deploy · [ ] `pg_cron` verificado antes (relances).

---

## 3. Datasources (`frontend/lib/data/datasources/`)

**Regra.** Classe só com métodos `static`, sem estado. Leituras **não sensíveis** passam por
[`DataCache`](../frontend/lib/data/cache/data_cache.dart)`.instance.get(chave, …)` com chave por escopo do utilizador (`CacheKeys.<x>` + escopo) e `{bool refresh = false}`;
**writes invalidam o prefixo** (`invalidatePrefix(CacheKeys.<x>)`).
**Dados sensíveis NÃO usam cache**: documentos do cofre, candidaturas, coordenadas de pagamento, assinaturas. O comentário de classe explica o porquê.
**Por quê.** Um cache em memória sobreviveria ao fim do acesso (contrato terminado) ou serviria um IBAN antigo; cada leitura sensível deve repassar pela RLS.
**Exemplos.** Sem cache: [`documents_locataire.dart`](../frontend/lib/data/datasources/documents_locataire.dart), [`candidatures.dart`](../frontend/lib/data/datasources/candidatures.dart),
[`payment_methods.dart`](../frontend/lib/data/datasources/payment_methods.dart), [`contrat_archives.dart`](../frontend/lib/data/datasources/contrat_archives.dart) (só leitura, sem método de escrita),
`StorageService.isCoffreRef`/`isSignatureRef`. Com cache: [`edl_historique.dart`](../frontend/lib/data/datasources/edl_historique.dart).

**Realtime só para tabelas leves.** `RealtimeService._tables` (hoje `Demandes_Contact`, `Notifications`, `Messages`) **deve espelhar** a publicação `supabase_realtime`.
Publicar tabela de RLS cara (`etat_de_lieux`, `Pieces`, `Inventaire`) congelou o web (`realtime.list_changes` > 12 s). O sinal entre utilizadores de um EDL viaja por uma `Notification`.
Telas que reagem usam `RealtimeRefreshMixin` com `watchedEntities`. Tabelas novas de documentos/pagamentos ficam **fora** do Realtime.
**Funções puras** (parse, regras) ficam em `static` testáveis (`ContratArchivesDatasource.parseRows`).
**Checklist:** [ ] chave por escopo · [ ] `refresh` · [ ] write invalida prefixo · [ ] dado sensível sem cache (e comentado) · [ ] Realtime só se RLS trivial e indexada.

---

## 4. Edge functions (`backend/supabase/functions/`)

**Regra.**
- **JWT validado à mão** (`userClient.auth.getUser()` → 401) quando `verify_jwt = false` (necessário para o preflight CORS); papel/vínculo conferido em seguida (403).
  `verify_jwt` de cada função é declarado em [`backend/supabase/config.toml`](../backend/supabase/config.toml) **e** em `VERIFY_JWT` de [`scripts/deploy_functions_coolify.py`](../scripts/deploy_functions_coolify.py) — mantenha os dois iguais.
- **Ler a linha com o cliente do chamador (RLS)**: se ele não a vê, 403 (assim `notify-edl`/`send-quittance` não deixam enumerar ids).
- **Destinatários derivados no servidor**; o corpo só traz ids. Todo campo dinâmico no HTML passa por `esc()`.
- **`mailTo`** (override de dev) só é honrado se **igual** ao secret `DEV_TEST_EMAIL` (comparação case-insensitive) — senão o link/e-mail poderia ser desviado.
- **Um envio por destinatário**; **anti-spam atômico** no servidor (`send-quittance`: 1 envio / linha / tipo de documento / 24 h via `claim_quittance_email`; `release_quittance_email` se o SMTP falha).
- Nenhum montante nem dado bancário em e-mails; links apontam para `APP_URL` (a app não tem deep-link para Finances).
**Por quê.** Cada uma destas portas já foi abusada em teoria na auditoria 11/2026 (reset de senha de terceiros, spam, injeção HTML).
**Exemplo.** [`send-quittance/index.ts`](../backend/supabase/functions/send-quittance/index.ts) concentra todos os pontos acima.
**Deploy ≠ web.** Função nova = pasta nova → reiniciar o runtime edge local; depois Coolify (`scripts/deploy_functions_coolify.py`) e cloud (MCP), com secrets `SMTP_*`, `APP_URL`, `DEV_TEST_EMAIL`.
**Checklist:** [ ] auth manual · [ ] RLS do chamador · [ ] `esc()` · [ ] `mailTo` ↔ `DEV_TEST_EMAIL` · [ ] 1 envio/destinatário · [ ] anti-spam · [ ] `config.toml` + `VERIFY_JWT` · [ ] openapi · [ ] aviso « não executada » se não rodou.

---

## 5. UI (Flutter, `package:material_ui/material_ui.dart`)

### 5.1 Componentes padrão (não recrie)

| Necessidade | Use | Onde |
|---|---|---|
| Barra de título (**inegociável**) | `AppTopBar` — só as ações (`trailing`) mudam; altura mínima = botão standard | [`app_top_bar.dart`](../frontend/lib/presentation/widgets/app_top_bar.dart) |
| Botões | `AppButton.primary/save/cancel/delete/edit/document` × `AppButtonSize` | [`app_button.dart`](../frontend/lib/presentation/widgets/app_button.dart), [`app_button_sizes.dart`](../frontend/lib/theme/app_button_sizes.dart) |
| Tela de edição | `FormPageHeader` + `FormHeaderActions` (Enregistrer · Fermer · \| · extras), sem X | [`form_page_header.dart`](../frontend/lib/presentation/widgets/form_page_header.dart) |
| Confirmar ação (destrutiva ou não) | `showConfirmDialog` → `Future<bool>`; `destructive: true` = botão vermelho (`AppButton.delete`) | [`confirm_dialog.dart`](../frontend/lib/presentation/widgets/confirm_dialog.dart) |
| Estado vazio de lista/tela | `AppEmptyState(icon, title, message, action?)` | [`app_empty_state.dart`](../frontend/lib/presentation/widgets/app_empty_state.dart) |
| Erro de carregamento (lista/tela) | `AppErrorState(error:, onRetry:)` — mensagem via `userMessage`, botão « Réessayer » | [`app_error_state.dart`](../frontend/lib/presentation/widgets/app_error_state.dart) |
| Carga parcial (um bloco falhou, o resto aparece) | `PartialLoadBanner` — diz que falta algo em vez de sumir em silêncio | [`partial_load_banner.dart`](../frontend/lib/presentation/widgets/partial_load_banner.dart) |
| Cartão de síntese clicável (filtro) | `FinanceSummaryChip` (teclado + leitor de ecrã) | [`finance_summary_chip.dart`](../frontend/lib/presentation/widgets/finance_summary_chip.dart) |
| Busca global com « Aide » | `SearchResultsWithHelp` (+ `HelpSearchSection`) sobre os resultados de bens | [`help_search_section.dart`](../frontend/lib/presentation/widgets/help_search_section.dart) |
| Sair com mudanças | `showUnsavedChangesDialog` | [`unsaved_changes_dialog.dart`](../frontend/lib/presentation/widgets/unsaved_changes_dialog.dart) |
| Seção de « Mon Profil » | `ProfileSectionCard` (nos **dois** perfis) | [`profile_section_card.dart`](../frontend/lib/presentation/widgets/profile_section_card.dart) |
| Notificações | `NotificationsPanel` (+ histórico das lidas) nos 3 perfis; destino por `bailNotifTarget` | [`notifications_panel.dart`](../frontend/lib/presentation/widgets/notifications_panel.dart) |
| Pessoa | `UserProfileCard` | [`user_profile_card.dart`](../frontend/lib/presentation/widgets/user_profile_card.dart) |
| Botão de PDF | `DocumentPdfButton` (libellé « Document ») | [`document_pdf_button.dart`](../frontend/lib/presentation/widgets/document_pdf_button.dart) |
| Imagem sensível / pública | `PrivateImage` / `PublicPhoto` | [`private_image.dart`](../frontend/lib/presentation/widgets/private_image.dart), [`public_photo.dart`](../frontend/lib/presentation/widgets/public_photo.dart) |
| Sanfona / excluir em card | `AppAccordion` / `CardDeleteButton` | [`app_accordion.dart`](../frontend/lib/theme/app_accordion.dart), [`card_delete_button.dart`](../frontend/lib/theme/card_delete_button.dart) |
| Filtros | `FilterButton` + `FilterPanel` / `EdlFilterBar` | `frontend/lib/presentation/widgets/` |

Telefone: `PhoneField` (+ `PhoneField.fullNumberFromState`); e-mail: `EmailField`. Nunca `TextField` cru em `FormBuilder`.

### 5.2 Tema — nada de cor em dur

**Regra.** Cores vêm de `AppColors.<token>` (getter da paleta corrente — logo **sem `const`**). Sobre um acento (`primary`, `error`, `tertiary`, `secondary`) use o token **`on*`**,
nunca `Colors.white`. Mudar a aparência = editar uma paleta em `frontend/lib/theme/app_palette.dart` ou criar um tema no admin. Se mexer em `AppTheme.current`, repita em
`AppLegacyTheme.current` (o teste de paridade falha se divergirem).
**Por quê.** O tema « Sombre » clareia os acentos; branco fixo sobre eles perde contraste. Um tema criado pelo super admin com 3 cores também precisa funcionar.
**Exceções legítimas** (documentadas no código): assinaturas (papel branco, traço preto), véu preto + texto branco sobre **fotos**, cores oficiais do DPE, cores categóricas do mapa.
**Teste:** `fvm flutter test frontend/test/theme/` ao mexer em paleta.

### 5.3 Cartões vs tabela — por **largura real**

**Regra.** Decida com `LayoutBuilder` (`constraints.maxWidth`), nunca `MediaQuery` (a sidebar consome largura). Limiar por padrão: [`AppBreakpoints`](../frontend/lib/theme/app_breakpoints.dart)
(`compact` 600, `medium` 900, `tableToCards` = 900). As tabelas **largas** de Recettes (Factures do proprietário, « Mes Finances » do locataire: 8-9 colunas com ações à direita) usam
`AppBreakpoints.recettesTableToCards` (**1300 px**, com o porquê documentado no token — [`factures_list_page.dart`](../frontend/lib/presentation/finances/factures_list_page.dart), [`locataire_recettes_view.dart`](../frontend/lib/presentation/widgets/locataire_recettes_view.dart)).
Outra tabela larga que precise de limiar próprio: crie um token nomeado em `AppBreakpoints` com comentário, não um número cru.
Texto em linha/coluna: `maxLines` + `ellipsis`.
**Wrap em vez de Row/Expanded** em colunas que podem ficar estreitas (bandeaux, indicadores): `Row`+`Expanded` esmagou um texto a 1 caractere de largura (F3);
[`edl_prefill_banner.dart`](../frontend/lib/presentation/widgets/edl_prefill_banner.dart) usa `Wrap` por isso. Não use `Expanded` dentro de `Row` sem largura limitada; `IntrinsicHeight` exige altura limitada acima.

### 5.4 Mensagens, snackbars, confirmações

- **Francês**, curtas e acionáveis. `snackBarTheme` já define `behavior: floating` — **não** repita por chamada. Snackbar = 1 frase; o detalhe vai em diálogo ou texto na tela
  (snackbars longos/persistentes escondiam botões — S2-23, « Reçu : 400 € … »).
- **Ação destrutiva** (supprimer, retirer, rompre) pede confirmação: use `showConfirmDialog(context, title:, message:, confirmLabel:, destructive: true)` (Annuler + botão vermelho; devolve `true` só se confirmar);
  o texto diz **o que será perdido**. Já adotado em « Retirer l'accès » (dossier partagé), suppression de document do coffre e suppression d'EDL; as ~50 confirmações antigas (`showDialog<bool>` ad hoc) migram aos poucos.
  Confirmações com regras próprias ficam em arquivos dedicados. Exemplos: [`edl_confirmations.dart`](../frontend/lib/presentation/widgets/edl_confirmations.dart) (`showConfirmUnlinkGarant`, `showConfirmSignerAvecEtatsManquants`).
  Ações **irreversíveis em dados** (assinar) mostram o documento antes (« Confirmer ma signature », W2-7).
- **Snackbar com ação** (« Ouvrir la discussion », « Ajouter une chambre »…) dura **≥ 10 s** (`snackDuration(hasAction: true)`, [`action_snack.dart`](../frontend/lib/presentation/widgets/action_snack.dart)); sem ação, curto (4 s). Usabilidade: 6 s não dava tempo de clicar.
- **Texto pré-preenchido e editável** (ex.: mensagem de candidatura): é **dinâmico** conforme a seleção (`candidatureMessage(selectedCount:)`) e só é regenerado enquanto o utilizador **não o editou** (`_userEdited`); nunca sobrescrever o que ele digitou.
- Validadores em francês: o locale da app é só `fr` (`appSupportedLocales`); com `en` na lista os validadores saíam em inglês.
- Erros de auth passam por `authErrorMessage` ([`auth_error.dart`](../frontend/lib/utils/auth_error.dart)). **Qualquer outro erro técnico** (Postgrest, Storage, rede, timeout)
  passa por **`userMessage(e, contexte: …)`** ([`user_message.dart`](../frontend/lib/utils/user_message.dart)): traduz para uma frase em francês e manda o detalhe para `debugPrint`.
  **Nunca** `Text('Erreur : $e')` — o utilizador não deve ver `PostgrestException(…)`.
- Marcar o campo que falta em vez de deixar o botão mudo; botão desabilitado **explica** por quê (ex.: « Rompre le bail » cinzento com texto).

### 5.5 Busca de texto

**Regra.** Filtro de texto em lista/tabela = **por palavras**, sem acento nem maiúscula, qualquer ordem: use `matchesSearchTokens(query, [campo1, campo2, …])`
([`search_match.dart`](../frontend/lib/utils/search_match.dart)). Cada palavra da consulta deve aparecer em **algum** campo (« Lucas décembre 2026 » acha « Loyer — décembre 2026 » do locataire « Lucas Martin »).
Não use `field.contains(query)` sobre **um só** campo — a consulta que cruza duas colunas devolvia vazio.
**Busca global da sidebar (proprietaire)**: os resultados de bens vêm embrulhados em `SearchResultsWithHelp` → a seção « Aide » (« onde faço … ? ») vem de [`help_index.dart`](../frontend/lib/data/help_index.dart)
(`searchHelp`: tolera acento/terminação, « résilier » ↔ « résiliation »). O host diz que destinos sabe abrir (`kProprietaireHelpDestinations`; o teste exige que **toda** entrada de ajuda do proprietaire seja navegável)
e traduz `HelpDestination` em navegação (`_goToHelpDestination` em `proprietaire_profil.dart`). **Os chemins da ajuda reproduzem os rótulos reais dos menus** — renomeou um menu, atualize `help_index.dart`.
O perfil do **locataire não tem busca na sidebar** (só a aba « Rechercher location »), logo as entradas `HelpAudience.locataire` existem no índice mas ainda não têm onde ser mostradas.
**Texto voltado ao locataire**: escreva « état des lieux », nunca a sigla « EDL » (o proprietaire conhece a sigla; o locataire não). Em widgets compartilhados vale a mesma regra.

### 5.6 Intenção de contato (visitante → cadastro → ficha)

**Regra.** Quando um visitante quer contactar um proprietário mas precisa criar conta, **a intenção não se perde**: [`contact_intent.dart`](../frontend/lib/data/contact_intent.dart) guarda (SharedPreferences, **TTL 6 h**,
consumo único; só um id de anúncio, nunca a mensagem) a chambre vista (`ContactIntentStore.viewing`, publicada pela `HomePage`). Depois do login/cadastro, `resumeContactIntent` (`login_dialog.dart`)
abre `/chambre` com `ChambreRouteArgs(id, resumeContact: true)`; `ChambreDetailView` decide por **`shouldResumeContact`** (função pura: locataire, sem discussão existente, uma só vez) e então chama `showContactDialog`.
Outros tipos de conta descartam a intenção em silêncio. A rota `/chambre` aceita `int` (padrão) **ou** `ChambreRouteArgs`.

**Checklist de tela nova:** [ ] `AppTopBar` · [ ] `AppButton` · [ ] tokens (sem cor em dur, sem `Colors.white` sobre acento) · [ ] `LayoutBuilder` · [ ] 360 px sem overflow ·
[ ] `maxLines`/`ellipsis` · [ ] confirmação destrutiva · [ ] textos em francês · [ ] rótulos de acessibilidade em ícones/switches.

---

## 6. Estados vazios, erros e carregamento

**Regra.** Toda lista/tela tem **três** estados desenhados: carregando (indicador), vazio (**texto que explica** o que é e o que fazer — nunca tela em branco) e erro (mensagem em francês +
« Réessayer » quando possível — use `AppErrorState`). **Erro nunca é silencioso**: `catch` vazio só em *best-effort* declarado (notificação complementar, geocodificação, POI) e comentado como tal.
**Por quê.** Nesta campanha, vários « bugs » eram na verdade estados vazios mudos (Finances do locataire sem échéances, « Mes baux » sem explicação, fio sem mensagens).
**Exemplos.** Vue générale de Finances: cartões sempre exibidos, com estado vazio explicado ([`finances_summary.dart`](../frontend/lib/presentation/finances/finances_summary.dart));
dashboard « Vous êtes à jour ✓ »; sessão expirada: `kSessionExpiredMessage` + `actionForSignedOut` em [`my_app.dart`](../frontend/lib/presentation/my_app.dart);
`isFailedRecoveryCodeExchange` → página « lien expiré » (erro de rede **não** conta como expirado).
Estado vazio **pleno** (lista/tela inteira): `AppEmptyState(icon:, title:, message:, action:)` ([`app_empty_state.dart`](../frontend/lib/presentation/widgets/app_empty_state.dart)) — título curto + 1 frase + ação opcional.
Já usado em 9 telas (« Contrats archivés », « Mes baux », « Garants », listas de chambres/immeubles, accueil, dossier…); os demais textos de vazio ainda são improvisados e migram aos poucos.
**Erro de carregamento**: `AppErrorState(error: snap.error!, onRetry: _reload)` ([`app_error_state.dart`](../frontend/lib/presentation/widgets/app_error_state.dart)) — frase em francês via `userMessage`, nunca `Erreur : $e`.
Já usado em ~40 pontos (chambres, immeubles, fiches públicas, Vue générale, Fournisseurs, Factures, Inventaire, Garants, espace locataire, telas de super admin, fiche de immeuble…). `grep -rn 'Erreur : \$' lib` = 0 (só a menção em comentário de `app_error_state.dart`); snackbars e `_error` passam por `userMessage(e)`. Exceção deliberada: o retorno bruto do « Test d'envoi d'e-mail » (Maintenance, super admin — diagnóstico estilo Swagger). **Falha parcial** (a tela carrega, mas um bloco não): `PartialLoadBanner`
([`partial_load_banner.dart`](../frontend/lib/presentation/widgets/partial_load_banner.dart)) em vez de deixar o bloco sumir (Vue générale do proprietaire e Tableau de bord do super admin — réglages/notifications ilegíveis). Para uma simples linha « rien de nouveau » dentro de um painel
(ex. `NotificationsPanel`) um `Text` com `AppTypography.bodyMd` + `AppColors.onSurfaceVariant` basta.
**`catch` sem corpo (auditoria 19/11/2026).** Todo `catch (_) {}` restante tem um comentário `best-effort : <porquê>` (nenhum `catch` vazio sem justificativa em `frontend/lib/presentation` e `frontend/lib/data/datasources`).
Leituras secundárias cujo fracasso faria uma seção sumir deixam de ser mudas: na fiche de EDL usam `_warnLoad(this, '…', e)` / `_warnEdl` (snackbar discreto + `debugPrint`, em `etat_de_lieux_page.dart`);
`communication_page` (grupos), `super_admin_profil` (réglages/notifications → `PartialLoadBanner`), `proprietaire_profil` (`debugPrint`).
**Checklist:** [ ] loading · [ ] vazio explicado · [ ] erro com mensagem útil · [ ] nenhum `catch (_) {}` sem comentário · [ ] `if (!mounted) return;` após `await`.

---

## 7. PDFs

**Regra.**
- **Fontes embarcadas**: Noto Sans em `frontend/assets/fonts/` via `loadPdfFonts()` ([`pdf_fonts.dart`](../frontend/lib/utils/pdf_fonts.dart)) → `PdfFonts.theme`. **Nunca** `PdfGoogleFonts` (baixaria a fonte do Google a cada geração: RGPD e PDF impossível offline). Só uma fonte Unicode desenha « é », « — », « € ».
- **Texto de referência de transferência SEPA** reduzido ao alfabeto SEPA (`sepaSafe`).
- **Builders testados**: gere o PDF no teste e extraia o texto com `pdftotext -layout` (paginação, acentos, cachets, ausência de páginas em branco antes de « SIGNATURES »). O teste dá `skip` se `pdftotext` não existir.
- **Bandeaux de aviso só ao proprietário** (`role == 'proprietaire'`): morada/DPE em falta são para o bailleur; o locataire não os vê. O bandeau de garant bloqueante vale para todos.
- **Bloqueios legais**: sem garant exigido → Imprimer/Télécharger desabilitados; **adresse manquante** bloqueia « Confirmer ma signature » e a emissão de quittance/reçu (uma adresse **ilegível** por RLS não bloqueia).
- Bloco que não pode ser partido (acte de caution, signatures) fica inseparável entre páginas; O aperçu de um contrato arquivado vem num bandeau « Archive — document figé » (`ArchiveDocumentFrame`); o carimbo **dentro** do PDF impresso é questão de produto em aberto.
**Exemplos.** [`bail_pdf_pagination_test.dart`](../frontend/test/presentation/bail_pdf_pagination_test.dart), [`pdf_fonts_test.dart`](../frontend/test/utils/pdf_fonts_test.dart), [`bail_signature_adresse_test.dart`](../frontend/test/presentation/bail_signature_adresse_test.dart), [`quittance_adresse_gate_test.dart`](../frontend/test/presentation/quittance_adresse_gate_test.dart).
**Checklist:** [ ] `loadPdfFonts` · [ ] sem requisição de rede ao gerar (verificado na aba Rede) · [ ] teste com `pdftotext` · [ ] `DocumentPdfButton` · [ ] bandeaux só ao bailleur · [ ] metadados em Latin-1.

---

## 8. RGPD e segurança

- **Ativos estáticos locais**: CanvasKit (`--no-web-resources-cdn` no `deploy.yml`), fontes de PDF. **Serviços de dados externos são deliberados e públicos** — BAN (`data.geopf.fr`), tuiles IGN, Overpass (OSM), roteamento IGN, geolocalização do navegador —
  e recebem **só** a consulta/bbox, nenhum dado do projeto; falham em *best-effort*. **Nenhum dado pessoal sai para terceiros.**
  Lacunas conhecidas (ver Incoerências): 7 `.ttf` da app ainda vêm de `fonts.gstatic.com`, pdf.js do pacote `printing` vem de `unpkg.com`, repli de glifos do Flutter.
- **Dados sensíveis só por `PrivateImage`/URL assinada curta** (referência `doc:<path>`; bucket privado `documents`). Assinaturas e `coffre/…` **nunca em cache** (`cacheControl` 0; bytes baixados com a sessão, `Image.memory`).
- **Consentimento explícito**: candidatura por documento, por demanda, revogável; o pop-up de contacto **enumera** o que será transmitido.
- **Masquage no servidor**: campo que a pessoa não aceita mostrar **não é transmitido** (RPC `demande_counterpart_profiles`). Defaults assimétricos: locataire = visível (consentimento no pop-up); bailleur = nada visível.
- Links externos de conteúdo de utilizador: `safeExternalUri` ([`safe_link.dart`](../frontend/lib/utils/safe_link.dart)) — só `http(s)`/`mailto`. Markdown **sem HTML bruto**.
- Telefone: único só entre **locataires ativos** (trigger). `timestamptz`: escreva UTC com `nowUtcIso()`/`toUtcIso()` e leia com `parseTimestamptz()` ([`date_time_utils.dart`](../frontend/lib/utils/date_time_utils.dart)); colunas `date` ficam `yyyy-MM-dd`.
- Segredos (token Coolify, `service_role`, senha Postgres): só em `~/.config/coolify/`, nunca no repo. `.env.*` é asset embarcado: mudar exige **rebuild**.
**Checklist:** [ ] URL externa nova? declarar e justificar · [ ] dado pessoal vai a terceiro? **não** · [ ] sensível via `PrivateImage` · [ ] sem cache · [ ] consentimento explícito e revogável.

---

## 9. Navegação

**Regra.** Fiches de **detalhe** (imóvel, chambre, discussão, arquivo) abrem **no quadro**, mantendo a sidebar: guarde `_detail<X>Id` no state da página e renderize em `_buildBody` com `onBack` que o limpa
(ex.: `HomePage._detailImmeubleId`/`_detailChambreId`). Cada fiche tem **seta de voltar** (« Retour »). Sem sessão, trocar de seção fecha a fiche aberta.
**Exceção que existe de facto:** previews de PDF e a galeria de fotos em tela cheia são `MaterialPageRoute` (com `AppBar` própria); rotas públicas fora do shell (`/chambre`, `/reset-password`, `creer_compte_*`).
**Sessão expirada**: saída **involuntária** → limpa a pilha, abre o login com `kSessionExpiredMessage`; saída voluntária → sem mensagem; rotas autogeridas (`_kSelfManagedRoutes`) não são fechadas por um `signedOut`.
**Messagerie**: um fil aberto **diretamente** de uma anúncio (`initialDemandeId`) volta à **lista** de discussões (seta do fil e re-clique em « Mes discussions » no menu via `resetToListToken`); estado em `MessagerieNav` ([`messagerie_model.dart`](../frontend/lib/presentation/messagerie/messagerie_model.dart), puro e testado). Uma `initialDemandeId` é consumida **uma só vez**.
**Deep-link:** não invente rotas; a seção do perfil vive no state (ver nota do e-mail « Bail signé »).
**Checklist:** [ ] fiche no quadro · [ ] voltar · [ ] sem `AppBar` do Material em página interna · [ ] estado preservado ao voltar (recarregar a lista no `onClose`).

---

## 10. Testes — a pirâmide

1. **Lógica pura** (sem Supabase nem widgets), testada em Dart: `frontend/lib/data/*_logic.dart` (`edl_historique_logic`, `edl_prefill_logic`, `parcours_logic`) e modelos/`*_model.dart`
   (`messagerie_model`, `listings_model`, `finances_summary`, `quittance_model`, `post_signature_guide`). **Ponha a decisão em função pura** e deixe o widget só desenhar.
2. **Widget** (`frontend/test/presentation`, `frontend/test/widgets`): `MaterialApp` mínimo + parâmetros injetados; sem rede.
   Padrão de mapas: `_pump`/`_tapAndSettle` em [`listings_map_view_test.dart`](../frontend/test/presentation/listings_map_view_test.dart) (`pumpAndSettle` nunca termina com tuiles HTTP em loop).
   Regra visual como teste: [`app_top_bar_test.dart`](../frontend/test/presentation/app_top_bar_test.dart) (a barra sem ação tem a mesma altura que com botões).
3. **SQL** (`backend/supabase/tests/`): RLS, triggers e RPCs (seção 2.1) — **única** forma de cobrir o que só o servidor decide (ex.: arquivamento à finalização da sortie).
4. **QA em UI** (agentes) sobre o build novo (seção 1).
- Suíte de temas: `frontend/test/theme/` ao mexer em paleta; goldens só sob `--dart-define=THEME_GALLERY=true`.
- Teste que mexe em `DateTime`: compare **instantes** (`.toUtc()`), não `==` entre local e UTC (ver seção 12).
- Declare o que **não** foi testado (« não verificado na UI », « função não executada »).
**Checklist:** [ ] regra nova = teste que falha sem a correção · [ ] lógica fora do widget · [ ] SQL com `rollback` · [ ] sem dependência de dados locais (ou documentada no cabeçalho).

---

## 11. Dados de teste e contas QA

- **Contas fictícias fixas** (BRIEF.md): `qa-admin@`, `camille.dubois.qa@` (propriétaire), `lucas.martin.qa@` (locataire 1), `sofia.bernard.qa@` (locataire 2), todas `@habitafrance.local`, marcadas `user_metadata.qa_test_account = true`.
  Reutilize **sempre as mesmas**; não invente outras. Senhas em [`BRIEF.md`](tests/e2e-colocation-2026-11/BRIEF.md) (valem **só** na base local).
- **Base LOCAL apenas** (`127.0.0.1:54321`; e-mails no Mailpit `:54324`). Nunca `online`/`cloud` para testar. **Nunca `supabase db reset`**; se acontecer: `python3 -I scripts/qa/seed_test_users.py [--with-locataires]` (idempotente, recusa alvo não local).
- Sessões: propriétaire em `http://localhost:44785`, locataire 1 em `http://127.0.0.1:44785` (origens distintas = sessões distintas).
- **Limpeza**: tudo o que você criar para um teste (chambre de teste, demanda, documentos, objetos de Storage `coffre/`) é removido **por SQL e pela Storage API** ao fim, e o LOG registra a base de referência
  (« dem 1, edl 4, notif 19, msg 3, docs 0, chambres 3, preneurs 3 »). Dado criado só em SQL é marcado « jetable » e listado no LOG.
- Dados **imutáveis** (arquivo de contrato, EDL finalisé) não se criam « de passagem »: ciclo completo de sortie só com autorização.
- Os testes SQL atuais **assumem** estes dados (EDL 4/5, assinaturas) — veja Incoerências. **Comando único** (base local, tudo em `ROLLBACK`):
  `docker exec -i supabase_db_habitafrance psql -U postgres -v ON_ERROR_STOP=1 < backend/supabase/tests/<teste>.sql`.
- `notifications_bail.sql` (T27) dependia de um 3º preneur « jetable » no EDL 3 (contava 4 notificações em vez de 3): agora esvazia os preneurs do EDL 3 **dentro da transação** antes de inserir os seus —
  passa em 29/29 sem alterar a base. Os demais ainda dependem dos dados QA descritos no cabeçalho de cada arquivo.

---

## 12. Armadilhas conhecidas (descobertas na campanha)

1. **`order()` do postgrest-dart é DESC por defeito.** Sempre `ascending: true/false` explícito ([`recettes.dart`](../frontend/lib/data/datasources/recettes.dart), comentado).
2. **`DateTime` local ≠ UTC**: `DateTime.parse` de `timestamptz` dá `isUtc == true`; `==` entre o mesmo instante local e UTC é `false` (7 testes de modelos falharam por isso). `now().toIso8601String()` sem `Z` é lido como UTC pelo servidor → hora errada. Use `date_time_utils.dart`.
3. **`PopupScope` obrigatório** em volta do mapa com `flutter_map_marker_popup`; o marcador não pode ter `GestureDetector`; `centerMarkerOnClick: false` ([`listings_map_view.dart`](../frontend/lib/presentation/home/listings_map_view.dart)).
4. **`material_ui` ≠ `flutter/material`**: o código usa `package:material_ui/material_ui.dart`; pacotes antigos (`sidebarx`, `printing`, `flutter_map`…) leem outro `Theme` → envolva em `LegacyMaterialScope`. Único arquivo de lib que importa `flutter/material`: `frontend/lib/theme/app_theme_legacy.dart`.
5. **Build web exige memória** (> ~3 GB; um build morreu por OOM): `systemd-run … -p MemoryMax=…` e no máx. 2 agentes.
6. **`dart format` em arquivos compartilhados** gera ruído de diff (incidente em `etat_de_lieux_page.dart`, ~13,7 mil linhas, com 272 arquivos já modificados na branch): formate só o que você escreveu.
7. **`CLAUDE.md` é gitignorado** (arquivo pessoal): não é fonte versionada nem alvo de link; a documentação que fica no repositório é `docs/`, `diagrams/` e `openapi.yaml`.
8. **PKCE de recuperação** falha **em silêncio** se pedido 2×/aberto noutro navegador; verificar a senha atual por **POST HTTP**, nunca com `SupabaseClient` efêmero (desligava o utilizador principal via `BroadcastChannel`).
9. **`setState(() => _future = _load())`** devolve um `Future` → erro. Atribua em corpo de bloco.
10. **Cache do build web**: `frontend/web/flutter_bootstrap.js` personalizado + `version.json`; **suba `version:` do `frontend/pubspec.yaml` a cada deploy** ou ninguém vê a novidade. `flutter_service_worker.js` é worker de **limpeza** — não remova.
11. **Redefinir uma função SQL sem partir da última versão** apaga correções posteriores (ex.: `generate_bail_echeances_core` e `notify_nouvelle_demande` têm várias versões; seção 2.6).
12. **`SECURITY DEFINER` sem `search_path` fixo** e `anon` com `EXECUTE` por omissão do Postgres: sempre `revoke`.
13. **Notificações**: a leitura é escopada ao destinatário (`recipient_id = auth.uid()`; as políticas legadas foram removidas em `…000100`). `NotificationsDatasource.listByOwner` é só um **alias** de `listForRecipient` — em código novo use `listForRecipient()`.
14. **Realtime**: publicar tabela cara congela o web (seção 3). **pg_cron**: confirmar a extensão **antes** de aplicar `…070000_relances_automatiques`; em local o job corre toda manhã sobre a base QA.
15. **Estado global estático de cores**: `AppColors` é getter global; sem o `markNeedsBuild` total de `MyApp._onThemeChanged`, as páginas do `Navigator` mantêm cores velhas. Não remova.
16. **Manual duplicado**: `docs/manual/` (fonte) e `frontend/web/manual/` (servido pela app) divergiram até 18/11/2026 (a app mostrava a versão de junho). `scripts/sync_manual.sh` espelha um no outro; os PNG de `screenshots/` são gitignorados (precisam existir no disco antes do build web).

---

## Checklist de revisão antes de commit (15 itens)

1. [ ] `fvm flutter analyze lib test` limpo e suíte Flutter completa verde.
2. [ ] Migration: idempotente, `search_path` fixo, `revoke` de `anon`/`PUBLIC`, RLS ligada, teste SQL com `rollback` e regressão vizinha.
3. [ ] Trigger de guarda: passa `auth.uid() is null` (ou exceção documentada) e erro em francês.
4. [ ] Dado de outra pessoa = RPC de retorno mínimo, não política mais larga.
5. [ ] Datasource: `static`, chave de cache por escopo, write invalida prefixo; dado sensível **sem** cache.
6. [ ] Edge function: auth manual, RLS do chamador, `esc()`, `mailTo` só = `DEV_TEST_EMAIL`, 1 envio/destinatário, anti-spam, `config.toml` + `VERIFY_JWT`.
7. [ ] UI: `AppTopBar`/`AppButton`/`FormPageHeader`; sem cor em dur nem `Colors.white` sobre acento; sem `const` em `AppColors`.
8. [ ] Layout por `LayoutBuilder` + `AppBreakpoints` (limiar local comentado); testado a 360 px; `Wrap` onde a coluna pode estreitar.
9. [ ] Estado vazio explicado, erro visível, loading; nenhum `catch` mudo não comentado.
10. [ ] Texto da UI em francês, snackbar curto, confirmação em ação destrutiva, rótulos de acessibilidade.
11. [ ] PDF: `loadPdfFonts`, teste com `pdftotext`, bandeaux só ao bailleur, bloqueios legais.
12. [ ] Nenhum terceiro novo em runtime; sensível por `PrivateImage`; `timestamptz` em UTC.
13. [ ] Fiche no quadro com « Retour »; sem rota/`AppBar` nova em página interna.
14. [ ] Documentação atualizada (diagramas, `openapi.yaml`, `infra/DEV_LOCAL.md`, changelog + `version:` do `frontend/pubspec.yaml` se for deploy) e `plan.json`/LOG/Leantime/Artifact em dia.
    **Manual do utilizador:** a fonte única é `docs/manual/`; a app serve `frontend/web/manual/` (botão « Manuel » da sidebar). Mudou texto/tela de um guia? Edite `docs/manual/` e rode **`bash scripts/sync_manual.sh`** (espelha para `frontend/web/manual/`, sem os `_dbg*`) antes do build web. Nunca edite `frontend/web/manual/` à mão. Confira os rótulos do guia contra as strings reais (`grep -rn "<rótulo>" lib`).
15. [ ] Dados de teste limpos (base = referência), `dart format` só no que escrevi, nada de segredo no diff.

---

## Incoerências conhecidas (código ↔ regras) — **listadas, não corrigidas**

Levantadas em 18/11/2026 ao redigir este guia. **R** = o código viola a regra; **D** = documentação desatualizada; **L** = lacuna/dívida.

### Violações reais (R)
- **R2. `Colors.white` a verificar (restante)** — texto das fatias do gráfico em `etat_de_lieux_page.dart` fica branco **de propósito** (fatias usam a paleta categórica fixa `_kContratColors`, não um acento do tema; comentado no código). `photo_picker_field.dart` já usa `onError` (resolvido). Pendente só: estado « não marcado » em `creer_piece_page.dart:~483` (estrela sobre foto, com sombra — provavelmente aceitável). As demais ocorrências são exceções legítimas.
- **R3. Limiares de largura (restante)** — `recettesTableToCards` (1300) e `compact`/`tableToCards` já substituem os números crus nas tabelas de Recettes e em 9 telas de semântica idêntica. Ficam crus, por semântica própria: `< 720` em `etat_de_lieux_page.dart:~1820`, `< 800` (`MediaQuery` do shell: `home_page`, `chambre_detail_page`, `locataire_profil`, `proprietaire_profil`, `super_admin_profil`), `< 450` (`agenda_page`) e demais valores 360–700 de layout interno.
- **R7. Edge functions sem testes e sem código compartilhado** — não existe `backend/supabase/functions/_shared`; `esc()` está copiado em 6 funções; zero testes Deno (só `notify_edl_*curl.sh`). `send-quittance` **nunca foi executada** (sem deno; sintaxe verificada por parser).
- **R8. Arquivo gigante** — `etat_de_lieux_page.dart` tem ~13,7 mil linhas; qualquer `dart format`/merge nele é de alto risco.
- **R9. Hook de pre-commit (parcial)** — agora usa `fvm flutter analyze --no-fatal-infos lib test` (cai para `flutter` sem fvm); continua **sem rodar testes** (de propósito: lento no commit — a suíte completa é do passo 1 do checklist). O hook só vale depois de `bash scripts/install-git-hooks.sh`.
- **R10. Testes SQL não herméticos** — dependem de contas e ids de EDL da base QA (cabeçalhos dizem « EDL ids 4 e 5 »). Comando de execução padronizado (seção 11) e `notifications_bail.sql` T27 tornado independente do 3º preneur; o resto segue dependente dos dados QA.

### Lacunas (L)
- **L1. RGPD residual** — 7 `.ttf` (Archivo, PublicSans-Medium/SemiBold/Bold, IBMPlexMono-Medium) ainda de `fonts.gstatic.com` (`--dart-define=FONTS_BUNDLED=true` só com os 9); pdf.js de `unpkg.com` (`frontend/web/pdfjs/` só tem README); repli de glifos do Flutter; em build de dev o CanvasKit ainda vem de `gstatic`.
- **L2. Adoção parcial dos widgets compartilhados** — `AppEmptyState` (9 usos), `AppErrorState` e `showConfirmDialog` (6 usos) existem (seção 5/6) mas ainda restam ≈ 50 `showDialog<bool>` ad hoc e vários textos de vazio improvisados (`grep -rn "showDialog<bool>" lib`).
- **L3. Recursos de build** — memória indicada como 3G (nota de infra), 4G + `old_gen_heap_size` (`FLUTTER_UPGRADE.md`), 6G (LOG, build que funcionou).
- **L4. `pdftotext`** — testes de PDF dão `skip` se o binário faltar: « testado com pdftotext » é condicional ao ambiente.
- **L5. Pendências de produto/deploy** — 15 migrations só em local; `notify-activation` e `admin_systeme` sem doc nem openapi; sessão expirada « não verificada com token real inválido »; sem seletor de PDF no cofre (F7: `pickPdfFile` aguarda a dependência `file_selector`); ficheiros do coffre não apagados por `delete-account`.

### Documentação desatualizada (D)
- **D3. `CLAUDE.md`** (pessoal, local) está defasado em pontos: seção « Ressources web locales » ainda diz que os PDF carregam Noto Sans do Google (resolvido: `pdf_fonts.dart`); seção Bail ainda trata a morada em falta como « bandeau não bloqueante » (agora bloqueia a assinatura — W2-4/W2-5); menção a `AppTheme.light` (renomeado para `AppTheme.current`; o comentário em `frontend/lib/theme/app_tab_bar.dart` já foi corrigido); `notify-activation` ausente. Como o arquivo é gitignorado, a correção não fica no repositório.
