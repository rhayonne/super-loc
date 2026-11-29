# Upgrade do Flutter — 3.44.8 → 3.47.9 (FVM + WASM)

> Data: 10/11/2026 · Branch de trabalho: `feat/recherche-par-carte` (nada commitado).

## Resumo

| | Antes | Depois |
|---|---|---|
| Flutter | 3.44.8 (SDK global `~/Dev/flutter`) | **3.47.9** (fixado por **FVM**, `frontend/.fvmrc`) |
| Dart | 3.12.2 (restrição `sdk: ^3.11.5`) | **3.13.7** (restrição `sdk: ^3.13.0`) |
| CI (`deploy.yml`) | `flutter-version: '3.41.7'` (fixo no arquivo, já desalinhado) | `flutter-version-file: frontend/.fvmrc` |
| `flutter analyze` | 0 error · 0 warning · 0 info | 0 error · 0 warning · 0 info |
| `flutter test --concurrency=2` | 447 ✓ · 3 skipped · 0 ✗ | 447 ✓ · 3 skipped · 0 ✗ |
| `build web` (JS) | — | ✓ |
| `build web --wasm` | ✗ (`dart:html` numa dependência, ver abaixo) | ✓ (+ fallback JS no mesmo build) |
| Builds Android/iOS/desktop | — | **não validados** (fora do escopo / memória) |

Versão-alvo escolhida pela fonte oficial
`https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json`
(`current_release.stable` = `c197ca5…` = **3.47.9**, publicada em 29/10/2026).
A 3.50 só existe em **beta** (`3.50.0-0.4.pre`) nesta data. Não houve 3.45/3.46 stable.

## FVM

Instalado sem sudo:

```bash
dart pub global activate fvm                    # fvm 4.3.2 → ~/.pub-cache/bin/fvm
ln -sf ~/.pub-cache/bin/fvm ~/.local/bin/fvm    # ~/.local/bin já está no PATH
fvm install 3.47.9                              # SDK em ~/fvm/versions/3.47.9
fvm use 3.47.9 --force --skip-pub-get           # escreve frontend/.fvmrc + .fvm/ (link para o SDK)
```

- **`frontend/.fvmrc`** (versionado): `{"flutter": "3.47.9"}` — fonte única da versão (dev + CI).
- **`.fvm/`** adicionado ao `.gitignore` (cache local / links simbólicos).
- **`.vscode/settings.json`**: `"dart.flutterSdkPath": ".fvm/flutter_sdk"` (link mantido pelo `fvm use`; acompanha a versão fixada sem editar o arquivo). Os comentários existentes foram preservados.
- Daqui em diante, **sempre** `fvm flutter …` / `fvm dart …`. Trocar de versão: `fvm install <v> && fvm use <v>` e commitar o `frontend/.fvmrc` (a CI segue sozinha).
- ⚠️ `frontend/.fvmrc` precisa ser **commitado junto** com o `frontend/pubspec.yaml` (`sdk: ^3.13.0`) e o `deploy.yml`; sem ele a CI resolveria uma versão que não satisfaz o SDK.

## Breaking changes e release notes (3.44 → 3.47.9)

Página oficial `docs.flutter.dev/release/breaking-changes`: nada para 3.45/3.46. Para **3.47**:

| Mudança | Impacto no projeto |
|---|---|
| Remoção de `describeEnum` | Nenhum uso (`grep`). |
| Semântica `header`/`headingLevel` iOS/Android | Nenhum uso. |
| OpenGL ES render-to-texture top-down | Só nativo; sem efeito no web. |

Release notes **3.47.0** (`release-notes-3.47.0`), itens relevantes:
- Web: unificação de `ui.Path`/`Image` entre CanvasKit e Skwasm, fallback de fontes, autocapitalize em campos de texto, remoção das últimas referências ao renderer HTML; loader `flutter.js` agora **explica por que cada build candidato foi descartado** e avisa quando o Wasm falha sem `crossOriginIsolated`.
- Testes: `isSemantics`/`matchesSemantics` ficaram mais estritos — nossos testes continuam verdes.
- Nada sobre `HtmlElementView` que afete o embed YouTube.

Hotfixes **3.47.1 → 3.47.9** (CHANGELOG do canal stable): nada que exija mudança de código. Itens web: hot restart de builds WASM (3.47.1), regeneração do `web_plugin_registrant` (3.47.1), aviso redundante do dry-run Wasm removido (3.47.4); 3.47.8 traz um advisory de segurança (certificados BoringSSL) — mais um motivo para estar na última patch.

**Dart 3.13** (CHANGELOG do SDK): breaking changes de linguagem (`final`/`var` proibidos em parâmetros não-declarativos; ajuste de promoção de tipo) — **nenhuma ocorrência** (analyze limpo). Novidades: construtores primários, parâmetros nomeados privados, `JSFunction` genérico em `dart:js_interop` (não usamos). `dart:html`/`dart:js` sem mudança de status (depreciados desde 3.7).

Mudanças efetivamente aplicadas:

| Arquivo | Mudança |
|---|---|
| `frontend/pubspec.yaml` | `environment.sdk: ^3.13.0`; versões major (ver abaixo); `dependency_overrides` para WASM. Seção `assets:` intacta. |
| `analysis_options.yaml` | Bloco `analyzer.exclude` (build + pastas nativas) inserido automaticamente pelo `pub get` do Flutter 3.47 — só reordenado/comentado. |
| `frontend/lib/data/models/profile_card_data.dart` | O lint `prefer_initializing_formals` passou a sugerir **parâmetros nomeados privados** (Dart 3.13) — 3 infos. Construtor agora usa `this._phone, this._email, this._age`; o nome público continua `phone:`/`email:`/`age:` — nenhum chamador alterado. |
| `.github/workflows/deploy.yml` | `flutter-version-file: frontend/.fvmrc` (suportado pelo `subosito/flutter-action@v2`). |
| `.gitignore`, `.vscode/settings.json`, `frontend/.fvmrc` | FVM (acima). |
| `CLAUDE.md` | Só os comandos (`fvm flutter …`). ⚠️ `CLAUDE.md` está no `.gitignore` → alteração apenas local. |

Nenhuma mudança necessária em `frontend/lib/main.dart` nem em `frontend/lib/config/env_config.dart`.

## Separação do Material (`material_ui` / `cupertino_ui`) — ~~NÃO migrada~~ → **migrada em 10/11/2026** (ver « Fase 2 »)

> **Atualização 10/11/2026 (fase 2):** migração **concluída** — seção « Fase 2 — material_ui » no fim do documento.
> O texto abaixo é o histórico da decisão inicial.
>
> **Atualização 10/11/2026:** o bloqueio `form_builder_phone_field` foi **removido** (PhoneField próprio). Ver a seção
> **« Fase 1 — material_ui »** no fim deste documento para o estado atual e o plano exato da fase 2.

