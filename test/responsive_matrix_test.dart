// Every page of the app, in every supported language, at every supported
// window size (small phone to 13" iPad, portrait and landscape) and at an
// enlarged system text size - with long, realistic data on screen rather
// than empty states.
//
// Three rules are checked for each combination, over the page's full scroll
// extent (so lazily-built list rows are covered too):
//  1. nothing overflows or fails layout;
//  2. on wide windows, body content stays within the shared
//     kMaxContentWidth column instead of stretching edge to edge;
//  3. headers and pinned bars never squeeze the scrollable content down to
//     nothing, including with the on-screen keyboard open.
//
// Each page is pumped once per language and then resized in place, which
// also exercises rotation of an already-open page.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:anc_fabrics/localization/app_translations_delegate.dart';
import 'package:anc_fabrics/models/account_transaction.dart';
import 'package:anc_fabrics/models/auth/auth_session.dart';
import 'package:anc_fabrics/models/balance_history_point.dart';
import 'package:anc_fabrics/models/business_central/business_central_item_search_group.dart';
import 'package:anc_fabrics/models/business_central/sales_order_line.dart';
import 'package:anc_fabrics/models/home_dashboard_data.dart';
import 'package:anc_fabrics/screens/account_balance_screen.dart';
import 'package:anc_fabrics/screens/account_transaction_details_screen.dart';
import 'package:anc_fabrics/screens/change_password_screen.dart';
import 'package:anc_fabrics/screens/check_availability_screen.dart';
import 'package:anc_fabrics/screens/contact_us_screen.dart';
import 'package:anc_fabrics/screens/edit_profile_screen.dart';
import 'package:anc_fabrics/screens/home_screen.dart';
import 'package:anc_fabrics/screens/invoice_details_screen.dart';
import 'package:anc_fabrics/screens/invoices_screen.dart';
import 'package:anc_fabrics/screens/login_screen.dart';
import 'package:anc_fabrics/screens/order_detail_screen.dart';
import 'package:anc_fabrics/screens/orders_screen.dart';
import 'package:anc_fabrics/screens/scan_history_screen.dart';
import 'package:anc_fabrics/screens/scan_stock_screen.dart';
import 'package:anc_fabrics/screens/support_screen.dart';
import 'package:anc_fabrics/screens/variation_detail_screen.dart';
import 'package:anc_fabrics/services/anc_api_client.dart';
import 'package:anc_fabrics/services/auth_service.dart';
import 'package:anc_fabrics/services/current_balance_service.dart';
import 'package:anc_fabrics/services/current_user_avatar_controller.dart';
import 'package:anc_fabrics/services/invoices_service.dart';
import 'package:anc_fabrics/services/item_catalogue_search_service.dart';
import 'package:anc_fabrics/services/last_payment_data_source.dart';
import 'package:anc_fabrics/services/last_scan_store.dart';
import 'package:anc_fabrics/services/stock_lookup_service.dart';
import 'package:anc_fabrics/utils/responsive.dart';
import 'package:anc_fabrics/widgets/custom_bottom_nav.dart';
import 'package:anc_fabrics/widgets/home_header.dart';

import 'helpers/fake_account_balance_service.dart';
import 'helpers/fake_account_statement_exporter.dart';
import 'helpers/fake_auth_session_store.dart';
import 'helpers/fake_avatar_cropper_service.dart';
import 'helpers/fake_avatar_image_processor.dart';
import 'helpers/fake_avatar_permission_service.dart';
import 'helpers/fake_avatar_picker_service.dart';
import 'helpers/fake_balance_history_data_source.dart';
import 'helpers/fake_barcode_scanner_controller.dart';
import 'helpers/fake_cached_current_balance_store.dart';
import 'helpers/fake_current_balance_data_source.dart';
import 'helpers/fake_document_export.dart';
import 'helpers/fake_home_dashboard_service.dart';
import 'helpers/fake_invoice_document_actions.dart';
import 'helpers/fake_invoice_lookup_data_source.dart';
import 'helpers/fake_invoice_pdf_service.dart';
import 'helpers/fake_item_catalogue_search_service.dart';
import 'helpers/fake_last_payment_data_source.dart';
import 'helpers/fake_last_scan_store.dart';
import 'helpers/fake_local_customer_profile_store.dart';
import 'helpers/fake_logout_service.dart';
import 'helpers/fake_order_detail_data_source.dart';
import 'helpers/fake_profile_service.dart';
import 'helpers/fake_quick_history_data_source.dart';
import 'helpers/fake_sales_order_lines_data_source.dart';
import 'helpers/fake_scan_camera_permission_service.dart';
import 'helpers/fake_scan_history_store.dart';
import 'helpers/fake_stock_lookup_service.dart';

