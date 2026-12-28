// Widget checks for the Stock tab's Check Availability screen and its
// Variation detail screen. The catalogue search / per-variation stock
// lookup tests below were moved here unchanged in intent from
// home_screen_test.dart when the Check Availability card moved off the
// Home screen into its own Stock tab.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:anc_fabrics/localization/app_translations_delegate.dart';
import 'package:anc_fabrics/models/auth/auth_session.dart';
import 'package:anc_fabrics/models/business_central/business_central_item_search_group.dart';
import 'package:anc_fabrics/models/local_customer_profile.dart';
import 'package:anc_fabrics/models/support_region.dart';
import 'package:anc_fabrics/screens/check_availability_screen.dart';
import 'package:anc_fabrics/screens/scan_stock_screen.dart';
import 'package:anc_fabrics/screens/variation_detail_screen.dart';
import 'package:anc_fabrics/services/anc_api_client.dart';
import 'package:anc_fabrics/services/auth_service.dart';
import 'package:anc_fabrics/services/item_catalogue_search_service.dart';
import 'package:anc_fabrics/services/local_customer_profile_store.dart';
import 'package:anc_fabrics/services/phone_launcher.dart';
import 'package:anc_fabrics/services/stock_lookup_service.dart';
import 'package:anc_fabrics/services/support_region_service.dart';
import 'package:anc_fabrics/services/whatsapp_launcher.dart';
import 'package:anc_fabrics/theme/app_colors.dart';
import 'package:anc_fabrics/widgets/availability_search_card.dart';
import 'package:anc_fabrics/widgets/custom_bottom_nav.dart';
import 'package:anc_fabrics/widgets/stock_availability_widgets.dart';
import 'package:anc_fabrics/widgets/swipe_between_hint.dart';
import 'package:anc_fabrics/widgets/swipe_to_check.dart';

import 'helpers/fake_auth_session_store.dart';
import 'helpers/fake_item_catalogue_search_service.dart';
import 'helpers/fake_local_customer_profile_store.dart';
import 'helpers/fake_stock_lookup_service.dart';
import 'helpers/fake_url_launcher_client.dart';

/// An http.Client that fails the test if it is ever called — this screen
/// only reads the persisted session (a local secure-storage read) through
/// [AuthService.currentSession], never the network.
class _ShouldNeverBeCalledHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw StateError('CheckAvailabilityScreen must not call the auth API.');
  }

  @override
  void close() {}
}

AuthService _authServiceFor({AuthSession? session}) {
  final store = FakeAuthSessionStore();
  if (session != null) store.seed(session);
  return AuthService(
    apiClient: AncApiClient(httpClient: _ShouldNeverBeCalledHttpClient()),
    sessionStore: store,
  );
}

AuthSession _session({
  String country = 'AE',
  String username = 'Mona Tarek',
  String? bcCustomerNo,
}) {
  return AuthSession(
    token: 'synthetic-id|synthetic-secret',
    userId: 7,
    username: username,
    phone: '+9715xxxxxxxx',
    country: country,
    clientId: 'ANCNAJJAR',
    mustChangePassword: false,
    bcCustomerNo: bcCustomerNo,
  );
}

/// Builds a single-variation exact-commonItemNo match — [commonItemNo] and
/// [itemNo] default to the same value so "search X" resolves straight to
/// one variation whose itemNo is also X.
ItemCatalogueExactMatch _singleVariationExactMatch(
  String commonItemNo, {
  String? itemNo,
  String? description,
}) {
  final resolvedItemNo = itemNo ?? commonItemNo;
  return ItemCatalogueExactMatch(
    commonItemNo,
    BusinessCentralItemSearchGroup(
      commonItemNo: commonItemNo,
      totalInventory: 0,
      variations: [
        BusinessCentralItemVariation(
          id: 'id-$resolvedItemNo',
          itemNo: resolvedItemNo,
          commonItemNo: commonItemNo,
          description: description,
        ),
      ],
    ),
  );
}

/// Pulls [itemNo]'s row far enough to snip the thread, then settles.
Future<void> _swipeToCheck(
  WidgetTester tester,
  String itemNo, {
  double dx = 160,
}) async {
  final row = find.byKey(ValueKey('variation-$itemNo'));
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.drag(row, Offset(dx, 0));
  await tester.pumpAndSettle();
}

/// Swipes the open variation page by [dx] (negative is a swipe to the left).
Future<void> _swipePage(WidgetTester tester, double dx) async {
  await tester.drag(
    find.byKey(const ValueKey('variation-detail-item-no')),
    Offset(dx, 0),
  );
  await tester.pumpAndSettle();
}

/// Swipes every row that has not been checked yet.
Future<void> _swipeAll(WidgetTester tester, {double dx = 160}) async {
  final itemNos = [
    for (final arrows in tester.widgetList<SwipeToCheckArrows>(
      find.byType(SwipeToCheckArrows),
    ))
      (arrows.key! as ValueKey<String>).value.replaceFirst(
        'variation-swipe-',
        '',
      ),
  ];
  expect(itemNos, isNotEmpty);
  for (final itemNo in itemNos) {
    await _swipeToCheck(tester, itemNo, dx: dx);
  }
}