**O que diz a doc oficial** (`release/breaking-changes/material-ui-and-cupertino-ui`):
`material_ui`/`cupertino_ui` estão no pub.dev e são **opt-in a partir da 3.47**; a **depreciação formal** de
`package:flutter/material.dart` só chega na **3.50** (hoje em beta) e não há data de remoção. Na 3.47 stable,
continuar em `flutter/material.dart` é totalmente suportado.

**Por que não migrar agora** — `material_ui` não é um re-export: é uma **cópia** do código Material com **tipos
próprios**. `InputDecoration` de `material_ui` ≠ `InputDecoration` de `flutter/material`. Toda API de pacote de
terceiros que expõe um tipo Material obriga nosso código a ficar no mesmo "lado":

- `flutter_form_builder` 11 / `form_builder_extra_fields` 13 já migraram para `material_ui`;
- porém **`form_builder_phone_field` 3.1.1 (última versão) fixa `flutter_form_builder: ^10.3.0+1`** (Material do
  framework) e depende de `intl_phone_field` 3.2.0 (abandonado desde 2023). O solver fica preso no `flutter_form_builder` 10.
- **Verificado na prática**: trocando `frontend/lib/utils/email_field.dart` e `frontend/lib/utils/phone_field.dart` para
  `package:material_ui/material_ui.dart`, o analyze dá
  `argument_type_not_assignable: InputDecoration (material_ui) can't be assigned to InputDecoration (flutter/material)` —
  o que atingiria os ~25 arquivos que usam `FormBuilder*`. (Teste desfeito, arquivos restaurados.)
- `dart fix --code=migrate_design_widgets` **existe** no Dart 3.13.7 (testado em `--dry-run`): reescrever os imports
  (159 arquivos em `frontend/lib/`+`frontend/test/`) será mecânico quando chegar a hora.

Outros pacotes **ainda não migrados** (usam `flutter/material` internamente; após migrar vão precisar do
`MaterialUiCompatibilityBridge` no `MaterialApp.builder`): `sidebarx`, `responsive_framework`, `carousel_slider`,
`printing` (`PdfPreview`), `flutter_markdown` (**descontinuado** — `MarkdownStyleSheet.fromTheme` recebe `ThemeData`),
`flutter_map` + `flutter_map_marker_cluster`/`_popup`, `crop_your_image`, `tutorial_coach_mark`, `intl_phone_field`,
`form_builder_phone_field`.

**Plano de migração (na 3.50, ou quando `form_builder_phone_field` publicar versão `material_ui`)**:
1. Substituir `form_builder_phone_field` (ou reescrever `PhoneField` como `FormBuilderField<String>` próprio: DDI + `TextField`);
2. `flutter_form_builder: ^11`, `form_builder_extra_fields: ^13` (remove também o override de `flutter_keyboard_visibility`);
3. `fvm flutter pub add material_ui`; `fvm dart fix --apply --code=migrate_design_widgets` **numa lista explícita de
   arquivos** (não deixar a ferramenta reescrever arquivos de outra sessão);
4. `my_app.dart`: `localizationsDelegates: GlobalMaterialLocalizations.delegates` (do `material_ui`) +
   `MaterialUiCompatibilityBridge` encadeado com o builder do `ResponsiveBreakpoints` (senão sidebarx/PdfPreview/markdown
   perdem o tema — inclusive o tema escuro);
5. `flutter_markdown` → `flutter_markdown_plus` (ou equivalente migrado).

> Os pacotes já migrados que usamos (`google_fonts` 9, `cached_network_image` 4) **não expõem nenhum tipo Material**
> nas APIs que chamamos (`GoogleFonts.xxx()` → `TextStyle`; `CachedNetworkImage` → builders de `Widget`): convivem sem
> conflito com nosso código em `flutter/material` (analyze + testes verdes, app renderiza em WASM). `material_ui` está
> presente apenas como **dependência transitiva**.

## Pacotes atualizados

`fvm flutter pub upgrade` (minors) e depois `fvm flutter pub upgrade --major-versions`:

| Pacote | Antes | Depois | Observação |
|---|---|---|---|
| `cached_network_image` | 3.4.1 | **4.0.6** | Major: passou a `material_ui` "para compatibilidade Wasm"; API igual para nós. |
| `google_fonts` | 6.3.3 | **9.0.0** | Major: `material_ui` + Flutter ≥ 3.47; `GoogleFonts.archivo/publicSans/ibmPlexMono` inalterados. |
| `flutter_localization` | 0.4.1 | **1.0.0** | Major: virou pacote Dart puro (sem plugin nativo — melhor para Wasm). `FlutterLocalization.instance.ensureInitialized()` (chamado no `main.dart`) continua existindo; nada a mudar. |
| `cupertino_icons` | 1.0.9 | **2.0.0** | Major; nenhum `CupertinoIcons` no código. |
| `flutter_keyboard_visibility` (transitivo) | 6.0.0 | **7.0.1** (override) | Ver WASM. |
| `supabase_flutter` | 2.17.1 | 2.18.3 | |
| `flutter_map` | 8.3.1 | 8.3.2 | |
| `geolocator` | 14.0.3 | 14.1.2 | |
| `printing` / `pdf` | 5.15.0 / 3.13.0 | 5.15.1 / 3.13.1 | |
| `image`, `image_picker`, `intl`, `crypto`, `url_launcher`, `shared_preferences`, `tutorial_coach_mark`, `crop_your_image`, `web` | — | patch/minor | |
| (74 dependências transitivas) | | | minor/patch |

**Ficaram para trás** (`pub outdated`): `flutter_form_builder` 10.3.0+2 (11.0.0 disponível) e
`form_builder_extra_fields` 12.2.0 (13.0.0) — bloqueados por `form_builder_phone_field`; `latlong2` 0.9.1 (0.10.1) —
fixado pelo `flutter_map` 8.x. `flutter_markdown` está **descontinuado** (substituto: `flutter_markdown_plus`) —
funciona; trocar junto com a migração `material_ui`.

## WASM

### Auditoria do código

Nada a migrar em `frontend/lib/`: `frontend/lib/utils/youtube_embed_web.dart` já usa `package:web` + `dart:ui_web`
(`platformViewRegistry`) e é importado condicionalmente via `if (dart.library.js_interop)` em `media_embed.dart`.
Nenhum `dart:html`, `dart:js`, `dart:js_util` ou `package:js` no projeto.

### Bloqueio encontrado e resolvido

