# État des Lieux (EDL) — Fluxo Completo

O état des lieux é o "contrato" entre propriétaire e locataire. Ele tem um **tipo**
(`entree` / `sortie`), um **tipo de bail** (`collectif` / `individuel`), uma
**partie** (`commune` / `privative`) e uma **situation** que evolui com o tempo.

> Modelos de referência (documentos reais preenchidos à mão) em [`../Maquettes/`](../Maquettes/):
> `edl partie commune` e `edl partie privée`.

## Partie commune × privative (vínculo collectif ↔ individuel)

```mermaid
graph TD
    IMM["🏢 Immeuble"]
    IMM -->|bail collectif| CO1["EDL partie=commune\n(chambre_id null)\n— ÚNICO"]
    IMM -->|bail individuel| CO2["EDL partie=commune\n(compartilhado do imóvel)"]
    CO2 --> P1["EDL partie=privative\nchambre A · edl_collectif_id → commune"]
    CO2 --> P2["EDL partie=privative\nchambre B · edl_collectif_id → commune"]
    CO2 --> P3["EDL partie=privative\nchambre C · edl_collectif_id → commune"]
```

- **Bail location** (ex-collectif) → existe **somente** o EDL `commune`.
- **Bail individuel** → 1 EDL `commune` por imóvel (parties communes) + 1 EDL
  `privative` por chambre/locataire, cada um apontando para o `commune` via
  `edl_collectif_id`.
- **O `commune` de bail individuel é INVISÍVEL nas listas** (Vision générale do
  proprietaire e lista do locataire) desde 2026-07: é um detalhe de implementação;
  as partes comuns são editadas dentro da fiche do EDL individual, e a assinatura
  do locataire no privatif vale pelo conjunto. Ao deletar o último privatif de um
  contrato, o `commune` órfão (não finalisé) é deletado junto — **atomicamente,
  por trigger DB** (`trg_delete_orphan_collectif`). Prédicat único no model:
  `EtatDesLieuxModel.isCollectifInterne`.
- Datasource: `EtatDesLieuxDatasource.ensureCollectif()`, `findCollectif()`,
  `listPrivativesByCollectif()`.

## Estrutura de dados do documento (tabelas filhas)

```mermaid
erDiagram
    etat_de_lieux ||--o{ etat_de_lieux_preneurs : "preneurs (colocataires)"
    etat_de_lieux ||--o{ etat_de_lieux_releves  : "compteurs/chauffage/eau chaude"
    etat_de_lieux ||--o{ etat_de_lieux_cles     : "remise des clés (privative)"
    etat_de_lieux ||--o{ etat_de_lieux_sections : "pièces do documento"
    etat_de_lieux_sections ||--o{ etat_de_lieux_lignes : "linhas de equipamento"
    etat_de_lieux ||--o| etat_de_lieux : "edl_collectif_id (privative→commune)"
```

| Tabela | Conteúdo no documento | Datasource |
|---|---|---|
| `etat_de_lieux_preneurs` | LE(S) PRENEUR(S) — nome + adresse | `EdlDetailsDatasource.*Preneur` |
| `etat_de_lieux_releves` | Compteurs eau/gaz/élec, chauffage, eau chaude | `*Releve` |
| `etat_de_lieux_cles` | REMISE DES CLÉS (type, nombre, date) | `*Cle` |
| `etat_de_lieux_sections` | Cada pièce (ENTREE, SEJOUR, CHAMBRE…) + commentaire global | `*Section` |
| `etat_de_lieux_lignes` | EQUIPEMENT · NATURE/NOMBRE · ÉTAT D'USURE · FONCTIONNEMENT · COMMENTAIRES | `*Ligne` |

`etat_usure`: `N` neuf · `B` bon état · `U` état d'usage · `M` mauvais.
As linhas de equipamento são alimentadas pelo `Inventaire` + estrutura da
chambre/immeuble, mais itens estruturais (SOL, MURs, PLAFOND, FENETRES…).
**Ordem das lignes:** ao adicionar « Ajouter un élément », a nova ligne recebe
`ordre = max(ordre)+1` (não `length`) → aparece sempre **no fim** da tabela
(evita colisão de `ordre` após exclusões).

### Onglet « Clés » (popup)
`EdlClesSection` — botão « Ajouter une clé » → popup repetível com **Nom de la
clé** (texto), **switch « Remise ce jour »** (data = hoje ; desativa o campo de
data) + **Date de remise** (para outra data), e **Commentaire**. Uma chave por
vez (o proprietaire repete para cada chave). Gravado em `etat_de_lieux_cles`.

