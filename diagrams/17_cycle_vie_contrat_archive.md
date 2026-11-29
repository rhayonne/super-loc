# Ciclo de vida do contrato até ao arquivo imutável (F11)

> Campanha E2E 11/2026. Migration `20261117000400_archive_contrat` — **aplicada só em LOCAL**.
> Code: [contrat_archives.dart](../frontend/lib/data/datasources/contrat_archives.dart),
> [contrat_archives_view.dart](../frontend/lib/presentation/archives/contrat_archives_view.dart).
> Teste: `backend/supabase/tests/archive_contrat.sql` (a criação do arquivo à finalização da sortie só é coberta por SQL).

## 1. Do contacto ao arquivo

```mermaid
flowchart TD
    A["Contact / candidature\n(Demandes_Contact, F2)"] --> B["EDL d'entrée\n(+ « dernier état connu » por pièce, F4)"]
    B --> C["Entrée finalisée\n(proprietaire) e aceite/assinada\n(locataire) → signature_audit"]
    C --> D["Bail assinado pelas 2 partes\n(bail_*_signature_url)"]
    D --> E["Trigger trg_generate_bail_echeances\n→ dépôt + loyers (Recettes)\n+ notificação echeances_creees"]
    C -.->|"locataire assinou"| COF["Proprietaire passa a ler o cofre\n(can_read_locataire_document, F1)"]
    E --> F["Contrato em vigor\n(quittances, relances, réserves na janela)"]
    F --> G["Résiliation (congé/préavis)\n+ EDL de SORTIE criado a partir da entrée\n(edl_entree_id)"]
    G --> H["Sortie FINALISÉ (proprietaire)\nUPDATE situation = 'finalise'"]
    H -->|"mesmo UPDATE (mesma transação)"| I["trg_create_contrat_archive\n→ INSERT Contrat_Archives\n(snapshot + documents)"]
    H --> J["Cofre: acesso do proprietaire termina\n(sortie finalisé liga à entrée)"]
    I --> K["EDL entrée/sortie CONGELADOS\n(trg_zz_guard_archived_edl + archive_gel_*)"]
    K --> L["Fecho: acceptation/assinatura do locataire\ne résiliation continuam possíveis\n(lista de colunas permitidas)"]
    I --> M["Leitura pelas 2 partes:\n« Contrats archivés » (locataire)\n« Archives » (proprietaire)"]
```

## 2. O que a archive contém e o que NÃO é copiado

```mermaid
flowchart LR
    S["Contrat_Archives"] --> SN["snapshot (JSON)\npartes, garants (nome/tipo),\nimóvel/chambre, loyer, dépôt,\nduração, datas, bail_avec_garant"]
    S --> DC["documents (JSON)\nids EDL entrée/sortie/collectifs,\nbail.signe,\nresolus_a_la_lecture"]
    DC -.-> V["vetuste_decompte · Recettes · acte de résiliation\n(resolvidos na LEITURA — não gelados,\nevoluem depois da sortie)"]
    S -.->|"PDF não é gravado:\nregenerado a pedido (« Archive — document figé »)\na partir de EDL congelados"| PDF["PDF idêntico ao arquivado"]
```

- **Bail individuel**: arquiva-se o **privatif**; o **collectif** (partes comuns) é partilhado com os co-locatários
  ainda sob contrato e **nunca é congelado**. **Bail location**: EDL `commune` da sortie, **uma arquivo por preneur**.
- Garants no snapshot: **só nome/tipo** (sem IBAN, rendimentos ou contactos).

## 3. Imutabilidade (quem pode mexer em quê)

```mermaid
flowchart TD
    OP["Qualquer UPDATE/DELETE/TRUNCATE\nem Contrat_Archives"] --> TR{"app.archive_maintenance = 'on'\nE current_user = 'postgres'?"}
    TR -->|não| X["❌ 42501 « Archive de contrat non modifiable »\n(inclui service_role e super admin,\nauth.uid() IS NULL NÃO passa)"]
    TR -->|sim| OK["✔ só via archive_maintenance_delete(id, raison)\nSQL direto como postgres, razão obrigatória\n(RGPD / erro de teste)"]
```

| Alvo | Regra após o arquivo |
|---|---|
| `Contrat_Archives` | imutável para todos; **sem FKs** (CASCADE/SET NULL bateria no trigger) |
| `etat_de_lieux` (entrée/sortie arquivados) | `DELETE` recusado; `UPDATE` só nas colunas de fecho: `locataire_accepte`, `date_finalisation`, `locataire_signed_at`, `locataire_signature_url`, `last_signature_request_at`, `preavis_mois`, `bail_conge_date`, `bail_fin_effective`, `bail_resilie_motif`, `bail_resilie_at` (+ `chambre_id`/`entreprise_id` → NULL por FK) |
| `etat_de_lieux_sections/releves/cles/preneurs/garants`, `lignes`, `observations`, `historique` | políticas `RESTRICTIVE` `archive_gel_insert/update/delete` (AND com todas as outras, **super admin incluído**) |
| `edl_additions_open` | devolve **false** → janela de réserves fechada |
| `vetuste_decompte`, `Recettes`, caution | **não** gelados |

## 4. Quem lê

- RLS `contrat_archives_parties_select`: `locataire_id = auth.uid() OR proprietaire_id = auth.uid()`.
  **Nem entreprise nem super admin** (acesso de suporte = questão de produto em aberto).
- O proprietaire **não** vê documentos do cofre (F1 termina com o contrato) — só o arquivo do contrato.
- Questões em aberto: arquivar à finalização da sortie (como feito) ou após a résiliation; destino do arquivo ao
  apagar imóvel/conta; cachet no PDF impresso; snapshot dos preneurs de um bail location.