O primeiro `build web --wasm` falhou em **`flutter_keyboard_visibility_web` 2.0.0** (`import 'dart:html'`).
Cadeia: `form_builder_extra_fields` 12 → `flutter_typeahead` 5.2.0 → `flutter_keyboard_visibility ^6`.
A 7.x (`_web` 3.0.0) usa `package:web`, **sem mudança de API pública** (changelog 7.0.0: versões mínimas, SPM,
Android `WindowInsets`). Adicionado ao `frontend/pubspec.yaml`:

```yaml
dependency_overrides:
  flutter_keyboard_visibility: ^7.0.1
```

**Remover** assim que `form_builder_extra_fields` 13 for resolvível (ele puxa `flutter_typeahead` 6, sem essa dependência).
⚠️ A 7.x também muda defaults de Gradle/SDK/Java no Android — o build Android **não foi validado**.

### Resultado

- `fvm flutter build web --wasm --dart-define=ENV=prod --release` → ✓ (`main.dart.wasm` 6,1 MB + `main.dart.mjs`,
  **e** `main.dart.js` 7,1 MB de fallback na mesma pasta).
- `fvm flutter build web --dart-define=ENV=prod --release` (só JS) → ✓.
- `flutter_bootstrap.js` traz dois builds: `dart2wasm/skwasm` e depois `dart2js/canvaskit`. O loader escolhe skwasm só
  com **WasmGC + WebGL** e se o motor estiver na lista padrão `{blink: true, gecko: false, webkit: false}` →
  **Chrome/Edge em Wasm; Firefox/Safari em JS**.

### Sem COOP/COEP (caso do GitHub Pages)

O loader da 3.47 **não volta para JS** por falta de isolamento: o skwasm roda em **modo single-thread**
(`!crossOriginIsolated` → aviso no console "Skwasm will run in single-threaded mode", silenciável com
`suppressMultithreadingWarning: true`). **Verificado**: `build/web` servido por `python3 -m http.server` (sem nenhum
header COOP/COEP) + Chromium 156 headless → requisições para `main.dart.wasm` e `main.dart.mjs` (não `main.dart.js`),
`.env.prod` carregado, home renderizada com um anúncio lido do Supabase, nenhum erro no console além do aviso
single-thread. **Não adicionar COEP**: quebraria os tiles IGN e as imagens do Supabase e não é necessário.

### `deploy.yml`: **mantido em JS** (decisão)

A troca para `--wasm` é segura quanto aos headers (fallback single-thread verificado), mas só a home foi testada em
Wasm. Antes de mudar a produção, testar manualmente em Wasm (`fvm flutter run -d chrome --wasm`, ou servir
`build/web`): mapa (tiles IGN, POI Overpass, itinerário, geolocalização), prévia e download de PDF (`printing`),
`image_picker` + upload no Storage, recorte de assinatura (`crop_your_image`), iframe YouTube (Communication),
Realtime/messagerie. Depois disso a troca é uma linha no `deploy.yml`:

```yaml
flutter build web --wasm --dart-define=ENV=prod --base-href /super-loc/ --release
```

(opcional: `suppressMultithreadingWarning: true` na config do loader em `frontend/web/index.html`).

## Memória (máquina de dev com 15 GB)

Builds web consomem muito; num cgroup com teto de 4 GB, `build web` foi **morto pelo OOM killer** sem limitar o heap
da VM Dart. Receita que funciona (pico ≈ 4 GB, swap < 300 MB):

```bash
# JS
systemd-run --user --scope -E DART_VM_OPTIONS=--old_gen_heap_size=2600 \
  -p MemoryMax=4G -p MemorySwapMax=512M -- fvm flutter build web --dart-define=ENV=prod --release
# WASM: dart2wasm e dart2js rodam EM PARALELO → heap menor por processo
systemd-run --user --scope -E DART_VM_OPTIONS=--old_gen_heap_size=1700 \
  -p MemoryMax=4G -p MemorySwapMax=512M -- fvm flutter build web --wasm --dart-define=ENV=prod --release
```

`analyze` (pico ≈ 2,2 GB) e `test --concurrency=2` cabem em 3 GB. A CI (runner GitHub com 16 GB) não precisa disso.

## Pendências

1. **Commit**: `frontend/.fvmrc` + `frontend/pubspec.yaml` + `deploy.yml` (+ `.gitignore`, `.vscode/settings.json`,
   `analysis_options.yaml`, `profile_card_data.dart`) precisam ir juntos. `frontend/pubspec.lock` não é versionado
   (`*.lock` no `.gitignore`).
2. **Builds Android/iOS/desktop não validados** — upgrade mexe em peças nativas (`flutter_keyboard_visibility` 7 via
   override, `geolocator_android` 5.2, `image_picker_android/_ios`, etc.). Rodar `fvm flutter build apk` / iOS antes de
   publicar mobile.
3. **Migração `material_ui`**: ~~bloqueada por `form_builder_phone_field`~~ — **feita** (Fase 1 + Fase 2, 10/11; ver « Fase 2 — material_ui »).
4. **Wasm em produção**: QA manual das telas listadas, depois `--wasm` no `deploy.yml`.
5. ~~**Override `flutter_keyboard_visibility`**: remover junto com `form_builder_extra_fields` 13.~~ — removido na Fase 2.
6. `flutter_markdown` descontinuado → `flutter_markdown_plus`.
7. Versão/changelog do app: não alterados (sem deploy nesta tarefa) — fazer no merge para `main`, conforme o CLAUDE.md.

---

## Fase 1 — material_ui (10/11/2026)

> Preparação para trocar `package:flutter/material.dart` → `package:material_ui/material_ui.dart`.
> **O app continua 100 % em `flutter/material`** nesta fase (a troca massiva de imports é a fase 2,
> feita depois do trabalho paralelo de segurança em `frontend/lib/`).

### Resultado

| | |
|---|---|
| `form_builder_phone_field` | **removido** — `PhoneField` reescrito sem pacote de telefone de terceiros |
| `intl_phone_field` | **removido** (zero imports em `frontend/lib/`/`frontend/test/`, abandonado desde 2023, Material legado) |
| `phone_numbers_parser` ^9.0.29 | **adicionado** como dependência direta (Dart puro, já vinha transitivo) |
| `flutter_form_builder` / `form_builder_extra_fields` | **mantidos em 10.3.0+2 / 12.2.0** — 11/13 resolvem mas **não compilam** sem a fase 2 (ver abaixo) |
| `fvm flutter analyze` | 0 issue |
| `fvm flutter test --concurrency=2` | **473 ✓ · 3 skipped · 0 ✗** (baseline 447 + 23 testes novos do PhoneField + 3 de outra sessão) |