### Onglet « Divers » (observations libres)
Novo onglet **Divers** na `EdlIndividuelMeubleePage` (index 4, antes de Avenants)
e seção **Divers** na `EdlCollectifNonMeubleePage`. Botão « Ajouter » → popup com
um campo texto + Annuler/Enregistrer. Persistido em `etat_de_lieux_observations`
com **`wall_key = 'divers'`** (sem `piece_id`/`chambre_id`), **sem migração**.
Escopo: no individuel grava no **privatif** → aparece no individuel ; no collectif
grava no **collectif** → aparece no collectif. Widget reutilizável
`EdlDiversSection(edlId, readOnly, authorRole)`. **PDF:** seção dedicada « DIVERS »
(`_sectionDivers`), excluída das observations orphelines para não duplicar.

## Estados (`SituationEdl`)

```mermaid
stateDiagram-v2
    [*] --> aVenir : date_etat_lieux no futuro
    [*] --> enCours : date_etat_lieux hoje/passado

    aVenir --> enCours : chega a data
    enCours --> finalise : propriétaire clica "Finaliser"
    finalise --> finalise : aguarda assinatura

    note right of finalise
        date_finalisation só é gravada
        quando o LOCATAIRE aceita e assina
        (locataire_accepte = true)
    end note
```

| `SituationEdl` | `raw` (DB) | Label | Origem |
|---|---|---|---|
| `aVenir` | `a_venir` | À venir | `date_etat_lieux` futura |
| `enCours` | `en_cours` | En cours | data atingida, ainda editável |
| `finalise` | `finalise` | Finalisé | propriétaire finalizou |

---

## Ciclo de Vida — Propriétaire cria e finaliza

```mermaid
sequenceDiagram
    actor PR as Propriétaire
    participant FORM as Formulaire EDL
    participant EDS as EtatDesLieuxDatasource
    participant OBS as ObservationsEdlDatasource
    participant DB as Supabase

    PR->>FORM: Nouveau (entrée/sortie)
    FORM->>EDS: searchLocataires(query)  %% RPC
    EDS->>DB: rpc('search_locataires')
    DB-->>FORM: lista de locataires
    alt locataire não existe
        PR->>FORM: "Créer un locataire" (dialog)
        FORM->>EDS: inviteLocataire(fullName, email, proprietaireId, phone?, dob?)
        EDS->>DB: functions.invoke('invite-locataire')
        DB-->>FORM: { userId } → chip selecionado
    end
    PR->>FORM: escolhe lieu (immeuble + chambre), type_bail, type_edl, date, montant
    FORM->>EDS: create(EtatDesLieuxModel) → situation derivada da data
    EDS->>DB: insert etat_de_lieux (+ observations JSONB)
    DB-->>FORM: EDL com id

    PR->>FORM: Plan 2D — observations por mur (fond/gauche/droit/porte)
    FORM->>OBS: insertWall / updateById (description + photos)
    OBS->>DB: etat_de_lieux_observations

    PR->>FORM: "Finaliser"
    FORM->>EDS: finaliser(id) → situation = finalise
    Note over FORM,DB: date_finalisation continua null\naté o locataire assinar
```

---

## Ciclo de Vida — Locataire aceita e assina

> Detalhe do fluxo de assinatura (proprietaire/locataire, `materializeForEdl`, audit,
> stockage privé) : ver [14_signatures.md](14_signatures.md).

```mermaid
sequenceDiagram
    actor LC as Locataire
    participant PROF as LocataireProfil (aba État des lieux)
    participant EDS as EtatDesLieuxDatasource
    participant DB as Supabase

    LC->>PROF: abre aba "État des lieux"
    PROF->>EDS: listByLocataire(uid)
    EDS->>DB: select etat_de_lieux (join proprietaire/immeuble/chambre)
    DB-->>PROF: lista

    Note over PROF: "Vision générale" destaca EDLs\nfinalisés ainda não aceitos (pending)

    LC->>PROF: "Accepter et signer"
    PROF->>EDS: locataireAccepter(id)
    EDS->>DB: update { locataire_accepte: true, date_finalisation: today }
    DB-->>PROF: ok → some da lista de pendências
```

---

## Tab "Vision générale" (Propriétaire — `EtatDesLieuxPage`)

