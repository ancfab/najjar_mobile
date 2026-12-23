//The test folder contains automated Flutter widget tests. We added Home screen tests to validate navigation, responsive layout, catalogue lookup states, and pull-to-refresh behavior. These tests do not affect the production app; they are only used during development to make sure future changes do not break the UI.
// Widget checks for the Home screen: narrow-width overflow safety and the
// navigation wiring for the Scan CTA and bottom tab bar.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:anc_fabrics/models/auth/auth_session.dart';
import 'package:anc_fabrics/models/cached_current_balance.dart';
import 'package:anc_fabrics/screens/account_balance_screen.dart';
import 'package:anc_fabrics/screens/edit_profile_screen.dart';
import 'package:anc_fabrics/screens/home_screen.dart';
import 'package:anc_fabrics/screens/orders_screen.dart';
import 'package:anc_fabrics/screens/scan_stock_screen.dart';
import 'package:anc_fabrics/screens/check_availability_screen.dart';
import 'package:anc_fabrics/services/anc_api_client.dart';
import 'package:anc_fabrics/services/auth_service.dart';
import 'package:anc_fabrics/services/business_central_error_mapper.dart';
import 'package:anc_fabrics/services/cached_current_balance_store.dart';
import 'package:anc_fabrics/services/current_balance_data_source.dart';
import 'package:anc_fabrics/services/current_balance_service.dart';
import 'package:anc_fabrics/services/demo_current_balance_data_source.dart';
import 'package:anc_fabrics/services/snapshot_current_balance_data_source.dart';
import 'package:anc_fabrics/services/home_dashboard_service.dart';
import 'package:anc_fabrics/services/last_payment_data_source.dart';
import 'package:anc_fabrics/widgets/balance_card.dart';
import 'package:anc_fabrics/widgets/custom_bottom_nav.dart';
import 'package:anc_fabrics/widgets/home_header.dart';
import 'package:anc_fabrics/widgets/last_payment_card.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:anc_fabrics/localization/app_translations_delegate.dart';

import 'helpers/fake_auth_session_store.dart';
import 'helpers/fake_cached_current_balance_store.dart';
import 'helpers/fake_current_balance_data_source.dart';
import 'helpers/fake_home_dashboard_service.dart';
import 'helpers/fake_last_payment_data_source.dart';

const _syntheticToken = 'synthetic-id|synthetic-secret';

/// An http.Client that fails the test if it is ever called — Home screen's
/// username load only ever calls [AuthService.currentSession] (a local
/// secure-storage read), never the network, so any real HTTP attempt here
/// indicates a bug.
class _ShouldNeverBeCalledHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw StateError(
      'AuthService must not call the ANC API from HomeScreen — only '
      'currentSession (a local secure-storage read) is used here.',
    );
  }

  @override
  void close() {}
}

/// Builds a real [AuthService] over a [FakeAuthSessionStore] seeded with
/// [session] (or left empty when `null`, simulating no persisted session) —
/// the same real-service-over-fake-transport pattern used throughout
/// edit_profile_screen_test.dart, so HomeScreen's real
/// `AuthService.currentSession` call is exercised for real rather than
/// re-implemented as a parallel fake.
AuthService _authServiceFor({AuthSession? session}) {
  final store = FakeAuthSessionStore();
  if (session != null) store.seed(session);
  return AuthService(
    apiClient: AncApiClient(httpClient: _ShouldNeverBeCalledHttpClient()),
    sessionStore: store,
  );
}

/// A canned [LastPaymentSummary] (negative `amount`, matching the confirmed
/// `customer_details.lastPaymentAmount` contract's sign convention), used
/// as the default Last Payment fixture so pre-existing Home screen tests
/// (that don't care about Last Payment specifically) get a fast,
/// deterministic, non-mock result instead of hitting real HTTP/secure
/// storage — which never resolves in this widget-test sandbox (see
/// AccountBalanceScreen's Quick History tests for the same issue with a
/// live data source default).
LastPaymentSummary _sampleLastPaymentSummary({
  DateTime? date,
  double amount = -200.0,
  String? currencyCode = 'AED',
}) {
  return LastPaymentSummary(
    amount: amount,
    date: date ?? DateTime(2026, 1, 5),
    currencyCode: currencyCode,
  );
}

/// A canned live [CurrentBalanceAmount], distinct from both the retired
/// `$42,850.00` mock and the confirmed USD contract example, used as the
/// default Current Balance fixture so pre-existing Home screen tests (that
/// don't care about Current Balance specifically) get a fast, deterministic,
/// non-mock result instead of hitting real HTTP/secure storage — which
/// never resolves in this widget-test sandbox (same issue documented for
/// Last Payment below).
const _sampleCurrentBalance = CurrentBalanceAmount(
  amount: 15320.75,
  currencyCode: 'AED',
);