const _sizes = <Size>[
  Size(320, 568), // smallest supported phone
  Size(390, 844),
  Size(430, 932), // largest phone
  Size(568, 320), // smallest phone, landscape
  Size(844, 390), // phone, landscape
  Size(768, 1024), // tablet
  Size(1366, 1024), // 13" iPad, landscape
];
const _textScales = <double>[1.0, 1.5];
const _languages = <String>['en', 'ar', 'fr'];

const _longCustomer = 'Al Najjar International Textiles & Furnishing Co. LLC';
const _longFabric = 'Egyptian Cotton Sateen 600TC Indigo Blue Double Width';
const _fabricCode = '1038 01-LONGVARIATION';

/// Answers every invoices request with one page of long-valued rows; any
/// other endpoint is a test bug, since no page here should reach the API.
class _InvoicesHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!request.url.path.endsWith('/business-central/invoices')) {
      throw StateError('Unexpected API call: ${request.url.path}');
    }
    final body = {
      'current_page': 1,
      'data': [
        for (var i = 0; i < 12; i++)
          {
            'Document_No': 'INV-2026-000$i-LONGNUMBER',
            'Line_No': 10000,
            'Posting_Date': '2026-03-21',
            'Sell_to_Customer_No': 'CLNT-0001',
            'Sell_to_Customer_Name': _longCustomer,
            'Type': 'Item',
            'No': _fabricCode,
            'Description': _longFabric,
            'Quantity': 1200,
            'Unit_Price': 1500,
            'Amount': 1234567.89,
            'Amount_Including_VAT': 1296296.28,
            'Order_No': 'SO-24001',
            'Currency_Code': 'AED',
          },
      ],
      'first_page_url': '/?page=1',
      'from': 1,
      'to': 12,
      'prev_page_url': null,
      'last_page_url': '/?page=2',
      'last_page': 2,
      'next_page_url': '/?page=2',
      'path': '/',
      'per_page': 25,
      'total': 24,
    };
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(body))),
      200,
      request: request,
      headers: {'content-type': 'application/json'},
    );
  }
}

FakeAuthSessionStore _sessionStore() => FakeAuthSessionStore()
  ..seed(
    const AuthSession(
      token: 'synthetic-id|synthetic-secret',
      userId: 7,
      username: _longCustomer,
      phone: '+971500000000',
      country: 'AE',
      clientId: 'ANCNAJJAR',
      bcCustomerNo: 'SAMPLE-0001',
      mustChangePassword: false,
    ),
  );

AuthService _auth() => AuthService(
  apiClient: AncApiClient(httpClient: _InvoicesHttpClient()),
  sessionStore: _sessionStore(),
);

final _transactions = [
  for (var i = 0; i < 5; i++)
    AccountTransaction(
      id: 'ledger-entry-$i',
      label: 'Credit Memo CM-2026-00$i-LONGREFERENCE',
      amount: i.isEven ? 1234567.89 : -1234567.89,
      type: AccountTransactionType.neutral,
      occurredAt: DateTime.utc(2026, 1, 5 + i),
      category: AccountTransactionCategory.ledgerEntry,
      reference: 'CM-2026-00$i-LONGREFERENCE',
    ),
];

