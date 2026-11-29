# Monorepo `frontend/` + `backend/` + `infra/` — executado em 29/11/2026

## Decisão
**Um repositório, duas aplicações**, deploy independente por aplicação. O Flutter foi movido para `frontend/`, o Supabase legado para `backend/supabase/`, o Docker do Postgres para `infra/`. Movimentação com `git mv` (histórico preservado: `git log --follow`).

## Estrutura real
```
/
├── frontend/                  # app Flutter (cwd de fvm, flutter analyze/test/build)
│   ├── lib/  test/  assets/  web/  android/  ios/  macos/  linux/  windows/
│   ├── pubspec.yaml  pubspec.lock  analysis_options.yaml  devtools_options.yaml
│   └── .fvmrc  .fvm/  .metadata  .env.dev  .env.prod   (assets do app)
├── backend/
│   ├── supabase/              # LEGADO até o corte E11 (migrations, functions, tests, templates, seed, config.toml)
│   └── api/                   # Spring Boot (Java 25 / Boot 4.1.x) — nasce na E3
├── infra/
│   ├── docker-compose.pg.yml  # Postgres + PostgREST (sandbox da migração)
│   └── docker/pg/             # bootstrap, extensões, pós-migrations (app_auth)
├── scripts/                   # ferramental do repositório inteiro (hooks, pg/, qa/, coolify, supabase_light…)
├── docs/  diagrams/  Maquettes/  changelogs/       # compartilhado
└── .github/  .claude/  CLAUDE.md  README.md  .gitignore  .env  .env.example   # .env (segredos) e .env.example na raiz
```
**Desvio do plano inicial:** `scripts/` ficou na raiz (não foi para `infra/`), porque quase todos descobrem a raiz do repositório subindo níveis (`dirname/..`); movê-los quebraria cada um.

## Como rodar agora
| Tarefa | Comando |
|---|---|
| Flutter (analyze, test, build) | `cd frontend && fvm flutter …` |
| Supabase local (legado) | `supabase --workdir backend start` (ou `scripts/supabase_light.sh`) |
| Sandbox Postgres | `sg docker -c "docker compose --env-file .env -f infra/docker-compose.pg.yml up -d"` |
| Servir o web | build em `frontend/build/web` |

## Regra: pasta de recursos compartilhados
**Usado por 2+ funcionalidades → `shared/`. Usado por uma só → dentro da própria feature.**
- Front: `frontend/lib/core/` (HTTP, config/env, rotas, tema, utilitários) · `frontend/lib/shared/` (repositories e models comuns: immeubles, chambres, utilisateurs; widgets comuns) · `frontend/lib/features/<feature>/{data,domain,presentation}`. *(Dentro de `lib/` ainda nada foi reorganizado: é a fase seguinte.)*
- Back: `backend/api/src/main/java/.../shared/` (segurança, erros, config, controllers de recursos usados por várias features) · um pacote por feature (`auth`, `invitation`, `notification`, `fichier`, `temps_reel`, `planification`), cada um com `controller|service|repository|model|dto`.

## Itens corrigidos na mudança
Workflows (`deploy.yml`: `working-directory`, `flutter-version-file`, `.env.prod/.env.dev`, `publish_dir ./frontend/build/web`; `release-notes.yml`) · hook `pre-commit` (analyze em `frontend/`) · 2 testes que leem arquivos de fora do app (`../backend/supabase/templates/…`, `../docs/manual/…`) · scripts (`--workdir backend`, `backend/supabase/…`, `infra/…`) · `.gitignore` (`frontend/web/manual/screenshots`) · `.vscode/launch.json` (`cwd: frontend`) · documentação, `CLAUDE.md`, agentes e diagramas (caminhos por substituição verificada).

## Verificação (resultado no relatório da etapa)
analyze · suíte completa · `flutter build web` · `supabase --workdir backend` (54 tabelas, RLS 54/54) · sandbox em `infra/` · testes SQL · hook de pré-commit · `git log --follow`.

## Repositório único × separados
| Critério | Monorepo | Separados |
|---|---|---|
| Mudar o contrato da API (backend + app + SQL) | um commit, um CI | 3 PRs coordenados, risco de versões incompatíveis |
| Agentes e documentação | um só contexto | contexto duplicado |
| Deploy independente | possível: Coolify aceita **diretório base** por aplicação; CI com filtro de caminho | natural |
| Velocidade/servidor | igual (o servidor só roda os artefatos) | igual |
| Permissões diferentes (front público, back privado) | não atende | atende |
Se um dia precisar dividir: `git subtree split` separa com histórico.
