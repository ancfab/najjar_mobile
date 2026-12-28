import 'dart:async';

import 'package:flutter/material.dart';

import '../localization/translations.dart';
import '../models/business_central/business_central_item_search_group.dart';
import '../models/support_region.dart';
import '../navigation/main_bottom_nav.dart';
import '../services/api_stock_lookup_service.dart';
import '../services/auth_service.dart';
import '../services/item_catalogue_search_service.dart';
import '../services/local_customer_profile_store.dart';
import '../services/phone_launcher.dart';
import '../services/stock_lookup_service.dart';
import '../services/support_region_service.dart';
import '../services/whatsapp_launcher.dart';
import '../theme/app_colors.dart';
import '../utils/date_time_format.dart';
import '../utils/responsive.dart';
import '../utils/user_initials.dart';
import '../widgets/availability_search_card.dart';
import '../widgets/custom_bottom_nav.dart';
import '../widgets/stock_availability_widgets.dart';
import '../widgets/swipe_to_check.dart';
import 'scan_stock_screen.dart';
import 'variation_detail_screen.dart';

/// UI state for one variation's inline stock lookup, derived from the
/// [StockLookupResult] the shared [StockLookupService] returns — see
/// [_CheckAvailabilityScreenState._stageForCheckAvailability]. Mirrors
/// `ScanStockScreen`'s `_LookupStage` convention, folding the categories
/// that show identical generic error+retry copy
/// ([StockLookupUnexpectedFailure], [StockLookupMappingNotConfigured]) into
/// [retryableFailure].
enum _CheckAvailabilityUiState {
  idle,
  loading,
  invalidInput,
  success,
  notFound,
  retryableFailure,
  temporarilyUnavailable,
}

/// UI state for the catalogue *search* step, derived from the
/// [ItemCatalogueSearchResult] `ItemCatalogueSearchService` returns — the
/// step ahead of [_CheckAvailabilityUiState], which only covers the final
/// per-variation stock lookup. See
/// [_CheckAvailabilityScreenState.searchFabricAvailabilityByCatalogueCode].
enum _CatalogueSearchUiState {
  idle,
  loading,
  invalidInput,
  noResults,
  error,
  temporarilyUnavailable,
  exactMatch,
  suggestions,
}

/// Stock tab: the Check Availability screen.
///
/// Moved here from the Home screen's former Check Availability card — the
/// catalogue search → variation → exact-`itemNo` stock lookup flow is
/// unchanged; only its presentation follows the approved Stock-tab design.
///
/// Real data only: the catalogue search ([ItemCatalogueSearchService],
/// `GET /items?search=`) and the per-variation stock lookup
/// ([StockLookupService], `GET /inventory?item_no=`). Statuses are shown as
/// labels only — the stock quantity itself is never displayed (confirmed
/// business rule; see [StockLookupSuccess.combinedAvailabilityLevel]).
/// Sections with no API data source (similar fabrics) show an empty
/// placeholder, never invented content.
class CheckAvailabilityScreen extends StatefulWidget {
  const CheckAvailabilityScreen({
    super.key,
    this.stockLookupService,
    this.catalogueSearchService,
    this.authService,
    this.regionService = const SupportRegionService(),
    this.phoneLauncher = const PhoneLauncher(),
    this.whatsAppLauncher = const WhatsAppLauncher(),
    this.swipeToCheckEnabled = true,
    this.localProfileStore,
  });

  /// Per-variation stock-lookup seam — the same shared [StockLookupService]
  /// contract `ScanStockScreen` depends on. Left `null` here and resolved
  /// lazily in [_CheckAvailabilityScreenState.initState]: the production
  /// default, [ApiStockLookupService], owns a real
  /// `AncApiClient`/`SecureAuthSessionStore` that must be closed on
  /// [State.dispose]. Overridable so tests can inject a fake.
  final StockLookupService? stockLookupService;

  /// Catalogue-search seam, called first once the user searches. Resolved
  /// lazily in [_CheckAvailabilityScreenState.initState], mirroring
  /// [stockLookupService]'s ownership-disposal pattern.
  final ItemCatalogueSearchService? catalogueSearchService;

  /// Session seam used only to read the signed-in user's username (header
  /// initials) and login country (which region's order contacts to use) —
  /// display only, never an auth check. Resolved lazily, mirroring
  /// [stockLookupService]'s ownership-disposal pattern.
  final AuthService? authService;

  /// Source of the verified per-region contact numbers used by the
  /// variation page's Call orders / WhatsApp bar.
  final SupportRegionService regionService;

  final PhoneLauncher phoneLauncher;
  final WhatsAppLauncher whatsAppLauncher;

  /// Whether a row of the list can be pulled to check its stock, with the
  /// message explaining it. Swiping is how the list checks stock; opening a
  /// variation shows its page with the order request.
  final bool swipeToCheckEnabled;

  /// Where the customer's full name is kept, for the variation page's
  /// WhatsApp order message. Defaults to the secure on-device store.
  final LocalCustomerProfileStore? localProfileStore;

  @override
  State<CheckAvailabilityScreen> createState() =>
      _CheckAvailabilityScreenState();
}

