# Diagramas — HabitaFrance

Documentação visual (MermaidJS) de como o sistema funciona. Renderiza no GitHub e em
qualquer visualizador compatível com Mermaid.

| # | Arquivo | Conteúdo |
|---|---|---|
| 01 | [01_casos_de_uso.md](01_casos_de_uso.md) | Casos de uso por ator (Visiteur, Locataire, Propriétaire, Super Admin) — menus `AppNavSidebar`, bail/garants/finances, admin EDL/Communication/Maintenance |
| 02 | [02_modelo_de_dados.md](02_modelo_de_dados.md) | ERD completo (todas as tabelas, relações e notas de implementação) — **inclui as tabelas da campanha E2E 11/2026** (cofre, candidature, arquivo, histórico, réglages) |
| 03 | [03_arquitetura.md](03_arquitetura.md) | Camadas, datasources, Supabase, edge functions, responsividade |
| 04 | [04_navegacao.md](04_navegacao.md) | Rotas, dashboards (proprietaire · super admin · locataire), auth, demande contact |
| 05 | [05_componentes_ui.md](05_componentes_ui.md) | Hierarquia de widgets, padrões responsivos, campos padronizados |
| 06 | [06_etat_des_lieux.md](06_etat_des_lieux.md) | Ciclo de vida do EDL (criar → finaliser → assinar), observations, vision générale, **aba Vétusté** |
| 07 | [07_convite_e_edge_functions.md](07_convite_e_edge_functions.md) | Convite de locataire, edge functions, RPCs |
| 08 | [08_gestion_inventaire.md](08_gestion_inventaire.md) | Gestion Immobilière, Pièces, Inventaire (**+ champs vétusté**), cadastro immeuble (draft, électroménager, charges), Agenda Visites |
| 09 | [09_immeuble_vers_bail.md](09_immeuble_vers_bail.md) | Caminho completo Immeuble → Bail : pré-requisitos, Configuration du bail (avenant/caution/garant), assinaturas `bail_*` das 2 partes, échéances geradas, impressão |
| 10 | [10_parcours_location.md](10_parcours_location.md) | **Fluxo de locação detalhado** : criação immeuble→chambres (draft), fases EDL→bail→échéances, résiliation/sortie/avenant, casos de uso, sequência, estados |
| 11 | [11_vetuste.md](11_vetuste.md) | **Vétusté** : barème, détection entrée→sortie, décompte de réparations locatives, PDF, à recevoir (Finances) |
| 12 | [12_finances_recettes.md](12_finances_recettes.md) | **Finances** : factures (TVA) + recettes (loyer/caution/vétusté), ciclo de vida do à recevoir, RLS locataire |
| 13 | [13_notifications.md](13_notifications.md) | **Notifications & badges** : eventos, RPC `notify_edl_*`, Realtime, pastilhas de menu |
| 14 | [14_signatures.md](14_signatures.md) | **Signatures** : flux proprio/locataire, materializeForEdl, `signature_audit`, stockage privé (`doc:`/PrivateImage) |
| 15 | [15_communication.md](15_communication.md) | **Communication** (super admin) : diffusion `admin_broadcast_notification`, audiences, média Markdown/YouTube |
| 16 | [16_coffre_candidature.md](16_coffre_candidature.md) | **Cofre de documents (F1) + Candidature com dossier (F2)** : quem lê o quê, anti-colheita (`signature_audit`), consentimento por documento, ciclo de vida do acesso |
| 17 | [17_cycle_vie_contrat_archive.md](17_cycle_vie_contrat_archive.md) | **Ciclo de vida do contrato até ao arquivo imutável (F11)** : contacto → EDL → bail → échéances → sortie → `Contrat_Archives`, gel dos EDL, imutabilidade |
| 18 | [18_relances_automatiques.md](18_relances_automatiques.md) | **Pagamentos, quittances e relances automáticas** : pagamento parcial (`montant_recu`), quittance/reçu, job pg_cron `process_echeances_relances`, `Proprietaire_Settings` |
| 19 | [19_edl_prefill_historique.md](19_edl_prefill_historique.md) | **EDL pré-rempli (F3) + histórico por pièce (F4)** : candidatos, morada via RPC, « dernier état connu », `etat_de_lieux_historique` |

> Especificação da API (objetos + endpoints Supabase): [`../docs/openapi.yaml`](../docs/openapi.yaml).

> **Estado de aplicação (11/2026):** os diagramas 16–19 e as partes novas de 02/06/07/09/10/12/13 descrevem
> migrations `20261116*`/`20261117*` **aplicadas só na base LOCAL**; Coolify e cloud ainda **não** as têm
> (ordem e pré-requisitos em [`../docs/infra/DEV_LOCAL.md`](../docs/infra/DEV_LOCAL.md) § « Migrations E2E 11/2026 »).