### Novo `PhoneField` ([frontend/lib/utils/phone_field.dart](../../frontend/lib/utils/phone_field.dart))

API pública **inalterada** (`PhoneField(name:, initialValue:, labelText:, required:, enabled:, onChanged:)`,
`PhoneField.normalize`, `PhoneField.fullNumberFromState`) → **nenhum dos 12 chamadores foi editado**.
Implementação: `PhoneField` (StatelessWidget `const`) → `_PhoneFormField extends FormBuilderFieldDecoration<String>`
com `TextField` + seletor de indicativo (`DropdownButton` no `prefixIcon`, 16 países, FR/BE/CH/LU no topo como a antiga
`priorityList`; « FR +33 » em texto — sem bandeira-imagem nem emoji, que não renderiza no Chrome/Windows).

**Semântica do valor (o que vai ao banco):**
- O **valor do campo é o número internacional completo, sem separadores** (`+33612345678`) ou `null` se vazio —
  `instantValue`, `value` e `saveAndValidate()` devolvem a mesma coisa (não há mais `valueTransformer`).
- Espaços, `.`, `-`, `()` ignorados; `00…` → `+…`; texto começando por `+` = internacional tal qual.
- **0 interurbano removido** (`06 12…` → `+33 6 12…`) para os planos que o têm (FR, BE, CH, DE, NL, GB, MA, DZ);
  mantido em IT/ES/PT/LU/MC/TN/SN/US.
- `initialValue` normalizado; o legado **`+330…` é reparado** para `+33…` (idem `+320…`, `+410…`…).
- Indicativo fora da lista (ex. `+420…`): exibido completo com `+` no campo, round-trip **exato** — nunca vira `+33+420…`.
- `reset()` / `patchValue` ressincronizam texto + indicativo (override de `didChange`).

**Mudanças de comportamento (intencionais — não é « idêntico »):**
1. **Validação** (antes: nenhuma, e `required` era ignorado): vazio → « Champ obligatoire » **só** com `required: true`;
   preenchido → « Numéro de téléphone invalide » se `PhoneNumber.parse(v).isValid()` falhar (metadados libphonenumber).
   Só dispara no `validate()`/`saveAndValidate()` do formulário (autovalidate herdado do `FormBuilder`).
   **Isenção:** um valor já gravado e **não editado** (`== initialValue` normalizado) passa sempre — uma ficha com
   telefone legado inválido (ex. `+33123`) continua salvável quando se mexe noutro campo (IBAN…).
2. **Bug corrigido — 0 interurbano:** o campo antigo concatenava o indicativo ao texto cru: digitar `06…` gravava
   **`+3306…`** (o trigger de unicidade normaliza só `[^0-9+]`, logo `+3306…` ≠ `+336…`).
3. **Bug corrigido — `onChanged`:** o campo antigo só chamava `onChanged` ao **trocar de país** (o `TextField` usava
   `setValue`). Agora dispara **a cada edição** com o número completo (ou `null`). Efeito: em
   `payment_methods_section.dart` o « Téléphone Wero » digitado **não era salvo** (capturado só via `onChanged`) — agora é;
   em `fournisseurs_page.dart` o `_syncPaymentType(wero)` passa a reagir à digitação.
4. Teclado filtrado para `[0-9+ .-()]` e `autofillHints: telephoneNumber`.

**Limitações conhecidas:**
- Indicativo fora da lista: o seletor continua mostrando « FR +33 » ao lado do texto `+420…` (só visual; o valor é o correto).
- O reparo `+330…` → `+33…` pode, em teoria, fazer o trigger `trg_users_client_phone_unique_locataire` recusar o save
  se outro **locataire ativo** já tiver o número correto (antes as duas formas « não colidiam »). Raro; mensagem do
  trigger já é clara (`authErrorMessage`).

Testes: [frontend/test/utils/phone_field_test.dart](../../frontend/test/utils/phone_field_test.dart) (23) — normalize/compose/split/validate, legado inválido não editado,
digitação FR sem `save()`, `saveAndValidate`, inválido+required, vazio opcional, valores iniciais `0612…`/`+33612…`/legado
`+330612…`, BE, indicativo fora da lista, `onChanged` por tecla, troca de indicativo, `reset()`, `patchValue`.

### Teste de resolução 11/13 (feito numa **cópia** do pubspec no scratchpad — o projeto não foi tocado)

1. `flutter_form_builder ^11` + `form_builder_extra_fields ^13` (sem o override) → **falha**:
   `form_builder_extra_fields 13 → dropdown_search ^7.0.0 → cupertino_icons ^1.0.9`, e o projeto tem
   `cupertino_icons ^2.0.0` (subido no upgrade anterior). **Novo bloqueio descoberto.**
2. Com `cupertino_icons: ^1.0.9` (nenhum `CupertinoIcons` no código → inofensivo) → **resolve**:
   `flutter_form_builder 11.0.0`, `form_builder_extra_fields 13.0.0`, `flutter_typeahead 6.0.0`, `dropdown_search 7.0.0`,
   `signature 6.4.0`, `material_ui 1.11.0`; **`flutter_keyboard_visibility` sai da árvore** (o override pode ser removido).
3. `flutter analyze` de uma cópia do `frontend/lib/` com essas versões e **sem** trocar imports: **115 erros em 20 arquivos**
   (109 `argument_type_not_assignable`, 5 `list_element_type_not_assignable`, 1 `return_of_invalid_type_from_closure`):
   `InputDecoration`, `DropdownMenuItem`, `ListTileControlAffinity`… de `flutter/material` passados a campos que agora
   esperam os tipos de `material_ui`. Mais atingidos: `nouveau_immeuble_page` (23), `garants_page` (17),
   `nouvelle_facture_page` (17), `creer_chambre_page` (11), `fournisseurs_page` (8).
   → **versões 10/12 mantidas**; a subida vai junto com a troca de imports (fase 2, passo 1).

### `dart fix --dry-run --code=migrate_design_widgets` (não aplicado)

`161 proposed fixes in 161 files` = **160 arquivos Dart** (144 em `frontend/lib/`, 16 em `frontend/test/`), **1 fix por arquivo**
(a troca do import `flutter/material.dart` → `material_ui/material_ui.dart`) + `frontend/pubspec.yaml` (`missing_dependency`:
adiciona `material_ui`). Nenhum import com `as`/`show`/`hide` de `flutter/material` no projeto; nenhum
`flutter/cupertino.dart`.

### Auditoria de dependências