class _CheckAvailabilityScreenState extends State<CheckAvailabilityScreen> {
  final TextEditingController _catalogueCodeController =
      TextEditingController();

  late final StockLookupService _checkAvailabilityService;

  /// Set only when this State created its own [ApiStockLookupService] — the
  /// only instance this screen ever closes.
  ApiStockLookupService? _ownedCheckAvailabilityService;

  late final ItemCatalogueSearchService _catalogueSearchService;

  /// Set only when this State created its own
  /// [ApiItemCatalogueSearchService] — the only instance this screen ever
  /// closes.
  ApiItemCatalogueSearchService? _ownedCatalogueSearchService;

  late final AuthService _authService;
  AuthService? _ownedAuthService;

  /// The signed-in user's initials for the header, `null` until the
  /// session is read (or when no username is available).
  String? _initials;

  /// The signed-in customer's Support region (from their login country),
  /// passed to the variation page for its Call orders / WhatsApp numbers.
  /// `null` while unknown.
  SupportRegionData? _region;

  /// The signed-in customer's name (full profile name, else username) and
  /// Business Central customer number, for the order message. `null` while
  /// unknown.
  String? _customerName;
  String? _customerNo;

  _CatalogueSearchUiState _catalogueSearchState = _CatalogueSearchUiState.idle;

  /// The raw (untrimmed) search text the most recent catalogue search was
  /// performed for — used only to render "{code}" in no-match copy.
  String _catalogueSearchQuery = '';

  /// The groups behind the current [_catalogueSearchState]: the single
  /// exact match when [_CatalogueSearchUiState.exactMatch], or every
  /// suggested group when [_CatalogueSearchUiState.suggestions].
  List<BusinessCentralItemSearchGroup> _catalogueGroups = const [];

  /// The catalogue group whose variations are currently shown.
  BusinessCentralItemSearchGroup? _selectedCatalogueGroup;

  /// Guards against a second search starting concurrently.
  bool _isCatalogueSearching = false;

  /// Bumped at the start of every search so a stale response is discarded.
  int _catalogueSearchGeneration = 0;

  /// Per-variation inline availability lookup state, keyed by exact
  /// `itemNo`. Cleared whenever a new search runs or a different group is
  /// selected.
  final Map<String, _VariationAvailability> _variationAvailability = {};

  /// `itemNo`s the user has swiped to check. Only these show a status in the
  /// list: [_variationAvailability] also holds sibling checks made for the
  /// "Similar fabrics" section, which the user did not ask to see here.
  final Set<String> _checkedVariations = {};

  /// `itemNo`s with an inline lookup currently in flight (per-row
  /// re-entrancy guard).
  final Set<String> _variationLookupsInFlight = {};

  /// Bumped whenever [_variationAvailability] changes, so the "Similar
  /// fabrics" section of an open variation page (a separate route, which
  /// this State's own rebuilds never reach) keeps up with the checks still
  /// running here.
  final ValueNotifier<int> _availabilityRevision = ValueNotifier(0);

  /// The "epoch" every in-flight [_checkVariation] captures, bumped on a
  /// new search / group selection so a slow response is discarded.
  int _checkAvailabilityGeneration = 0;

  @override
  void initState() {
    super.initState();
    final injectedStockLookupService = widget.stockLookupService;
    if (injectedStockLookupService != null) {
      _checkAvailabilityService = injectedStockLookupService;
    } else {
      final owned = ApiStockLookupService();
      _ownedCheckAvailabilityService = owned;
      _checkAvailabilityService = owned;
    }
    final injectedCatalogueSearchService = widget.catalogueSearchService;
    if (injectedCatalogueSearchService != null) {
      _catalogueSearchService = injectedCatalogueSearchService;
    } else {
      final owned = ApiItemCatalogueSearchService();
      _ownedCatalogueSearchService = owned;
      _catalogueSearchService = owned;
    }
    final injectedAuthService = widget.authService;
    if (injectedAuthService != null) {
      _authService = injectedAuthService;
    } else {
      final owned = AuthService.production();
      _ownedAuthService = owned;
      _authService = owned;
    }
    unawaited(_loadSessionDetails());
  }

  @override
  void dispose() {
    _catalogueCodeController.dispose();
    _availabilityRevision.dispose();
    // Bumping every generation means an in-flight continuation recognizes
    // itself as stale and never calls setState after dispose.
    _catalogueSearchGeneration++;
    _checkAvailabilityGeneration++;
    _ownedCheckAvailabilityService?.close();
    _ownedCatalogueSearchService?.close();
    _ownedAuthService?.close();
    super.dispose();
  }

