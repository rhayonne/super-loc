# Notifications, badges & Realtime

> Notificações in-app para **proprietaire e locataire** (tabela `Notifications`,
> `recipient_id` = destinatário efetivo). Code :
> [notifications.dart](../frontend/lib/data/datasources/notifications.dart),
> [realtime_service.dart](../frontend/lib/data/cache/realtime_service.dart),
> [app_sidebar.dart](../frontend/lib/presentation/nav/app_sidebar.dart).

## Eventos

```mermaid
graph LR
    subgraph "→ Proprietaire"
        E1["edl_accepte\n(locataire aceita/assina)"]
        E2["edl_addition\n(locataire ajoute une addition)"]
    end
    subgraph "→ Locataire"
        E3["edl_a_signer\n(proprietaire finalise)"]
        E4["vetuste_a_recevoir\n(décompte → à recevoir)"]
        E5["bail_garant_requis\n(garant manquant)"]
    end
    subgraph "→ Audience (super admin)"
        E6["admin_message\n(diffusion)"]
    end
    subgraph "→ 2 partes do bail / financeiro (E2E 11/2026)"
        E7["bail_a_signer · bail_signe\n(assinaturas do bail)"]
        E8["echeances_creees\n(trigger do bail)"]
        E9["quittance_disponible\n(« Prévenir le locataire »)"]
        E10["echeance_rappel · echeance_en_retard\n(job pg_cron de relances)"]
        E11["nouvelle_demande\n(nome + extrato + nº de documentos)"]
    end

    E1 & E2 --> RPCp["RPC notify_edl_proprietaire\n(SECURITY DEFINER, recipient dérivé de l'EDL)"]
    E3 & E4 & E5 --> RPCl["RPC notify_edl_locataire"]
    E6 --> RPCa["RPC admin_broadcast_notification"]
    E7 --> RPCp
    E7 --> RPCl
    E8 --> RPCe["notify_bail_echeances_creees\n(interne, chamada pelo core)"]
    E9 --> RPCq["RPC notify_quittance_disponible"]
    E10 --> RPCr["process_echeances_relances\n(service_role / cron)"]
    E11 --> RPCn["RPC notify_nouvelle_demande"]
    RPCp & RPCl & RPCa & RPCe & RPCq & RPCr & RPCn --> N[("Notifications\nrecipient_id, type, title, body,\netat_de_lieux_id?, demande_id?, recette_id?,\nmedia_*?, is_read")]
```

- **INSERT só via funções** `SECURITY DEFINER` (o `recipient_id` é derivado do EDL / da audiência / da linha,
  não falsificável). RLS de SELECT/UPDATE/DELETE **só** por `recipient_id = auth.uid()` — **sem exceção
  para super admin** (as policies legacy por `proprietaire_id`/`is_super_admin()` foram apagadas em
  `20261116000100`; `listByOwner` = alias de `listForRecipient`).
- **Clic → destino** (`bailNotifTarget`): `echeances_creees`/`quittance_disponible`/`echeance_rappel`/`echeance_en_retard`
  → Finances ; `bail_a_signer`/`bail_signe`/`edl_addition` → États des lieux ; `nouvelle_demande` → discussão
  (`demande_id`). `NotificationsPanel` (3 perfis) tem « Voir les notifications lues ».
- Eventos do proprietaire (`edl_accepte`, `edl_addition`) também disparam **e-mail** via edge
  function `notify-edl` (eventos `accepte`, `addition`, `a_signer`, `bail_a_signer`, `bail_signe`) ;
  `vetuste_a_recevoir`, `nouvelle_demande`, `echeances_creees`, `quittance_disponible` e as relances são
  **só in-app/realtime**; `quittance_disponible` tem ainda um e-mail complementar (edge `send-quittance`, anti-spam 24 h); **não há e-mail de relance**.

## Badges de menu + Realtime

```mermaid
sequenceDiagram
    participant DB as Supabase Realtime
    participant RT as RealtimeService (singleton)
    participant ST as State (RealtimeRefreshMixin)
    participant UI as SidebarX (badgedSidebarItem)

    DB-->>RT: change sur Notifications / Demandes_Contact
    RT->>RT: invalide le cache + incrémente revision (ValueNotifier)
    RT-->>ST: onRealtimeChange() (watchedEntities)
    ST->>ST: _refresh() (recharge + recalcule compteurs)
    ST-->>UI: badge mis à jour (count non lus)
```

- **Publicação realtime reduzida** a 3 tabelas leves : `Notifications` + `Demandes_Contact` + `Messages`. As tabelas novas (cofre, candidature, arquivo, histórico, réglages) **não** são publicadas.
  As demais entidades dependem de cache + recarregamento em ação/navegação.
- **Badges** (`badgedSidebarItem`) :
  - Proprietaire → **Interactions** = notifs não lidas + demandes não estabelecidas.
  - Locataire → **État des lieux** = EDL finalizados não assinados ; **Messages/Interactions** = notifs não lidas.
- O badge **só some quando o item é tratado** (assinar / ler / contato estabelecido).
- UI : aba **Notifications** na `InteractionsPage` (proprietaire) + « Notifications récentes »
  na `VueGeneralePage` ; menu **Interactions/Messages** do locataire (`NotificationCard`).