/// Taps a failed variation's inline "Retry" button (keyed
/// `variation-check-<itemNo>`) and settles. (This button
/// only appears after a failed lookup.)
Future<void> _tapRetry(WidgetTester tester, String itemNo) async {
  final finder = find.byKey(ValueKey('variation-check-$itemNo'));
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// The background colour of a resolved variation status badge — [suffix]
/// is `'available'`, `'low'`, or `'out'`.
Color? _pillColor(WidgetTester tester, String suffix) {
  final container = tester.widget<Container>(
    find
        .descendant(
          of: find.byKey(ValueKey('variation-status-$suffix')),
          matching: find.byType(Container),
        )
        .first,
  );
  return (container.decoration as BoxDecoration?)?.color;
}

Future<void> _pumpStockScreen(
  WidgetTester tester,
  double width, {
  StockLookupService? checkAvailabilityService,
  ItemCatalogueSearchService? catalogueSearchService,
  AuthService? authService,
  PhoneLauncher? phoneLauncher,
  WhatsAppLauncher? whatsAppLauncher,
  SupportRegionService regionService = const SupportRegionService(),
  Locale locale = const Locale('en'),
  double height = 800,
  bool swipeToCheckEnabled = true,
  LocalCustomerProfileStore? localProfileStore,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
      localizationsDelegates: const [
        AppTranslationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: CheckAvailabilityScreen(
        catalogueSearchService:
            catalogueSearchService ?? FakeItemCatalogueSearchService(),
        stockLookupService:
            checkAvailabilityService ?? FakeStockLookupService(),
        authService: authService ?? _authServiceFor(),
        regionService: regionService,
        phoneLauncher: phoneLauncher ?? const PhoneLauncher(),
        whatsAppLauncher: whatsAppLauncher ?? const WhatsAppLauncher(),
        swipeToCheckEnabled: swipeToCheckEnabled,
        localProfileStore: localProfileStore ?? FakeLocalCustomerProfileStore(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Catalogue search shows a validation error on empty input without '
    'calling the API',
    (tester) async {
      final catalogueSearchService = FakeItemCatalogueSearchService();
      await _pumpStockScreen(
        tester,
        390,
        catalogueSearchService: catalogueSearchService,
      );

      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pump();

      expect(find.text('Please enter a catalogue code.'), findsOneWidget);
      expect(catalogueSearchService.callCount, 0);
    },
  );

  testWidgets(
    'Catalogue search resolves an exact match, and selecting its only '
    'variation shows a success result',
    (tester) async {
      final gate = Completer<void>();
      final catalogueSearchService = FakeItemCatalogueSearchService()
        ..gate = gate
        ..defaultResultBuilder = (query) =>
            _singleVariationExactMatch(query, description: 'Test Fabric');
      final stockLookupService = FakeStockLookupService()
        ..defaultResultBuilder = (rawCode) => StockLookupSuccess(
          rawCode,
          scannedAt: DateTime(2026, 1, 1),
          description: 'Test Fabric',
          availabilityByLocation: const [
            StockLocationAvailability(
              locationCode: 'LOC-01',
              remainingQuantity: 150,
              unitOfMeasureCode: 'MT',
            ),
          ],
        );
      await _pumpStockScreen(
        tester,
        390,
        catalogueSearchService: catalogueSearchService,
        checkAvailabilityService: stockLookupService,
      );

      await tester.enterText(find.byType(TextField), 'TEST-ITEM-01');
      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pump();

      // The search action in the header turns into a spinner.
      expect(
        find.descendant(
          of: find.byType(AvailabilitySearchCard),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(catalogueSearchService.calls, ['TEST-ITEM-01']);

      gate.complete();
      await tester.pumpAndSettle();
      expect(
        stockLookupService.calls,
        isEmpty,
        reason: 'stock is only checked once the user swipes the variation',
      );

      await _swipeToCheck(tester, 'TEST-ITEM-01');

      expect(stockLookupService.calls, ['TEST-ITEM-01']);
      // The variation's own description is shown as the row subtitle.
      expect(find.textContaining('Test Fabric'), findsWidgets);
      // One combined status pill — green (150 m MT, above the threshold) —
      // never a per-location breakdown and never the real quantity.
      expect(
        find.byKey(const ValueKey('variation-status-available')),
        findsOneWidget,
      );
      expect(_pillColor(tester, 'available'), AppColors.stockBadgeAvailableBg);
      expect(find.text('Available'), findsOneWidget);
      expect(find.text('LOC-01'), findsNothing);
      expect(find.textContaining('150'), findsNothing);
    },
  );

  testWidgets('Catalogue search shows a no-match state for unknown codes', (
    tester,
  ) async {
    final catalogueSearchService = FakeItemCatalogueSearchService()
      ..defaultResultBuilder = ItemCatalogueNoResults.new;
    await _pumpStockScreen(
      tester,
      390,
      catalogueSearchService: catalogueSearchService,
    );

    await tester.enterText(find.byType(TextField), 'UNKNOWN-CODE');
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();

    expect(find.text('No catalogue found for "UNKNOWN-CODE".'), findsOneWidget);
  });

  group('Check Availability', () {
    /// Finds the search button's InkWell, scoped to AvailabilitySearchCard
    /// so it is never confused with any other card's tap target — stable
    /// across loading/idle states, unlike `find.byIcon(Icons.search_rounded)`
    /// which disappears once the button swaps to a spinner.
    final searchButtonFinder = find.descendant(
      of: find.byType(AvailabilitySearchCard),
      matching: find.byType(InkWell),
    );

    group('catalogue search', () {
      testWidgets('surrounding whitespace is trimmed before searching', (
        tester,
      ) async {
        final catalogueSearchService = FakeItemCatalogueSearchService();
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
        );

        await tester.enterText(find.byType(TextField), '  TEST-ITEM-01  ');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();

        expect(catalogueSearchService.calls, ['TEST-ITEM-01']);
      });

      testWidgets('a meaningful internal space is preserved exactly', (
        tester,
      ) async {
        final catalogueSearchService = FakeItemCatalogueSearchService();
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
        );

        await tester.enterText(find.byType(TextField), '  1038 01  ');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();

        expect(catalogueSearchService.calls, ['1038 01']);
      });

      testWidgets(
        'duplicate submissions are prevented while a search is active',
        (tester) async {
          final gate = Completer<void>();
          final catalogueSearchService = FakeItemCatalogueSearchService()
            ..gate = gate;
          await _pumpStockScreen(
            tester,
            390,
            catalogueSearchService: catalogueSearchService,
          );

          await tester.enterText(find.byType(TextField), 'ITEM-DUP');
          await tester.tap(searchButtonFinder);
          await tester.pump();

          expect(catalogueSearchService.callCount, 1);

          // A further tap while loading (the button now shows a spinner,
          // onTap: null) must not start a second search.
          await tester.tap(searchButtonFinder, warnIfMissed: false);
          await tester.pump();

          expect(catalogueSearchService.callCount, 1);

          gate.complete();
          await tester.pumpAndSettle();
        },
      );

      testWidgets(
        'keyboard submission and the search button use the same search '
        'logic',
        (tester) async {
          final catalogueSearchService = FakeItemCatalogueSearchService()
            ..defaultResultBuilder = _singleVariationExactMatch;
          await _pumpStockScreen(
            tester,
            390,
            catalogueSearchService: catalogueSearchService,
          );

          await tester.enterText(find.byType(TextField), 'ITEM-KB');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();

          expect(catalogueSearchService.calls, ['ITEM-KB']);
          expect(
            find.byKey(const ValueKey('variation-ITEM-KB')),
            findsOneWidget,
            reason:
                'the default exact-match fixture always yields a resolved '
                'group, whichever code path triggered the search',
          );
        },
      );

      testWidgets('HTTP 401 (session expiry) shows no local error card', (
        tester,
      ) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = ItemCatalogueSessionExpired.new;
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
        );

        await tester.enterText(find.byType(TextField), 'ITEM-401');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();

        expect(
          find.text('Something went wrong while searching. Please try again.'),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('HTTP 502 / a network failure shows a retryable error', (
        tester,
      ) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = ItemCatalogueRetryableFailure.new;
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
        );

        await tester.enterText(find.byType(TextField), 'ITEM-502');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();

        expect(
          find.text('Something went wrong while searching. Please try again.'),
          findsOneWidget,
        );
      });

      testWidgets('HTTP 503 shows a distinct temporarily-unavailable error', (
        tester,
      ) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = ItemCatalogueTemporarilyUnavailable.new;
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
        );

        await tester.enterText(find.byType(TextField), 'ITEM-503');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();

        expect(find.text('Temporarily unavailable.'), findsOneWidget);
      });

      testWidgets(
        'retry after a search failure sends a new API request and no mock '
        'result is ever shown',
        (tester) async {
          final catalogueSearchService = FakeItemCatalogueSearchService()
            ..defaultResultBuilder = ItemCatalogueRetryableFailure.new;
          await _pumpStockScreen(
            tester,
            390,
            catalogueSearchService: catalogueSearchService,
          );

          await tester.enterText(find.byType(TextField), 'ITEM-RETRY');
          await tester.tap(find.byIcon(Icons.search_rounded));
          await tester.pumpAndSettle();

          expect(catalogueSearchService.callCount, 1);
          expect(
            find.text(
              'Something went wrong while searching. Please try again.',
            ),
            findsOneWidget,
          );

          catalogueSearchService.defaultResultBuilder =
              _singleVariationExactMatch;
          await tester.tap(find.byIcon(Icons.search_rounded));
          await tester.pumpAndSettle();

          expect(catalogueSearchService.callCount, 2);
          expect(
            find.byKey(const ValueKey('variation-ITEM-RETRY')),
            findsOneWidget,
          );
          expect(
            find.text(
              'Something went wrong while searching. Please try again.',
            ),
            findsNothing,
          );
        },
      );

      testWidgets(
        'starting a new search clears a previous selection and result',
        (tester) async {
          final catalogueSearchService = FakeItemCatalogueSearchService()
            ..defaultResultBuilder = _singleVariationExactMatch;
          final stockLookupService = FakeStockLookupService()
            ..defaultResultBuilder = (rawCode) => StockLookupSuccess(
              rawCode,
              scannedAt: DateTime(2026, 1, 1),
              availabilityByLocation: const [
                StockLocationAvailability(
                  locationCode: 'LOC-01',
                  remainingQuantity: 150,
                  unitOfMeasureCode: 'MT',
                ),
              ],
            );
          await _pumpStockScreen(
            tester,
            390,
            catalogueSearchService: catalogueSearchService,
            checkAvailabilityService: stockLookupService,
          );

          await tester.enterText(find.byType(TextField), 'ITEM-A');
          await tester.tap(find.byIcon(Icons.search_rounded));
          await tester.pumpAndSettle();
          await _swipeToCheck(tester, 'ITEM-A');

          expect(
            find.byKey(const ValueKey('variation-ITEM-A')),
            findsOneWidget,
          );
          expect(find.text('Available'), findsOneWidget);

          await tester.enterText(find.byType(TextField), 'ITEM-B');
          await tester.tap(find.byIcon(Icons.search_rounded));
          await tester.pumpAndSettle();
          await _swipeToCheck(tester, 'ITEM-B');

          // ITEM-A's block and result are gone; only ITEM-B remains, with
          // its own check (one status, not two).
          expect(find.byKey(const ValueKey('variation-ITEM-A')), findsNothing);
          expect(
            find.byKey(const ValueKey('variation-ITEM-B')),
            findsOneWidget,
          );
          expect(find.text('Available'), findsOneWidget);
          expect(stockLookupService.calls, ['ITEM-A', 'ITEM-B']);
        },
      );

      testWidgets(
        'an exact commonItemNo match shows only that group\'s variations, '
        'never other groups the search also returned',
        (tester) async {
          final catalogueSearchService = FakeItemCatalogueSearchService()
            ..defaultResultBuilder = (query) => ItemCatalogueExactMatch(
              query,
              const BusinessCentralItemSearchGroup(
                commonItemNo: '1012',
                totalInventory: 2523.9,
                variations: [
                  BusinessCentralItemVariation(id: 'id-1', itemNo: '1012A01'),
                  BusinessCentralItemVariation(id: 'id-2', itemNo: '1012A02'),
                ],
              ),
            );
          await _pumpStockScreen(
            tester,
            390,
            catalogueSearchService: catalogueSearchService,
          );

          await tester.enterText(find.byType(TextField), '1012');
          await tester.tap(find.byIcon(Icons.search_rounded));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('variation-1012A01')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('variation-1012A02')),
            findsOneWidget,
          );
          // Each variation block names its catalogue in its own subtitle.
          expect(find.textContaining('Catalogue 1012'), findsNWidgets(2));
          expect(find.text('Matching catalogues'), findsNothing);
        },
      );

      testWidgets('no exact commonItemNo match shows every returned group as a '
          'suggestion', (tester) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = (query) => ItemCatalogueSuggestions(query, [
            const BusinessCentralItemSearchGroup(
              commonItemNo: '1101',
              totalInventory: 40,
              variations: [
                BusinessCentralItemVariation(id: 'id-1', itemNo: '110120'),
              ],
            ),
            const BusinessCentralItemSearchGroup(
              commonItemNo: '1610',
              totalInventory: 12,
              variations: [
                BusinessCentralItemVariation(id: 'id-2', itemNo: '161012'),
              ],
            ),
          ]);
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
        );

        await tester.enterText(find.byType(TextField), '1012');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();

        expect(find.text('Matching catalogues'), findsOneWidget);
        expect(find.text('Catalogue 1101'), findsOneWidget);
        expect(find.text('Catalogue 1610'), findsOneWidget);
        expect(find.byKey(const ValueKey('variation-110120')), findsNothing);
      });
    });

    group('variation selection and stock lookup', () {
      testWidgets('each variation is looked up by its own exact itemNo', (
        tester,
      ) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = (query) => ItemCatalogueExactMatch(
            query,
            const BusinessCentralItemSearchGroup(
              commonItemNo: '1012',
              totalInventory: 100,
              variations: [
                BusinessCentralItemVariation(id: 'id-1', itemNo: '1012A01'),
                BusinessCentralItemVariation(id: 'id-2', itemNo: '1012B03'),
              ],
            ),
          );
        final stockLookupService = FakeStockLookupService();
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
          checkAvailabilityService: stockLookupService,
        );

        await tester.enterText(find.byType(TextField), '1012');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        await _swipeAll(tester);

        expect(
          stockLookupService.calls,
          unorderedEquals(['1012A01', '1012B03']),
        );
      });

      testWidgets('resolving a catalogue calls the catalogue search exactly '
          'once (for the original query) and the stock lookup once per '
          'exact itemNo — never a catalogue search for an itemNo', (
        tester,
      ) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = (query) => ItemCatalogueExactMatch(
            query,
            const BusinessCentralItemSearchGroup(
              commonItemNo: '1012',
              totalInventory: 2523.9,
              variations: [
                BusinessCentralItemVariation(id: 'id-1', itemNo: '1012A01'),
                BusinessCentralItemVariation(id: 'id-2', itemNo: '1012A02'),
              ],
            ),
          );
        final stockLookupService = FakeStockLookupService();
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
          checkAvailabilityService: stockLookupService,
        );

        // 1-2. Enter "1012" and tap Search.
        await tester.enterText(find.byType(TextField), '1012');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        await _swipeAll(tester);

        // 3-4. The fake catalogue service resolves to the exact 1012
        // group, and 1012A01 is visible as a variation row.
        expect(find.byKey(const ValueKey('variation-1012A01')), findsOneWidget);

        // 5. Catalogue search was called exactly once, with "1012" only.
        expect(catalogueSearchService.calls, ['1012']);
        // 6-7. Stock lookup was called exactly once per variation, each with
        // its own exact itemNo.
        expect(
          stockLookupService.calls,
          unorderedEquals(['1012A01', '1012A02']),
        );
        // 8. Catalogue search was never called again — in particular
        // never with the selected exact itemNo "1012A01".
        expect(catalogueSearchService.calls, isNot(contains('1012A01')));
      });

      testWidgets('manually typing the exact itemNo and pressing Search calls '
          'catalogue search with it — a distinct user action from tapping '
          'an already-visible variation row', (tester) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = (query) =>
              ItemCatalogueSuggestions(query, const [
                BusinessCentralItemSearchGroup(
                  commonItemNo: '1012',
                  totalInventory: 2523.9,
                  variations: [
                    BusinessCentralItemVariation(id: 'id-1', itemNo: '1012A01'),
                  ],
                ),
              ]);
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
        );

        await tester.enterText(find.byType(TextField), '1012A01');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();

        expect(catalogueSearchService.calls, ['1012A01']);
        expect(find.text('Matching catalogues'), findsOneWidget);
      });

      ItemCatalogueSearchResult fiveVariations(String query) =>
          ItemCatalogueExactMatch(
            query,
            BusinessCentralItemSearchGroup(
              commonItemNo: '1012',
              totalInventory: 0,
              variations: [
                for (var i = 1; i <= 5; i++)
                  BusinessCentralItemVariation(id: 'id-$i', itemNo: '1012A0$i'),
              ],
            ),
          );

      Future<FakeStockLookupService> pumpFive(
        WidgetTester tester, {
        Locale locale = const Locale('en'),
      }) async {
        final service = FakeStockLookupService()
          ..defaultResultBuilder = (rawCode) => StockLookupSuccess(
            rawCode,
            scannedAt: DateTime(2026),
            availabilityByLocation: const [
              StockLocationAvailability(
                locationCode: 'LOC-01',
                remainingQuantity: 150,
                unitOfMeasureCode: 'MT',
              ),
            ],
          );
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: FakeItemCatalogueSearchService()
            ..defaultResultBuilder = fiveVariations,
          checkAvailabilityService: service,
          locale: locale,
        );
        await tester.enterText(find.byType(TextField), '1012');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        return service;
      }

      testWidgets('nothing is checked until a row is swiped, and then only '
          'that row, with a spinner until it resolves', (tester) async {
        final service = await pumpFive(tester);
        expect(service.calls, isEmpty);
        expect(find.text('Available'), findsNothing);

        final gate = Completer<void>();
        service.gate = gate;
        await tester.drag(
          find.byKey(const ValueKey('variation-1012A02')),
          const Offset(160, 0),
        );
        await tester.pump();
        expect(service.calls, ['1012A02']);
        expect(
          find.byKey(const ValueKey('variation-checking-1012A02')),
          findsOneWidget,
        );

        gate.complete();
        await tester.pumpAndSettle();
        expect(service.calls, ['1012A02']);
        expect(find.text('Available'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('variation-swipe-1012A02')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('variation-swipe-1012A01')),
          findsOneWidget,
        );
      });

      testWidgets('a short pull, or one the wrong way, springs back without '
          'checking', (tester) async {
        final service = await pumpFive(tester);
        await _swipeToCheck(tester, '1012A01', dx: 60);
        await _swipeToCheck(tester, '1012A01', dx: -160);
        expect(service.calls, isEmpty);
        expect(find.byIcon(Icons.content_cut_rounded), findsNothing);
      });

      testWidgets('the scissors show while a row is being pulled', (
        tester,
      ) async {
        await pumpFive(tester);
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('variation-1012A01'))),
        );
        await gesture.moveBy(const Offset(30, 0));
        await gesture.moveBy(const Offset(50, 0));
        await tester.pump();
        expect(find.byIcon(Icons.content_cut_rounded), findsOneWidget);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.content_cut_rounded), findsNothing);
      });

      testWidgets('Arabic rows are pulled left, not right', (tester) async {
        final service = await pumpFive(tester, locale: const Locale('ar'));
        expect(
          find.text('اسحب الصنف إلى اليسار لقصّ الخيط والتحقق من التوفر'),
          findsOneWidget,
        );
        await _swipeToCheck(tester, '1012A01');
        expect(service.calls, isEmpty);
        await _swipeToCheck(tester, '1012A01', dx: -160);
        expect(service.calls, ['1012A01']);
      });

      testWidgets('the swipe message shows until every row has been checked', (
        tester,
      ) async {
        final hint = find.byKey(const ValueKey('stock-swipe-hint'));
        await pumpFive(tester);
        expect(
          find.text(
            'Pull an item right to snip the thread and check availability',
          ),
          findsOneWidget,
        );
        await _swipeToCheck(tester, '1012A01');
        expect(hint, findsOneWidget);
        await _swipeAll(tester);
        expect(hint, findsNothing);
      });

      testWidgets('opening a variation checks its siblings at most 3 at a '
          'time, without giving them a status in the list', (tester) async {
        final service = await pumpFive(tester);
        final gate = Completer<void>();
        service.gate = gate;
        await tester.tap(find.byKey(const ValueKey('variation-1012A01')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        // Three of its four siblings, and the page's own lookup.
        expect(service.callCount, 4);

        gate.complete();
        await tester.pumpAndSettle();
        expect(
          service.calls,
          unorderedEquals([for (var i = 1; i <= 5; i++) '1012A0$i']),
        );

        await tester.tap(find.byKey(const ValueKey('stock-header-back')));
        await tester.pumpAndSettle();
        expect(find.text('Available'), findsNothing);
        expect(find.byType(SwipeToCheckArrows), findsNWidgets(5));
      });

      testWidgets('locations are summed into one combined status, never a '
          'per-location breakdown, and the quantity is never shown', (
        tester,
      ) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = _singleVariationExactMatch;
        final stockLookupService = FakeStockLookupService()
          ..defaultResultBuilder = (rawCode) => StockLookupSuccess(
            rawCode,
            scannedAt: DateTime(2026, 1, 1),
            availabilityByLocation: const [
              // Two MT locations that individually sit at/below the 100 m
              // threshold but together (60 + 55 = 115) clear it.
              StockLocationAvailability(
                locationCode: 'LOC-01',
                remainingQuantity: 60,
                unitOfMeasureCode: 'MT',
              ),
              StockLocationAvailability(
                locationCode: 'LOC-02',
                remainingQuantity: 55,
                unitOfMeasureCode: 'MT',
              ),
            ],
          );
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
          checkAvailabilityService: stockLookupService,
        );

        await tester.enterText(find.byType(TextField), 'TEST-ITEM-01');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        await _swipeAll(tester);

        // One combined pill, green (summed 115 m > 100), no location codes,
        // no numbers.
        expect(
          find.byKey(const ValueKey('variation-status-available')),
          findsOneWidget,
        );
        expect(
          _pillColor(tester, 'available'),
          AppColors.stockBadgeAvailableBg,
        );
        expect(find.text('Available'), findsOneWidget);
        expect(find.text('LOC-01'), findsNothing);
        expect(find.text('LOC-02'), findsNothing);
        expect(find.textContaining('60'), findsNothing);
        expect(find.textContaining('55'), findsNothing);
      });

      group('combined status thresholds (quantity never shown)', () {
        Future<void> checkWith(
          WidgetTester tester,
          List<StockLocationAvailability> availability,
        ) async {
          final catalogueSearchService = FakeItemCatalogueSearchService()
            ..defaultResultBuilder = _singleVariationExactMatch;
          final stockLookupService = FakeStockLookupService()
            ..defaultResultBuilder = (rawCode) => StockLookupSuccess(
              rawCode,
              scannedAt: DateTime(2026, 1, 1),
              availabilityByLocation: availability,
            );
          await _pumpStockScreen(
            tester,
            390,
            catalogueSearchService: catalogueSearchService,
            checkAvailabilityService: stockLookupService,
          );

          await tester.enterText(find.byType(TextField), 'ITEM-THRESHOLD');
          await tester.tap(find.byIcon(Icons.search_rounded));
          await tester.pumpAndSettle();
          await _swipeAll(tester);
        }

        Future<void> checkMeters(WidgetTester tester, num quantity) =>
            checkWith(tester, [
              StockLocationAvailability(
                locationCode: 'LOC-01',
                remainingQuantity: quantity,
                unitOfMeasureCode: 'MT',
              ),
            ]);

        // Business rule (meters only): < 10 unavailable, 10..50 low stock
        // (quantity hidden), > 50 available.
        testWidgets('0 m → red "Currently unavailable" pill, no location, '
            'no number', (tester) async {
          await checkMeters(tester, 0);

          expect(find.text('Currently unavailable'), findsOneWidget);
          expect(find.text('Available'), findsNothing);
          expect(find.text('LOC-01'), findsNothing);
          expect(_pillColor(tester, 'out'), AppColors.stockBadgeOutBg);
        });

        testWidgets('9.99 m (just under the unavailable floor) → red '
            '"Currently unavailable" pill, not the quantity', (tester) async {
          await checkMeters(tester, 9.99);

          expect(find.text('Currently unavailable'), findsOneWidget);
          expect(find.textContaining('9.99'), findsNothing);
          expect(_pillColor(tester, 'out'), AppColors.stockBadgeOutBg);
        });

        testWidgets('10 m (the low-stock floor) → yellow "contact the orders '
            'department" pill, not the quantity', (tester) async {
          await checkMeters(tester, 10);

          expect(
            find.text(
              'For more information, please contact the orders department.',
            ),
            findsOneWidget,
          );
          expect(find.text('Available'), findsNothing);
          expect(find.text('LOC-01'), findsNothing);
          expect(_pillColor(tester, 'low'), AppColors.stockBadgeLowBg);
        });

        testWidgets('50 m (the low-stock ceiling) → yellow pill, not the '
            'quantity', (tester) async {
          await checkMeters(tester, 50);

          expect(
            find.text(
              'For more information, please contact the orders department.',
            ),
            findsOneWidget,
          );
          expect(find.text('Available'), findsNothing);
          expect(find.textContaining('50 m'), findsNothing);
          expect(_pillColor(tester, 'low'), AppColors.stockBadgeLowBg);
        });

        testWidgets('50.01 m → green "Available" pill, not the quantity', (
          tester,
        ) async {
          await checkMeters(tester, 50.01);

          expect(find.text('Available'), findsOneWidget);
          expect(find.textContaining('50.01'), findsNothing);
          expect(
            find.text(
              'For more information, please contact the orders department.',
            ),
            findsNothing,
          );
          expect(
            _pillColor(tester, 'available'),
            AppColors.stockBadgeAvailableBg,
          );
        });

        testWidgets('150 m → green "Available" pill, not the quantity', (
          tester,
        ) async {
          await checkMeters(tester, 150);

          expect(find.text('Available'), findsOneWidget);
          expect(find.textContaining('150'), findsNothing);
          expect(
            _pillColor(tester, 'available'),
            AppColors.stockBadgeAvailableBg,
          );
        });

        testWidgets('a non-meters unit with stock → green "Available" pill, '
            'the meters bands do not apply and no quantity is shown', (
          tester,
        ) async {
          await checkWith(tester, const [
            StockLocationAvailability(
              locationCode: 'LOC-01',
              remainingQuantity: 5,
              unitOfMeasureCode: 'YD',
            ),
          ]);

          expect(find.text('Available'), findsOneWidget);
          expect(find.text('5 YD'), findsNothing);
          expect(find.text('LOC-01'), findsNothing);
          expect(
            find.text(
              'For more information, please contact the orders department.',
            ),
            findsNothing,
          );
          expect(
            _pillColor(tester, 'available'),
            AppColors.stockBadgeAvailableBg,
          );
        });

        testWidgets('a non-meters unit summing to zero → red "Currently '
            'unavailable"', (tester) async {
          await checkWith(tester, const [
            StockLocationAvailability(
              locationCode: 'LOC-01',
              remainingQuantity: 0,
              unitOfMeasureCode: 'PCS',
            ),
          ]);

          expect(find.text('Currently unavailable'), findsOneWidget);
          expect(find.text('Available'), findsNothing);
          expect(_pillColor(tester, 'out'), AppColors.stockBadgeOutBg);
        });
      });

      testWidgets(
        'a second tap on Retry while its lookup is in flight does not start '
        'a duplicate',
        (tester) async {
          final catalogueSearchService = FakeItemCatalogueSearchService()
            ..defaultResultBuilder = _singleVariationExactMatch;
          final stockLookupService = FakeStockLookupService()
            ..defaultResultBuilder = StockLookupRetryableFailure.new;
          await _pumpStockScreen(
            tester,
            390,
            catalogueSearchService: catalogueSearchService,
            checkAvailabilityService: stockLookupService,
          );

          await tester.enterText(find.byType(TextField), 'ITEM-DUP');
          await tester.tap(find.byIcon(Icons.search_rounded));
          await tester.pumpAndSettle();
          await _swipeAll(tester);
          // The swiped check failed; Retry is shown.
          expect(stockLookupService.callCount, 1);

          final gate = Completer<void>();
          stockLookupService.gate = gate;
          final checkButton = find.byKey(
            const ValueKey('variation-check-ITEM-DUP'),
          );
          await tester.ensureVisible(checkButton);
          await tester.pump();
          await tester.tap(checkButton);
          await tester.pump();

          expect(stockLookupService.callCount, 2);
          // While loading, the inline control is a spinner, not the button.
          expect(
            find.byKey(const ValueKey('variation-checking-ITEM-DUP')),
            findsOneWidget,
          );

          gate.complete();
          await tester.pumpAndSettle();

          expect(stockLookupService.callCount, 2);
        },
      );

      testWidgets('HTTP 401 (session expiry) shows no local error card', (
        tester,
      ) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = _singleVariationExactMatch;
        final stockLookupService = FakeStockLookupService()
          ..defaultResultBuilder = StockLookupSessionExpired.new;
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
          checkAvailabilityService: stockLookupService,
        );

        await tester.enterText(find.byType(TextField), 'ITEM-401');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        await _swipeAll(tester);

        expect(find.text('Available'), findsNothing);
        expect(
          find.text('Something went wrong. Please try again.'),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('HTTP 502 / a network failure shows a retryable error', (
        tester,
      ) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = _singleVariationExactMatch;
        final stockLookupService = FakeStockLookupService()
          ..defaultResultBuilder = StockLookupRetryableFailure.new;
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
          checkAvailabilityService: stockLookupService,
        );

        await tester.enterText(find.byType(TextField), 'ITEM-502');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        await _swipeAll(tester);

        expect(
          find.text('Something went wrong. Please try again.'),
          findsOneWidget,
        );
      });

      testWidgets('HTTP 503 shows a distinct temporarily-unavailable error', (
        tester,
      ) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = _singleVariationExactMatch;
        final stockLookupService = FakeStockLookupService()
          ..defaultResultBuilder = StockLookupTemporarilyUnavailable.new;
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
          checkAvailabilityService: stockLookupService,
        );

        await tester.enterText(find.byType(TextField), 'ITEM-503');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        await _swipeAll(tester);

        expect(find.text('Temporarily unavailable.'), findsOneWidget);
      });

      testWidgets('a malformed successful response fails safely', (
        tester,
      ) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = _singleVariationExactMatch;
        final stockLookupService = FakeStockLookupService()
          ..defaultResultBuilder = StockLookupUnexpectedFailure.new;
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
          checkAvailabilityService: stockLookupService,
        );

        await tester.enterText(find.byType(TextField), 'ITEM-MALFORMED');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        await _swipeAll(tester);

        expect(
          find.text('Something went wrong. Please try again.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'retry (re-tapping the variation) after a failure sends a new API '
        'request and no mock result is ever shown',
        (tester) async {
          final catalogueSearchService = FakeItemCatalogueSearchService()
            ..defaultResultBuilder = _singleVariationExactMatch;
          final stockLookupService = FakeStockLookupService()
            ..defaultResultBuilder = StockLookupRetryableFailure.new;
          await _pumpStockScreen(
            tester,
            390,
            catalogueSearchService: catalogueSearchService,
            checkAvailabilityService: stockLookupService,
          );

          await tester.enterText(find.byType(TextField), 'ITEM-RETRY');
          await tester.tap(find.byIcon(Icons.search_rounded));
          await tester.pumpAndSettle();
          await _swipeAll(tester);

          expect(stockLookupService.callCount, 1);
          expect(
            find.text('Something went wrong. Please try again.'),
            findsOneWidget,
          );
          expect(find.text('320 yd available at Warehouse A.'), findsNothing);
          expect(find.textContaining('\$1,250.00'), findsNothing);

          stockLookupService.defaultResultBuilder = (rawCode) =>
              StockLookupSuccess(
                rawCode,
                scannedAt: DateTime(2026, 1, 1),
                availabilityByLocation: const [
                  StockLocationAvailability(
                    locationCode: 'LOC-01',
                    remainingQuantity: 150,
                    unitOfMeasureCode: 'MT',
                  ),
                ],
              );
          // The inline control is now a "Retry" button; tapping it sends a
          // fresh request.
          await _tapRetry(tester, 'ITEM-RETRY');

          expect(stockLookupService.callCount, 2);
          expect(
            find.byKey(const ValueKey('variation-status-available')),
            findsOneWidget,
          );
          expect(find.text('Available'), findsOneWidget);
          expect(find.text('LOC-01'), findsNothing);
          expect(find.textContaining('150'), findsNothing);
          expect(
            find.text('Something went wrong. Please try again.'),
            findsNothing,
          );
        },
      );
    });

    group('catalogue suggestions', () {
      testWidgets('typing alone shows no dropdown and calls no API; only '
          'searching does', (tester) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = _singleVariationExactMatch;
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
        );

        await tester.enterText(find.byType(TextField), '2002');
        await tester.pump(const Duration(seconds: 1));
        expect(catalogueSearchService.callCount, 0);

        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        expect(catalogueSearchService.calls, ['2002']);
        expect(find.byKey(const ValueKey('variation-2002')), findsOneWidget);
        expect(find.byIcon(Icons.north_west_rounded), findsNothing);
      });

      testWidgets(
        'selecting a suggestion shows its variations, then selecting a '
        'variation performs the exact stock lookup',
        (tester) async {
          final catalogueSearchService = FakeItemCatalogueSearchService()
            ..defaultResultBuilder = (query) => ItemCatalogueSuggestions(
              query,
              [
                const BusinessCentralItemSearchGroup(
                  commonItemNo: '1101',
                  totalInventory: 40,
                  variations: [
                    BusinessCentralItemVariation(id: 'id-1', itemNo: '110120'),
                    BusinessCentralItemVariation(id: 'id-2', itemNo: '110121'),
                  ],
                ),
                const BusinessCentralItemSearchGroup(
                  commonItemNo: '1610',
                  totalInventory: 12,
                  variations: [
                    BusinessCentralItemVariation(id: 'id-3', itemNo: '161012'),
                  ],
                ),
              ],
            );
          final stockLookupService = FakeStockLookupService();
          await _pumpStockScreen(
            tester,
            390,
            catalogueSearchService: catalogueSearchService,
            checkAvailabilityService: stockLookupService,
          );

          await tester.enterText(find.byType(TextField), '1012');
          await tester.tap(find.byIcon(Icons.search_rounded));
          await tester.pumpAndSettle();

          await tester.ensureVisible(
            find.byKey(const ValueKey('catalogue-group-1101')),
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('catalogue-group-1101')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('variation-110120')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('variation-110121')),
            findsOneWidget,
          );
          expect(find.byKey(const ValueKey('variation-161012')), findsNothing);

          await _swipeAll(tester);
          expect(
            stockLookupService.calls,
            unorderedEquals(['110120', '110121']),
            reason: 'only the selected catalogue\'s variations are checked',
          );
        },
      );

      testWidgets('"Matching catalogues" returns from a selected suggestion\'s '
          'variations to the suggestions list, clearing the selection', (
        tester,
      ) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = (query) => ItemCatalogueSuggestions(query, [
            const BusinessCentralItemSearchGroup(
              commonItemNo: '1101',
              totalInventory: 40,
              variations: [
                BusinessCentralItemVariation(id: 'id-1', itemNo: '110120'),
              ],
            ),
            const BusinessCentralItemSearchGroup(
              commonItemNo: '1610',
              totalInventory: 12,
              variations: [
                BusinessCentralItemVariation(id: 'id-2', itemNo: '161012'),
              ],
            ),
          ]);
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
        );

        await tester.enterText(find.byType(TextField), '1012');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('catalogue-group-1101')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('catalogue-group-1101')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('variation-110120')), findsOneWidget);

        await tester.ensureVisible(find.text('Matching catalogues'));
        await tester.pump();
        await tester.tap(find.text('Matching catalogues'));
        await tester.pumpAndSettle();

        expect(find.text('Catalogue 1101'), findsOneWidget);
        expect(find.text('Catalogue 1610'), findsOneWidget);
        expect(find.byKey(const ValueKey('variation-110120')), findsNothing);
      });
    });
  });

  group('Stock tab layout', () {
    for (final width in [320.0, 360.0, 390.0, 430.0]) {
      testWidgets('has no overflow at ${width}px width', (tester) async {
        await _pumpStockScreen(tester, width);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('has no overflow in Arabic (RTL) at 320px width', (
      tester,
    ) async {
      await _pumpStockScreen(tester, 320, locale: const Locale('ar'));

      expect(tester.takeException(), isNull);
      expect(
        Directionality.of(tester.element(find.byType(AvailabilitySearchCard))),
        TextDirection.rtl,
      );
    });

    testWidgets(
      'initially shows the "No variation checked yet" empty state, the scan '
      'action, and no contact bar — with no fake results',
      (tester) async {
        await _pumpStockScreen(tester, 390);

        expect(find.text('Check availability'), findsOneWidget);
        expect(find.text('No variation checked yet'), findsOneWidget);
        expect(find.byKey(const ValueKey('stock-swipe-hint')), findsNothing);
        expect(
          find.byKey(const ValueKey('stock-scan-qr-button')),
          findsOneWidget,
        );
        expect(find.byType(OrderContactBar), findsNothing);
        expect(find.textContaining('Variation'), findsNothing);
        expect(find.text('Available'), findsNothing);
        expect(find.text('Out of stock'), findsNothing);
      },
    );

    testWidgets('the footer has Home · Orders · Stock · Profile with Stock '
        'selected', (tester) async {
      await _pumpStockScreen(tester, 390);

      final nav = tester.widget<CustomBottomNav>(find.byType(CustomBottomNav));
      expect(nav.currentIndex, 2);
      final labels = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(CustomBottomNav),
              matching: find.byType(Text),
            ),
          )
          .map((t) => t.data)
          .toList();
      expect(labels, ['Home', 'Orders', 'Stock', 'Profile']);
      expect(find.text('Support'), findsNothing);
    });

    testWidgets('the header shows the signed-in user\'s initials', (
      tester,
    ) async {
      await _pumpStockScreen(
        tester,
        390,
        authService: _authServiceFor(session: _session()),
      );

      expect(find.byKey(const ValueKey('stock-header-initials')), findsOne);
      expect(find.text('MT'), findsOneWidget);
    });

    testWidgets('with no session, no initials are invented', (tester) async {
      await _pumpStockScreen(tester, 390);

      expect(find.byKey(const ValueKey('stock-header-initials')), findsNothing);
    });

    testWidgets(
      'when the searched variation has no in-stock siblings, "Similar fabrics '
      'in stock" shows an empty placeholder rather than invented fabrics',
      (tester) async {
        final catalogueSearchService = FakeItemCatalogueSearchService()
          ..defaultResultBuilder = _singleVariationExactMatch;
        final stockLookupService = FakeStockLookupService()
          ..defaultResultBuilder = (rawCode) => StockLookupSuccess(
            rawCode,
            scannedAt: DateTime(2026),
            availabilityByLocation: const [
              StockLocationAvailability(
                locationCode: 'LOC-01',
                remainingQuantity: 150,
                unitOfMeasureCode: 'MT',
              ),
            ],
          );
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: catalogueSearchService,
          checkAvailabilityService: stockLookupService,
        );

        await tester.enterText(find.byType(TextField), 'ITEM-SIM');
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Suggested fabrics'), findsNothing);
        await _swipeAll(tester);

        expect(find.text('No variation checked yet'), findsNothing);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('stock-similar-fabrics-placeholder')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Suggested fabrics'), findsOneWidget);
        expect(
          find.text('No similar fabrics in stock to suggest.'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('stock-similar-fabrics')),
          findsNothing,
        );
      },
    );

    group('Similar fabrics in stock cards', () {
      ItemCatalogueSearchResult catalogue2002(String query) =>
          ItemCatalogueExactMatch(
            query,
            const BusinessCentralItemSearchGroup(
              commonItemNo: '2002',
              totalInventory: 0,
              variations: [
                BusinessCentralItemVariation(
                  id: 'id-03',
                  itemNo: '200203',
                  description: '2002 03',
                  baseUnitOfMeasure: 'MT',
                ),
                BusinessCentralItemVariation(
                  id: 'id-09',
                  itemNo: '200209',
                  description: 'Same tone, warm weave',
                  baseUnitOfMeasure: 'MT',
                ),
                BusinessCentralItemVariation(
                  id: 'id-11',
                  itemNo: '200211',
                  description: 'Matching texture',
                  baseUnitOfMeasure: 'MT',
                ),
              ],
            ),
          );

      StockLookupResult lookup(String rawCode) {
        switch (rawCode) {
          case '200209':
            return StockLookupSuccess(
              rawCode,
              scannedAt: DateTime(2026),
              availabilityByLocation: const [
                StockLocationAvailability(
                  locationCode: 'DXB-01',
                  remainingQuantity: 72,
                  unitOfMeasureCode: 'MT',
                ),
              ],
            );
          case '200211':
            return StockLookupSuccess(
              rawCode,
              scannedAt: DateTime(2026),
              availabilityByLocation: const [
                StockLocationAvailability(
                  locationCode: 'DXB-01',
                  remainingQuantity: 60,
                  unitOfMeasureCode: 'MT',
                ),
                StockLocationAvailability(
                  locationCode: 'SHJ-02',
                  remainingQuantity: 80,
                  unitOfMeasureCode: 'MT',
                ),
              ],
            );
          default:
            return StockLookupNotFound(rawCode);
        }
      }

      Future<FakeStockLookupService> pumpCatalogue(
        WidgetTester tester, {
        Locale locale = const Locale('en'),
        double width = 390,
        String query = '2002',
        StockLookupResult Function(String rawCode)? lookupOverride,
      }) async {
        final stockLookupService = FakeStockLookupService()
          ..defaultResultBuilder = lookupOverride ?? lookup;
        await _pumpStockScreen(
          tester,
          width,
          catalogueSearchService: FakeItemCatalogueSearchService()
            ..defaultResultBuilder = catalogue2002,
          checkAvailabilityService: stockLookupService,
          locale: locale,
        );
        await tester.enterText(find.byType(TextField), query);
        await tester.tap(find.byIcon(Icons.search_rounded));
        await tester.pumpAndSettle();
        // 200203 is out of stock in the default data, or the one searched for.
        await _swipeToCheck(
          tester,
          '200203',
          dx: locale.languageCode == 'ar' ? -160 : 160,
        );
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('stock-similar-fabrics')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        return stockLookupService;
      }

      testWidgets(
        'when a variation is out of stock, its in-stock catalogue siblings '
        'appear as cards with no image box, real description, the status '
        'only (no locations or meters) and a View details button',
        (tester) async {
          await pumpCatalogue(tester);

          expect(find.text('Suggested fabrics'), findsOneWidget);
          // The out-of-stock variation is never offered as a card.
          expect(
            find.byKey(const ValueKey('similar-fabric-200203')),
            findsNothing,
          );
          for (final itemNo in ['200209', '200211']) {
            expect(
              find.byKey(ValueKey('similar-fabric-$itemNo')),
              findsOneWidget,
            );
            // The image box is hidden until the API provides images.
            expect(
              find.byKey(ValueKey('similar-fabric-image-$itemNo')),
              findsNothing,
            );
            expect(
              find.byKey(ValueKey('similar-fabric-view-details-$itemNo')),
              findsOneWidget,
            );
            // Same card size as the design.
            expect(
              tester
                  .getSize(find.byKey(ValueKey('similar-fabric-$itemNo')))
                  .width,
              216,
            );
          }
          expect(find.text('Same tone, warm weave'), findsWidgets);
          expect(find.text('Matching texture'), findsWidgets);
          expect(find.text('View details'), findsNWidgets(2));

          // The status only: never a location's meters or a warehouse count.
          for (final itemNo in ['200209', '200211']) {
            expect(
              tester
                  .widget<Text>(
                    find.byKey(ValueKey('similar-fabric-quantity-$itemNo')),
                  )
                  .data,
              'Available',
            );
          }
          expect(find.textContaining('72'), findsNothing);
          expect(find.textContaining('140'), findsNothing);
          expect(find.textContaining('warehouse'), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('View details opens that variation\'s detail screen', (
        tester,
      ) async {
        final service = await pumpCatalogue(tester);

        final button = find.byKey(
          const ValueKey('similar-fabric-view-details-200209'),
        );
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();

        expect(find.byType(VariationDetailScreen), findsOneWidget);
        expect(find.text('Variation 200209'), findsOneWidget);
        // Already checked to be offered as a similar fabric: shown at once,
        // without asking the API again.
        expect(service.calls.where((c) => c == '200209'), hasLength(1));
        expect(
          find.byKey(const ValueKey('variation-detail-availability-card')),
          findsOneWidget,
        );
      });

      testWidgets(
        'searching one variation code shows only that variation, with its '
        'in-stock catalogue siblings as cards right below — even when the '
        'searched variation itself is available',
        (tester) async {
          // Every variation available (as on the device screenshot).
          await pumpCatalogue(
            tester,
            query: '200203',
            lookupOverride: (rawCode) => StockLookupSuccess(
              rawCode,
              scannedAt: DateTime(2026),
              availabilityByLocation: const [
                StockLocationAvailability(
                  locationCode: 'DXB-01',
                  remainingQuantity: 150,
                  unitOfMeasureCode: 'MT',
                ),
              ],
            ),
          );

          expect(
            find.byKey(const ValueKey('variation-200203')),
            findsOneWidget,
          );
          // The rest of the catalogue is not listed again as blocks…
          expect(find.byKey(const ValueKey('variation-200209')), findsNothing);
          expect(find.byKey(const ValueKey('variation-200211')), findsNothing);
          // …it is offered as "Similar fabrics in stock" cards instead.
          expect(find.text('Suggested fabrics'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('similar-fabric-200203')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('similar-fabric-200209')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('similar-fabric-200211')),
            findsOneWidget,
          );
          expect(find.textContaining('150'), findsNothing);
          expect(find.text('View details'), findsNWidgets(2));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'a searched out-of-stock variation offers only its in-stock siblings',
        (tester) async {
          await pumpCatalogue(tester, query: '200203');

          expect(
            find.byKey(const ValueKey('variation-200203')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('variation-status-out')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('similar-fabric-200209')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('similar-fabric-200211')),
            findsOneWidget,
          );
        },
      );

      testWidgets('Arabic (RTL) cards render without overflow at 320 px', (
        tester,
      ) async {
        await pumpCatalogue(tester, locale: const Locale('ar'), width: 320);

        expect(find.text('أقمشة مقترحة'), findsOneWidget);
        expect(find.text('عرض التفاصيل'), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('"Scan QR roll tag" opens the Scan Stock screen', (
      tester,
    ) async {
      await _pumpStockScreen(tester, 390);

      await tester.ensureVisible(
        find.byKey(const ValueKey('stock-scan-qr-button')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('stock-scan-qr-button')));
      // ScanStockScreen animates perpetually — never pumpAndSettle here.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(ScanStockScreen), findsOneWidget);
    });
  });

  for (final locale in const [Locale('en'), Locale('ar'), Locale('fr')]) {
    group('Swiping between variations ($locale)', () {
      // Forward is to the left, except in Arabic.
      final forward = locale.languageCode == 'ar' ? 300.0 : -300.0;
      final pageMessage = find.byKey(const ValueKey('variation-swipe-message'));

      Future<FakeStockLookupService> pumpList(
        WidgetTester tester, {
        required int count,
        double width = 390,
        double height = 800,
      }) async {
        final stock = FakeStockLookupService()
          ..defaultResultBuilder = (rawCode) => StockLookupSuccess(
            rawCode,
            scannedAt: DateTime(2026),
            availabilityByLocation: const [
              StockLocationAvailability(
                locationCode: 'DXB-01',
                remainingQuantity: 72,
                unitOfMeasureCode: 'MT',
              ),
            ],
          );
        await _pumpStockScreen(
          tester,
          width,
          height: height,
          catalogueSearchService: FakeItemCatalogueSearchService()
            ..defaultResultBuilder = (query) => ItemCatalogueExactMatch(
              query,
              BusinessCentralItemSearchGroup(
                commonItemNo: '2002',
                totalInventory: 0,
                variations: [
                  for (var i = 1; i <= count; i++)
                    BusinessCentralItemVariation(
                      id: '20020$i',
                      itemNo: '20020$i',
                      commonItemNo: '2002',
                    ),
                ],
              ),
            ),
          checkAvailabilityService: stock,
          locale: locale,
          swipeToCheckEnabled: false,
        );
        await tester.enterText(find.byType(TextField), '2002');
        await tester.tap(find.byIcon(Icons.search_rounded).first);
        await tester.pumpAndSettle();
        return stock;
      }

      Future<void> open(WidgetTester tester, String itemNo) async {
        final row = find.byKey(ValueKey('variation-$itemNo'));
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        await tester.tap(row);
        await tester.pumpAndSettle();
      }

      String shown(WidgetTester tester) => tester
          .widget<Text>(find.byKey(const ValueKey('variation-detail-item-no')))
          .data!;

      testWidgets('moves forward and back through the catalogue, checking '
          'each variation once by itself', (tester) async {
        final stock = await pumpList(tester, count: 3);
        // The list has no message of its own, and checks nothing.
        expect(find.byType(SwipeBetweenHint), findsNothing);
        expect(find.byType(SwipeToCheckHint), findsNothing);
        expect(find.byType(SwipeToCheckArrows), findsNothing);
        expect(stock.calls, isEmpty);

        await open(tester, '200201');
        final availability = find.byKey(
          const ValueKey('variation-detail-availability-card'),
        );
        expect(shown(tester), '200201');
        expect(pageMessage, findsOneWidget);
        expect(availability, findsOneWidget);

        // Nothing before the first variation.
        await _swipePage(tester, -forward);
        expect(shown(tester), '200201');

        await _swipePage(tester, forward);
        expect(shown(tester), '200202');
        expect(find.textContaining('200202'), findsNWidgets(2));
        expect(pageMessage, findsOneWidget);
        expect(availability, findsOneWidget);
        // The variation just left is now one of the similar fabrics.
        expect(
          find.byKey(const ValueKey('similar-fabric-200201')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('similar-fabric-200202')),
          findsNothing,
        );

        // Three variations, three requests, although each one was needed
        // by its own page and by the similar fabrics.
        expect(stock.calls, unorderedEquals(['200201', '200202', '200203']));

        await _swipePage(tester, forward);
        expect(shown(tester), '200203');
        // Nothing after the last one.
        await _swipePage(tester, forward);
        expect(shown(tester), '200203');

        // Going back shows what is already known.
        stock.calls.clear();
        await _swipePage(tester, -forward);
        await _swipePage(tester, -forward);
        expect(shown(tester), '200201');
        expect(availability, findsOneWidget);
        expect(stock.calls, isEmpty);

        // Pulling the page down asks the API again.
        await tester.fling(
          find.byKey(const ValueKey('variation-detail-item-no')),
          const Offset(0, 300),
          1000,
        );
        await tester.pumpAndSettle();
        expect(stock.calls, ['200201']);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a failed check is tried again, not shared', (tester) async {
        final stock = await pumpList(tester, count: 2);
        final answer = stock.defaultResultBuilder;
        stock.defaultResultBuilder = StockLookupRetryableFailure.new;
        await open(tester, '200201');
        final retry = find.byKey(const ValueKey('variation-detail-retry'));
        expect(retry, findsOneWidget);
        stock.defaultResultBuilder = answer;
        await _swipePage(tester, forward);
        expect(shown(tester), '200202');
        expect(
          find.byKey(const ValueKey('variation-detail-availability-card')),
          findsOneWidget,
        );
        await _swipePage(tester, -forward);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(retry, findsNothing);
        expect(
          find.byKey(const ValueKey('variation-detail-availability-card')),
          findsOneWidget,
        );
      });

      testWidgets('starts from the variation that was opened', (tester) async {
        await pumpList(tester, count: 3);
        await open(tester, '200202');
        expect(shown(tester), '200202');
        await _swipePage(tester, -forward);
        expect(shown(tester), '200201');
      });

      testWidgets('a lone variation has no swipe message', (tester) async {
        await pumpList(tester, count: 1);
        await open(tester, '200201');
        expect(pageMessage, findsNothing);
      });

      for (final (width, height) in [
        (320.0, 568.0),
        (844.0, 390.0),
        (768.0, 1024.0),
        (1280.0, 800.0),
      ]) {
        testWidgets('works at ${width.toInt()}x${height.toInt()}', (
          tester,
        ) async {
          await pumpList(tester, count: 3, width: width, height: height);
          await open(tester, '200201');
          final item = find.byKey(const ValueKey('variation-detail-item-no'));
          await tester.ensureVisible(item);
          await tester.pumpAndSettle();
          await _swipePage(tester, forward.sign * width * 0.7);
          expect(shown(tester), '200202');
          // Each page still scrolls up and down.
          final specs = find.byKey(
            const ValueKey('variation-detail-specs-card'),
          );
          await tester.ensureVisible(specs);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    });
  }

  group('Call orders / WhatsApp', () {
    /// The bar lives on the variation page only, so open one from the list.
    Future<void> openVariationPage(WidgetTester tester) async {
      await tester.enterText(find.byType(TextField), '1038 01');
      await tester.tap(find.byIcon(Icons.search_rounded).first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('variation-1038 01')), findsOneWidget);
      expect(find.byType(OrderContactBar), findsNothing);

      await tester.tap(find.byKey(const ValueKey('variation-1038 01')));
      await tester.pumpAndSettle();
      expect(find.byType(VariationDetailScreen), findsOneWidget);
      expect(find.byType(OrderContactBar), findsOneWidget);
    }

    testWidgets(
      'Call orders dials the customer\'s region hotline from the verified '
      'Support data',
      (tester) async {
        final client = FakeUrlLauncherClient(telResult: true);
        await _pumpStockScreen(
          tester,
          390,
          catalogueSearchService: FakeItemCatalogueSearchService()
            ..defaultResultBuilder = _singleVariationExactMatch,
          authService: _authServiceFor(session: _session(country: 'AE')),
          phoneLauncher: PhoneLauncher(client: client),
        );
        await openVariationPage(tester);
        await tester.tap(
          find.byKey(const ValueKey('stock-call-orders-button')),
        );
        await tester.pumpAndSettle();

        expect(client.attemptedUris, hasLength(1));
        expect(client.attemptedUris.single.scheme, 'tel');
        expect(client.attemptedUris.single.path, contains('971'));
      },
    );

    testWidgets('with no known region, Call orders shows a "not available" '
        'message and never dials a guessed number', (tester) async {
      final client = FakeUrlLauncherClient(telResult: true);
      await _pumpStockScreen(
        tester,
        390,
        catalogueSearchService: FakeItemCatalogueSearchService()
          ..defaultResultBuilder = _singleVariationExactMatch,
        phoneLauncher: PhoneLauncher(client: client),
      );
      await openVariationPage(tester);
      await tester.tap(find.byKey(const ValueKey('stock-call-orders-button')));
      await tester.pump();

      expect(client.attemptedUris, isEmpty);
      expect(
        find.text(
          'An orders phone number is not available for your region yet.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('WhatsApp opens the branch\'s general number from the real '
        'contact list', (tester) async {
      final client = FakeUrlLauncherClient(nativeResult: true, webResult: true);
      await _pumpStockScreen(
        tester,
        390,
        catalogueSearchService: FakeItemCatalogueSearchService()
          ..defaultResultBuilder = _singleVariationExactMatch,
        authService: _authServiceFor(session: _session(country: 'AE')),
        whatsAppLauncher: WhatsAppLauncher(client: client),
      );
      await openVariationPage(tester);
      await tester.tap(find.byKey(const ValueKey('stock-whatsapp-button')));
      await tester.pumpAndSettle();

      expect(client.attemptedUris, hasLength(1));
      expect(
        client.attemptedUris.single.queryParameters['phone'],
        '971564127448',
      );
      expect(find.textContaining('WhatsApp is not available'), findsNothing);
      expect(
        find.textContaining('phone number is not available'),
        findsNothing,
      );
    });

    testWidgets('In Syria, which has no general number, WhatsApp and Call '
        'orders ask for the area and use its customer service', (tester) async {
      final whatsApp = FakeUrlLauncherClient(nativeResult: true);
      final phone = FakeUrlLauncherClient(telResult: true);
      await _pumpStockScreen(
        tester,
        390,
        catalogueSearchService: FakeItemCatalogueSearchService()
          ..defaultResultBuilder = _singleVariationExactMatch,
        authService: _authServiceFor(session: _session(country: 'SY')),
        whatsAppLauncher: WhatsAppLauncher(client: whatsApp),
        phoneLauncher: PhoneLauncher(client: phone),
      );
      await openVariationPage(tester);

      await tester.tap(find.byKey(const ValueKey('stock-whatsapp-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('order-contact-sheet')), findsOneWidget);
      expect(find.text('Choose your area'), findsOneWidget);
      expect(whatsApp.attemptedUris, isEmpty);

      // The first area: Daraa - Sweida, 0989204480 → +963 989 204 480.
      await tester.tap(find.byKey(const ValueKey('order-contact-0')));
      await tester.pumpAndSettle();
      expect(whatsApp.attemptedUris, hasLength(1));
      expect(
        whatsApp.attemptedUris.single.queryParameters['phone'],
        '963989204480',
      );

      // Closing the sheet without choosing calls nobody.
      await tester.tap(find.byKey(const ValueKey('stock-call-orders-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('order-contact-sheet')), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(phone.attemptedUris, isEmpty);
      expect(find.textContaining('WhatsApp is not available'), findsNothing);
      expect(
        find.textContaining('phone number is not available'),
        findsNothing,
      );
    });

    testWidgets('WhatsApp opens the region\'s number when one is configured', (
      tester,
    ) async {
      final client = FakeUrlLauncherClient(nativeResult: true);
      await _pumpStockScreen(
        tester,
        390,
        catalogueSearchService: FakeItemCatalogueSearchService()
          ..defaultResultBuilder = _singleVariationExactMatch,
        authService: _authServiceFor(session: _session(country: 'AE')),
        whatsAppLauncher: WhatsAppLauncher(client: client),
        regionService: const _FixedRegionService([
          SupportRegionData(
            id: SupportRegionId.uae,
            displayName: 'UAE',
            whatsappNumber: '+971500000000',
          ),
        ]),
      );
      await openVariationPage(tester);
      await tester.tap(find.byKey(const ValueKey('stock-whatsapp-button')));
      await tester.pumpAndSettle();

      expect(client.attemptedUris, hasLength(1));
      expect(client.attemptedUris.single.scheme, 'whatsapp');
    });

    const uaeWhatsApp = _FixedRegionService([
      SupportRegionData(
        id: SupportRegionId.uae,
        displayName: 'UAE',
        whatsappNumber: '+971500000000',
      ),
    ]);

    testWidgets('Place order without meters asks for them and opens nothing', (
      tester,
    ) async {
      final client = FakeUrlLauncherClient(nativeResult: true);
      await _pumpStockScreen(
        tester,
        390,
        catalogueSearchService: FakeItemCatalogueSearchService()
          ..defaultResultBuilder = _singleVariationExactMatch,
        authService: _authServiceFor(session: _session(country: 'AE')),
        whatsAppLauncher: WhatsAppLauncher(client: client),
        regionService: uaeWhatsApp,
      );
      await openVariationPage(tester);
      final place = find.byKey(const ValueKey('variation-order-place'));
      await tester.ensureVisible(place);
      await tester.pumpAndSettle();
      await tester.tap(place);
      await tester.pump();

      expect(client.attemptedUris, isEmpty);
      expect(find.text('Enter how many meters you need.'), findsOneWidget);
    });

    testWidgets('Place order opens WhatsApp with the customer, the variation, '
        'the meters and the note written out', (tester) async {
      final client = FakeUrlLauncherClient(nativeResult: true);
      final profiles = FakeLocalCustomerProfileStore()
        ..seed(
          7,
          const LocalCustomerProfile(
            fullName: 'Mona Tarek Haddad',
            email: '',
            company: '',
            businessAddress: '',
          ),
        );
      await _pumpStockScreen(
        tester,
        390,
        catalogueSearchService: FakeItemCatalogueSearchService()
          ..defaultResultBuilder = _singleVariationExactMatch,
        authService: _authServiceFor(
          session: _session(country: 'AE', bcCustomerNo: 'C00042'),
        ),
        whatsAppLauncher: WhatsAppLauncher(client: client),
        regionService: uaeWhatsApp,
        localProfileStore: profiles,
      );
      await openVariationPage(tester);

      final preset = find.byKey(const ValueKey('variation-order-preset-10'));
      await tester.ensureVisible(preset);
      await tester.pumpAndSettle();
      await tester.tap(preset);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('variation-order-quantity')),
            )
            .controller!
            .text,
        '10',
      );
      // Typing overrides the choice.
      await tester.enterText(
        find.byKey(const ValueKey('variation-order-quantity')),
        '12,5',
      );
      await tester.enterText(
        find.byKey(const ValueKey('variation-order-note')),
        'Need it by Friday',
      );
      final place = find.byKey(const ValueKey('variation-order-place'));
      await tester.ensureVisible(place);
      await tester.pumpAndSettle();
      await tester.tap(place);
      await tester.pumpAndSettle();

      expect(client.attemptedUris, hasLength(1));
      final uri = client.attemptedUris.single;
      expect(uri.scheme, 'whatsapp');
      expect(uri.queryParameters['phone'], '971500000000');
      expect(
        uri.queryParameters['text'],
        'Hello, I am Mona Tarek Haddad (customer C00042).\n'
        'I would like to order 12.5 m of 1038 01.\n'
        'Catalogue: 1038 01\n'
        'Note: Need it by Friday',
      );
      // Spaces are sent as %20, never "+".
      expect(uri.toString(), isNot(contains('+')));
    });
  });

  group('Variation detail', () {
    Future<FakeStockLookupService> openDetail(
      WidgetTester tester,
      StockLookupResult Function(String rawCode) resultBuilder, {
      Locale locale = const Locale('en'),
    }) async {
      final catalogueSearchService = FakeItemCatalogueSearchService()
        ..defaultResultBuilder = (query) =>
            _singleVariationExactMatch(query, description: 'Same tone weave');
      final stockLookupService = FakeStockLookupService()
        ..defaultResultBuilder = resultBuilder;
      await _pumpStockScreen(
        tester,
        390,
        catalogueSearchService: catalogueSearchService,
        checkAvailabilityService: stockLookupService,
        locale: locale,
      );

      await tester.enterText(find.byType(TextField), '200209');
      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pumpAndSettle();

      // Tapping a variation block opens its detail screen.
      final block = find.byKey(const ValueKey('variation-200209'));
      await tester.ensureVisible(block);
      await tester.pump();
      await tester.tap(block);
      await tester.pumpAndSettle();
      return stockLookupService;
    }

    testWidgets(
      'opening runs a fresh exact-itemNo lookup and shows the status only — '
      'no locations, meters or warehouse counts',
      (tester) async {
        final service = await openDetail(
          tester,
          (rawCode) => StockLookupSuccess(
            rawCode,
            scannedAt: DateTime(2026, 12, 23, 10, 30),
            availabilityByLocation: const [
              StockLocationAvailability(
                locationCode: 'DXB-01',
                remainingQuantity: 150,
                unitOfMeasureCode: 'MT',
              ),
              StockLocationAvailability(
                locationCode: 'SHJ-02',
                remainingQuantity: 40,
                unitOfMeasureCode: 'MT',
              ),
              StockLocationAvailability(
                locationCode: 'AUH-03',
                remainingQuantity: 0,
                unitOfMeasureCode: 'MT',
              ),
            ],
          ),
        );

        expect(find.byType(VariationDetailScreen), findsOneWidget);
        expect(find.text('Variation 200209'), findsOneWidget);
        // Only the page's own lookup.
        expect(service.calls, ['200209']);
        expect(find.byKey(const ValueKey('stock-header-back')), findsOneWidget);

        // Combined badge level → Available (label only, no total shown).
        expect(
          find.byKey(const ValueKey('variation-detail-status-available')),
          findsOneWidget,
        );
        // No location, no quantity and no warehouse count anywhere.
        for (final hidden in ['DXB-01', 'SHJ-02', 'AUH-03']) {
          expect(find.text(hidden), findsNothing);
        }
        for (final figure in ['150', '40', '190']) {
          expect(find.textContaining(figure), findsNothing);
        }
        expect(find.textContaining('warehouse'), findsNothing);
        // Real description and lookup time.
        expect(find.text('Same tone weave'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('variation-detail-last-checked')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('an available variation still offers its in-stock siblings, '
        'looking each one up only once', (tester) async {
      final stock = FakeStockLookupService()
        ..defaultResultBuilder = (rawCode) => rawCode == '200203'
            ? StockLookupNotFound(rawCode)
            : StockLookupSuccess(
                rawCode,
                scannedAt: DateTime(2026),
                availabilityByLocation: const [
                  StockLocationAvailability(
                    locationCode: 'DXB-01',
                    remainingQuantity: 72,
                    unitOfMeasureCode: 'MT',
                  ),
                ],
              );
      await _pumpStockScreen(
        tester,
        390,
        catalogueSearchService: FakeItemCatalogueSearchService()
          ..defaultResultBuilder = (query) => ItemCatalogueExactMatch(
            query,
            BusinessCentralItemSearchGroup(
              commonItemNo: '2002',
              totalInventory: 0,
              variations: [
                for (final itemNo in ['200201', '200202', '200203'])
                  BusinessCentralItemVariation(
                    id: itemNo,
                    itemNo: itemNo,
                    commonItemNo: '2002',
                  ),
              ],
            ),
          ),
        checkAvailabilityService: stock,
      );
      await tester.enterText(find.byType(TextField), '2002');
      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('variation-200201')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('variation-detail-status-available')),
        findsOneWidget,
      );
      expect(find.text('Suggested fabrics'), findsOneWidget);
      // Its in-stock sibling only: not itself, not the out-of-stock one.
      expect(
        find.byKey(const ValueKey('similar-fabric-200202')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('similar-fabric-200201')), findsNothing);
      expect(find.byKey(const ValueKey('similar-fabric-200203')), findsNothing);
      expect(stock.calls, unorderedEquals(['200201', '200202', '200203']));
      stock.calls.clear();

      // A similar fabric opens its own page; Stock then returns straight to
      // the search results rather than to the previous variation.
      final view = find.byKey(
        const ValueKey('similar-fabric-view-details-200202'),
      );
      await tester.ensureVisible(view);
      await tester.pumpAndSettle();
      await tester.tap(view);
      await tester.pumpAndSettle();
      expect(find.text('Variation 200202'), findsOneWidget);
      // Everything it shows was answered moments ago.
      expect(
        find.byKey(const ValueKey('similar-fabric-200201')),
        findsOneWidget,
      );
      expect(stock.calls, isEmpty);
      await tester.tap(find.text('Stock'));
      await tester.pumpAndSettle();
      expect(find.byType(VariationDetailScreen), findsNothing);
      expect(find.byKey(const ValueKey('variation-200201')), findsOneWidget);
    });

    testWidgets('fabric image is hidden and specifications show a placeholder '
        '(no API data) — no invented values', (tester) async {
      await openDetail(
        tester,
        (rawCode) => StockLookupSuccess(rawCode, scannedAt: DateTime(2026)),
      );

      // The fabric image box is hidden until the API provides images.
      expect(find.text('No fabric image available yet.'), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('variation-detail-specs-card')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Fabric Specifications'), findsOneWidget);
      expect(
        find.text('Fabric specifications are not available yet.'),
        findsOneWidget,
      );
      // The only variation of its catalogue: nothing similar to offer.
      expect(
        find.byKey(const ValueKey('stock-similar-fabrics-placeholder')),
        findsOneWidget,
      );
      expect(find.textContaining('Polyester'), findsNothing);
      expect(find.textContaining('g/m'), findsNothing);
    });

    testWidgets('an item with no open inventory rows shows Out of stock, no '
        'locations, and the expected restock date', (tester) async {
      await openDetail(
        tester,
        (rawCode) => StockLookupNotFound(
          rawCode,
          expectedRestockDate: DateTime(2027, 1, 15),
        ),
      );

      expect(
        find.byKey(const ValueKey('variation-detail-status-out')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('variation-detail-restock-date')),
        findsOneWidget,
      );
    });

    testWidgets('a failed lookup shows an error, and Retry sends a new '
        'request', (tester) async {
      final service = await openDetail(tester, StockLookupRetryableFailure.new);

      expect(
        find.byKey(const ValueKey('variation-detail-error')),
        findsOneWidget,
      );
      expect(find.text('Available'), findsNothing);

      service.defaultResultBuilder = (rawCode) =>
          StockLookupSuccess(rawCode, scannedAt: DateTime(2026));
      await tester.tap(find.byKey(const ValueKey('variation-detail-retry')));
      await tester.pumpAndSettle();

      // Detail lookup + Retry.
      expect(service.callCount, 2);
      expect(
        find.byKey(const ValueKey('variation-detail-error')),
        findsNothing,
      );
      // Empty breakdown → out of stock.
      expect(
        find.byKey(const ValueKey('variation-detail-status-out')),
        findsOneWidget,
      );
    });

    testWidgets('HTTP 503 shows the temporarily-unavailable message', (
      tester,
    ) async {
      await openDetail(tester, StockLookupTemporarilyUnavailable.new);

      expect(find.text('Temporarily unavailable.'), findsOneWidget);
    });

    testWidgets('Arabic (RTL) detail renders without overflow', (tester) async {
      await openDetail(
        tester,
        (rawCode) => StockLookupSuccess(
          rawCode,
          scannedAt: DateTime(2026),
          availabilityByLocation: const [
            StockLocationAvailability(
              locationCode: 'DXB-01',
              remainingQuantity: 150,
              unitOfMeasureCode: 'MT',
            ),
          ],
        ),
        locale: const Locale('ar'),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('DXB-01'), findsNothing);
      expect(
        Directionality.of(
          tester.element(
            find.byKey(const ValueKey('variation-detail-item-no')),
          ),
        ),
        TextDirection.ltr,
        reason: 'item numbers are technical identifiers, kept LTR',
      );
    });

    testWidgets('the Stock tab on the detail screen returns to the search '
        'results', (tester) async {
      await openDetail(
        tester,
        (rawCode) => StockLookupSuccess(rawCode, scannedAt: DateTime(2026)),
      );

      await tester.tap(find.text('Stock'));
      await tester.pumpAndSettle();

      expect(find.byType(VariationDetailScreen), findsNothing);
      expect(find.byKey(const ValueKey('variation-200209')), findsOneWidget);
    });
  });
}

class _FixedRegionService extends SupportRegionService {
  const _FixedRegionService(this.regions);

  final List<SupportRegionData> regions;

  @override
  Future<List<SupportRegionData>> fetchSupportRegions() async => regions;
}