```mermaid
graph TD
    VG["Vision générale"]
    VG --> URG["Card Urgents\n(EDLs com date_etat_lieux entre hoje e hoje+3)"]
    VG --> INV["Card Locataires invités\n(listInvitedLocataires — invited_by_proprietaire_id)"]
    VG --> TAB["_EdlTableCard\n(busca + chips de situation + lista)"]

    INV --> RES["Botão 'Renvoyer →'\n(invite-locataire em modo resend)"]
    TAB -->|"&lt; 900px"| CARDS["Cards verticais (responsivo)"]
    TAB -->|"&ge; 900px"| TABLE["Tabela com colunas"]
```

- **Urgents**: conta EDLs cuja `date_etat_lieux` cai entre hoje e hoje+3 dias.
- **Locataires invités**: vem de `list_invited_locataires` (RPC), filtrando por
  `invited_by_proprietaire_id`. Mostra coluna "E-mail envoyé" + botão "Renvoyer →".
- Após criar locataire pelo dialog, ele aparece como **chip** no formulário
  (avatar + nome + email + ×) e é imediatamente populado na tabela de invités.

> **Abas da `EtatDesLieuxPage`**: **Vision générale · Entrée · Sortie · Vétusté** (4 abas).

---

## Aba "Vétusté" — Décompte de réparations locatives (Option B)

```mermaid
graph TD
    SORT["EDL de SORTIE finalisé\n(_finaliser)"] --> DET["buildCandidatesForSortie\n(compara etat_usure entrée→sortie, rangs N<B<U<M)"]
    DET -->|"dégradations détectées"| POP["Pop-up\n« Dégradation détectée — créer la vétusté ? »\n(proposerVetusteSiDegradation)"]
    POP -->|Oui| DEC["createDecompteFromSortie\n(vetuste_decompte + lignes, idempotent)"]
    DEC --> TAB["Aba Vétusté (VetustePage)"]

    TAB --> BAR["AppAccordion « Barème de vétusté »\n(editável: durée/franchise/coef/résiduel par catégorie)"]
    TAB --> LIST["Liste des décomptes (groupés par EDL/immeuble)"]
    TAB --> ADD["« Ajouter une vétusté » (manuel)\n→ choix immeuble + chambre"]
    LIST --> ED["_DecompteEditor\n(imputable on/off · catégorie · valeur d'achat → recalcul live)"]
    ED --> PDF["DocumentPdfButton\n→ « Décompte de réparations locatives » (PDF)"]
    ED --> REC["« Générer l'à recevoir »\n→ Recettes (statut a_recevoir)"]
    REC --> FIN["Finances proprietaire **et** locataire\n(+ notif locataire si EDL lié)"]
```

- **Détection** (`VetusteDatasource.buildCandidatesForSortie`): para cada `etat_de_lieux_lignes`
  da sortie cujo `etat_usure` piorou em relação à entrée couplée (`edl_entree_id`), cria uma
  ligne candidate. Pré-preenche `valeur_achat`/`date_acquisition`/`categorie` via o artigo de
  `Inventaire` de mesmo nome.
- **Cálculo** (`VetusteCalc`, `frontend/lib/utils/vetuste_calc.dart`): `abattement% = clamp((âge − franchise)
  × coef_annuel, 0, 100 − résiduel_min)`; `valeur_résiduelle = valeur_achat × (1 − abattement/100)`.
- **Barème** (`vetuste_bareme`): 1 linha por **catégorie de meuble**, editável pelo proprietaire
  na própria aba (seed automático de valores padrão na 1ª leitura).
- **Manual**: o proprietaire pode criar um décompte a qualquer momento, ligado a um imóvel
  (+ chambre opcional), sem EDL.
- **À recevoir**: « Générer l'à recevoir » cria uma `Recettes` (statut `a_recevoir`, échéance +30 j),
  marca o décompte `genere`, e (se houver `etat_de_lieux_id`) notifica o locataire. A recette
  aparece em **Finances** dos dois lados (RLS).

---

## Observations (Plan 2D)

```mermaid
graph LR
    subgraph Murs["wall_key conhecidas (6 zonas + général)"]
        F["fond — Mur du fond"]
        G["gauche — Mur gauche"]
        D["droit — Mur droit"]
        P["porte — Mur d'entrée / Porte"]
        S["sol — Sol (intérieur, moitié basse)"]
        PL["plafond — Plafond (intérieur, moitié haute)"]
        N["null — Général"]
    end

    subgraph Persistencia["Persistência dupla"]
        J["etat_de_lieux.observations (JSONB)\n{ wall_key: { description, photos } }"]
        T["etat_de_lieux_observations (linhas)\n(id, wall_key, piece_id?, chambre_id?, description, photos)"]
    end

    Murs --> Persistencia
```