  /// Reads the persisted session (display only) for the header initials and
  /// the customer's region. Any failure leaves both unknown — the header
  /// then shows no initials and the contact bar shows its "not available"
  /// message, rather than anything fabricated.
  Future<void> _loadSessionDetails() async {
    try {
      final session = await _authService.currentSession();
      final username = session?.username.trim() ?? '';
      final customerNo = session?.bcCustomerNo?.trim() ?? '';
      final regionId = SupportRegionId.fromCountryIsoCode(session?.country);
      SupportRegionData? region;
      if (regionId != null) {
        final regions = await widget.regionService.fetchSupportRegions();
        for (final candidate in regions) {
          if (candidate.id == regionId) {
            region = candidate;
            break;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _initials = username.isEmpty
            ? null
            : userInitials(username, fallback: '');
        _region = region;
        _customerName = username.isEmpty ? null : username;
        _customerNo = customerNo.isEmpty ? null : customerNo;
      });
      if (session != null) unawaited(_loadCustomerFullName(session.userId));
    } catch (_) {
      // Display-only lookup; leave initials/region unknown.
    }
  }

  /// Replaces the username in the order message with the customer's full
  /// profile name, when one is kept on the device. Separate from
  /// [_loadSessionDetails] so a slow secure store never holds up the
  /// header or the contact numbers.
  Future<void> _loadCustomerFullName(int userId) async {
    try {
      final store =
          widget.localProfileStore ?? SecureLocalCustomerProfileStore();
      final profile = await store.load(userId);
      final fullName = profile?.fullName.trim() ?? '';
      if (!mounted || fullName.isEmpty) return;
      setState(() => _customerName = fullName);
    } catch (_) {
      // Display-only; the username covers it.
    }
  }

  /// Looks up fabric availability using the entered code — the single entry
  /// point both the search action and keyboard submission call.
  ///
  /// The entered text is first resolved to a catalogue group via
  /// [_catalogueSearchService]. An exact `commonItemNo` match shows that
  /// group's variations directly; anything else shows every returned group
  /// as a suggestion. Only swiping a variation (or opening its details) runs the exact-`itemNo` [StockLookupService] lookup.
  Future<void> searchFabricAvailabilityByCatalogueCode() async {
    final rawInput = _catalogueCodeController.text;
    final trimmedCode = rawInput.trim();

    if (trimmedCode.isEmpty) {
      _catalogueSearchGeneration++;
      _checkAvailabilityGeneration++;
      setState(() {
        _catalogueSearchState = _CatalogueSearchUiState.invalidInput;
        _catalogueGroups = const [];
        _selectedCatalogueGroup = null;
        _variationAvailability.clear();
        _recentLookups.clear();
        _checkedVariations.clear();
      });
      return;
    }

    // Duplicate-submission guard.
    if (_isCatalogueSearching) return;
    _isCatalogueSearching = true;
    _checkAvailabilityGeneration++;
    final requestId = ++_catalogueSearchGeneration;

    setState(() {
      _catalogueSearchState = _CatalogueSearchUiState.loading;
      _catalogueGroups = const [];
      _selectedCatalogueGroup = null;
      _variationAvailability.clear();
      _recentLookups.clear();
      _checkedVariations.clear();
    });

    ItemCatalogueSearchResult result;
    try {
      result = await _catalogueSearchService.search(trimmedCode);
    } catch (error) {
      // A truly unexpected exception must not crash the screen.
      debugPrint('Catalogue search threw unexpectedly: $error');
      result = ItemCatalogueRetryableFailure(trimmedCode);
    }

    _isCatalogueSearching = false;
    if (!mounted || requestId != _catalogueSearchGeneration) return;

    if (result is ItemCatalogueSessionExpired) {
      // The session coordinator already navigates to Login.
      setState(() {
        _catalogueSearchState = _CatalogueSearchUiState.idle;
        _catalogueGroups = const [];
      });
      return;
    }

    setState(() {
      _catalogueSearchQuery = result.rawQuery;
      switch (result) {
        case ItemCatalogueExactMatch(:final group):
          _catalogueSearchState = _CatalogueSearchUiState.exactMatch;
          _catalogueGroups = [group];
          _selectedCatalogueGroup = group;
        case ItemCatalogueSuggestions(:final groups):
          _catalogueSearchState = _CatalogueSearchUiState.suggestions;
          _catalogueGroups = groups;
        case ItemCatalogueNoResults():
          _catalogueSearchState = _CatalogueSearchUiState.noResults;
          _catalogueGroups = const [];
        case ItemCatalogueInvalidQuery():
          _catalogueSearchState = _CatalogueSearchUiState.invalidInput;
          _catalogueGroups = const [];
        case ItemCatalogueRetryableFailure():
          _catalogueSearchState = _CatalogueSearchUiState.error;
          _catalogueGroups = const [];
        case ItemCatalogueTemporarilyUnavailable():
          _catalogueSearchState =
              _CatalogueSearchUiState.temporarilyUnavailable;
          _catalogueGroups = const [];
        case ItemCatalogueSessionExpired():
          break; // unreachable — handled above
      }
    });
  }

  String? _catalogueSearchErrorText() {
    return switch (_catalogueSearchState) {
      _CatalogueSearchUiState.invalidInput => context.t(
        'home.enterCatalogueCodeValidation',
      ),
      _CatalogueSearchUiState.error => context.t('home.catalogueSearchError'),
      _CatalogueSearchUiState.temporarilyUnavailable => context.t(
        'home.catalogueSearchUnavailable',
      ),
      _ => null,
    };
  }

  String? _catalogueSearchResultText() {
    if (_catalogueSearchState != _CatalogueSearchUiState.noResults) {
      return null;
    }
    return context.t(
      'home.catalogueNoMatchFound',
      params: {'code': _catalogueSearchQuery},
    );
  }

  void _selectCatalogueGroup(BusinessCentralItemSearchGroup group) {
    _checkAvailabilityGeneration++;
    setState(() {
      _selectedCatalogueGroup = group;
      _variationAvailability.clear();
      _recentLookups.clear();
      _checkedVariations.clear();
    });
  }

  /// At most this many per-variation inventory lookups run at once when a
  /// catalogue's siblings are checked for "Similar fabrics" — keeps a large
  /// catalogue from flooding the ANC API.
  static const int _maxConcurrentLookups = 3;

  /// Checks a variation the user swiped (or retried). If the "Similar
  /// fabrics" section then applies, its siblings are checked too.
  Future<void> _checkSwipedVariation(
    BusinessCentralItemSearchGroup group,
    BusinessCentralItemVariation variation,
  ) async {
    final epoch = _checkAvailabilityGeneration;
    setState(() => _checkedVariations.add(variation.itemNo));
    // Already known (or on its way) from a similar-fabrics check: show that
    // rather than asking the API again.
    if (!_isKnownOrLoading(variation)) await _checkVariation(variation);
    if (!mounted || epoch != _checkAvailabilityGeneration) return;
    if (_shouldOfferSimilarFabrics(group)) _checkSiblings(group);
  }

  /// Whether the search results should suggest similar fabrics: once the
  /// one searched variation has been checked, or, for a whole catalogue,
  /// once a checked variation turns out to be out of stock.
  bool _shouldOfferSimilarFabrics(BusinessCentralItemSearchGroup group) {
    final focused = _focusedVariation(group);
    if (focused != null) {
      final state = _checkedVariations.contains(focused.itemNo)
          ? _variationAvailability[focused.itemNo]?.state
          : null;
      return state == _CheckAvailabilityUiState.success ||
          state == _CheckAvailabilityUiState.notFound;
    }
    return _checkedVariations.any((itemNo) {
      final result = _variationAvailability[itemNo]?.result;
      return result is StockLookupNotFound ||
          result is StockLookupSuccess &&
              result.combinedAvailabilityLevel ==
                  StockAvailabilityLevel.outOfStock;
    });
  }

  /// Whether [variation]'s stock is known or being looked up. A failed
  /// lookup counts as unknown, so it is tried again.
  bool _isKnownOrLoading(BusinessCentralItemVariation variation) =>
      switch (_variationAvailability[variation.itemNo]?.state) {
        _CheckAvailabilityUiState.loading ||
        _CheckAvailabilityUiState.success ||
        _CheckAvailabilityUiState.notFound => true,
        _ => false,
      };

  /// Checks every variation of [group] not yet known (each one its own
  /// exact-`itemNo` lookup — never a combined/group-level figure), at most
  /// [_maxConcurrentLookups] at a time. Superseded (stops starting new
  /// lookups) as soon as a new search / group selection bumps
  /// [_checkAvailabilityGeneration].
  void _checkSiblings(
    BusinessCentralItemSearchGroup group, {
    BusinessCentralItemVariation? except,
  }) {
    final epoch = _checkAvailabilityGeneration;
    final queue = [
      for (final variation in group.variations)
        if (variation.itemNo != except?.itemNo && !_isKnownOrLoading(variation))
          variation,
    ];
    if (queue.isEmpty) return;
    setState(() {
      for (final variation in queue) {
        _variationAvailability[variation.itemNo] =
            const _VariationAvailability.loading();
      }
    });
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        if (!mounted || epoch != _checkAvailabilityGeneration) return;
        await _checkVariation(queue.removeAt(0));
      }
    }