Legenda: ✅ já em `material_ui` · ⚪ neutro (não importa Material) · 🟡 importa `flutter/material` mas **não expõe tipo
Material** na API que usamos e não depende do tema · 🔴(a) **erro de tipo** (passamos um tipo Material à API) ·
🔴(b) **tema perdido em silêncio** (o pacote faz `Theme.of` legado internamente → depois da fase 2 só vê o que o
`MaterialUiCompatibilityBridge` mapear: **apenas `colorScheme`, `textTheme`, `visualDensity` e `platform`** — todos os
*component themes* (`inputDecorationTheme`, botões, `cardTheme`, `tabBarTheme`, `iconButtonTheme`,
`scaffoldBackgroundColor`…) caem nos defaults).

| Pacote | Usado → última | Depende de | Uso no projeto / exposição | Class. | Mitigação (fase 2) |
|---|---|---|---|---|---|
| `flutter_form_builder` | 10.3.0+2 → **11.0.0** | 10: flutter/material · 11: **material_ui** | 25 arquivos; `InputDecoration`, `DropdownMenuItem`… na API | 🔴(a) hoje → ✅ | Subir para ^11 junto com o `dart fix` |
| `form_builder_extra_fields` | 12.2.0 → **13.0.0** | 13: **material_ui** (+ converte `InputDecoration` p/ o dropdown_search) | `FormBuilderTypeAhead` ×2, `FormBuilderSearchableDropdown` ×2 | 🔴(a) hoje → ✅ | Subir para ^13. ⚠️ `TextFieldProps`/`PopupProps` vêm do **dropdown_search 7 (legado)**: `_searchBoxDecoration` em `nouvelle_facture_page.dart` deve continuar `flutter/material` (`import … as legacy show InputDecoration…`) |
| ↳ `dropdown_search` (transitivo) | 6.0.2 → 7.0.0 (via 13) | flutter/material (40 arq.) | popup das 2 listas pesquisáveis | 🔴(a)+(b) | Ver linha acima; 6→7 é *major*: rever `PopupProps.menu`/`TextFieldProps`; checar o popup no tema escuro |
| ↳ `flutter_typeahead` (transitivo) | 5.2.0 → 6.0.0 (via 13) | flutter/material | caixa de sugestões (fournisseurs, creer_piece) | 🔴(b) | QA visual claro/escuro; se preciso, `decorationBuilder` explícito com `AppColors` |
| `form_builder_validators` | 11.3.0 (última) | flutter/material (1 arq.) | `FormFieldValidator` (widgets) | 🟡 | — |
| `form_builder_phone_field` | 3.1.1 | flutter_form_builder ^10 | — | **removido** | — |
| `intl_phone_field` | 3.2.0 (2023) | flutter/material | sem uso | **removido** | — |
| `phone_numbers_parser` | 9.0.29 | Dart puro | parse/validação do `PhoneField` | ⚪ | — |
| `google_fonts` | 9.0.0 | **material_ui** | `GoogleFonts.xxx()` → `TextStyle` | ✅ | — |
| `cached_network_image` | 4.0.6 | **material_ui** | builders de `Widget` | ✅ | — |
| `sidebarx` | 0.17.2 (07/2025, última) | flutter/material | `SidebarX` + `SidebarXTheme` ×2; `SidebarXTheme` lê `Theme.of` para os campos não informados | 🔴(b) | Bridge + garantir que **todos** os campos de cor/estilo do `SidebarXTheme` venham de `AppColors`/`AppTypography` |
| `printing` | 5.15.1 | flutter/material | `PdfPreview` ×12; `Theme.of` na barra de ações e sombra das páginas | 🔴(b) | Bridge + passar explícitos `actionBarTheme: PdfActionBarTheme(...)` e `pdfPreviewPageDecoration` com `AppColors` (hoje não passamos nenhum) |
| `pdf` | 3.13.1 | Dart puro (`Theme` é o do próprio pdf) | builders de PDF | ⚪ | — |
| `flutter_markdown` | 0.7.7+1 (**descontinuado**) | flutter/material | `MarkdownBody` ×3 **sem `styleSheet`** → `MarkdownStyleSheet.fromTheme(Theme.of)` legado | 🔴(b) | **Sem bridge, texto escuro no tema Sombre.** `flutter_markdown_plus` 1.0.12 **também** é flutter/material → trocar não resolve. Bridge (mapeia `textTheme`) **ou** `styleSheet: MarkdownStyleSheet(p:…, h1:…)` explícito com `AppTypography` (só `TextStyle`) |
| `flutter_map` | 8.3.2 | flutter/material | `Theme.of` na atribuição (`RichAttributionWidget`: `surface`, `titleSmall`) e no tile de erro | 🔴(b) leve | Coberto pela bridge (só `colorScheme`/`textTheme`) |
| `flutter_map_marker_cluster` / `_popup` | 8.2.2 / 8.1.2 | flutter/material, sem `Theme.of` | `PopupScope`, `MarkerClusterLayerWidget` | 🟡 | — |
| `responsive_framework` | 1.5.1 (2024) | flutter/material | `ResponsiveBreakpoints.builder`; só `Theme.of(context).platform` | 🟡 | `platform` é mapeado pela bridge |
| `carousel_slider` | 5.1.2 | flutter/material, sem `Theme.of` | `CarouselSlider` | 🟡 | — |
| `flutter_localization` | 1.0.0 | flutter/material | só `FlutterLocalization.instance.ensureInitialized()` | 🟡 | — |
| `flutter_localizations` (SDK) | — | flutter/material | `GlobalMaterialLocalizations.delegate` em `my_app.dart` | 🔴 (runtime) | Trocar por `GlobalMaterialLocalizations.delegates` **do `material_ui`** — senão os widgets material_ui (date pickers do FormBuilder…) não acham `MaterialLocalizations` FR. O pacote continua necessário (a bridge usa os delegates legados) |
| `crop_your_image` | 2.0.1 | só widgets | recorte de assinatura | ⚪ | — |
| `tutorial_coach_mark` | 1.3.4 | flutter/material | **sem uso** (0 imports) | — | Candidato a remoção (fora do escopo desta fase) |
| `supabase_flutter`, `flutter_dotenv` | 2.18.3, 6.0.1 | flutter/material (1 arq., sem UI) | sem tipo Material | 🟡 | — |
| `image_picker`, `geolocator`, `url_launcher`, `shared_preferences`, `http`, `intl`, `image`, `crypto`, `web`, `latlong2` | — | sem Material | — | ⚪ | — |

### Plano exato da fase 2

**Pré-condições:** árvore limpa (trabalho de segurança commitado), branch dedicada (ex. `chore/material-ui`), memória
livre ≥ 2,5 GB. Os comandos pesados no cgroup (`systemd-run --user --scope -p MemoryMax=3G -p MemorySwapMax=512M -- …`).

