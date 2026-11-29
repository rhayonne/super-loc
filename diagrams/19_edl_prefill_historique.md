# EDL pré-rempli (F3) e histórico por pièce (F4)

> Campanha E2E 11/2026. F3 **sem migration**; F4 = `20261117000500_edl_historique_piece` (**aplicada só em LOCAL**).
> Code: [edl_prefill.dart](../frontend/lib/data/datasources/edl_prefill.dart),
> [edl_historique.dart](../frontend/lib/data/datasources/edl_historique.dart),
> [edl_historique_logic.dart](../frontend/lib/data/edl_historique_logic.dart),
> [edl_historique_badge.dart](../frontend/lib/presentation/widgets/edl_historique_badge.dart).
> Teste SQL: `backend/supabase/tests/edl_historique_piece.sql`.

## 1. Pré-preenchimento do EDL (F3)

```mermaid
flowchart TD
    NEW["Novo EDL de entrada (proprietaire)"] --> CAND["Candidatos sugeridos\nDemandes_Contact da chambre (sem ignore, máx 5)\nnome via demande_counterpart_profiles"]
    CAND --> ADD["Adicionar = 1 clique (preneur)"]
    ADD --> ADR{"Locataire já ligado ao EDL?"}
    ADR -->|"sim"| RPC["RPC bail_parties_adresses(edl)\n(guarda can_access_edl)"]
    ADR -->|"não"| MASK["texto « adresse masquée » + « Saisir »"]
    RPC --> FILL["Morada no preneur\nselo « Pré-rempli »"]
    ADD --> DOS["Indicador « Dossier : N document(s) »\n(Candidature_Documents) + « Dossier du locataire »"]
    NEW --> CTR["Último índice de contador conhecido\n(hint cinzento nos relevés)"]
```

- **Só leitura**: nenhuma escrita em `Users_Client`; nenhuma leitura mais larga do que as políticas existentes.
- Não feito: « date d'entrée prévue » (sem campo na base), indicador do dossier ao reabrir o EDL.
- ⚠️ Bug corrigido: apagar um EDL individual só retira o preneur do collectif se **nenhum outro privatif** do mesmo
  collectif o referenciar; adicionar um locataire já preneur não duplica a linha.

## 2. « Dernier état connu » por pièce (F4)

```mermaid
sequenceDiagram
    participant UI as EDL (proprietaire)
    participant DS as EdlHistoriqueDatasource
    participant RPC as RPC edl_candidats_historique
    participant DB as Supabase (RLS proprietaire)

    UI->>DS: apply(targetEdl, immeuble, targets[pièces/chambre])
    DS->>RPC: candidatos do imóvel (metadados apenas)
    RPC-->>DS: edl_id, partie, datas, section_noms[], obs_*_ids[] (≤ 40)
    DS->>DS: edl_historique_logic: fonte POR pièce\n(finalisé ativo mais recente, sortie antes de entrée à mesma data)
    DS->>DB: copia lignes com estado + observações + fotos (recopiadas) → EDL alvo
    DS->>DB: INSERT etat_de_lieux_historique (statut = repris)
    UI-->>UI: selo « Dernier état connu — EDL du JJ/MM/AAAA »
    UI->>DS: « Inchangée » → statut inchange
    UI->>DS: « Réinitialiser (vierge) » → apaga o copiado no EDL alvo, statut vierge
```

- A cozinha pode vir de um EDL e a sala de outro. O EDL fonte **nunca** é modificado.
- A RPC **não devolve** nomes de locataire nem fotos; guarda: `Immeubles.owner_id = auth.uid()` (ou super admin).
- Observações copiadas são **re-etiquetadas como do proprietaire**; fotos recopiadas para o EDL alvo.
- Substitui o antigo diálogo « Copier les parties communes ? ». Os relevés (compteurs) continuam a ser copiados
  (`copyReleves`). No collectif de um avenant a reprise não corre.
- `source_edl_id` **sem FK**; um EDL arquivado (F11) fica congelado também em `etat_de_lieux_historique`
  (políticas `archive_gel_*`).
- Em aberto: copiar observações escritas por um locataire? réserves do locataire anterior? preferir a sortie?
  **Não verificado na UI** (exige sortie finalisé + novo locataire na mesma chambre).