Future<void> _pumpHomeScreen(
  WidgetTester tester,
  double width, {
  LastPaymentDataSource? lastPaymentSource,
  CurrentBalanceDataSource? currentBalanceSource,
  CachedCurrentBalanceStore? currentBalanceCache,
  AuthService? authService,
  HomeDashboardService? dashboardService,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
      localizationsDelegates: const [
        AppTranslationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: HomeScreen(
        lastPaymentSource:
            lastPaymentSource ??
            FakeLastPaymentDataSource(entry: _sampleLastPaymentSummary()),
        currentBalanceSource:
            currentBalanceSource ??
            FakeCurrentBalanceDataSource(amount: _sampleCurrentBalance),
        // Empty by default: the live SecureCachedCurrentBalanceStore would
        // reach for the real secure-storage platform channel, and an empty
        // cache keeps every pre-existing expectation (spinner first, then
        // the live figure) exactly as it was.
        currentBalanceCache:
            currentBalanceCache ?? FakeCachedCurrentBalanceStore(),
        authService: authService ?? _authServiceFor(),
        // Defaults to a fake — the live ApiHomeDashboardService default
        // would make a real network call in this widget-test sandbox.
        dashboardService: dashboardService ?? FakeHomeDashboardService(),
      ),
    ),
  );
  await tester.pump();
  // Home screen loads dashboard data on initState; advance past the fake's
  // async resolution explicitly since pumpAndSettle won't wait for a bare
  // Timer that isn't tied to a scheduled frame.
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pumpAndSettle();
}