Cada observação tem `description` (texto livre) e `photos` (URLs do bucket `photos`).

### Plano de murs por pièce e por chambre (EDL collectif)

No fluxo **bail collectif**, o step **« État des pièces et chambres »** (após
« Composition ») mostra uma **lista expansível**: um item por **pièce** comum e um
por **chambre** do imóvel. Expandir um item revela o mesmo diagrama 2D de murs
(`_RoomDiagram`) daquela peça, com observações e fotos por mur + observação geral.

O escopo é feito por `etat_de_lieux_observations.piece_id` / `chambre_id`:

| Cenário | `piece_id` | `chambre_id` |
|---|---|---|
| Observação de uma pièce comum (collectif) | preenchido | null |
| Observação de uma chambre (collectif) | null | preenchido |
| EDL privatif (single-room) / observação geral | null | null |

O EDL **privatif** (bail individuel) mantém o step único « État de la chambre »
com observações de target null — comportamento inalterado.

### Novo fluxo "Nouveau EDL" — Collectif + non meublée

Ao clicar « Nouveau » em Vision générale / Entrée / Sortie:

1. Abre **`showSelectImmeubleDialog`** com a lista de imóveis (chips bail + meublée).
2. Se o imóvel é **bail collectif** e **`location_meuble = false`** → abre a página
   **`EdlCollectifNonMeubleePage`** (full-width):
   - Topo 3 colunas: **Bien** (nome, endereço, m², chips Collectif/Non meublée) ·
     **Locataires** · **Dates** (`date_etat_lieux`).
   - **Locataires**: campo de busca (`search_locataires`) cujos resultados são
     exibidos num **painel flutuante** (`OverlayPortal` + `CompositedTransformFollower`)
     que **não empurra** o resto da UI. O rodapé do painel sempre oferece
     **« Enregistrer un nouveau locataire »** (em destaque quando a busca não retorna
     nada) → abre o `_CreerLocataireDialog` (nom, e-mail, téléphone). Os preneurs
     adicionados aparecem em **cards compactos** (grade via `Wrap`, avatar + nom +
     e-mail) com botão **lixeira** (`CardDeleteButton`, widget padrão do tema).
     Persistidos em `etat_de_lieux_preneurs`. O e-mail vem do join `Users_Client`,
     com fallback num cache local (`_emailByLocataire`) caso a RLS bloqueie o embed.
   - Abaixo: lista expansível de pièces + chambres com o `_RoomDiagram` de **6
     zonas** (4 murs + plafond + sol). Observações escopadas via
     `piece_id`/`chambre_id` + `wall_key`. Ao expandir um item, a tela faz
     `Scrollable.ensureVisible` (após a animação) para trazê-lo ao topo; o header do
     accordeon tem cor distinta do corpo para sinalizar a área clicável.
3. Demais combinações (Individuel / Meublée) → SnackBar
   « Ce cas est en cours de développement » — a edição de EDLs existentes
   continua usando o stepper `_EdlFormOverlay`.

Schema: `etat_de_lieux.locataire_id` é **nullable** desde a migração
`etat_de_lieux_locataire_id_nullable` (collectif usa `preneurs`, sem locataire
principal).

### Criar locataire pelo EDL → e-mail de ativação → criação de senha

```mermaid
sequenceDiagram
    actor PR as Propriétaire
    participant UI as EdlCollectifNonMeubleePage
    participant EDS as EtatDesLieuxDatasource
    participant FN as Edge invite-locataire
    participant MAIL as SMTP (Supabase)
    actor LC as Locataire

    PR->>UI: busca não acha → "Enregistrer un nouveau locataire"
    UI->>EDS: inviteLocataire(fullName, email, phone, redirectTo, mailTo?)
    Note over EDS: redirectTo = raiz do app\n(URL_EMAIL_CONFIRMATION_DEV/PROD)\nmailTo = ADDR_MAIL_CONFIRMATION (dev)
    EDS->>FN: functions.invoke
    FN->>FN: admin.createUser (senha aleatória NUNCA enviada)\n(email_confirm:true, needs_completion:true)
    FN->>MAIL: e-mail com link recovery de uso único (generateLink)
    FN-->>UI: { userId, emailSent } → snackbar « Invitation envoyée à … »\n+ adicionado como preneur
    LC->>LC: clica no link do e-mail (mesmo navegador)
    LC->>UI: GoTrue verifica o token → passwordRecovery
    Note over UI: my_app._handleRecoverySession:\nrouteForRecoverySession(needsCompletion:true)\n→ /completer-inscription
    LC->>EDS: define a senha (updateUser, needs_completion=false) → /profile
```