List<BusinessCentralSalesOrderLine> _orderLines({bool distinct = false}) => [
  for (var i = 0; i < 8; i++)
    sampleSalesOrderLine(
      documentNo: distinct ? 'SO-2026-00$i-LONG' : 'SO-24001',
      lineNo: 10000 * (i + 1),
      sellToCustomerName: _longCustomer,
      itemNo: _fabricCode,
      description: _longFabric,
      quantity: 12345.5,
      unitPrice: 1234.75,
      amount: 1234567.89,
    ),
];

BusinessCentralItemVariation _variation(int i) => BusinessCentralItemVariation(
  id: 'id-$i',
  itemNo: '$_fabricCode-$i',
  commonItemNo: '1038',
  description: _longFabric,
);

FakeStockLookupService _stock() =>
    FakeStockLookupService()
      ..defaultResultBuilder = (rawCode) => StockLookupSuccess(
        rawCode,
        scannedAt: DateTime.utc(2026, 7, 31, 10),
        itemNo: rawCode,
        description: _longFabric,
        batchReference: 'BATCH-2026-000001-LONG',
        availabilityByLocation: const [
          StockLocationAvailability(
            locationCode: 'DUBAI-MAIN-WAREHOUSE',
            remainingQuantity: 123456.75,
            unitOfMeasureCode: 'MT',
          ),
          StockLocationAvailability(
            locationCode: 'ABU-DHABI',
            remainingQuantity: 20,
            unitOfMeasureCode: 'MT',
          ),
        ],
      );

class _PageCase {
  const _PageCase(this.name, this.build, {this.prepare});

  final String name;
  final Widget Function() build;

  /// Brings the page into its data-filled state once it is on screen.
  final Future<void> Function(WidgetTester tester)? prepare;
}