    for (var i = 0; i < _maxConcurrentLookups; i++) {
      unawaited(worker());
    }
  }

  /// How long a stock answer is shared between the variation pages and
  /// "Similar fabrics" before the API is asked again.
  static const Duration _shareLookupsFor = Duration(minutes: 2);

  final Map<String, ({DateTime at, Future<StockLookupResult> result})>
  _recentLookups = {};

  /// Looks [itemNo] up, or joins its lookup already running or just
  /// answered, so swiping to a fabric whose stock is already known shows it
  /// at once. Failures are never shared: the next caller tries again.
  Future<StockLookupResult> _lookupShared(String itemNo) {
    final now = DateTime.now();
    final recent = _recentLookups[itemNo];
    if (recent != null && now.difference(recent.at) < _shareLookupsFor) {
      return recent.result;
    }
    final result = _checkAvailabilityService.lookup(itemNo);
    _recentLookups[itemNo] = (at: now, result: result);
    void forget() {
      if (identical(_recentLookups[itemNo]?.result, result)) {
        _recentLookups.remove(itemNo);
      }
    }

    result.then((answer) {
      if (answer is! StockLookupSuccess && answer is! StockLookupNotFound) {
        forget();
      }
    }, onError: (_) => forget());
    return result;
  }

  void _clearSelectedCatalogueGroup() {
    _checkAvailabilityGeneration++;
    setState(() {
      _selectedCatalogueGroup = null;
      _variationAvailability.clear();
      _recentLookups.clear();
      _checkedVariations.clear();
    });
  }

  /// Runs the unchanged exact-`itemNo` stock lookup for one variation (on
  /// its own, or as a "Retry" after a failure) and stores its result per
  /// `itemNo`; other variations are unaffected.
  Future<void> _checkVariation(BusinessCentralItemVariation variation) async {
    final itemNo = variation.itemNo;
    final epoch = _checkAvailabilityGeneration;
    // Per-epoch re-entrancy guard (e.g. a rapid double-tap on Retry).
    final inFlightKey = '$epoch\u0000$itemNo';
    if (_variationLookupsInFlight.contains(inFlightKey)) return;
    _variationLookupsInFlight.add(inFlightKey);

    setState(() {
      _variationAvailability[itemNo] = const _VariationAvailability.loading();
    });
    _availabilityRevision.value++;

    StockLookupResult result;
    try {
      result = await _lookupShared(itemNo);
    } catch (error) {
      debugPrint('Check Availability lookup threw unexpectedly: $error');
      result = StockLookupUnexpectedFailure(itemNo);
    }

    _variationLookupsInFlight.remove(inFlightKey);
    if (!mounted || epoch != _checkAvailabilityGeneration) return;

    if (result is StockLookupSessionExpired) {
      setState(() => _variationAvailability.remove(itemNo));
      _availabilityRevision.value++;
      return;
    }

    setState(() {
      _variationAvailability[itemNo] = _VariationAvailability.resolved(
        _stageForCheckAvailability(result),
        result,
      );
    });
    _availabilityRevision.value++;
  }

  /// Exhaustive mapping of every [StockLookupResult] subtype to this
  /// screen's per-variation UI state. Mirrors `ScanStockScreen._stageFor`.
  static _CheckAvailabilityUiState _stageForCheckAvailability(
    StockLookupResult result,
  ) => switch (result) {
    StockLookupSuccess() => _CheckAvailabilityUiState.success,
    StockLookupNotFound() => _CheckAvailabilityUiState.notFound,
    StockLookupInvalidCode() => _CheckAvailabilityUiState.invalidInput,
    StockLookupRetryableFailure() => _CheckAvailabilityUiState.retryableFailure,
    StockLookupUnexpectedFailure() =>
      _CheckAvailabilityUiState.retryableFailure,
    StockLookupTemporarilyUnavailable() =>
      _CheckAvailabilityUiState.temporarilyUnavailable,
    StockLookupMappingNotConfigured() =>
      _CheckAvailabilityUiState.retryableFailure,
    StockLookupSessionExpired() => _CheckAvailabilityUiState.idle,
  };

  void _openScanStockScreen() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => ScanStockScreen()));
  }

  void _openVariationDetails(
    BusinessCentralItemSearchGroup group,
    BusinessCentralItemVariation variation,
  ) {
    // For the page's "Similar fabrics"; the page asks for its own stock.
    _checkSiblings(group, except: variation);
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: VariationDetailScreen.routeName),
        builder: (_) => VariationDetailScreen(
          variation: variation,
          variations: group.variations,
          // Fills in the variation just swiped away from, now a sibling.
          onVariationChanged: (current) =>
              _checkSiblings(group, except: current),
          commonItemNo: group.commonItemNo,
          stockLookupService: _checkAvailabilityService,
          firstLookup: _lookupShared,
          initials: _initials,
          region: _region,
          customerName: _customerName,
          customerNo: _customerNo,
          phoneLauncher: widget.phoneLauncher,
          whatsAppLauncher: widget.whatsAppLauncher,
          // Sibling checks are kept here, so opening another variation of
          // the same catalogue does not repeat them.
          similarFabricsBuilder: (_, current) => ListenableBuilder(
            listenable: _availabilityRevision,
            builder: (_, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _buildSimilarFabrics(group, focused: current),
            ),
          ),
        ),
      ),
    );
  }

  void _handleBottomNavTap(int tabIndex) {
    handleMainBottomNavTap(context, tabIndex, ownTabIndex: kMainNavIndexStock);
  }

  @override
  Widget build(BuildContext context) {
    return StockSheetScaffold(
      title: context.t('stockCheck.title'),
      initials: _initials,
      // The search field sits inside the navy header, per the design.
      headerBottom: AvailabilitySearchCard(
        onDark: true,
        hintText: context.t('stockCheck.searchHint'),
        searchTooltip: context.t('stockCheck.searchAction'),
        controller: _catalogueCodeController,
        onSearch: searchFabricAvailabilityByCatalogueCode,
        isLoading: _catalogueSearchState == _CatalogueSearchUiState.loading,
        errorText: _catalogueSearchErrorText(),
        resultText: _catalogueSearchResultText(),
      ),
      bottom: [
        SafeArea(
          top: false,
          child: CustomBottomNav(
            currentIndex: kMainNavIndexStock,
            onTap: _handleBottomNavTap,
          ),
        ),
      ],
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: ResponsiveMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _buildResultsSection(),
          ),
        ),
      ),
    );
  }

  /// Whatever belongs in the sheet: the suggestions list, the selected
  /// group's variation blocks followed by "Similar fabrics in stock", or
  /// the "No variation checked yet" empty state with the scan action.
  List<Widget> _buildResultsSection() {
    final selectedGroup = _selectedCatalogueGroup;
    if (selectedGroup == null) {
      if (_catalogueSearchState == _CatalogueSearchUiState.suggestions) {
        return [
          _CatalogueSuggestionsList(
            key: const ValueKey('catalogue-suggestions'),
            groups: _catalogueGroups,
            onSelectGroup: _selectCatalogueGroup,
          ),
        ];
      }
      if (_catalogueSearchState == _CatalogueSearchUiState.loading) {
        return const [
          Padding(
            padding: EdgeInsets.only(top: 48),
            child: Center(child: CircularProgressIndicator()),
          ),
        ];
      }
      return [
        const SizedBox(height: 40),
        StockEmptyPlaceholder(
          key: const ValueKey('stock-empty-state'),
          icon: Icons.search,
          title: context.t('stockCheck.emptyTitle'),
          message: context.t('stockCheck.emptyMessage'),
        ),
        const SizedBox(height: 24),
        Center(child: _ScanQrButton(onPressed: _openScanStockScreen)),
      ];
    }

    // A search for one variation's exact code shows only that variation,
    // with its catalogue siblings offered below as "Similar fabrics".
    final focused = _focusedVariation(selectedGroup);
    final variations = focused != null ? [focused] : selectedGroup.variations;
    return [
      if (_catalogueSearchState == _CatalogueSearchUiState.suggestions)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: InkWell(
              key: const ValueKey('catalogue-back-to-suggestions'),
              onTap: _clearSelectedCatalogueGroup,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Directional chevron: flips automatically in RTL.
                  const BackButtonIcon(),
                  const SizedBox(width: 4),
                  Text(
                    context.t('home.catalogueMatchingTitle'),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.stockNavy,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      if (widget.swipeToCheckEnabled &&
          variations.any((v) => !_checkedVariations.contains(v.itemNo)))
        const Padding(
          padding: EdgeInsets.only(top: 16, bottom: 6),
          child: SwipeToCheckHint(key: ValueKey('stock-swipe-hint')),
        ),
      Column(
        key: const ValueKey('catalogue-variations'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < variations.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: Color(0xFFE6E6EA)),
            _VariationBlock(
              key: ValueKey('variation-${variations[i].itemNo}'),
              commonItemNo: selectedGroup.commonItemNo,
              variation: variations[i],
              swipeEnabled: widget.swipeToCheckEnabled,
              availability: _checkedVariations.contains(variations[i].itemNo)
                  ? _variationAvailability[variations[i].itemNo]
                  : null,
              onCheck: () => unawaited(
                _checkSwipedVariation(selectedGroup, variations[i]),
              ),
              onOpen: () => _openVariationDetails(selectedGroup, variations[i]),
            ),
          ],
        ],
      ),
      if (_shouldOfferSimilarFabrics(selectedGroup)) ...[
        const SizedBox(height: 24),
        StockSectionTitle(context.t('stockCheck.similarFabricsTitle')),
        const SizedBox(height: 14),
        ..._buildSimilarFabrics(selectedGroup, focused: focused),
      ],
    ];
  }

  /// The variation of [group] whose exact `itemNo` was searched for, if any
  /// (trimmed, case-insensitive) — e.g. searching "200203" focuses 200203.
  BusinessCentralItemVariation? _focusedVariation(
    BusinessCentralItemSearchGroup group,
  ) {
    final query = _catalogueSearchQuery.trim().toLowerCase();
    if (query.isEmpty) return null;
    for (final variation in group.variations) {
      if (variation.itemNo.trim().toLowerCase() == query) return variation;
    }
    return null;
  }

  /// "Similar fabrics in stock": the API has no similarity source, so the
  /// cards are the *real* in-stock variations of the same catalogue.
  ///
  /// * With a [focused] variation (searched for, or open on its own page):
  ///   every other in-stock variation of its catalogue, always - whether or
  ///   not [focused] itself is in stock.
  /// * When the whole catalogue is listed: only when at least one of its
  ///   variations is out of stock (otherwise the cards would just repeat
  ///   the list above).
  ///
  /// While sibling checks are still running and none is known in stock, a
  /// small spinner; when none is in stock, an empty placeholder.
  List<Widget> _buildSimilarFabrics(
    BusinessCentralItemSearchGroup group, {
    BusinessCentralItemVariation? focused,
  }) {
    var anyOutOfStock = focused != null;
    var anyLoading = false;
    final inStock = <(BusinessCentralItemVariation, StockLookupSuccess)>[];
    for (final variation in group.variations) {
      if (focused != null && variation.itemNo == focused.itemNo) continue;
      final entry = _variationAvailability[variation.itemNo];
      final result = entry?.result;
      if (entry?.state == _CheckAvailabilityUiState.loading) {
        anyLoading = true;
      } else if (entry?.state == _CheckAvailabilityUiState.notFound) {
        anyOutOfStock = true;
      } else if (entry?.state == _CheckAvailabilityUiState.success &&
          result is StockLookupSuccess) {
        if (result.combinedAvailabilityLevel ==
            StockAvailabilityLevel.outOfStock) {
          anyOutOfStock = true;
        } else {
          inStock.add((variation, result));
        }
      }
    }

    if (inStock.isEmpty && anyLoading) {
      return const [
        Padding(
          key: ValueKey('stock-similar-fabrics-loading'),
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      ];
    }
    if (!anyOutOfStock || inStock.isEmpty) {
      return [
        StockEmptyPlaceholder(
          key: const ValueKey('stock-similar-fabrics-placeholder'),
          icon: Icons.layers_outlined,
          message: context.t('stockCheck.similarFabricsEmpty'),
        ),
      ];
    }

    return [
      SingleChildScrollView(
        key: const ValueKey('stock-similar-fabrics'),
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < inStock.length; i++) ...[
              if (i > 0) const SizedBox(width: 18),
              _SimilarFabricCard(
                key: ValueKey('similar-fabric-${inStock[i].$1.itemNo}'),
                variation: inStock[i].$1,
                result: inStock[i].$2,
                onViewDetails: () =>
                    _openVariationDetails(group, inStock[i].$1),
              ),
            ],
          ],
        ),
      ),
    ];
  }
}

