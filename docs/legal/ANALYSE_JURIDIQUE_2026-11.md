# Análise jurídica dos documentos gerados (bail, acte de caution, EDL, quittance, cofre)

> Data: 29/11/2026 · Escopo: PDF do bail, acte de caution, EDL, quittance/reçu, cofre de documentos (F1/F2).
> **Isto NÃO é aconselhamento jurídico.** É uma conferência técnica entre o que o código emite e os textos de lei que consegui ler. W2-4 e W2-5 continuam exigindo a validação de um jurista (avocat / notaire / ADIL).

## 0. Como ler este relatório — nível de confiança

| Selo | Significado |
|---|---|
| ✅ **LIDO** | Texto lido em fonte oficial (Légifrance, "en vigueur au 29/11/2026") nesta sessão |
| 🟡 **SECUNDÁRIO** | Lido apenas em fonte não oficial (ANIL, service-public) — confirmar no Légifrance |
| ❓ **NÃO CONFIRMADO** | Não consegui ler; conhecimento geral, **não** usar sem checar |

Fontes lidas: art. 21, 22, 22-1, 22-2, 8-1 da loi 89-462 (Légifrance), décret 2016-382 (Légifrance, arts. 1-6), service-public F31270 / F33671 / F31697, ANIL (contrat type).
**Não lidos** (bloqueio 403 ou fora do orçamento de leitura): décret 2015-587 (anexos 1 e 2), décret 2015-1437 (lista de documentos), Code civil art. 2297, arts. 3, 3-3, 15, 24, 25-6 da loi 89-462, décret 87-712, décret 2015-981 (mobiliário).

---

## 1. Quadro de lacunas

### 1.1 Corrigido agora (mudança de texto inequívoca)

| # | Documento | Antes | Depois | Base |
|---|---|---|---|---|
| C1 | Bail art. 6.3 *Clause résolutoire* | « deux (2) mois après un commandement » | « six (6) semaines après un commandement » | 🟡 ANIL (loi du 27/07/2023). **Ler art. 24 no Légifrance antes de publicar** |
| C2 | Bail art. 6.1 *Congé du locataire* | « signification d'huissier » | « acte de commissaire de justice » | ✅ vocabulário atual (décret 2016-382 / service-public usam « commissaire de justice ») |

### 1.2 A corrigir — prioridade ALTA

