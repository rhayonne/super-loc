import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:form_builder_extra_fields/form_builder_extra_fields.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:habitafrance/data/models/notification_model.dart';
import 'package:habitafrance/presentation/nav/app_sidebar.dart';
import 'package:habitafrance/presentation/widgets/notification_card.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_palette.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_theme.dart';
import 'package:habitafrance/theme/app_theme_legacy.dart';
import 'package:habitafrance/theme/theme_controller.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// **Planche de contrôle visuel des paquets tiers** (sidebarx, flutter_markdown,
/// printing, dropdown_search, flutter_typeahead, sélecteur de date).
///
/// Complète `dark_gallery_golden_test.dart` : celle-ci ne montre que nos propres
/// composants, alors que ce sont les **paquets tiers** qui risquent de perdre le
/// thème (clair ET sombre) — ils lisent `Theme.of` de `flutter/material`, pas
/// celui de `material_ui` (voir docs/infra/FLUTTER_UPGRADE.md, « Fase 2 »).
///
/// ```
/// fvm flutter test test/theme/legacy_packages_gallery_test.dart \
///   --dart-define=THEME_GALLERY=true --update-goldens
/// ```
/// puis ouvrir `test/theme/goldens/legacy_*.png`.
///
/// Hors CI (même interrupteur `THEME_GALLERY` que l'autre planche). En mode
/// debug, la planche sert aussi de **détecteur** : un widget sans ancêtre
/// `Material`/`MaterialLocalizations` du bon « côté » lève une assertion ici.
const _galerieActive = bool.fromEnvironment('THEME_GALLERY');

const _palettes = <String, AppPalette>{
  'sombre': AppPalettes.sombre,
  'ardoise': AppPalettes.ardoise,
};

/// Même configuration que `MyApp` (délégués + builder).
Widget _app(Widget home) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.current,
  locale: const Locale('fr'),
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  supportedLocales: const [Locale('fr'), Locale('en')],
  builder: (context, child) =>
      LegacyMaterialScope(material: false, child: child!),
  home: home,
);

final _notification = NotificationModel(
  id: 1,
  proprietaireId: 'p',
  recipientId: 'p',
  type: 'admin_message',
  title: 'Message de l\'administrateur',
  body: '## Titre Markdown\n\n'
      'Un paragraphe avec du **gras**, de l\'*italique* et un '
      '[lien](https://example.org).\n\n'
      '- premier point\n- second point\n\n'
      '> une citation\n\n'
      'Du `code en ligne`.',
  isRead: false,
  createdAt: DateTime(2026, 11, 10, 9, 30),
);

Future<void> _setView(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  final initiale = ThemeController.instance.value;
  tearDown(() => ThemeController.instance.value = initiale);

  // `printing` passe par un canal natif : info → impression/partage
  // « disponibles » pour que la barre d'actions s'affiche ; le rendu des pages
  // n'aboutit jamais (le chargement reste affiché), c'est la barre qu'on regarde.
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('net.nfet.printing'),
            (call) async {
      if (call.method == 'printingInfo') {
        return <String, dynamic>{
          'canPrint': true,
          'canShare': true,
          'canRaster': true,
        };
      }
      return null;
    });
  });

  for (final entree in _palettes.entries) {
    testWidgets('paquets — sidebar, markdown, pdf — ${entree.key}',
        (tester) async {
      ThemeController.instance.value = entree.value;
      await _setView(tester, const Size(1000, 760));
      final controller = SidebarXController(selectedIndex: 1);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSidebar(
                  controller: controller,
                  showToggleButton: false,
                  items: [
                    badgedSidebarItem(
                        icon: Icons.dashboard_outlined,
                        label: 'Vue générale',
                        extended: false),
                    badgedSidebarItem(
                        icon: Icons.apartment_outlined,
                        label: 'Immeubles',
                        extended: false),
                    badgedSidebarItem(
                        icon: Icons.forum_outlined,
                        label: 'Interactions',
                        count: 3,
                        extended: false),
                  ],
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        NotificationCard(notification: _notification),
                        const SizedBox(height: AppSpacing.md),
                        Expanded(
                          child: LegacyMaterialScope(
                            child: PdfPreview(
                            build: (_) async {
                              final doc = pw.Document()
                                ..addPage(pw.Page(
                                    build: (_) => pw.Text('Document')));
                              return doc.save();
                            },
                            canDebug: false,
                            pdfFileName: 'apercu.pdf',
                            loadingWidget: Center(
                              child: Text('Chargement du document…',
                                  style: TextStyle(
                                      color: AppColors.onSurfaceVariant)),
                            ),
                          ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      // Survol d'un élément NON sélectionné de la barre (style de survol).
      final gesture =
          await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(tester.getCenter(find.byIcon(Icons.dashboard_outlined)));
      await tester.pump(const Duration(milliseconds: 300));

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/legacy_shell_${entree.key}.png'),
      );
    }, skip: !_galerieActive);

    testWidgets('paquets — formulaires (typeahead, dropdown, date) — '
        '${entree.key}', (tester) async {
      ThemeController.instance.value = entree.value;
      await _setView(tester, const Size(1000, 760));

      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: FormBuilder(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          FormBuilderTypeAhead<String>(
                            name: 'categorie',
                            decoration: const InputDecoration(
                              labelText: 'Catégorie',
                              suffixIcon: Icon(Icons.arrow_drop_down),
                            ),
                            suggestionsCallback: (q) => const [
                              'Électricité',
                              'Plomberie',
                              'Syndic / Copropriété',
                            ],
                            itemBuilder: (context, item) => Material(
                              type: MaterialType.transparency,
                              child: ListTile(
                                dense: true,
                                title: Text(item),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(
                      child: Column(
                        children: [
                          LegacyMaterialScope(
                            child: FormBuilderSearchableDropdown<String>(
                              name: 'immeuble',
                              items: const ['Les Tilleuls', 'Le Moulin'],
                              dropdownBuilder: (context, v) => Text(v ?? ''),
                              decoration: const InputDecoration(
                                  labelText: 'Immeuble'),
                              popupProps: PopupProps.menu(
                                showSearchBox: true,
                                searchFieldProps: TextFieldProps(
                                  decoration: AppLegacyTheme
                                      .dropdownSearchBoxDecoration(),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          FormBuilderDateTimePicker(
                            name: 'date',
                            inputType: InputType.date,
                            initialDate: DateTime(2026, 11, 10),
                            decoration:
                                const InputDecoration(labelText: 'Date'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Ouvre les suggestions du typeahead.
      await tester.tap(find.byType(TextField).first);
      await tester.enterText(find.byType(TextField).first, 'e');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 300));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/legacy_typeahead_${entree.key}.png'),
      );

      // Ferme les suggestions, puis ouvre le menu du dropdown pesquisable.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byType(FormBuilderSearchableDropdown<String>));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 300));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/legacy_dropdown_${entree.key}.png'),
      );
      // Ferme le menu (Échap = barrière du popup).
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 600));

      // Ouvre le sélecteur de date (libellés en français attendus).
      await tester.tap(find.byType(FormBuilderDateTimePicker));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 300));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/legacy_date_${entree.key}.png'),
      );
    }, skip: !_galerieActive);
  }
}