1. **`frontend/pubspec.yaml`** (num só passo, senão nada compila):
   - `flutter_form_builder: ^11.0.0`, `form_builder_extra_fields: ^13.0.0`;
   - `cupertino_icons: ^1.0.9` (exigido por `dropdown_search 7`);
   - **remover** o bloco `dependency_overrides` (`flutter_keyboard_visibility`) — some da árvore;
   - opcional: remover `tutorial_coach_mark` (sem uso).
   - `fvm flutter pub add material_ui` (fixar `^1.11.0`; o pacote publica com frequência).
2. **Imports:** `fvm dart fix --apply --code=migrate_design_widgets lib test` → 160 arquivos, 1 linha cada.
   Conferir com `git diff --stat` que só linhas de import mudaram.
3. **`frontend/lib/presentation/my_app.dart`:**
   - `localizationsDelegates: GlobalMaterialLocalizations.delegates` (do `material_ui`; tirar o import de
     `flutter_localizations` daqui);
   - encadear a bridge **por fora** do `ResponsiveBreakpoints` no `builder` (o `builder` do `MaterialApp` já fica
     abaixo do `Theme`, então a bridge lê o tema atual e acompanha a troca de paleta/escuro):
     ```dart
     builder: (context, child) =>
         // ignore: deprecated_member_use
         MaterialUiCompatibilityBridge(child: ResponsiveBreakpoints.builder(child: child!, breakpoints: …)),
     ```
4. **`nouvelle_facture_page.dart`:** `_searchBoxDecoration` (usado em `TextFieldProps` do dropdown_search 7) volta a
   `flutter/material` via `import 'package:flutter/material.dart' as legacy show InputDecoration, OutlineInputBorder…`;
   rever a API `PopupProps.menu`/`TextFieldProps` 6→7 (changelog do `dropdown_search`).
5. `fvm flutter analyze` → corrigir o que sobrar (esperado: só pontos de fronteira com pacotes legados como o do passo 4).
6. `fvm flutter test --concurrency=2` (inclui `frontend/test/theme/builtin_palettes_test.dart`, `dark_theme_wiring_test.dart`,
   `frontend/test/utils/phone_field_test.dart`).
7. **Mitigações de tema (🔴(b))** — preferir parâmetros explícitos a depender da bridge:
   `PdfPreview(actionBarTheme: PdfActionBarTheme(backgroundColor:, iconColor:, textStyle:), pdfPreviewPageDecoration:, scrollViewDecoration:)`
   (nomes conferidos no printing 5.15.1), `SidebarXTheme` completo (`decoration`, `iconTheme`, `selectedIconTheme`,
   `textStyle`, `selectedTextStyle` — senão `mergeFlutterTheme` usa `theme.cardColor`/`theme.primaryColor` legados),
   `MarkdownBody(styleSheet: ...)`. Se algum subtree legado ainda destoar, criar `frontend/lib/theme/app_theme_legacy.dart`
   (único arquivo que importa `flutter/material as legacy`) com um `legacy.ThemeData` derivado da `AppPalette`
   (inputDecorationTheme/listTileTheme/iconButtonTheme) e envolvê-lo **só** naquele subtree.
8. **QA visual — tema claro (Ardoise) E escuro (Sombre), desktop e < 600 px:**
   - sidebar (`sidebarx`): item selecionado, hover, recolhida + tooltip, badges, interrupteur claro/escuro;
   - `PdfPreview`: EDL, bail, vétusté, acte de résiliation — barra de ações (ícones visíveis no escuro), fundo, sombra;
   - Markdown: Communication (aperçu + histórico) e `NotificationCard` no dashboard (texto legível no Sombre);
   - mapa: atribuição IGN (`RichAttributionWidget`) aberta/fechada;
   - `FormBuilderTypeAhead` (catégorie de fournisseur, nom de pièce): caixa de sugestões;
   - `FormBuilderSearchableDropdown` (nouvelle facture): popup + campo de busca;
   - `FormBuilderDateTimePicker`: textos do calendário em **francês** (prova de que os delegates estão certos);
   - `PhoneField` (dropdown de indicativo), carrossel de fotos, recorte de assinatura;
   - golden de referência: `fvm flutter test frontend/test/theme/dark_gallery_golden_test.dart --dart-define=THEME_GALLERY=true --update-goldens` e comparar com a prancha atual.
9. Build web (JS e `--wasm`, receitas de memória acima) e smoke test.

**Riscos:** `MaterialUiCompatibilityBridge` é `@Deprecated` (temporário por definição) — rastrear a migração de
`sidebarx`/`printing`/`flutter_map`/`flutter_markdown` para `material_ui`; component themes perdidos nos subtrees
legados (passo 7); `dropdown_search` 6→7 é major; `flutter_markdown` descontinuado sem substituto já migrado;
`frontend/pubspec.lock` não é versionado → a CI resolve do zero (fixar `material_ui`).

**Estimativa:** ~160 arquivos mecânicos (1 linha) + 3–5 manuais (`frontend/pubspec.yaml`, `my_app.dart`,
`nouvelle_facture_page.dart`, mitigações de tema) + QA visual das telas acima — ≈ meio dia a 1 dia.

---

## Fase 2 — material_ui (10/11/2026)

> O app passou de `package:flutter/material.dart` para **`package:material_ui/material_ui.dart`**.
> Único arquivo de `frontend/lib/` que ainda importa `flutter/material` (prefixado `legacy`):
> [frontend/lib/theme/app_theme_legacy.dart](../../frontend/lib/theme/app_theme_legacy.dart).

### Resultado

| | Antes (fim da fase 1) | Depois |
|---|---|---|
| `fvm flutter analyze` | 0 issue | **0 issue** |
| `fvm flutter test --concurrency=2` | 473 ✓ · 3 skipped | **478 ✓ · 7 skipped · 0 ✗** (+5 testes de paridade do tema legacy; +4 planches de golden fora da CI) |
| `flutter build web --release` (JS) | ✓ | **✓** (`--no-wasm-dry-run`, ver « Memória » abaixo) — `main.dart.js` 7,9 MB |
| Wasm (`dart compile wasm -O2`, mesmos flags do `flutter build web --wasm`) | ✓ | **✓** — `main.dart.wasm` 6,6 MB, sem aviso de compatibilidade |
| `flutter build web --wasm` completo **na máquina de dev** | ✓ (4 GB) | ⚠️ **OOM no cgroup de 4 GB** (dart2js 2,0 GB + dart2wasm 2,9 GB em paralelo) — na CI (16 GB) não há limite |
| Goldens (`frontend/test/theme/goldens/`) | — | **idênticos pixel a pixel** ao estado pré-migração, salvo o efeito previsto do `dropdown_search` 7 (abaixo) |