| # | Documento | Problema | Base | Correção proposta |
|---|---|---|---|---|
| A1 | **Acte de caution — colocation** | O acte não identifica o colocatário nem diz que a extinção da solidariedade dele encerra o compromisso do garant | ✅ art. 8-1 VI: o acte « identifie nécessairement, sous peine de nullité, le colocataire pour lequel l'extinction de la solidarité met fin à l'engagement de la caution » | Passar `typeBail`/`isColocation` a `ActeCautionData` e imprimir a cláusula. **Risco de nulidade do cautionnement** |
| A2 | **Bail location (bail único) — solidariedade** | Art. 7.1 só trata do bail individual. Para o bail único (location), não há cláusula de solidariedade nem de seu fim | ✅ art. 8-1 VI: a solidariedade termina na *date d'effet du congé* se um novo colocatário consta do bail; senão, no máx. **6 meses depois da date d'effet du congé** (não depois da saída física) | Redigir art. 7.1 para o bail único: solidariedade (se desejada) + regra do art. 8-1 VI. 🟡 ANIL: a solidariedade é facultativa no contrato |
| A3 | **Garant × assurance do bailleur** | O app nunca avisa que o cautionnement é nulo se o bailleur tem seguro/garantia | ✅ art. 22-1: « Le cautionnement ne peut pas être demandé, à peine de nullité, par un bailleur qui a souscrit une assurance, ou toute autre forme de garantie... sauf en cas de logement loué à un étudiant ou un apprenti » | Aviso na ficha do garant e na geração do acte (checkbox « Je n'ai pas souscrit de GLI/garantie »). ❓ Visale conta como « autre forme de garantie »? — perguntar ao jurista |
| A4 | **Cofre: RIB e pedido de documentos** | O cofre lista `rib` e `attestation_assurance` entre os documentos « do dossier » e a candidatura (F2) pode partilhá-los | ✅ art. 22-2: lista **limitativa** fixada por décret (2015-1437, alterado pelo 2019-1019) + multa até 3 000 € (pessoa física) / 15 000 € (pessoa jurídica). 🟡 ANIL (« à jour au 6 avril 2020 »): o **RIB e o relevé de compte NÃO estão na lista**; a **attestation d'assurance** só aparece para a **caution** (anexo 2, domicílio), não para o candidato. A lista vale « en préalable à la signature du bail ». ❓ texto oficial do décret e vigência em 2026 **não lidos** | **Tirar `rib` e `attestation_assurance` do locataire da candidatura (F2)** (mantê-los no cofre como armazenamento do próprio locatário, apenas oferecidos *após* a assinatura). Garant: `attestation d'assurance` ok como justificatif de domicile |

### 1.3 A corrigir — prioridade MÉDIA

| # | Documento | Problema | Base |
|---|---|---|---|
| M1 | Bail art. 9.1 (anexos) | Lista DPE, EDL, inventário, acte de cautionnement. Faltam ao menos: **attestation d'assurance habitation**, **extrait du règlement de copropriété** (imóvel coletivo), **grille de vétusté** (se houver), **ERP** e zona de ruído citados como parte do dossier de diagnostic | 🟡 ANIL (lista de anexos). Sanção por anexo ausente e art. 3-3: ❓ **não confirmados** |
| M2 | Bail — *notice d'information* | O texto diz que a notice « é remetida »; é anexo obrigatório (arrêté de 29/05/2015) | 🟡 ANIL. Não há como o app **anexá-la** hoje: oferecer o PDF oficial para download/anexo |
| M3 | Bail art. 4.4 (dépôt) | Frase de restituição correta (1 mês se EDL conforme / 2 meses senão, a partir da remise des clés). Faltam: sem juros; **majoração de 10 % do loyer por mês de atraso**; proibição de dépôt se loyer pago antecipadamente por mais de 2 meses | ✅ art. 22 (lido) — acrescentar as 3 frases |
| M4 | Bail art. 3 (duração) | Art. « 10 » fixa 3 anos para o nu. Bailleur **pessoa jurídica** (SCI) → 6 anos | 🟡 ANIL (« 3 ou 6 ans selon la qualité du bailleur »). Hoje o app não pergunta a natureza do bailleur |
| M5 | Bail — mention de performance énergétique | Imprime a classe DPE. Faltam: *rappel* da escala de decência (F desde 1/1/2025, E em 2028, D em 2034 na metrópole), **dépenses énergétiques estimadas** (desde 1/1/2022), **interdição de révision do loyer em F/G** (baux depois de 24/08/2022), **identifiant fiscal** (desde 1/1/2024), **último aluguel pago** pelo locatário anterior | 🟡 ANIL (todos). ❓ décret 2015-587 não lido |
| M6 | Bail individual × contrat type | O contrat type (décret 2015-587) **não cobre** colocation com contratos individuais — o modelo é livre aí | 🟡 ANIL. Consequência: para o bail individuel o app usa um modelo próprio; vale ser revisto por jurista |
| M7 | Acte de caution — mention manuscrite | O app propõe a fórmula « Je me porte caution… dans la limite de la somme de… pour la durée de… ». O art. 22-1 remete ao **art. 2297 do Code civil** | ✅ art. 22-1 remete ao 2297. ❓ **art. 2297 não lido na fonte** (a URL Légifrance consultada era o art. 2301; um resumo indireto diz « la caution personne physique appose elle-même la mention », montante « en toutes lettres et en chiffres », « à peine de nullité », sem dizer « manuscrite » nem tratar de assinatura eletrônica — **não confirmado**): as fontes de busca divergem sobre se a mention ainda deve ser *manuscrita* ou apenas escrita pelo próprio garant. A fórmula atual é **mais ampla** que o necessário (prudente), mas confirmar o texto |
| M8 | Acte de caution — cláusula de resiliação | O art. 22-1 trata do cautionnement de **duração indeterminada** (a caution pode resilir, efeito no *terme du contrat*) e exige reproduzir um alinéa. O acte usa duração **determinada**, então o risco é baixo; se o bailleur editar para « indéterminada », falta o texto | ✅ art. 22-1 (lido); reprodução exata do alinéa: ❓ confirmar |

### 1.4 Conforme (nada a mudar)

| Item | Base |
|---|---|
| **Remise d'un exemplaire du bail à la caution** — presente no acte (« Remise d'un exemplaire du bail ») | ✅ art. 22-1 (« Le bailleur remet à la caution un exemplaire du contrat de location ») |
| **Loyer e condições de révision** reproduzidos no acte | ✅ art. 22-1 |
| **Quittance gratuita, com detalhe loyer × charges; recibo (e não quittance) em pagamento parcial; envio digital só com acordo do locatário** — o app gera « quittance » (soldado) e « reçu » (parcial/dépôt) e distingue loyer/charges quando conhece a ventilação | ✅ art. 21. Verificar: o envio por e-mail (`send-quittance`) exige o **acordo expresso** do locatário (« Avec l'accord exprès du locataire... transmission dématérialisée ») — **hoje não há aceite registrado** |
| **Dépôt de garantie 1 mês (nu) / 2 meses (meublé)** em `depotMaxMois` | ✅ art. 22 para 1 mês; 🟡 ANIL para 2 meses (meublé, art. 25-6 não lido) |
| **EDL — mentions** (tipo, data, localização, partes, domicílio do bailleur, compteurs, clés, descrição por pièce, assinatura; na sortie: novo endereço, data do EDL de entrada, evoluções) | ✅ décret 2016-382 art. 2. O app tem os campos; conferir se a **nova adresse** da sortie é impressa |
| **EDL — exemplar entregue a cada parte, formato comparável entrada/saída, papel ou eletrônico** | ✅ décret 2016-382 art. 3 |
| **Vétusté**: grille convencional e dedução proibida por vétusté | ✅ décret 2016-382 art. 4 (as partes « peuvent convenir » de uma grille de accord collectif). ⚠️ O art. 8.4 do bail diz que a grille é anexada: **não** afirmar « valeur contractuelle » — só o que o décret diz |
| **Congé do locatário** (3 meses nu / 1 mês meublé; 1 mês em zona tendue) e **do bailleur** (6 meses nu / 3 meses meublé) | ❓ art. 15 **não lido** nesta sessão; os números coincidem com o conhecimento geral, **confirmar** |

---

## 2. O que o EDL deve passar a verificar (pequenas melhorias)

1. **Complemento do EDL de entrada**: o locatário tem **10 dias** para pedir correção; para aquecimento, até o **1º mês da période de chauffe** (🟡 service-public F31270). O app tem a janela de « réserves » configurável (0/7/15/30/60/90 dias): **a opção padrão deveria ser 10 dias**, e a UI deve citar o prazo legal.
2. **Recusa de uma parte**: se alguém recusa o EDL contradictoire, recorre-se a um *commissaire de justice* (constat locatif, aviso com ≥ 7 dias) e o custo é dividido ao meio (🟡 service-public). O app não explica isso ao proprietário que não consegue o EDL.
3. **Custo**: com profissional, o locatário paga no máximo metade e até **3,03 €/m²** (🟡 service-public, valor 2026). Não é um campo do app; nada a fazer, apenas documentar.
4. **Na sortie**: as diferenças por vétusté **não** podem gerar retenção (✅ service-public e décret art. 4). O módulo Vétusté já aplica o barème; confirmar que o décompte mostra a parte « vétusté » **separada** da parte imputável.

## 3. Pontos que dependem do jurista (W2-4 / W2-5 continuam abertos)

1. Texto do art. 2297 do Code civil e forma da mention (manuscrita vs. escrita pelo garant).
2. Texto oficial e vigência em 2026 do décret 2015-1437 (a conclusão sobre RIB e attestation d'assurance vem da ANIL de 2020).
3. Visale é « autre forme de garantie » para o art. 22-1?
4. Sanção por anexo ausente (art. 3-3) e obrigações do bail meublé (arts. 25-3 a 25-11, décret 2015-981, mobiliário mínimo).
5. Modelo próprio do bail individuel (fora do contrat type).
6. Art. 24: prazos exatos da clause résolutoire para dépôt de garantie, loyer e assurance (C1 acima) e aplicação no tempo (🟡 ANIL cita aplicação a contratos conclus/renouvelés a partir de 1/10/2026 — **não verificado**).

> Atenção: a ANIL menciona um « décret n° 2026-596 de 06/07/2026 » e um arrêté de 09/10/2026 (telefone das partes, conteúdo da clause résolutoire). **Não foram verificados** em fonte oficial. Se existirem, impactam o modelo de bail.

## 4. Próximos passos de código (por ordem)

1. A1 + A2 — dados de colocation no acte de caution e art. 7.1 do bail único (+ testes).
2. A3 — aviso GLI/garantia no fluxo do garant.
3. M3, M1, M5 — frases adicionais no bail (baratas, só texto; testes de string).
4. Registrar o **acordo do locatário** para quittance por e-mail (art. 21) antes de `send-quittance` enviar.
5. A4 — depende da leitura do décret 2015-1437.