/// One "Similar fabrics in stock" card in the approved design, with its
/// image space commented out (no image API exists): the exact `itemNo`, the
/// variation's real description, a dot + availability line and a navy
/// "View details" button.
///
/// The availability line is the status only ("Available" or "Contact
/// support"): no locations or quantities are shown in the app.
class _SimilarFabricCard extends StatelessWidget {
  const _SimilarFabricCard({
    super.key,
    required this.variation,
    required this.result,
    required this.onViewDetails,
  });

  static const double cardWidth = 216;

  final BusinessCentralItemVariation variation;
  final StockLookupSuccess result;
  final VoidCallback onViewDetails;

  @override
  Widget build(BuildContext context) {
    final itemNo = variation.itemNo;
    final description = variation.description ?? result.description;
    final level = result.combinedAvailabilityLevel;
    final color = level == StockAvailabilityLevel.low
        ? AppColors.stockBadgeLowText
        : AppColors.stockBadgeAvailableText;
    final availabilityText = stockLevelStyle(context, level).label;

    return Container(
      width: cardWidth,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEDEDF0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F1F4B),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Fabric image box - hidden for now because the API has no fabric
          // images. Uncomment to show it again.
          // Semantics(
          //   label: context.t('stockCheck.imageUnavailable'),
          //   child: Container(
          //     key: ValueKey('similar-fabric-image-$itemNo'),
          //     height: 140,
          //     width: double.infinity,
          //     decoration: BoxDecoration(
          //       borderRadius: BorderRadius.circular(14),
          //       gradient: const LinearGradient(
          //         begin: Alignment.topLeft,
          //         end: Alignment.bottomRight,
          //         colors: [Color(0xFFEFEBE4), Color(0xFFE2DCD1)],
          //       ),
          //     ),
          //     child: const Icon(
          //       Icons.image_outlined,
          //       size: 34,
          //       color: Color(0xFFB7AE9F),
          //     ),
          //   ),
          // ),
          // const SizedBox(height: 20),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              itemNo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: AppColors.stockNavy,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            (description != null && description.isNotEmpty) ? description : '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 15,
              color: AppColors.stockMutedText,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  availabilityText,
                  key: ValueKey('similar-fabric-quantity-$itemNo'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton(
              key: ValueKey('similar-fabric-view-details-$itemNo'),
              onPressed: onViewDetails,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.stockNavy,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text(
                context.t('stockCheck.viewDetails'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Outlined "Scan QR roll tag" action shown under the empty state.
class _ScanQrButton extends StatelessWidget {
  const _ScanQrButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      key: const ValueKey('stock-scan-qr-button'),
      onPressed: onPressed,
      icon: const Icon(Icons.qr_code_2_rounded, size: 22),
      label: Text(context.t('stockCheck.scanQrRollTag')),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.stockNavy,
        backgroundColor: AppColors.surface,
        minimumSize: const Size(0, 54),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        side: const BorderSide(color: Color(0xFFE2E5EC)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Catalogue search "no exact commonItemNo match" result: every returned
/// group as a tappable suggestion.
class _CatalogueSuggestionsList extends StatelessWidget {
  const _CatalogueSuggestionsList({
    super.key,
    required this.groups,
    required this.onSelectGroup,
  });

  final List<BusinessCentralItemSearchGroup> groups;
  final ValueChanged<BusinessCentralItemSearchGroup> onSelectGroup;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StockSectionTitle(context.t('home.catalogueMatchingTitle')),
          const SizedBox(height: 12),
          for (final group in groups)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                key: ValueKey('catalogue-group-${group.commonItemNo}'),
                color: AppColors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: const BorderSide(color: Color(0xFFECECEF)),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onSelectGroup(group),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.t(
                                  'home.catalogueGroupLabel',
                                  params: {'code': group.commonItemNo},
                                ),
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.stockNavy,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                context.t(
                                  'home.catalogueVariationCount',
                                  params: {
                                    'count': '${group.variations.length}',
                                  },
                                ),
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: AppColors.stockMutedText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.stockMutedText,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One variation's availability lookup state.
class _VariationAvailability {
  const _VariationAvailability.loading()
    : state = _CheckAvailabilityUiState.loading,
      result = null;

  const _VariationAvailability.resolved(this.state, this.result);

  final _CheckAvailabilityUiState state;
  final StockLookupResult? result;
}

/// One variation in the approved design: "Variation", the exact `itemNo`
/// in large navy type, the status badge at the trailing edge, and
/// "Catalogue {code} · {description} · {unit}" below. Tapping it opens the
/// Variation detail screen (per-location quantities); swiping it checks its
/// stock. Until then ">>" stands in for the badge; while checking it is a
/// small spinner, and after a failure a "Retry" action.
class _VariationBlock extends StatelessWidget {
  const _VariationBlock({
    super.key,
    required this.commonItemNo,
    required this.variation,
    required this.swipeEnabled,
    required this.availability,
    required this.onCheck,
    required this.onOpen,
  });

  final String commonItemNo;
  final BusinessCentralItemVariation variation;
  final bool swipeEnabled;
  final _VariationAvailability? availability;
  final VoidCallback onCheck;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final description = variation.description;
    final unit = variation.baseUnitOfMeasure;
    final subtitleParts = [
      context.t('home.catalogueGroupLabel', params: {'code': commonItemNo}),
      if (description != null && description.isNotEmpty) description,
      if (unit != null && unit.isNotEmpty) unit,
    ];

    final entry = availability;
    final state = entry?.state;
    final result = entry?.result;

    final Widget? trailing;
    Widget? belowLine;

    if (entry == null || state == _CheckAvailabilityUiState.idle) {
      trailing = swipeEnabled
          ? SwipeToCheckArrows(
              key: ValueKey('variation-swipe-${variation.itemNo}'),
            )
          : null;
    } else if (state == _CheckAvailabilityUiState.loading) {
      trailing = SizedBox(
        key: ValueKey('variation-checking-${variation.itemNo}'),
        width: 22,
        height: 22,
        child: const CircularProgressIndicator(strokeWidth: 2),
      );
    } else if (state == _CheckAvailabilityUiState.success &&
        result is StockLookupSuccess) {
      final level = result.combinedAvailabilityLevel;
      trailing = _StatusBadge(level: level);
      if (level != StockAvailabilityLevel.available) {
        belowLine = _restockLine(context, result.expectedRestockDate);
      }
    } else if (state == _CheckAvailabilityUiState.notFound) {
      // No open inventory rows — out of stock, with any incoming
      // purchase-order date.
      trailing = const _StatusBadge(level: StockAvailabilityLevel.outOfStock);
      belowLine = _restockLine(
        context,
        result is StockLookupNotFound ? result.expectedRestockDate : null,
      );
    } else {
      // retryableFailure / temporarilyUnavailable / invalidInput
      trailing = OutlinedButton(
        key: ValueKey('variation-check-${variation.itemNo}'),
        onPressed: onCheck,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 36),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          foregroundColor: AppColors.stockNavy,
          side: const BorderSide(color: AppColors.stockNavy),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        child: Text(context.t('common.retry')),
      );
      belowLine = Text(
        state == _CheckAvailabilityUiState.temporarilyUnavailable
            ? context.t('home.checkAvailabilityUnavailable')
            : context.t('home.catalogueLookupError'),
        key: ValueKey('variation-error-${variation.itemNo}'),
        style: const TextStyle(fontSize: 14, color: AppColors.dangerRed),
      );
    }

    return SwipeToCheck(
      enabled: swipeEnabled && entry == null,
      onCheck: onCheck,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.t('stockCheck.variationLabel'),
                          style: const TextStyle(
                            fontSize: 17,
                            color: AppColors.stockMutedText,
                          ),
                        ),
                        const SizedBox(height: 2),
                        // Technical identifier — always LTR.
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            variation.itemNo,
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w700,
                              color: AppColors.stockNavy,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 12),
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Align(
                          alignment: AlignmentDirectional.topEnd,
                          child: trailing,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                subtitleParts.join(' · '),
                style: const TextStyle(
                  fontSize: 17,
                  color: AppColors.stockMutedText,
                ),
              ),
              if (belowLine != null) ...[const SizedBox(height: 8), belowLine],
            ],
          ),
        ),
      ),
    );
  }

  Widget? _restockLine(BuildContext context, DateTime? restockDate) {
    if (restockDate == null) return null;
    return Text(
      context.t(
        'home.stockExpectedBy',
        params: {'date': formatNumericDayMonth(restockDate)},
      ),
      key: const ValueKey('variation-restock-date'),
      style: const TextStyle(fontSize: 14, color: AppColors.stockBadgeOutText),
    );
  }
}

/// [StockStatusBadge] keyed `variation-status-<available|low|out>` so the
/// resolved status of a variation block is addressable in tests.
class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.level});

  final StockAvailabilityLevel level;

  @override
  Widget build(BuildContext context) {
    final suffix = stockLevelStyle(context, level).keySuffix;
    return KeyedSubtree(
      key: ValueKey('variation-status-$suffix'),
      child: StockStatusBadge(level: level),
    );
  }
}
