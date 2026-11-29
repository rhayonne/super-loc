# Arquitetura do front — proposta (29/11/2026)

## Diagnóstico (medido no código)
| Fato | Valor |
|---|---|
| Rotas nomeadas | **8** (`/`, `/profile`, `/proprietaire`, `/reset-password`…) + `onGenerateRoute` só para `/chambre` |
| Pacote de roteamento / estado | **nenhum** |
| Navegação interna | por **estado** (`_Section` em `proprietaire_profil.dart`); só **3** `Navigator.push` no app inteiro |
| UI chamando `*Datasource` direto | **74 de 180** arquivos |
| «Páginas deus» | `etat_de_lieux_page.dart` **13 495 linhas**, `locataire_profil.dart` 4 371, `agenda_page.dart` 2 108 |
Consequência: a URL não muda ao navegar (recarregar perde o lugar, não dá para compartilhar nem abrir uma tela por link). O e-mail de EDL/bail já sofre disso: o link aponta para a raiz (CLAUDE.md, «sem deep-link para Finances»).

## Proposta (3 decisões)
1. **Uma rota por tela** com `go_router`: URL por tela (`/proprietaire/immeubles/42`, `/locataire/finances`), botão voltar, recarregar mantém o lugar, links nos e-mails. `ShellRoute` mantém a barra lateral (convenção «fiche no frame lateral»). `redirect` centraliza as guardas (login, papel, conta inativa, `needs_completion`, recovery `?recovery=1`).
2. **Chamadas à API por funcionalidade, não por página.** Cada feature tem um *repository* (interface + implementação); a página fala com um *controller*, que fala com o repository; a UI **nunca** chama o datasource. Os endpoints continuam orientados a **recursos** e compartilhados (Immeubles é usado em 5 telas). «Um endpoint por tela» gera duplicação.
3. **Pastas por feature** (feature-first): `features/<feature>/{data,domain,presentation}`: auth, annonces, immeubles, chambres, edl, bail, finances, messagerie, agenda, documents, admin, profil. Quebrar as páginas deus por rota (cada aba/seção vira arquivo e rota).

## Por que isso casa com a migração de backend
O *repository* esconde se os dados vêm de PostgREST ou do Spring: na E6 só a implementação muda, e os testes usam *fakes* (TDD, como no backend).

## Ordem recomendada (sem big-bang)
| Passo | Quando | Risco |
|---|---|---|
| F1 `go_router`: tabela de rotas espelhando os `_Section`, páginas intactas | já, independente do backend | baixo; ganho imediato |
| F2 interfaces de repository + controllers, feature a feature | junto da **E6** | médio |
| F3 mover pastas (feature-first) e partir as páginas deus; mover `frontend/lib/` → `app/` | **depois do corte E11** | alto: um commit só de movimentação |

## Atenção (web)
Em GitHub Pages (`/super-loc/`) URLs por *path* dão 404 ao recarregar, a menos que haja `404.html` de fallback ou se use a estratégia por *hash*. No **VPS/Coolify** (nginx com `try_files`) o *path* funciona sem truque.