final _pages = <_PageCase>[
  _PageCase('Login', () => LoginScreen(authService: _auth())),
  _PageCase('Contact Us', () => const ContactUsScreen()),
  _PageCase(
    'Support (signed out, from Login)',
    () => SupportScreen(authService: _auth(), showBottomNav: false),
  ),
  _PageCase('Support (signed in)', () => SupportScreen(authService: _auth())),
  _PageCase(
    'Home',
    () => HomeScreen(
      lastPaymentSource: FakeLastPaymentDataSource(
        entry: LastPaymentSummary(
          amount: 1234567.89,
          date: DateTime.utc(2026, 9, 28),
          currencyCode: 'AED',
        ),
      ),
      currentBalanceSource: FakeCurrentBalanceDataSource(
        amount: const CurrentBalanceAmount(
          amount: 12345678.90,
          currencyCode: 'AED',
        ),
      ),
      currentBalanceCache: FakeCachedCurrentBalanceStore(),
      dashboardService: FakeHomeDashboardService(
        data: const HomeDashboardData(
          activeOrdersCount: '1,234',
          overdueInvoicesAmount: '1,234,567.89',
        ),
      ),
    ),
  ),
  _PageCase(
    'Orders',
    () => OrdersScreen(
      salesOrderLinesSource: FakeSalesOrderLinesDataSource(
        page: samplePage(rows: _orderLines(distinct: true)),
      ),
    ),
  ),
  _PageCase(
    'Order Detail',
    () => OrderDetailScreen(
      documentNo: 'SO-24001',
      orderDetailSource: FakeOrderDetailDataSource(lines: _orderLines()),
      invoiceLookupSource: FakeInvoiceLookupDataSource(),
    ),
  ),
  _PageCase(
    'Check Availability',
    () => CheckAvailabilityScreen(
      catalogueSearchService: FakeItemCatalogueSearchService()
        ..defaultResultBuilder = (query) => ItemCatalogueExactMatch(
          query,
          BusinessCentralItemSearchGroup(
            commonItemNo: '1038',
            totalInventory: 0,
            variations: [for (var i = 0; i < 6; i++) _variation(i)],
          ),
        ),
      stockLookupService: _stock(),
      authService: _auth(),
    ),
    prepare: (tester) async {
      await tester.enterText(find.byType(TextField), '1038');
      await tester.tap(find.byIcon(Icons.search_rounded));
      await _settle(tester);
      final row = find.byKey(const ValueKey('variation-$_fabricCode-0'));
      expect(row, findsOneWidget);
    },
  ),
  _PageCase(
    'Variation Detail',
    () => VariationDetailScreen(
      variation: _variation(0),
      commonItemNo: '1038',
      stockLookupService: _stock(),
      initials: 'AN',
    ),
  ),
  _PageCase(
    'Variation Detail (swiped to the next)',
    () => VariationDetailScreen(
      variation: _variation(0),
      variations: [for (var i = 0; i < 3; i++) _variation(i)],
      commonItemNo: '1038',
      stockLookupService: _stock(),
      initials: 'AN',
    ),
    prepare: (tester) async {
      final pages = find.byKey(const ValueKey('variation-detail-pages'));
      final isRtl =
          Directionality.of(tester.element(pages)) == TextDirection.rtl;
      final width = tester.getSize(pages).width;
      await tester.drag(pages, Offset((isRtl ? 0.7 : -0.7) * width, 0));
      await _settle(tester);
      expect(
        find.byKey(ValueKey('variation-page-${_variation(1).itemNo}')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('variation-swipe-message')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('variation-detail-availability-card')),
        findsOneWidget,
      );
    },
  ),
  _PageCase(
    'Variation Detail (similar fabrics)',
    () => CheckAvailabilityScreen(
      catalogueSearchService: FakeItemCatalogueSearchService()
        ..defaultResultBuilder = (query) => ItemCatalogueExactMatch(
          query,
          BusinessCentralItemSearchGroup(
            commonItemNo: '1038',
            totalInventory: 0,
            variations: [for (var i = 0; i < 4; i++) _variation(i)],
          ),
        ),
      stockLookupService: _stock(),
      authService: _auth(),
    ),
    prepare: (tester) async {
      await tester.enterText(find.byType(TextField), '1038');
      await tester.tap(find.byIcon(Icons.search_rounded));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('variation-$_fabricCode-0')));
      await _settle(tester);
      expect(
        find.byKey(const ValueKey('stock-similar-fabrics')),
        findsOneWidget,
      );
    },
  ),
  _PageCase(
    'Scan Stock',
    () => ScanStockScreen(
      permissionService: FakeScanCameraPermissionService(),
      scannerController: FakeBarcodeScannerController(),
      stockLookupService: _stock(),
      lastScanStore: FakeLastScanStore(),
      scanHistoryStore: FakeScanHistoryStore(),
    ),
  ),
  _PageCase(
    'Scan Stock (result)',
    () => ScanStockScreen(
      permissionService: FakeScanCameraPermissionService(),
      scannerController: _resultScanner = FakeBarcodeScannerController(),
      stockLookupService: _stock(),
      lastScanStore: FakeLastScanStore(),
      scanHistoryStore: FakeScanHistoryStore(),
    ),
    prepare: (tester) async {
      _resultScanner.emit(_fabricCode);
      await _settle(tester);
      expect(
        find.byKey(const ValueKey('scan-stock-result-card')),
        findsOneWidget,
      );
    },
  ),
  _PageCase(
    'Scan History',
    () => ScanHistoryScreen(
      historyStore: FakeScanHistoryStore(
        initial: [
          for (var i = 0; i < 12; i++)
            PersistedScanRecord(
              rawCode: '$_fabricCode-$i',
              scannedAt: DateTime.utc(2026, 7, 1 + i, 10),
              itemNo: '$_fabricCode-$i',
              description: _longFabric,
              batchReference: 'BATCH-2026-000001-LONG',
            ),
        ],
      ),
      lastScanStore: FakeLastScanStore(),
    ),
  ),
  _PageCase(
    'Account Balance',
    () => AccountBalanceScreen(
      service: FakeAccountBalanceService(),
      exporter: FakeAccountStatementExporter(),
      currencyCode: 'AED',
      quickHistorySource: FakeQuickHistoryDataSource(rows: _transactions),
      balanceHistorySource: FakeBalanceHistoryDataSource(
        currencyCode: 'AED',
        points: [
          for (var i = 0; i < 12; i++)
            BalanceHistoryPoint(
              date: DateTime.utc(2026, 1, 1 + i * 2),
              balance: 1000000.0 + i * 54321,
              currencyCode: 'AED',
            ),
        ],
      ),
      authService: _auth(),
      localProfileStore: FakeLocalCustomerProfileStore(),
      invoiceLinesService: FakeInvoiceLinesByNumberService(),
      pdfService: FakeOrderPdfService(),
      documentActions: FakeDocumentActions(),
      orderDocumentContext: FakeOrderDocumentContext(),
    ),
  ),
  _PageCase(
    'Transaction Details',
    () => AccountTransactionDetailsScreen(transaction: _transactions.first),
  ),
  _PageCase(
    'Invoices',
    () => InvoicesScreen(
      invoicesService: InvoicesService(
        apiClient: AncApiClient(httpClient: _InvoicesHttpClient()),
        sessionStore: _sessionStore(),
      ),
      pdfService: FakeOrderPdfService(),
      documentActions: FakeDocumentActions(),
      orderDocumentContext: FakeOrderDocumentContext(),
    ),
    prepare: (tester) async {
      expect(find.textContaining('INV-2026-0000'), findsWidgets);
    },
  ),
  _PageCase(
    'Invoice Details',
    () => InvoiceDetailsScreen(
      invoiceNumber: '#INV-8821',
      pdfService: FakeInvoicePdfService(),
      documentActions: FakeInvoiceDocumentActions(),
    ),
  ),
  _PageCase(
    'Edit Profile',
    () => EditProfileScreen(
      service: FakeProfileService(),
      logoutService: FakeLogoutService(),
      authService: _auth(),
      localProfileStore: FakeLocalCustomerProfileStore(),
      avatarPickerService: FakeAvatarPickerService(),
      avatarPermissionService: FakeAvatarPermissionService(),
      avatarCropperService: FakeAvatarCropperService(),
      avatarImageProcessor: FakeAvatarImageProcessor(),
      avatarController: CurrentUserAvatarController(),
    ),
  ),
  _PageCase(
    'Change Password',
    () => ChangePasswordScreen(
      authService: _auth(),
      avatarController: CurrentUserAvatarController(),
    ),
  ),
];