O link é de **uso único e expira** (`otp_expiry` / `ACTIVATION_LINK_TTL_SECONDS`); « Renvoyer »
**invalida o link anterior**. Não há mais senha temporária (campanha E2E 11/2026); links antigos
`?email&temp` continuam aceites só como legado. O e-mail real do compte nunca muda; em dev o e-mail
é só **entregue** em `ADDR_MAIL_CONFIRMATION`.

### Locataire visualiza/anota o EDL collectif

- A aba "État des lieux" do locataire lista, em Vision générale / Entrée / Sortie,
  os EDLs **privatifs** (`locataire_id`) **+** os **collectifs onde é preneur**
  (`EtatDesLieuxDatasource.listForLocataire` = `listByLocataire` ∪ `listByPreneur`).
- Abrir um EDL **collectif** → `EdlCollectifNonMeubleePage` em **modo locataire**
  (`isLocataire: true`): Bien/Locataires/Dates **read-only**; o locataire só
  **adiciona** observações próprias (gravadas com `author_role='locataire'`, selo
  **"Ajouté par le locataire"**) e edita/exclui **apenas as suas**; as do
  proprietário aparecem read-only.
- **RLS**: função `is_edl_preneur(edl)` (SECURITY DEFINER) habilita o preneur a
  **ler** o `etat_de_lieux`, suas `Pieces` e **todas** as observações; e a
  **inserir/editar/excluir** só observações com `author_role='locataire'`
  (políticas `preneur_*`). `can_access_edl` também passou a incluir o preneur.
- A lista "OBSERVATIONS ENREGISTRÉES" usa 2 colunas (cada seção = metade da
  largura) em telas ≥600px; empilha no mobile.

### Collectif ouvert/finalisé, Avenant et table (atualização)

- **Ligação individuel→collectif**: `etat_de_lieux.edl_collectif_id`. Ao criar um
  EDL individuel, `EtatDesLieuxDatasource.ensureCollectif` reusa o collectif
  **aberto** (`findOpenCollectif`: `partie=commune`, `situation != finalise`) ou
  **cria um novo** — nunca reusa um collectif finalizado.
- **Finalizar** o collectif é permitido mesmo com chambres livres.
- **Avenant** (`is_avenant`, `avenant_date` no privatif): locataire que entra
  depois da finalização do collectif.
  - "Nouveau" numa chambre de imóvel com collectif finalizado → pergunta
    **novo contrato** (cria novo collectif) **ou avenant** (liga ao collectif
    finalizado existente).
  - Botão **"Avenant"** → escolhe um collectif finalizado **com chambres livres**
    (`listAmendableCollectifs` → `AmendableCollectif`, mostra date EDL + date do
    1er contrat signé `firstSignedContractDate`) → chambre livre → privatif
    `is_avenant`.
  - O collectif (bail individuel) é read-only para locataires (vêm dos privatifs)
    e exibe a seção **AVENANTS**. Apagar um privatif remove o preneur do collectif.
- **Tabela "Tous les états des lieux"**: colunas LOCATAIRE · IMMEUBLE · **TYPE**
  (Collectif/Individuel) · **SITUATION** (4ª) · **SENS** (Entrée/Sortie) · DATE EDL
  · FINALISATION · ações. Filtros via `EdlFilterBar`
  ([widgets/edl_filter_bar.dart](../frontend/lib/presentation/widgets/edl_filter_bar.dart)).

## Atualizações da campanha E2E 11/2026

- **« Réserves »** (ex-Additions/Avenants na UI): separador **« Réserves »** + botão « Faire une réserve » (locataire);
  a janela fecha em `date_finalisation + N − 1` dia (inclusivo) e **fecha de vez quando o contrato é arquivado**
  (`edl_additions_open` → false). O e-mail `notify-edl` de `addition` ainda diz « Avenants » (dívida).
- **« Copier les parties communes ? » foi substituído** pela reprise automática do **dernier état connu por pièce**
  (F4) — ver [19_edl_prefill_historique.md](19_edl_prefill_historique.md).
- **Pré-preenchimento** (F3): candidatos, morada via `bail_parties_adresses`, dossier — mesmo ficheiro 19.
- **Apagar um privatif**: o preneur só sai do collectif se **nenhum outro privatif** do mesmo collectif o referenciar.
- **Sortie finalisé ⇒ arquivo imutável** (F11): EDL entrée/sortie ficam congelados — ver
  [17_cycle_vie_contrat_archive.md](17_cycle_vie_contrat_archive.md).