### Pacotes

| Pacote | Antes | Depois | Observação |
|---|---|---|---|
| `material_ui` | 1.11.0 (transitivo) | **1.8.0 (direto, versão EXATA)** | Última versão publicada há ≥ 14 dias em 10/11 (1.9–1.11 têm < 14 dias). Sem `^` porque `frontend/pubspec.lock` não é versionado e o pacote publica toda semana. |
| `flutter_form_builder` | 10.3.0+2 | **11.0.0** | já em `material_ui` |
| `form_builder_extra_fields` | 12.2.0 | **13.0.0** | já em `material_ui` (converte o `InputDecoration` para o `dropdown_search`) |
| ↳ `dropdown_search` | 6.0.2 | **7.0.0** | ainda `flutter/material` |
| ↳ `flutter_typeahead` | 5.2.0 | **6.0.0** | ainda `flutter/material`; não depende mais de `flutter_keyboard_visibility` |
| `cupertino_icons` | 2.0.0 | **1.0.9** | exigido por `dropdown_search` 7; nenhum `CupertinoIcons` no código |
| `flutter_keyboard_visibility` (override) | 7.0.1 | **removido** | saiu da árvore (o bloco `dependency_overrides` foi apagado) |
| `cupertino_ui` (transitivo) | 1.1.6 | 1.1.6 | ⚠️ publicado em 03/11 (< 14 dias) — já estava no lock antes desta fase; não foi fixado (seria um novo `dependency_overrides`) |

Ficam **legacy** (`flutter/material`), sem versão `material_ui` publicada: `sidebarx`, `printing`, `flutter_markdown`
(descontinuado; `flutter_markdown_plus` também é legacy), `flutter_map` (+ `_marker_cluster`/`_popup`),
`dropdown_search` 7 (a 8 migrou, mas `form_builder_extra_fields` 13 exige `^7`), `flutter_typeahead` 6,
`responsive_framework`, `carousel_slider`, `form_builder_validators`, `flutter_localization`.

### O que mudou no código

1. **Imports** — `fvm dart fix --apply --code=migrate_design_widgets`: **161 arquivos** (144 `frontend/lib/` + 17 `frontend/test/`), 1 linha
   cada (`flutter/material.dart` → `material_ui/material_ui.dart`). Conferido contra o backup: nenhuma outra linha mudou;
   `main.dart`/`env_config.dart` só o import; nada em `supabase/`, `scripts/`, `.env*`.
2. **[frontend/lib/theme/app_theme_legacy.dart](../../frontend/lib/theme/app_theme_legacy.dart)** (novo):
   - `AppLegacyTheme.current` — `ThemeData` **legacy** gêmeo de `AppTheme.current`, construído dos mesmos tokens
     (`AppColors`/`AppTypography`), linha a linha (só os tipos Material prefixados `legacy.`). Segue a paleta corrente,
     clara ou escura, sem nada a fazer.
   - `LegacyMaterialScope` — dá aos widgets legacy de `child`: o tema acima, os `MaterialLocalizations`/`CupertinoLocalizations`
     **legacy** (`Localizations.override`, herda a locale) e, se `material: true` (padrão), um `Material` legacy
     transparente.
   - `AppLegacyTheme.dropdownSearchBoxDecoration()` — `InputDecoration` legacy do campo de busca dos popups
     `dropdown_search` (antigo `_searchBoxDecoration` de `nouvelle_facture_page.dart`).
3. **`my_app.dart`** — `localizationsDelegates: GlobalMaterialLocalizations.delegates` (do `material_ui`; import de
   `flutter_localizations` retirado — senão `ambiguous_import`) e `builder:` envolto em
   `LegacyMaterialScope(material: false, …)` **por fora** do `ResponsiveBreakpoints` → todas as rotas, diálogos e overlays.
4. **Em cada uso de pacote legacy** (`LegacyMaterialScope` local, para o widget se bastar sozinho — testes, overlays):
   `SidebarX` (app_sidebar), os 4 `PdfPreview` (EDL, bail, vétusté, résiliation), os 3 `MarkdownBody`
   (`NotificationCard` + 2 em `CommunicationPage`, `material: false`), `RichAttributionWidget` (mapa, `material: false`),
   os 2 `FormBuilderSearchableDropdown` (nouvelle facture).
5. **Sentido inverso** — o `ListTile` (material_ui) devolvido pelo `itemBuilder` dos 2 `FormBuilderTypeAhead`
   (fournisseurs, creer_piece) agora vem dentro de um `Material(type: MaterialType.transparency)` **material_ui**: a
   caixa de sugestões é um `Material` legacy, e um `InkWell`/`ListTile` só reconhece um `Material` do **seu** tipo
   (senão « No Material widget found » em debug / ink no lugar errado em release).
6. **`SidebarXTheme`** — `hoverTextStyle` e `hoverIconTheme` agora explícitos (`AppColors.primary`). O fallback do
   sidebarx é `Theme.of(context).primaryColor`, que o `ThemeData` legacy deriva como **`surface` no tema escuro**: o
   rótulo sobrevoado ficava invisível no « Sombre » (bug **pré-existente**, corrigido de passagem; em claro nada muda).
7. **`dropdown_search` 7** — com o campo **vazio**, a v7 não põe filho nenhum no `InputDecorator` (a v6 punha um
   `Text('')`) → o campo ficava **8 px mais baixo** que os vizinhos. `dropdownBuilder: (context, v) => Text(v?.x ?? '')`
   nos 2 campos restaura a altura (verificado no golden).

### Por que não só o `MaterialUiCompatibilityBridge`

O bridge oficial (`@Deprecated` desde a publicação) recopia **só** `colorScheme`, `textTheme`, `visualDensity`,
`platform`. **Contra-prova feita**: trocando temporariamente `AppLegacyTheme.current` pelo equivalente do bridge, os
goldens mudaram em 6 das 8 pranchas legacy — campo do `dropdown_search` volta a « sublinhado » cinza, busca do popup sem
fundo nem borda, rótulos com outra cor. Além disso o bridge **não** fornece um `Material` legacy (os `InkWell` do
sidebarx/dropdown_search exigem um). Por isso o projeto não usa o bridge (nenhum `deprecated_member_use`).

### Testes adicionados

