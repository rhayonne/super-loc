# Relatório da aplicação HabitaFrance — 29/11/2026

## 1. O que é
Plataforma Flutter (web + mobile) para **alugar quartos individuais e imóveis em colocation** no mercado francófono. Três perfis: **locataire**, **proprietaire**, **super admin**. Backend Supabase (Postgres 17, GoTrue, PostgREST, Storage, Realtime, 10 edge functions).

## 2. Números
| Item | Valor |
|---|---|
| Versão | 1.13.1+28 (branch `fix/e2e-colocation-2026-11`, 19 commits à frente de `main`, **sem push**) |
| Código Dart | 328 arquivos, ~111 mil linhas |
| Testes Dart | 140 arquivos · **1 634 passam, 7 ignorados, 0 falhas** · `analyze` limpo |
| Testes SQL | 17 arquivos (cofre, candidatura, arquivo, histórico, relances… passando) |
| Banco | 54 tabelas no `public`, **RLS ativo em 54/54**, 243 políticas, 120 funções `SECURITY DEFINER`, 149 migrations |
| Plano E2E | 46 de 56 itens `done` (resto: 6 `doing`, 4 `todo` congelados) |
| Build web release | OK em 61 s, com as 9 fontes e o pdf.js **locais** (sem Google/CDN) |

## 3. Usabilidade medida (teste cronometrado de hoje, agente automatizado, 862 px)
Relatório completo: `docs/tests/usabilite-chrono-2026-11-29.md`.

| Parcours | Tempo | Ações | Resultado |
|---|---|---|---|
| **A** — publicar um bem + chambre até aparecer no acueil público | **2 min 36 s** | ~48 | 0 erro |
| **B** — locação até o bail assinado pelas duas partes | **5 min 21 s** | ~79 (≈ 41 telas/diálogos) | 13 échéances (dépôt + 12 loyers) geradas |

Notas de facilidade: **A 4,0 · B 4,0**. Evolução em relação ao LOG: proprietaire 3,2 → 4,0 → 4,0; locataire ≈ 3,5 → 4,0. Os tempos incluem esperas fixas de 2–4 s do agente: valem como medida **relativa**, não como tempo humano. **Sem comparação com o mercado** (nenhuma fonte consultada).

Fricções, por ganho estimado: (1) assinatura do bail bloqueada sem endereço — **corrigida hoje**; (2) autocomplete BAN perdia o número — **corrigida hoje**; (3) EDL finalizado com 117 linhas sem estado — **à decidir** (ação « Tout marquer Bon état »); (4) confirmações redundantes (« Accepter et signer » ×2; bail com 3 cliques por parte); (5) inventário da chambre ausente do anúncio e dépôt/1º loyer vencendo antes do início do bail, sem prorata — **decisões de produto**.

## 4. Feito nesta sessão
- **Jurídico** (`docs/legal/ANALYSE_JURIDIQUE_2026-11.md`): lei lida no Légifrance (arts. 21, 22, 22-1, 22-2, 8-1; décret 2016-382). Corrigido no bail: clause résolutoire « deux mois » → **« six semaines »** (fonte secundária, confirmar art. 24), « huissier » → **commissaire de justice**, dépôt **sem juros e majoração de 10 %**. Abertos: acte de caution em colocation (art. 8-1 VI, risco de nulidade), cláusula de solidariedade do bail único, aviso GLI/garantia (art. 22-1), RIB e attestation d'assurance fora da candidatura. **Não é aconselhamento jurídico; W2-4/W2-5 continuam exigindo jurista.**
- **Postgres puro** (`docs/infra/POSTGRES_PUR_VS_SUPABASE.md`): **não migrar**. Reescreveria 396 chamadas `.from(`, 243 RLS e 10 edge functions para ganhar < 1 GB.
- **RAM**: `scripts/supabase_light.sh` (sem studio/pg_meta/imgproxy) → contêineres 1 544 → ~850 MiB (hoje 1 153 MiB, com 2 gestes de teste vivos). **Docker Desktop custa ~4,3 GB no host** — é o verdadeiro alvo.
- **DossierFacile (F7)** (`docs/infra/DOSSIERFACILE.md`): tipo `dossierfacile_pdf`, cartão « Importer mon DossierFacile » em Mon dossier, migration `20261129000100` (só LOCAL), testes verdes. **Seletor de PDF pendente** (`file_selector` precisa da sua autorização). Integração oficial **Connect** depende de charte + PAS + credenciais.
- **Docker**: 3 imagens inúteis removidas.
- **Correções (qa-correcteur)**: botão « Compléter mon adresse » no bail; busca BAN exige número **e** rua.
- **Agentes novos**: `qa-correcteur`, `qa-usabilite-chrono`. **Vigia** a cada 30 min (cron de sessão, expira em 30 dias; sem API de saldo, só retoma após limite).

## 5. Riscos e pendências
| Tema | Situação |
|---|---|
| Publicação | 16 migrations (15 E2E + `20261129000100`) e a edge function `send-quittance` **só em LOCAL**; Coolify/cloud pendentes, com seu aval |
| Dados de teste | Imóvel 20 / EDL 85-86 / Recettes 922-934 / Demande 39 / Doc 204 etc. na base local (EDL finalizado só se apaga como `postgres`). O job `pg_cron` das relances vai gerar notificações às 07 h Paris |
| Sem commit | 27 arquivos modificados + 21 novos, **nada commitado** nesta sessão |
| Edge runtime | Aviso conhecido no boot: `recovery.html` recusado pelo Kong (corrida de inicialização) |
| `send-quittance` | Falta o **acordo expresso do locatário** para envio digital (art. 21) |
| Privacidade (F1) | Depois da assinatura do EDL de entrada, o bailleur lê o cofre **inteiro** (inclui o PDF DossierFacile); texto da UI ajustado a isso |

## 6. Decisões que dependem de você
1. Apagar `mongodb` + `mongo-data` + imagem `mongo` + 6 volumes anônimos órfãos (não são do projeto)?
2. Docker Desktop: limitar a VM a 2 GB, ou migrar para Docker nativo (ganha ~3,4 GB; exige `sudo` e recriar a base local)?
3. Autorizar `file_selector` (pacote oficial flutter.dev) para ativar o upload do PDF do DossierFacile?
4. Produto: prorata, inventário da chambre no anúncio, ação « Bon état » em massa, pedir o endereço mais cedo.
5. Jurista: art. 2297 do Code civil e décret 2015-1437 (texto oficial), Visale como « autre forme de garantie ».
6. Commitar tudo na branch (sem push)?
