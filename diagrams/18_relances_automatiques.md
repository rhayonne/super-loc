# Pagamentos, quittances e relances automáticas

> Campanha E2E 11/2026. Migrations `20261116050000_recettes_paiement_detail`,
> `20261116060000_notify_quittance_disponible` e `20261116070000_relances_automatiques` —
> **aplicadas só em LOCAL**. Testes SQL: `recettes_paiement.sql`, `notify_quittance.sql`, `relances_auto.sql`.
> Code: [recettes.dart](../frontend/lib/data/datasources/recettes.dart),
> [proprietaire_settings.dart](../frontend/lib/data/datasources/proprietaire_settings.dart),
> [relances_auto_section.dart](../frontend/lib/presentation/widgets/relances_auto_section.dart),
> [quittance_model.dart](../frontend/lib/presentation/finances/quittance_model.dart).

## 1. Estado de uma échéance (sem `partiel`)

```mermaid
stateDiagram-v2
    [*] --> a_recevoir : trigger do bail (dépôt + loyers)
    a_recevoir --> a_recevoir : « Reçu le · mode · montant » PARCIAL\n(montant_recu < montant)
    a_recevoir --> recu : recebido por inteiro\n(montant_recu ≥ montant − 0,01)
    a_recevoir --> en_retard : job (vencida e não paga)
    en_retard --> en_retard : relança a cada 7 dias
    en_retard --> recu : recebido por inteiro
    recu --> a_recevoir : « Annuler paiement »
```

- **Não existe statut `partiel`**: um acompte deixa o `statut` e preenche `montant_recu`; `solde = montant − montant_recu`.
  A UI mostra « Partiel » / « reçu X · reste Y » (`Recette.isPartiel`/`solde`, igual para proprietaire e locataire).
- CHECK `recettes_recu_solde_check`: linha `recu` com `montant_recu` < `montant` é recusada.
- `mode_paiement` ∈ virement, cheque, especes, wero, paypal, carte, prelevement, titre_service, autre.

## 2. Quittance / reçu

```mermaid
flowchart LR
    R["Recettes (sens = recevoir)"] --> K{"quittanceKindOf"}
    K -->|"loyer soldado"| Q["Quittance (art. 21 lei 1989)"]
    K -->|"dépôt"| D["Reçu do dépôt"]
    K -->|"pagamento parcial"| P["Reçu parcial"]
    Q & D & P --> PDF["quittance_pdf_builder (PDF)\nbotão « Quittance »/« Reçu »\n(proprietaire e « Mes Finances »)"]
    PDF -.->|"« Prévenir le locataire » (menu ⋮, anti-duplicado)"| RPC["RPC notify_quittance_disponible(recette_id)"]
    RPC --> N[("Notifications\nquittance_disponible\nrecette_id, destinatário derivado da linha")]
```

**E-mail complementar** (acrescentado a 17/11, em curso): o front chama também a edge function `send-quittance`
(`verify_jwt:false` com validação manual do JWT; só o proprietaire da linha; destinatário derivado da linha;
**sem montante nem IBAN**; **1 envio / 24 h** por (linha, tipo `quittance`/`recu`/`depot`) via
`claim_quittance_email` / `release_quittance_email`, só `service_role`, tabela `Recettes_Email_Quittance`
sem política RLS). Falha de e-mail nunca falha a notificação (best-effort). O clique na notificação leva a **Finances**.

## 3. Relances automáticas (job diário)

```mermaid
flowchart TD
    CRON["pg_cron echeances-relances-auto\n0 5,6 * * * UTC → só corre às 7 h em Paris"] --> FN["process_echeances_relances()\nEXECUTE só service_role"]
    FN --> SEL["Recettes sens=recevoir, statut ∈ {a_recevoir,en_retard}\nsolde > 0, EDL ativo, vencimento ≤ hoje+3\nproprietaire com relances_auto ≠ false"]
    SEL --> C1{"vencimento?"}
    C1 -->|"hoje … hoje+3, a_recevoir,\nrappel_envoye_at nulo"| R1["echeance_rappel (1 vez)\n→ locataire / preneurs"]
    C1 -->|"vencido e a_recevoir"| R2["statut → en_retard + derniere_relance_at\necheance_en_retard → locataire\n+ aviso ao proprietaire"]
    C1 -->|"já en_retard e\nderniere_relance_at ≥ 7 dias"| R3["relança → echeance_en_retard\n(« Rappel : échéance en retard »)"]
    R1 & R2 & R3 --> N[("Notifications (recette_id)\nnunca 2 não lidas iguais")]
    SET["Proprietaire_Settings.relances_auto\n(Mon Profil → Relances automatiques)"] -.->|"false = o job ignora tudo"| SEL
```

- **Sem e-mail** de relance (só in-app + Realtime).
- **pg_cron obrigatório**: a migration só agenda o job se a extensão existir (senão só um `NOTICE`). Em Coolify/cloud
  verificar `select 1 from pg_extension where extname='pg_cron'` **antes** de aplicar; reaplicar a migration depois de
  ativar a extensão. Suspender em local: `select cron.unschedule('echeances-relances-auto')`.
- Clique nas notificações: `echeance_rappel`/`echeance_en_retard`/`quittance_disponible`/`echeances_creees` → **Finances**
  (`bailNotifTarget`).