- [frontend/test/theme/legacy_theme_parity_test.dart](../../frontend/test/theme/legacy_theme_parity_test.dart) (CI) — para as **4 paletas
  integradas**, compara `AppLegacyTheme.current` × `AppTheme.current`: cores base e derivadas que os pacotes leem
  (`primaryColor`, `cardColor`, `canvasColor`, `hoverColor`, `primaryIconTheme`…), `colorScheme`, `textTheme`,
  `inputDecorationTheme` (bordas incl. raio), card/divider/chip/dialog/snackBar/tabBar/drawer, e os 4 `*ButtonTheme`
  resolvidos em 4 estados. **Mutação verificada**: alterar `fillColor`/espessura de borda só no legacy → 4 falhas. +1 teste
  de que `LegacyMaterialScope` dá o tema escuro + localizações legacy em francês, e que as localizações **material_ui**
  também são francesas (`Annuler`).
- [frontend/test/theme/legacy_packages_gallery_test.dart](../../frontend/test/theme/legacy_packages_gallery_test.dart) (fora da CI,
  `--dart-define=THEME_GALLERY=true`) — pranchas Ardoise + Sombre: sidebar recolhida com hover + badge, `NotificationCard`
  com Markdown, `PdfPreview` (barra de ações; canal `printing` simulado), typeahead aberto, dropdown pesquisável aberto,
  date picker aberto → `frontend/test/theme/goldens/legacy_*.png`. Em debug, serve também de detector de `Material`/localizações
  faltando.

### Verificação visual (goldens)

Gerados **antes** (código ainda em `flutter/material`) e **depois**, comparados pixel a pixel (RGB):
- `theme_ardoise/sombre`, `legacy_shell_*` (sidebar, Markdown, PdfPreview), `legacy_typeahead_*`, `legacy_date_*`:
  **idênticos** (0 pixel diferente), em claro e escuro.
- `legacy_dropdown_*`: diferença só no popup — o teste passou a usar a decoração **real** do app
  (`dropdownSearchBoxDecoration`, mais densa) e a moldura/sombra do menu da v7; fundo, campo de busca preenchido com
  borda arrondie e cores do tema iguais. Campo fechado: mesma altura de antes.
- Limitação: no ambiente de teste as fontes Google não carregam (texto em blocos) — os goldens validam **cores,
  superfícies, bordas e dimensões**, não a tipografia.

### Memória (atualiza a seção « Memória » acima)

O programa ficou maior (duas cópias da biblioteca Material). Medido em 10/11:
- `flutter build web` JS: com o *wasm dry run* (padrão, roda em paralelo) **estoura 4 GB** → usar
  `--no-wasm-dry-run` localmente (pico 2,0 GB com `--old_gen_heap_size=2600`).
- `flutter build web --wasm`: dart2js (~2,0 GB) + dart2wasm (~2,9 GB) em paralelo → **OOM em 4 GB** mesmo com heap 1300
  (a memória extra é nativa, `wasm-opt`). Validação local feita compilando o wasm **sozinho** com os mesmos flags:
  ```bash
  systemd-run --user --scope -E DART_VM_OPTIONS=--old_gen_heap_size=2600 -p MemoryMax=4G -p MemorySwapMax=512M -- \
    $PWD/.fvm/flutter_sdk/bin/cache/dart-sdk/bin/dart compile wasm \
    --packages=$PWD/.dart_tool/package_config.json \
    --extra-compiler-option=--platform=$PWD/.fvm/flutter_sdk/bin/cache/flutter_web_sdk/kernel/dart2wasm_platform.dill \
    -Ddart.vm.product=true -DENV=prod -O2 --strip-wasm --no-source-maps --minify \
    -o /tmp/wasm/main.dart.wasm .dart_tool/flutter_build/<hash>/main.dart   # gerado por um build web anterior
  ```
  O build `--wasm` completo precisa de ~5 GB (ok na CI).

### Smoke test do build (headless Chromium)

Build `--profile` (JS) servido localmente e aberto em Chromium headless, claro e escuro (`flutter.theme_choice=sombre`
pré-gravado no localStorage): home pública renderiza (sidebar `sidebarx` + interrupteur claro/escuro + cards), **nenhuma
exceção não capturada**, cores do Sombre corretas.

⚠️ **Bug pré-existente, sem relação com a migração** (encontrado no smoke test): com o `.env.prod` atual o app **não
inicia** (tela branca, `Assertion failed: "SUPA_URL variable not found"`). Em `frontend/lib/config/env_config.dart` (alterado por
outra sessão, ainda não commitado), `dotenv.get('SUPA_URL_CLOUD', fallback: dotenv.get('SUPA_URL'))` avalia o
`fallback` **sempre** — e o `.env.prod` não tem mais `SUPA_URL`. Correção sugerida: `dotenv.maybeGet('SUPA_URL_CLOUD')
?? dotenv.get('SUPA_URL')` (idem `SUP_ANNON_KEY`). Não corrigido aqui (arquivo fora do escopo desta fase); para o smoke
test, as duas chaves foram acrescentadas **só na cópia do build no scratchpad**.

### Falta testar à mão (claro **e** escuro, desktop e < 600 px)

- **Sidebar**: item selecionado, **hover com a barra aberta** (rótulo agora visível no Sombre), recolhida + tooltip,
  badges, interrupteur claro/escuro, busca no cabeçalho.
- **PdfPreview**: EDL, bail, vétusté, résiliation — barra de ações (impressão/partilha), fundo, sombra; botão « Signer ».
- **Markdown**: Communication (aperçu `selectable` → menu de seleção/cópia em francês) e notificações no dashboard; links.
- **Nouvelle facture**: os 2 dropdowns pesquisáveis (abrir, buscar, escolher, limpar, desabilitado), altura igual aos
  outros campos.
- **Typeahead**: catégorie de fournisseur, nom de pièce — hover/teclado na lista, seleção.
- **Mapa**: atribuição IGN aberta/fechada.
- **Date pickers** do FormBuilder (francês), `PhoneField`, carrossel, recorte de assinatura.
- Mudança de tema com páginas abertas (`_onThemeChanged`): sidebar/PDF/Markdown devem trocar de cor junto.
- Builds Android/iOS/desktop continuam não validados.

### Pendências atualizadas

- Itens **3** (migração `material_ui`) e **5** (override `flutter_keyboard_visibility`) da lista « Pendências »: **feitos**.
- `flutter_markdown` descontinuado: segue legacy (o substituto também é legacy) — coberto por `LegacyMaterialScope`.
- Quando um pacote legacy migrar para `material_ui`: retirar o `LegacyMaterialScope` do uso dele; quando **nenhum**
  restar, apagar `app_theme_legacy.dart`, o teste de paridade e o scope do `MaterialApp.builder`.
- `dropdown_search` 8 (já `material_ui`) virá com um `form_builder_extra_fields` futuro; rever então o
  `dropdownSearchBoxDecoration` e o `dropdownBuilder`.
- Subir `material_ui` periodicamente (versão exata no `frontend/pubspec.yaml`), respeitando a carência de 14 dias.