late FakeBarcodeScannerController _resultScanner;

/// Fixed pumps rather than pumpAndSettle: the scanner frame animates
/// forever.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 400));
}

/// Body elements wider than the shared content column. App bars and the tab
/// bar span the window by design; so do plain page-wide backgrounds, which
/// is why only interactive and card-like (rounded/bordered) widgets count.
Set<String> _overWideContent(double windowWidth) {
  bool isContent(Widget widget) {
    if (widget is InkWell ||
        widget is TextField ||
        widget is ButtonStyleButton) {
      return true;
    }
    if (widget is DecoratedBox) {
      final decoration = widget.decoration;
      return decoration is BoxDecoration &&
          (decoration.borderRadius != null || decoration.border is Border);
    }
    return false;
  }

  final found = <String>{};
  for (final element in find.byWidgetPredicate(isContent).evaluate()) {
    var isChrome = false;
    element.visitAncestorElements((ancestor) {
      isChrome =
          ancestor.widget is AppBar ||
          ancestor.widget is HomeHeader ||
          ancestor.widget is CustomBottomNav;
      return !isChrome;
    });
    final box = element.renderObject;
    if (isChrome || box is! RenderBox || !box.hasSize) continue;
    if (element.widget is DecoratedBox && box.size.width == windowWidth) {
      continue;
    }
    if (box.size.width > kMaxContentWidth) {
      found.add(
        '${box.size.width.round()}px wide: '
        '${element.debugGetCreatorChain(12)}',
      );
    }
  }
  return found;
}

