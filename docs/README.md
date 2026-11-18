# docs/ — HabitaFrance

## Índice

| Documento | Conteúdo |
|---|---|
| [`PATTERNS.md`](PATTERNS.md) | **Guia de padrões do projeto** — fluxo por correção, banco/RLS, datasources, edge functions, UI, PDFs, RGPD, testes, armadilhas e checklist de revisão. **Ler antes de implementar algo novo.** |
| [`openapi.yaml`](openapi.yaml) | Especificação OpenAPI da superfície Supabase (seção abaixo) |
| [`infra/`](infra/) | Bases (local / Coolify / cloud), upgrade Flutter, auditoria de segurança, recursos web locais |
| [`modules/`](modules/MODULE_OVERVIEW.md) · [`manual/`](manual/index.html) | Documentação por módulo e manual do utilizador |
| [`tests/e2e-colocation-2026-11/`](tests/e2e-colocation-2026-11/) | Campanha E2E « colocation » (plano, log, relatório, briefing QA) |
| [`../diagrams/`](../diagrams/README.md) | Diagramas MermaidJS (fluxos, ERD, arquitetura) |

## `openapi.yaml`

Especificação OpenAPI 3.0 da superfície de API Supabase consumida pelo app
(`habitafrance`). Cobre **todos os objetos de dados** do código (tabelas + modelos Dart,
em `components/schemas`) e os endpoints de **PostgREST**, **RPC**, **Edge Functions**,
**Auth** e **Storage**.

### Como visualizar

- **Swagger Editor online**: cole o conteúdo em https://editor.swagger.io
- **Redocly CLI**:
  ```bash
  npx @redocly/cli preview-docs docs/openapi.yaml
  ```
- **VS Code**: extensão "OpenAPI (Swagger) Editor" → abrir `docs/openapi.yaml`
- **Gerar HTML estático**:
  ```bash
  npx @redocly/cli build-docs docs/openapi.yaml -o docs/api.html
  ```

### Convenções

- `*Write` = corpo de inserção/atualização (espelha `Model.toInsert()`).
- Os embeds PostgREST (joins) estão descritos no campo `description` de cada path
  e refletem as constantes `_select` dos datasources.
- A autenticação é `apikey` (anon) + `Authorization: Bearer <jwt>`; o acesso real
  é regido por **RLS** no PostgreSQL.

> Diagramas de comportamento/arquitetura: [`../diagrams/`](../diagrams/).
