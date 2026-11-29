# Cofre de documentos (F1) & Candidature com dossier (F2)

> Campanha E2E 11/2026. Migrations `20261117000300_coffre_documents` e
> `20261117000600_candidature_dossier` — **aplicadas só em LOCAL** (pendentes Coolify/cloud).
> Code: [documents_locataire.dart](../frontend/lib/data/datasources/documents_locataire.dart),
> [candidatures.dart](../frontend/lib/data/datasources/candidatures.dart),
> [mon_dossier_page.dart](../frontend/lib/presentation/users/locataires/mon_dossier_page.dart),
> [candidature_dialog.dart](../frontend/lib/presentation/widgets/candidature_dialog.dart).
> Testes SQL: `backend/supabase/tests/coffre_documents_rls.sql`, `candidature_dossier_rls.sql`.

## 1. Quem lê o quê

```mermaid
flowchart TD
    DOC[("Documents_Locataire\n(bucket privado documents\ncoffre/locataire/…)")]
    LOC["Locataire dono"] -->|"tudo (documents_locataire_owner)"| DOC
    OUTRO["Outro locataire"] -.->|"NUNCA (nem os docs do garant)"| DOC
    ADMIN["Super admin / entreprise"] -.->|"NUNCA lê o conteúdo"| DOC

    PROP["Proprietaire"] --> Q1{"Candidature consentida?\ncan_read_candidature_document"}
    PROP --> Q2{"Contrato ativo?\ncan_read_locataire_document"}
    Q1 -->|"documento marcado, não revogado,\ndemande ≠ ignore, doc actif"| DOC
    Q2 -->|"EDL entrée ativo do proprietaire\n+ LOCATAIRE assinou (signature_audit)\n+ sem sortie finalisé"| DOC
```

- **Anti-colheita**: `locataire_id`/preneurs são escritos **pelo bailleur**; criar um EDL no nome de um
  e-mail conhecido não abre nada. O acesso F1 só abre quando existe uma linha de `signature_audit`
  (`role='locataire'`, `signer_id` = esse locataire) **para esse EDL** — escrita pela edge function
  `record-signature-audit` com service role (sem política de INSERT). Vale a assinatura do **EDL ou do bail**.
- **Bail individuel**: o vínculo é o `locataire_id` do **privatif** (o preneur do collectif sobreviveria à saída
  de um co-locatário). **Bail location**: preneur do EDL `commune`.
- **Estreitamento**: nenhuma das duas regras usa `can_access_edl` (que abriria super admin e entreprise).

## 2. Ciclo de vida do acesso do proprietaire

```mermaid
stateDiagram-v2
    [*] --> SemAcesso
    SemAcesso --> AcessoCandidature : locataire marca documentos\nem « Candidater avec mon dossier »
    AcessoCandidature --> SemAcesso : locataire retira (revoked_at)\nou proprietaire recusa (statut = ignore)
    AcessoCandidature --> AcessoContrato : locataire ASSINA o EDL de entrada / bail
    SemAcesso --> AcessoContrato : locataire assina (sem ter candidatado)
    AcessoContrato --> SemAcesso : EDL de SORTIE finalisé\n(fim do contrato → só o ARQUIVO, ver 17)
    SemAcesso --> AcessoContrato : novo contrato com a mesma chambre/proprietaire
```

> ⚠️ Em `AcessoContrato` o proprietaire lê o **cofre inteiro** (não só os documentos marcados na candidature).

## 3. Candidature com dossier

```mermaid
sequenceDiagram
    participant L as Locataire
    participant APP as App (candidature_dialog)
    participant DB as Supabase
    participant P as Proprietaire

    L->>APP: « Entrer en contact » + « Candidater avec mon dossier »
    APP->>DB: Demandes_Contact + Message (createWithMessage)
    L->>APP: escolhe documentos do cofre
    APP->>DB: INSERT Candidature_Documents (demande_id, document_id)
    Note over DB: trigger candidature_documents_guard:\nlocataire só partilha documentos SEUS numa demanda SUA
    APP->>DB: RPC notify_nouvelle_demande
    DB-->>P: Notification « Nouvelle demande de contact — nome »\n+ extrato + « Dossier partagé : N document(s) » (só o número)
    P->>DB: SELECT documentos (RLS candidature)
    Note over P: bloco « Dossier partagé » na messagerie (leitura)
    L->>DB: « Retirer » → revoked_at (corte imediato)
```

## 4. Armazenamento e limites

- Bucket **privado** `documents`, caminho `coffre/<locataire_id>/<timestamp>.<ext>`; PDF/JPG/PNG ≤ 10 Mo; o cliente
  valida os primeiros bytes (`DocumentRules.sniffMime`). O bucket passou a aceitar `application/pdf` para **todos**
  os usos (EDL incluídos).
- **Sem cache**: `DocumentsLocataireDatasource` não usa `DataCache`; `StorageService.isCoffreRef` trata o coffre como
  as assinaturas. Tabelas fora do Realtime.
- Dívidas: sem seletor de PDF (só imagens), `delete-account` não apaga os ficheiros `coffre/…`, acesso de
  `admin_groupe`/entreprise e bail location multi-preneurs por decidir.