/// Pumps a Home screen without ever calling `pumpAndSettle`, for scenarios
/// where the Last Payment row is left showing its indeterminate
/// [CircularProgressIndicator] (loading, or a swallowed
/// [SessionExpiredException]) — `pumpAndSettle` would wait on that
/// perpetually-animating spinner forever.
Future<void> _pumpHomeScreenWithoutSettling(
  WidgetTester tester,
  LastPaymentDataSource lastPaymentSource, {
  CurrentBalanceDataSource? currentBalanceSource,
  CachedCurrentBalanceStore? currentBalanceCache,
}) async {
  tester.view.physicalSize = const Size(390, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
      localizationsDelegates: const [
        AppTranslationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: HomeScreen(
        lastPaymentSource: lastPaymentSource,
        currentBalanceSource:
            currentBalanceSource ??
            FakeCurrentBalanceDataSource(amount: _sampleCurrentBalance),
        currentBalanceCache:
            currentBalanceCache ?? FakeCachedCurrentBalanceStore(),
        authService: _authServiceFor(),
        dashboardService: FakeHomeDashboardService(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
}

/// Throws a [BusinessCentralFailureException] on its first call (simulating
/// a retryable upstream failure), then succeeds on every call after —
/// lets a test prove Retry issues a brand-new live request rather than
/// replaying a cached failure.
class _FlakyLastPaymentDataSource implements LastPaymentDataSource {
  int callCount = 0;

  @override
  Future<LastPaymentSummary?> fetchLatestPayment() async {
    callCount++;
    if (callCount == 1) {
      throw const BusinessCentralFailureException(
        BusinessCentralUpstreamFailure(),
      );
    }
    return _sampleLastPaymentSummary();
  }
}

/// Throws a [BusinessCentralFailureException] on its first call (simulating
/// a retryable upstream failure), then succeeds on every call after — the
/// Current Balance counterpart to [_FlakyLastPaymentDataSource].
class _FlakyCurrentBalanceDataSource implements CurrentBalanceDataSource {
  int callCount = 0;

  @override
  Future<CurrentBalanceAmount> fetchCurrentBalance() async {
    callCount++;
    if (callCount == 1) {
      throw const BusinessCentralFailureException(
        BusinessCentralUpstreamFailure(),
      );
    }
    return _sampleCurrentBalance;
  }
}

/// Answers each successive [fetchCurrentBalance] call with the next
/// [Completer] from [_pending], in call order — lets a test control exactly
/// when each of several in-flight calls resolves, to exercise stale-response
/// protection (a slower earlier call resolving after a faster later one).
class _SequencedCurrentBalanceDataSource implements CurrentBalanceDataSource {
  _SequencedCurrentBalanceDataSource(this._pending);

  final List<Completer<CurrentBalanceAmount>> _pending;
  int callCount = 0;

  @override
  Future<CurrentBalanceAmount> fetchCurrentBalance() async {
    final completer = _pending[callCount];
    callCount++;
    return completer.future;
  }
}

/// Pumps only far enough for a pushed route's transition to finish, without
/// waiting for every animation to settle.
///
/// AccountBalanceScreen's Quick History defaults to a live
/// LedgerQuickHistoryDataSource, which in this widget-test sandbox never
/// resolves (no secure-storage platform handler is registered), leaving its
/// loading spinner animating indefinitely. These navigation tests only care
/// that the push transition completed, not that Quick History finished
/// loading, so `pumpAndSettle` (which would wait on that spinner forever)
/// is deliberately avoided here.
Future<void> _pumpRouteTransition(WidgetTester tester) async {
  await tester.pump(); // start the push transition
  // AccountBalanceScreen's _loadSummary awaits MockAccountBalanceService's
  // two 400ms simulated delays sequentially (fetchSummary, then
  // fetchCreditUtilization) — long enough for both, plus the push
  // transition, to finish, so no dangling Timer trips
  // AutomatedTestWidgetsFlutterBinding's post-test invariant check.
  await tester.pump(const Duration(milliseconds: 900));
  await tester.pump(); // let the now-covered route finish settling offstage
}

void main() {
  for (final width in [320.0, 360.0, 390.0, 430.0]) {
    testWidgets('Home screen has no overflow at ${width}px width', (
      tester,
    ) async {
      await _pumpHomeScreen(tester, width);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Scan Fabric Availability CTA opens the Scan Stock screen', (
    tester,
  ) async {
    await _pumpHomeScreen(tester, 390);

    await tester.tap(find.text('Scan Fabric Availability'));
    // ScanStockScreen's QR-frame corners/scan-line run a perpetually
    // repeating AnimationController, which pumpAndSettle would wait on
    // forever — pump just far enough for the push transition to finish.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(ScanStockScreen), findsOneWidget);
    expect(find.text('Scan Stock'), findsOneWidget);
    // Not asserted here: the scanning UI (QR frame/instruction), since
    // reaching it requires the real camera permission request to resolve
    // — this test doesn't inject a fake permission/scanner service (that's
    // covered in scan_stock_screen_test.dart), and no platform channel
    // handler is registered for permission_handler in this widget test.
  });

  testWidgets(
    'Home no longer shows the Check Availability search card (moved to the '
    'Stock tab), and Support is no longer a footer tab',
    (tester) async {
      await _pumpHomeScreen(tester, 390);

      expect(find.byType(TextField), findsNothing);
      expect(find.text('Check Availability'), findsNothing);
      // The Scan Fabric Availability CTA stays on Home.
      expect(find.text('Scan Fabric Availability'), findsOneWidget);

      final navLabels = find.descendant(
        of: find.byType(CustomBottomNav),
        matching: find.byType(Text),
      );
      expect(tester.widgetList<Text>(navLabels).map((t) => t.data).toList(), [
        'Home',
        'Orders',
        'Stock',
        'Profile',
      ]);
    },
  );

  testWidgets('Bottom tabs navigate to Orders, Stock, and Profile', (
    tester,
  ) async {
    await _pumpHomeScreen(tester, 390);

    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    expect(find.byType(OrdersScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Stock'));
    await tester.pumpAndSettle();
    expect(find.byType(CheckAvailabilityScreen), findsOneWidget);
    // The Stock tab root has no back arrow; return through its footer.
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    expect(find.byType(CheckAvailabilityScreen), findsNothing);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.byType(EditProfileScreen), findsOneWidget);
  });

  group('Bottom navigation', () {
    testWidgets('Shows the bottom navigation with Home selected', (
      tester,
    ) async {
      await _pumpHomeScreen(tester, 390);

      expect(find.byType(CustomBottomNav), findsOneWidget);
      expect(find.byType(CustomBottomNavItem), findsNWidgets(4));

      final bottomNav = tester.widget<CustomBottomNav>(
        find.byType(CustomBottomNav),
      );
      expect(bottomNav.currentIndex, 0);
    });

    testWidgets(
      'Tapping the already-selected Home tab does not push a new route',
      (tester) async {
        await _pumpHomeScreen(tester, 390);

        await tester.tap(find.text('Home'));
        await tester.pumpAndSettle();

        expect(find.byType(HomeScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  testWidgets('Pull-to-refresh reloads the dashboard without errors', (
    tester,
  ) async {
    await _pumpHomeScreen(tester, 390);

    await tester.fling(
      find.byType(RefreshIndicator),
      const Offset(0, 300),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(BalanceCard), findsOneWidget);
  });

  group('Current Balance card', () {
    testWidgets('Loading state does not show mock or stale balance data', (
      tester,
    ) async {
      final pending = Completer<CurrentBalanceAmount>();
      await _pumpHomeScreenWithoutSettling(
        tester,
        FakeLastPaymentDataSource(entry: _sampleLastPaymentSummary()),
        currentBalanceSource: FakeCurrentBalanceDataSource(
          pendingFuture: pending.future,
        ),
      );

      expect(
        find.byKey(const ValueKey('current-balance-loading')),
        findsOneWidget,
      );
      expect(find.byType(BalanceCard), findsNothing);
      expect(find.text('\$42,850.00'), findsNothing);

      pending.complete(_sampleCurrentBalance);
      await tester.pump();
      await tester.pump();
    });

    testWidgets('Successful live data replaces the mock value', (tester) async {
      await _pumpHomeScreen(tester, 390);

      expect(
        find.descendant(
          of: find.byType(BalanceCard),
          matching: find.text('AED 15,320.75'),
        ),
        findsOneWidget,
      );
      expect(find.text('\$42,850.00'), findsNothing);
    });

    testWidgets(
      'A zero balance displays a real zero, never an empty card or mock '
      'data',
      (tester) async {
        await _pumpHomeScreen(
          tester,
          390,
          currentBalanceSource: FakeCurrentBalanceDataSource(
            amount: const CurrentBalanceAmount(amount: 0, currencyCode: 'USD'),
          ),
        );

        expect(
          find.descendant(
            of: find.byType(BalanceCard),
            matching: find.text('USD 0.00'),
          ),
          findsOneWidget,
        );
        expect(find.text('\$42,850.00'), findsNothing);
      },
    );

    testWidgets(
      'A blank/unknown currency shows the plain amount, never a guessed '
      '"\$"',
      (tester) async {
        await _pumpHomeScreen(
          tester,
          390,
          currentBalanceSource: FakeCurrentBalanceDataSource(
            amount: const CurrentBalanceAmount(amount: 500, currencyCode: null),
          ),
        );

        expect(
          find.descendant(
            of: find.byType(BalanceCard),
            matching: find.text('500.00'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(BalanceCard),
            matching: find.textContaining('\$'),
          ),
          findsNothing,
        );
      },
    );

    testWidgets('Failed live requests do not show mock financial data', (
      tester,
    ) async {
      await _pumpHomeScreen(
        tester,
        390,
        currentBalanceSource: FakeCurrentBalanceDataSource(
          error: const BusinessCentralFailureException(
            BusinessCentralUpstreamFailure(),
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey('current-balance-error')),
        findsOneWidget,
      );
      expect(find.byType(BalanceCard), findsNothing);
      expect(find.text('\$42,850.00'), findsNothing);
    });

    testWidgets(
      'HTTP 401 (SessionExpiredException) shows no local error card',
      (tester) async {
        await _pumpHomeScreenWithoutSettling(
          tester,
          FakeLastPaymentDataSource(entry: _sampleLastPaymentSummary()),
          currentBalanceSource: FakeCurrentBalanceDataSource(
            error: const SessionExpiredException(),
          ),
        );

        expect(
          find.byKey(const ValueKey('current-balance-error')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('HTTP 502 shows a retryable upstream error', (tester) async {
      await _pumpHomeScreen(
        tester,
        390,
        currentBalanceSource: FakeCurrentBalanceDataSource(
          error: const BusinessCentralFailureException(
            BusinessCentralUpstreamFailure(),
          ),
        ),
      );

      final shell = find.byKey(const ValueKey('current-balance-error'));
      expect(shell, findsOneWidget);
      expect(
        find.descendant(
          of: shell,
          matching: find.text("Couldn't load data right now."),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: shell, matching: find.text('Retry')),
        findsOneWidget,
      );
    });

    testWidgets('HTTP 503 shows a distinct temporarily-unavailable error', (
      tester,
    ) async {
      await _pumpHomeScreen(
        tester,
        390,
        currentBalanceSource: FakeCurrentBalanceDataSource(
          error: const BusinessCentralFailureException(
            BusinessCentralTemporarilyUnavailable(),
          ),
        ),
      );

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('current-balance-error')),
          matching: find.text('Temporarily unavailable.'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('A network failure shows a retryable error', (tester) async {
      await _pumpHomeScreen(
        tester,
        390,
        currentBalanceSource: FakeCurrentBalanceDataSource(
          error: const BusinessCentralFailureException(
            BusinessCentralNetworkFailure(),
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey('current-balance-error')),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsWidgets);
    });

    testWidgets(
      'An inconsistent-currency response shows a safe generic error',
      (tester) async {
        await _pumpHomeScreen(
          tester,
          390,
          currentBalanceSource: FakeCurrentBalanceDataSource(
            error: const CurrentBalanceInconsistentCurrencyException({
              'AED',
              'USD',
            }),
          ),
        );

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('current-balance-error')),
            matching: find.text("Couldn't load data right now."),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Retry issues a new live request and a successful retry replaces the '
      'error state',
      (tester) async {
        final source = _FlakyCurrentBalanceDataSource();
        await _pumpHomeScreen(tester, 390, currentBalanceSource: source);
        expect(source.callCount, 1);
        expect(
          find.byKey(const ValueKey('current-balance-error')),
          findsOneWidget,
        );

        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('current-balance-error')),
            matching: find.text('Retry'),
          ),
        );
        await tester.pump();
        await tester.pumpAndSettle();

        expect(source.callCount, 2);
        expect(
          find.byKey(const ValueKey('current-balance-error')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(BalanceCard),
            matching: find.text('AED 15,320.75'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('Pull-to-refresh reloads Current Balance', (tester) async {
      final source = FakeCurrentBalanceDataSource(
        amount: _sampleCurrentBalance,
      );
      await _pumpHomeScreen(tester, 390, currentBalanceSource: source);
      expect(source.callCount, 1);

      await tester.fling(
        find.byType(RefreshIndicator),
        const Offset(0, 300),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();

      expect(source.callCount, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Stale-response protection: a slower initial load never overwrites a '
      'faster refresh result',
      (tester) async {
        final firstCall = Completer<CurrentBalanceAmount>();
        final secondCall = Completer<CurrentBalanceAmount>();
        final source = _SequencedCurrentBalanceDataSource([
          firstCall,
          secondCall,
        ]);

        tester.view.physicalSize = const Size(390, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
            localizationsDelegates: const [
              AppTranslationsDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: HomeScreen(
              lastPaymentSource: FakeLastPaymentDataSource(
                entry: _sampleLastPaymentSummary(),
              ),
              currentBalanceSource: source,
              currentBalanceCache: FakeCachedCurrentBalanceStore(),
              authService: _authServiceFor(),
              dashboardService: FakeHomeDashboardService(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        // Current Balance's first load (call #1) is still pending.
        expect(source.callCount, 1);

        await tester.fling(
          find.byType(RefreshIndicator),
          const Offset(0, 300),
          1000,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        // Pull-to-refresh started a second Current Balance load (call #2).
        expect(source.callCount, 2);

        // The newer call resolves first...
        secondCall.complete(
          const CurrentBalanceAmount(amount: 500.0, currencyCode: 'USD'),
        );
        await tester.pump();
        await tester.pump();

        // ...then the stale first call resolves after it — it must be
        // discarded, never overwriting the fresher result.
        firstCall.complete(
          const CurrentBalanceAmount(amount: 999.0, currencyCode: 'USD'),
        );
        await tester.pump();
        await tester.pump();
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(BalanceCard),
            matching: find.text('USD 500.00'),
          ),
          findsOneWidget,
        );
        expect(find.text('USD 999.00'), findsNothing);
      },
    );
  });

  group('Current Balance cache', () {
    CachedCurrentBalance cachedBalance(double amount, {String? currency}) {
      return CachedCurrentBalance(
        amount: CurrentBalanceAmount(amount: amount, currencyCode: currency),
        cachedAt: DateTime.utc(2026, 9, 30, 12),
      );
    }

    testWidgets(
      'A cached balance renders while the live sweep is still running, '
      'instead of a spinner',
      (tester) async {
        final pending = Completer<CurrentBalanceAmount>();
        await _pumpHomeScreenWithoutSettling(
          tester,
          FakeLastPaymentDataSource(entry: _sampleLastPaymentSummary()),
          currentBalanceSource: FakeCurrentBalanceDataSource(
            pendingFuture: pending.future,
          ),
          currentBalanceCache: FakeCachedCurrentBalanceStore(
            cached: cachedBalance(1234.50, currency: 'USD'),
          ),
        );
        await tester.pump();

        expect(
          find.descendant(
            of: find.byType(BalanceCard),
            matching: find.text('USD 1,234.50'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('current-balance-loading')),
          findsNothing,
        );
        // Nothing claims the figure is stale while the refresh is still
        // in flight — it is about to be replaced either way.
        expect(find.byKey(const ValueKey('balance-card-note')), findsNothing);

        pending.complete(
          const CurrentBalanceAmount(amount: 2000, currencyCode: 'USD'),
        );
        await tester.pump();
        await tester.pump();
      },
    );

    testWidgets('The live result replaces the cached figure and is saved', (
      tester,
    ) async {
      final cache = FakeCachedCurrentBalanceStore(
        cached: cachedBalance(1234.50, currency: 'USD'),
      );
      await _pumpHomeScreen(
        tester,
        390,
        currentBalanceSource: FakeCurrentBalanceDataSource(
          amount: const CurrentBalanceAmount(
            amount: 15320.75,
            currencyCode: 'AED',
          ),
        ),
        currentBalanceCache: cache,
      );

      expect(
        find.descendant(
          of: find.byType(BalanceCard),
          matching: find.text('AED 15,320.75'),
        ),
        findsOneWidget,
      );
      expect(find.text('USD 1,234.50'), findsNothing);
      expect(find.byKey(const ValueKey('balance-card-note')), findsNothing);
      expect(cache.savedAmounts, hasLength(1));
      expect(cache.savedAmounts.single.amount, 15320.75);
      expect(cache.savedAmounts.single.currencyCode, 'AED');
    });

    testWidgets(
      'A failed refresh keeps the cached figure, labelled as last saved, '
      'instead of the error card',
      (tester) async {
        await _pumpHomeScreen(
          tester,
          390,
          currentBalanceSource: FakeCurrentBalanceDataSource(
            error: const BusinessCentralFailureException(
              BusinessCentralTemporarilyUnavailable(),
            ),
          ),
          currentBalanceCache: FakeCachedCurrentBalanceStore(
            cached: cachedBalance(1234.50, currency: 'USD'),
          ),
        );

        expect(
          find.descendant(
            of: find.byType(BalanceCard),
            matching: find.text('USD 1,234.50'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('current-balance-error')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('balance-card-note')), findsOneWidget);
      },
    );

    testWidgets(
      'A failed load with nothing cached still shows the error card',
      (tester) async {
        await _pumpHomeScreen(
          tester,
          390,
          currentBalanceSource: FakeCurrentBalanceDataSource(
            error: const BusinessCentralFailureException(
              BusinessCentralTemporarilyUnavailable(),
            ),
          ),
          currentBalanceCache: FakeCachedCurrentBalanceStore(),
        );

        expect(
          find.byKey(const ValueKey('current-balance-error')),
          findsOneWidget,
        );
        expect(find.byType(BalanceCard), findsNothing);
      },
    );

    testWidgets('A cached figure never overwrites an already-live result', (
      tester,
    ) async {
      final slowCache = FakeCachedCurrentBalanceStore(
        cached: cachedBalance(1234.50, currency: 'USD'),
      );
      final cacheGate = Completer<void>();
      slowCache.loadDelay = cacheGate.future;

      await _pumpHomeScreen(
        tester,
        390,
        currentBalanceSource: FakeCurrentBalanceDataSource(
          amount: const CurrentBalanceAmount(
            amount: 15320.75,
            currencyCode: 'AED',
          ),
        ),
        currentBalanceCache: slowCache,
      );

      // The live figure is already on screen; the cache read only resolves
      // now, and must not drag the card back to the older number.
      cacheGate.complete();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(BalanceCard),
          matching: find.text('AED 15,320.75'),
        ),
        findsOneWidget,
      );
      expect(find.text('USD 1,234.50'), findsNothing);
    });
  });

  group('Current Balance card navigation', () {
    testWidgets('Home screen renders the Current Balance card', (tester) async {
      await _pumpHomeScreen(tester, 390);

      expect(find.byType(BalanceCard), findsOneWidget);
    });

    testWidgets('Tapping the Current Balance card opens AccountBalanceScreen', (
      tester,
    ) async {
      await _pumpHomeScreen(tester, 390);

      await tester.tap(find.byType(BalanceCard));
      await _pumpRouteTransition(tester);

      expect(find.byType(AccountBalanceScreen), findsOneWidget);
    });

    testWidgets('Back navigation from AccountBalanceScreen returns to Home', (
      tester,
    ) async {
      await _pumpHomeScreen(tester, 390);

      await tester.tap(find.byType(BalanceCard));
      await _pumpRouteTransition(tester);
      expect(find.byType(AccountBalanceScreen), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(AccountBalanceScreen), findsNothing);
    });

    testWidgets(
      'Selecting Home from AccountBalanceScreen bottom nav returns to Home '
      'without creating a duplicate Home screen',
      (tester) async {
        await _pumpHomeScreen(tester, 390);

        await tester.tap(find.byType(BalanceCard));
        await _pumpRouteTransition(tester);
        expect(find.byType(AccountBalanceScreen), findsOneWidget);

        await tester.tap(find.text('Home'));
        await tester.pumpAndSettle();

        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.byType(AccountBalanceScreen), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Repeated opening and returning does not create navigation errors',
      (tester) async {
        await _pumpHomeScreen(tester, 390);

        for (var i = 0; i < 3; i++) {
          await tester.tap(find.byType(BalanceCard));
          await _pumpRouteTransition(tester);
          expect(find.byType(AccountBalanceScreen), findsOneWidget);

          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.byType(HomeScreen), findsOneWidget);
        }

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Passes Current Balance\'s already-loaded ledger-derived currency '
      'code into AccountBalanceScreen',
      (tester) async {
        await _pumpHomeScreen(tester, 390);

        await tester.tap(find.byType(BalanceCard));
        await _pumpRouteTransition(tester);

        final screen = tester.widget<AccountBalanceScreen>(
          find.byType(AccountBalanceScreen),
        );
        // _sampleCurrentBalance's fixture currency — see its doc comment.
        expect(screen.currencyCode, 'AED');
      },
    );

    testWidgets(
      'A blank/unresolved Current Balance currency passes null through, '
      'never a guessed code',
      (tester) async {
        await _pumpHomeScreen(
          tester,
          390,
          currentBalanceSource: FakeCurrentBalanceDataSource(
            amount: const CurrentBalanceAmount(amount: 500, currencyCode: null),
          ),
        );

        await tester.tap(find.byType(BalanceCard));
        await _pumpRouteTransition(tester);

        final screen = tester.widget<AccountBalanceScreen>(
          find.byType(AccountBalanceScreen),
        );
        expect(screen.currencyCode, isNull);
      },
    );

    testWidgets(
      'Regression: Account Balance shows the ledger Currency_Code, never '
      'the login country region — a login country of AE with a ledger '
      'Currency_Code of USD must render USD, not AED',
      (tester) async {
        const sessionWithAeCountry = AuthSession(
          token: 'synthetic-id|synthetic-secret',
          userId: 7,
          username: 'sample.user',
          phone: '+9715xxxxxxxx',
          country: 'AE',
          clientId: 'ANCNAJJAR',
          mustChangePassword: false,
        );
        await _pumpHomeScreen(
          tester,
          390,
          authService: _authServiceFor(session: sessionWithAeCountry),
          currentBalanceSource: FakeCurrentBalanceDataSource(
            amount: const CurrentBalanceAmount(
              amount: 36711.73,
              currencyCode: 'USD',
            ),
          ),
        );

        await tester.tap(find.byType(BalanceCard));
        await _pumpRouteTransition(tester);

        final screen = tester.widget<AccountBalanceScreen>(
          find.byType(AccountBalanceScreen),
        );
        expect(screen.currencyCode, 'USD');
        expect(screen.currencyCode, isNot('AED'));
      },
    );
  });

  group('Current Balance demo mode', () {
    // TEMPORARY CLIENT DEMO MODE: covers resolveDefaultCurrentBalanceDataSource
    // (the pure resolver HomeScreen falls back to when no currentBalanceSource
    // is injected) for both DemoConfig.useDemoCurrentBalance branches,
    // regardless of the flag's current compiled-in value. With the flag now
    // false, HomeScreen's real default is SnapshotCurrentBalanceDataSource
    // (the two-parallel-request balance, replacing the full ledger sweep), so
    // the widget test below always injects a currentBalanceSource rather
    // than relying on the default (which would attempt real HTTP/secure
    // storage and hang in the widget-test sandbox).
    test('useDemo: true resolves to DemoCurrentBalanceDataSource, never the '
        'live ledger-entries integration', () {
      final source = resolveDefaultCurrentBalanceDataSource(useDemo: true);
      expect(source, isA<DemoCurrentBalanceDataSource>());
    });

    test('useDemo: false resolves to SnapshotCurrentBalanceDataSource — the '
        'single-snapshot balance, never the per-page ledger sweep that left '
        'the card spinning', () {
      final source = resolveDefaultCurrentBalanceDataSource(useDemo: false);
      expect(source, isA<SnapshotCurrentBalanceDataSource>());
      expect(source, isNot(isA<LiveCurrentBalanceDataSource>()));
    });

    testWidgets(
      'With DemoConfig.useDemoCurrentBalance false, HomeScreen resolves its '
      'default CurrentBalanceDataSource to Live — so widget tests must '
      'always inject a currentBalanceSource to avoid real HTTP/secure '
      'storage, and whatever that injected source returns is what the card '
      'shows',
      (tester) async {
        // Distinct from DemoCurrentBalanceDataSource.mockBalance (AED
        // 18,450.75) on purpose: if HomeScreen ever silently fell back to
        // the demo source instead of the injected one, this assertion would
        // catch it.
        const liveStyleBalance = CurrentBalanceAmount(
          amount: 27610.40,
          currencyCode: 'AED',
        );

        await _pumpHomeScreen(
          tester,
          390,
          currentBalanceSource: FakeCurrentBalanceDataSource(
            amount: liveStyleBalance,
          ),
        );

        expect(
          find.descendant(
            of: find.byType(BalanceCard),
            matching: find.text('AED 27,610.40'),
          ),
          findsOneWidget,
        );
        expect(find.text('AED 18,450.75'), findsNothing);
      },
    );
  });

  group('Last Payment row', () {
    testWidgets(
      'Successful live result appears in the Last Payment row, with the '
      'absolute amount (never the negative sign) and the currencyCode as '
      'returned',
      (tester) async {
        await _pumpHomeScreen(tester, 390);

        expect(
          find.descendant(
            of: find.byType(LastPaymentCard),
            matching: find.text('AED 200.00'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(LastPaymentCard),
            matching: find.text('Jan 5'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(LastPaymentCard),
            matching: find.textContaining('-'),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      '\$1,250.00 and Oct 24 are no longer used as production Last Payment '
      'data',
      (tester) async {
        await _pumpHomeScreen(tester, 390);

        expect(find.text('\$1,250.00'), findsNothing);
        expect(find.text('Oct 24'), findsNothing);
      },
    );

    testWidgets(
      'Shows the plain amount, no currency prefix, when the source has no '
      'currency — never guesses \$ or any code',
      (tester) async {
        await _pumpHomeScreen(
          tester,
          390,
          lastPaymentSource: FakeLastPaymentDataSource(
            entry: _sampleLastPaymentSummary(
              amount: -200.0,
              currencyCode: null,
            ),
          ),
        );

        expect(
          find.descendant(
            of: find.byType(LastPaymentCard),
            matching: find.text('200.00'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(LastPaymentCard),
            matching: find.textContaining('\$'),
          ),
          findsNothing,
        );
      },
    );

    testWidgets('Empty API data shows the no-payments state', (tester) async {
      await _pumpHomeScreen(
        tester,
        390,
        lastPaymentSource: FakeLastPaymentDataSource(entry: null),
      );

      expect(find.byKey(const ValueKey('last-payment-empty')), findsOneWidget);
      expect(find.text('No payments yet'), findsOneWidget);
      expect(find.byType(LastPaymentCard), findsNothing);
    });

    testWidgets('Loading state does not show mock or stale payment data', (
      tester,
    ) async {
      final pending = Completer<LastPaymentSummary?>();
      await _pumpHomeScreenWithoutSettling(
        tester,
        FakeLastPaymentDataSource(pendingFuture: pending.future),
      );

      expect(
        find.byKey(const ValueKey('last-payment-loading')),
        findsOneWidget,
      );
      expect(find.byType(LastPaymentCard), findsNothing);
      expect(find.text('\$1,250.00'), findsNothing);
      expect(find.text('Oct 24'), findsNothing);

      pending.complete(_sampleLastPaymentSummary());
      await tester.pump();
      await tester.pump();
    });

    testWidgets(
      'HTTP 401 (SessionExpiredException) shows no local error card',
      (tester) async {
        await _pumpHomeScreenWithoutSettling(
          tester,
          FakeLastPaymentDataSource(error: const SessionExpiredException()),
        );

        // The centralized session coordinator owns this case — Last
        // Payment must show no error card/toast of its own.
        expect(find.byKey(const ValueKey('last-payment-error')), findsNothing);
        expect(find.textContaining("Couldn't load"), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('HTTP 502 shows a retryable upstream error', (tester) async {
      await _pumpHomeScreen(
        tester,
        390,
        lastPaymentSource: FakeLastPaymentDataSource(
          error: const BusinessCentralFailureException(
            BusinessCentralUpstreamFailure(),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('last-payment-error')), findsOneWidget);
      expect(find.text("Couldn't load data right now."), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('HTTP 503 shows a distinct temporarily-unavailable error', (
      tester,
    ) async {
      await _pumpHomeScreen(
        tester,
        390,
        lastPaymentSource: FakeLastPaymentDataSource(
          error: const BusinessCentralFailureException(
            BusinessCentralTemporarilyUnavailable(),
          ),
        ),
      );

      expect(find.text('Temporarily unavailable.'), findsOneWidget);
    });

    testWidgets('A network failure shows a retryable error', (tester) async {
      await _pumpHomeScreen(
        tester,
        390,
        lastPaymentSource: FakeLastPaymentDataSource(
          error: const BusinessCentralFailureException(
            BusinessCentralNetworkFailure(),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('last-payment-error')), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('A malformed response shows a safe unexpected-data error', (
      tester,
    ) async {
      await _pumpHomeScreen(
        tester,
        390,
        lastPaymentSource: FakeLastPaymentDataSource(
          error: const BusinessCentralFailureException(
            BusinessCentralProtocolFailure(),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('last-payment-error')), findsOneWidget);
      expect(find.text("Couldn't load data right now."), findsOneWidget);
    });

    testWidgets(
      'Retry issues a new live request and a successful retry replaces the '
      'error state',
      (tester) async {
        final source = _FlakyLastPaymentDataSource();
        await _pumpHomeScreen(tester, 390, lastPaymentSource: source);
        expect(source.callCount, 1);
        expect(
          find.byKey(const ValueKey('last-payment-error')),
          findsOneWidget,
        );

        await tester.tap(find.text('Retry'));
        await tester.pump();
        await tester.pumpAndSettle();

        expect(source.callCount, 2);
        expect(find.byKey(const ValueKey('last-payment-error')), findsNothing);
        expect(
          find.descendant(
            of: find.byType(LastPaymentCard),
            matching: find.text('AED 200.00'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('Pull-to-refresh reloads the Last Payment row', (tester) async {
      final source = FakeLastPaymentDataSource(
        entry: _sampleLastPaymentSummary(),
      );
      await _pumpHomeScreen(tester, 390, lastPaymentSource: source);
      expect(source.callCount, 1);

      await tester.fling(
        find.byType(RefreshIndicator),
        const Offset(0, 300),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();

      expect(source.callCount, 2);
      expect(tester.takeException(), isNull);
    });
  });

  group('Home header username', () {
    AuthSession sessionWithUsername(String username) => AuthSession(
      token: _syntheticToken,
      userId: 7,
      username: username,
      phone: '+96890000000',
      country: 'OM',
      clientId: 'ANCNAJJAR',
      bcCustomerNo: 'SAMPLE-0001',
      mustChangePassword: false,
    );

    testWidgets(
      'Shows the authenticated username from the persisted session, never '
      'the mock name',
      (tester) async {
        await _pumpHomeScreen(
          tester,
          390,
          authService: _authServiceFor(session: sessionWithUsername('rasha')),
        );

        expect(find.widgetWithText(HomeHeader, 'rasha'), findsOneWidget);
        expect(find.text('Alex Sterling'), findsNothing);
      },
    );

    testWidgets('A different authenticated username changes the header', (
      tester,
    ) async {
      await _pumpHomeScreen(
        tester,
        390,
        authService: _authServiceFor(session: sessionWithUsername('nour')),
      );

      expect(find.widgetWithText(HomeHeader, 'nour'), findsOneWidget);
      expect(find.widgetWithText(HomeHeader, 'rasha'), findsNothing);
    });

    testWidgets(
      'Falls back to a safe generic label — never "Alex Sterling" — when no '
      'session is persisted',
      (tester) async {
        await _pumpHomeScreen(
          tester,
          390,
          authService: _authServiceFor(session: null),
        );

        expect(find.widgetWithText(HomeHeader, 'User'), findsOneWidget);
        expect(find.text('Alex Sterling'), findsNothing);
      },
    );
  });
}