/// Height of the tallest vertical scroll area - what is left for the
/// page's own content once headers, pinned bars and the keyboard are placed.
double _contentHeight(WidgetTester tester) => tester
    .stateList<ScrollableState>(find.byType(Scrollable))
    .where((s) => axisDirectionToAxis(s.axisDirection) == Axis.vertical)
    .map((s) => s.position.viewportDimension)
    .fold(0, math.max);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final page in _pages) {
    for (final language in _languages) {
      testWidgets('${page.name} is responsive in $language', (tester) async {
        final problems = <String>{};
        var where = 'initial layout';

        // Collected rather than thrown, so one run reports every broken
        // size instead of only the first.
        final originalOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          final location = RegExp(
            r'(\w+\.dart):(\d+)',
          ).firstMatch(details.toString().split('widget was').last);
          problems.add(
            '$where: ${details.exceptionAsString().split('\n').first} '
            '[${location?.group(0) ?? 'unknown'}]',
          );
        };

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        try {
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(language),
              supportedLocales: const [
                Locale('en'),
                Locale('ar'),
                Locale('fr'),
              ],
              localizationsDelegates: const [
                AppTranslationsDelegate(),
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: page.build(),
            ),
          );
          await _settle(tester);
          await page.prepare?.call(tester);

          for (final scale in _textScales) {
            for (final size in _sizes) {
              where = '${size.width.toInt()}x${size.height.toInt()} @${scale}x';
              tester.platformDispatcher.textScaleFactorTestValue = scale;
              tester.view.physicalSize = size;
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 400));

              void checkWidths() {
                if (size.width <= kMaxContentWidth) return;
                problems.addAll(
                  _overWideContent(size.width).map((e) => '$where: $e'),
                );
              }

              checkWidths();
              final height = _contentHeight(tester);
              if (height < 100) {
                problems.add('$where: only ${height.round()}px for content');
              }
              for (final state
                  in tester
                      .stateList<ScrollableState>(find.byType(Scrollable))
                      .toList()) {
                if (!state.mounted ||
                    axisDirectionToAxis(state.axisDirection) != Axis.vertical) {
                  continue;
                }
                final position = state.position;
                // Stops once a jump makes no progress; an extent that cannot be
                // reached would otherwise loop forever.
                var previous = double.negativeInfinity;
                while (position.pixels > previous &&
                    position.pixels < position.maxScrollExtent) {
                  previous = position.pixels;
                  position.jumpTo(
                    (position.pixels + position.viewportDimension).clamp(
                      0.0,
                      position.maxScrollExtent,
                    ),
                  );
                  await tester.pump();
                  checkWidths();
                }
                position.jumpTo(position.minScrollExtent);
                await tester.pump();
              }
            }
          }

          tester.platformDispatcher.textScaleFactorTestValue = 1.0;
          for (final size in _sizes) {
            where = '${size.width.toInt()}x${size.height.toInt()} keyboard';
            tester.view.physicalSize = size;
            tester.view.viewInsets = FakeViewPadding(
              bottom: size.height * 0.42,
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            // Only pages that can bring up the keyboard themselves; Scan
            // Stock's manual entry opens in a sheet above the page.
            final hasField = find.byType(TextField).evaluate().isNotEmpty;
            final height = _contentHeight(tester);
            if (hasField && height < 48) {
              problems.add('$where: only ${height.round()}px for content');
            }
          }
          // Unmount so perpetual animations/timers end with the test.
          await tester.pumpWidget(const SizedBox());
        } finally {
          FlutterError.onError = originalOnError;
        }

        expect(problems, isEmpty, reason: problems.join('\n'));
      });
    }
  }
}
