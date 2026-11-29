# Reorganização em monorepo `frontend/` + `backend/` (decisão de 29/11/2026)

## Decisão: UM repositório, duas aplicações
Monorepo, com deploy **independente** por aplicação (ver § Repositório único × separados no fim).

## Estrutura-alvo
```
/
├── frontend/              # app Flutter
│   ├── lib/ test/ assets/ web/ android/ ios/ macos/ linux/ windows/
│   ├── pubspec.yaml pubspec.lock analysis_options.yaml devtools_options.yaml
│   └── .fvmrc .fvm/ .metadata .env.dev .env.prod   (assets do app)
├── backend/
│   ├── api/               # Spring Boot (Java 25 / Boot 4.1.x) — NOVO
│   └── supabase/          # LEGADO até o corte E11: migrations/ functions/ tests/ templates/ config.toml seed.sql
├── infra/                 # docker-compose.pg.yml, docker/, scripts de infra (pg, coolify, qa, docker nativo, supabase_light)
├── docs/ diagrams/ Maquettes/ changelogs/          # compartilhado
├── scripts/git-hooks/ scripts/install-git-hooks.sh # ganchos do repositório inteiro
└── .github/ .claude/ CLAUDE.md README.md .gitignore .env .env.example
```
- `supabase/` entra em `backend/supabase/` **sem mudar por dentro** (a CLI usa `supabase --workdir backend …`). A pasta de banco definitiva (`backend/database/`) só nasce no corte E11.
- Dentro de `frontend/lib/` **nada muda nesta fase**: primeiro a mudança física; a organização por feature e a pasta `shared/` vêm depois.

## Pasta de endpoints/repositórios compartilhados (regra)
**Usado por 2+ funcionalidades → `shared/`. Usado por uma só → dentro da própria feature.**
- **Front:** `frontend/lib/core/` (cliente HTTP, config/env, rotas, tema, utilitários) · `frontend/lib/shared/` (repositories e models compartilhados: immeubles, chambres, utilisateurs; widgets comuns) · `frontend/lib/features/<feature>/{data,domain,presentation}`.
- **Back:** `backend/api/src/main/java/.../shared/` (segurança, erros, config, controllers de recursos usados por várias features) · um pacote por feature (`auth`, `invitation`, `notification`, `fichier`, `temps_reel`, `planification`), cada um com `controller|service|repository|model|dto`.

## Impactos a corrigir na mudança (checklist verificável)
| Item | Ação |
|---|---|
| `.github/workflows/deploy.yml` e `release-notes.yml` | `working-directory: frontend`, `flutter-version-file: frontend/.fvmrc`, `publish_dir: ./frontend/build/web`, caminho do `pubspec.yaml` |
| Hook `scripts/git-hooks/pre-commit` | `analyze` em `frontend/` (lib + test); depois o hook do `backend/` |
| 2 testes que leem arquivos fora do app | `supabase/templates/recovery.html` → `../backend/supabase/templates/recovery.html`; `docs/manual/…` → `../docs/manual/…` (os testes rodam com cwd = `frontend/`) |
| Scripts (`supabase_light.sh`, `apply_migrations_remote.py`, `deploy_functions_coolify.py`, `replay_migrations.sh`, `run_tests.sh`, `seed_test_users.py`) | caminhos para `backend/supabase/` e `infra/…`; o `.env` continua na raiz |
| `docker-compose.pg.yml`, `docker/`, `scripts/pg/` | para `infra/`, com contextos de build e volumes relativos revisados |
| Docs, `CLAUDE.md`, `.claude/agents/*.md`, memória | `lib/…` → `frontend/lib/…`, `supabase/…` → `backend/supabase/…`, por script, só onde não há `/` antes |
| `.vscode`, `.idea`, `.mcp.json`, `.claudeignore` | revisar caminhos |
| FVM | `.fvmrc` e `.fvm/` dentro de `frontend/` (rodar `fvm` de lá) |

## Verificação (tudo precisa passar antes do commit de movimentação)
`fvm flutter analyze` e a suíte completa (`systemd-run -p MemoryMax=5G`) em `frontend/` · `fvm flutter build web` · `supabase --workdir backend start` (54 tabelas, RLS 54/54) · replay do sandbox em `infra/` · testes SQL · hook de pré-commit rodando · `git log --follow` preservando o histórico.

## Quando
**Logo depois que o `senior-database` terminar a E2 e antes de iniciar a E3** (o `backend-spring` já nasce em `backend/api/`). Nunca com agente ativo: mover pastas durante o trabalho de um agente quebra os caminhos dele.

## Repositório único × separados
| Critério | Monorepo | Repositórios separados |
|---|---|---|
| Mudar o contrato da API (backend + app + SQL) | **um commit, um revisor, um CI** | 3 PRs coordenados, risco de versões incompatíveis |
| Agentes e documentação | um só contexto (CLAUDE.md, STATE, docs) | contexto duplicado e agentes perdidos entre repos |
| Deploy independente | **possível**: Coolify usa «diretório base» por aplicação; CI com filtro de caminho | natural |
| Velocidade/servidor | **igual**: o servidor só executa os artefatos; o repositório não pesa | igual |
| Permissões diferentes (front público, back privado) | não atende | atende |
Dividir só compensa se houver times com permissões ou ciclos de release diferentes. Se um dia for preciso, `git subtree split` separa com histórico.
