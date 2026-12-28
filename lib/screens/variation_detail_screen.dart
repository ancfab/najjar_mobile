import 'dart:async';

import 'package:flutter/material.dart';

import '../localization/translations.dart';
import '../models/business_central/business_central_item_search_group.dart';
import '../models/support_region.dart';
import '../navigation/main_bottom_nav.dart';
import '../services/phone_launcher.dart';
import '../services/stock_lookup_service.dart';
import '../services/whatsapp_launcher.dart';
import '../theme/app_colors.dart';
import '../utils/date_time_format.dart';
import '../utils/responsive.dart';
import '../widgets/custom_bottom_nav.dart';
import '../widgets/stock_availability_widgets.dart';
import '../widgets/swipe_between_hint.dart';

/// Lookup lifecycle for one [_VariationPage].
enum _DetailLookupState {
  loading,
  success,
  notFound,
  retryableFailure,
  temporarilyUnavailable,
}

/// Variation detail (Stock tab), in the approved design. Swiping left or
/// right moves between the catalogue's [variations], one page each.
///
/// Shows only real data: the variation's exact `itemNo`, catalogue
/// (`commonItemNo`), description and unit from the catalogue search, plus an
/// exact-`itemNo` lookup through the shared [StockLookupService] as each
/// variation is reached:
/// the combined status badge, each location with its own real remaining
/// quantity and status (never summed across locations — CLAUDE.md §10;
/// showing quantities is a product decision of 2026-12-23), how many
/// locations have stock, any expected restock date, and when it was last
/// checked.
///
/// The fabric photo and fabric specifications have no API data source yet:
/// the photo box is commented out in build, and the specifications show an
/// empty placeholder.
class VariationDetailScreen extends StatefulWidget {
  const VariationDetailScreen({
    super.key,
    required this.variation,
    required this.commonItemNo,
    required this.stockLookupService,
    this.firstLookup,
    this.variations = const [],
    this.onVariationChanged,
    this.initials,
    this.region,
    this.phoneLauncher = const PhoneLauncher(),
    this.whatsAppLauncher = const WhatsAppLauncher(),
    this.similarFabricsBuilder,
  });

  /// Shared by every variation page, so the Stock tab can close a chain of
  /// them (one opened from another's similar fabrics) in one step.
  static const String routeName = '/stock/variation';

  /// The variation shown first.
  final BusinessCentralItemVariation variation;

  /// Every variation the user can swipe to, in order, [variation] included.
  /// Without it, [variation] is the only page.
  final List<BusinessCentralItemVariation> variations;

  /// Called when the user has swiped to another variation.
  final ValueChanged<BusinessCentralItemVariation>? onVariationChanged;

  final String commonItemNo;

  /// Owned by the caller (the Check Availability screen) — never closed
  /// here.
  final StockLookupService stockLookupService;

  /// Used instead of [stockLookupService] when a variation is first reached,
  /// so the caller can share an answer it already has. Refreshing and
  /// retrying always ask [stockLookupService].
  final Future<StockLookupResult> Function(String itemNo)? firstLookup;

  final String? initials;
  final SupportRegionData? region;
  final PhoneLauncher phoneLauncher;
  final WhatsAppLauncher whatsAppLauncher;

  /// Content of a variation's "Similar fabrics in stock" section, shown
  /// whatever its own availability is. Supplied by the caller, which already
  /// holds the sibling variations' stock; the section is omitted when null.
  final Widget Function(BuildContext, BusinessCentralItemVariation)?
  similarFabricsBuilder;

  @override
  State<VariationDetailScreen> createState() => _VariationDetailScreenState();
}

class _VariationDetailScreenState extends State<VariationDetailScreen> {
  late final List<BusinessCentralItemVariation> _variations;
  late int _index;
  late final PageController _pages;

  @override
  void initState() {
    super.initState();
    final index = widget.variations.indexWhere(
      (variation) => variation.itemNo == widget.variation.itemNo,
    );
    _variations = index < 0 ? [widget.variation] : widget.variations;
    _index = index < 0 ? 0 : index;
    _pages = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _handlePageChanged(int index) {
    setState(() => _index = index);
    widget.onVariationChanged?.call(_variations[index]);
  }

  // Stock returns to the Check Availability screen this was opened from
  // (keeping its search results); every other tab navigates normally.
  void _handleBottomNavTap(int tabIndex) {
    if (tabIndex == kMainNavIndexStock) {
      Navigator.of(context).popUntil(
        (route) => route.settings.name != VariationDetailScreen.routeName,
      );
      return;
    }
    handleMainBottomNavTap(context, tabIndex, ownTabIndex: kMainNavIndexNone);
  }

  @override
  Widget build(BuildContext context) {
    return StockSheetScaffold(
      title: context.t(
        'stockCheck.detailTitle',
        params: {'code': _variations[_index].itemNo},
      ),
      initials: widget.initials,
      showBackButton: true,
      bottom: [
        OrderContactBar(
          region: widget.region,
          phoneLauncher: widget.phoneLauncher,
          whatsAppLauncher: widget.whatsAppLauncher,
        ),
        SafeArea(
          top: false,
          child: CustomBottomNav(
            // A drill-down of the Stock tab, so Stock stays selected;
            // tapping it returns to the Check Availability root.
            currentIndex: kMainNavIndexStock,
            onTap: _handleBottomNavTap,
          ),
        ),
      ],
      // Follows the reading direction: in Arabic the next variation is to
      // the left.
      body: PageView.builder(
        key: const ValueKey('variation-detail-pages'),
        controller: _pages,
        itemCount: _variations.length,
        onPageChanged: _handlePageChanged,
        itemBuilder: (context, index) => _VariationPage(
          key: ValueKey('variation-page-${_variations[index].itemNo}'),
          variation: _variations[index],
          commonItemNo: widget.commonItemNo,
          stockLookupService: widget.stockLookupService,
          firstLookup: widget.firstLookup,
          showSwipeHint: _variations.length > 1,
          similarFabricsBuilder: widget.similarFabricsBuilder,
        ),
      ),
    );
  }
}

/// One variation's page: looks its stock up when first reached, then keeps
/// the result while the user swipes to other variations and back.
class _VariationPage extends StatefulWidget {
  const _VariationPage({
    super.key,
    required this.variation,
    required this.commonItemNo,
    required this.stockLookupService,
    required this.firstLookup,
    required this.showSwipeHint,
    required this.similarFabricsBuilder,
  });

  final BusinessCentralItemVariation variation;
  final String commonItemNo;
  final StockLookupService stockLookupService;
  final Future<StockLookupResult> Function(String itemNo)? firstLookup;
  final bool showSwipeHint;
  final Widget Function(BuildContext, BusinessCentralItemVariation)?
  similarFabricsBuilder;

  @override
  State<_VariationPage> createState() => _VariationPageState();
}

class _VariationPageState extends State<_VariationPage>
    with AutomaticKeepAliveClientMixin {
  _DetailLookupState _state = _DetailLookupState.loading;
  StockLookupResult? _result;

  /// Bumped per lookup so a stale response (or one landing after dispose)
  /// is discarded.
  int _generation = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    unawaited(_lookup(widget.firstLookup));
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  Future<void> _lookup([
    Future<StockLookupResult> Function(String itemNo)? lookup,
  ]) async {
    final generation = ++_generation;
    if (_state != _DetailLookupState.loading) {
      setState(() => _state = _DetailLookupState.loading);
    }
    final itemNo = widget.variation.itemNo;
    StockLookupResult result;
    try {
      result = await (lookup ?? widget.stockLookupService.lookup)(itemNo);
    } catch (error) {
      debugPrint('Variation detail lookup threw unexpectedly: $error');
      result = StockLookupUnexpectedFailure(itemNo);
    }
    if (!mounted || generation != _generation) return;
    if (result is StockLookupSessionExpired) {
      // The session coordinator already navigates to Login.
      return;
    }
    setState(() {
      _result = result;
      _state = switch (result) {
        StockLookupSuccess() => _DetailLookupState.success,
        StockLookupNotFound() => _DetailLookupState.notFound,
        StockLookupTemporarilyUnavailable() =>
          _DetailLookupState.temporarilyUnavailable,
        StockLookupInvalidCode() ||
        StockLookupRetryableFailure() ||
        StockLookupUnexpectedFailure() ||
        StockLookupMappingNotConfigured() ||
        StockLookupSessionExpired() => _DetailLookupState.retryableFailure,
      };
    });
  }

  /// The resolved combined level, or `null` while loading/failed.
  StockAvailabilityLevel? get _level => switch (_state) {
    _DetailLookupState.success =>
      (_result as StockLookupSuccess).combinedAvailabilityLevel,
    _DetailLookupState.notFound => StockAvailabilityLevel.outOfStock,
    _ => null,
  };

  DateTime? get _restockDate => switch (_result) {
    StockLookupSuccess(:final expectedRestockDate) => expectedRestockDate,
    StockLookupNotFound(:final expectedRestockDate) => expectedRestockDate,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final similarFabricsBuilder = widget.similarFabricsBuilder;
    return RefreshIndicator(
      onRefresh: _lookup,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: ResponsiveMaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Fabric image box - hidden for now because the API has no
              // fabric images. Uncomment to show it again.
              // StockEmptyPlaceholder(
              //   key: const ValueKey('variation-image-placeholder'),
              //   icon: Icons.image_outlined,
              //   message: context.t('stockCheck.imageUnavailable'),
              //   minHeight: 200,
              // ),
              // const SizedBox(height: 20),
              if (widget.showSwipeHint) ...[
                SwipeBetweenHint(
                  key: const ValueKey('variation-swipe-message'),
                  message: context.t('stockCheck.swipeBetweenHint'),
                ),
                const SizedBox(height: 20),
              ],
              _buildIdentity(context),
              const SizedBox(height: 18),
              _buildAvailabilityCard(context),
              if (similarFabricsBuilder != null) ...[
                const SizedBox(height: 24),
                StockSectionTitle(context.t('stockCheck.similarFabricsTitle')),
                const SizedBox(height: 14),
                similarFabricsBuilder(context, widget.variation),
              ],
              const SizedBox(height: 20),
              _SpecificationsCard(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildIdentity(BuildContext context) {
    final variation = widget.variation;
    final description = variation.description;
    final unit = variation.baseUnitOfMeasure;
    final subtitleParts = [
      context.t(
        'home.catalogueGroupLabel',
        params: {'code': widget.commonItemNo},
      ),
      if (unit != null && unit.isNotEmpty) unit,
    ];
    final level = _level;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.t('stockCheck.variationLabel').toUpperCase(),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8,
                      color: AppColors.grayText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      variation.itemNo,
                      key: const ValueKey('variation-detail-item-no'),
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textNavy,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (level != null)
              Flexible(
                child: KeyedSubtree(
                  key: ValueKey(
                    'variation-detail-status-'
                    '${stockLevelStyle(context, level).keySuffix}',
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.topEnd,
                    child: StockStatusBadge(level: level, showDot: true),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          subtitleParts.join(' · '),
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: AppColors.grayText,
          ),
        ),
        if (description != null && description.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            key: const ValueKey('variation-detail-description'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F3F7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              description,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textNavy,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAvailabilityCard(BuildContext context) {
    switch (_state) {
      case _DetailLookupState.loading:
        return _AvailabilityShell(
          key: const ValueKey('variation-detail-loading'),
          child: Row(
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  context.t('scanStock.lookupLoadingMessage'),
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.grayText,
                  ),
                ),
              ),
            ],
          ),
        );
      case _DetailLookupState.retryableFailure:
      case _DetailLookupState.temporarilyUnavailable:
        return _AvailabilityShell(
          key: const ValueKey('variation-detail-error'),
          child: Row(
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: AppColors.dangerRed,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _state == _DetailLookupState.temporarilyUnavailable
                      ? context.t('home.checkAvailabilityUnavailable')
                      : context.t('home.catalogueLookupError'),
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.dangerRed,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey('variation-detail-retry'),
                onPressed: _lookup,
                child: Text(context.t('common.retry')),
              ),
            ],
          ),
        );
      case _DetailLookupState.success:
      case _DetailLookupState.notFound:
        return _buildResolvedAvailability(context, _level!);
    }
  }

  Widget _buildResolvedAvailability(
    BuildContext context,
    StockAvailabilityLevel level,
  ) {
    final style = stockLevelStyle(context, level);
    final result = _result;
    final locations = result is StockLookupSuccess
        ? result.availabilityByLocation
        : const <StockLocationAvailability>[];
    final scannedAt = result is StockLookupSuccess ? result.scannedAt : null;
    // A count of locations that can sell (not out of stock / under the
    // unavailable floor) — never a quantity total.
    final stockedLocations = locations
        .where(
          (location) =>
              location.availabilityLevel != StockAvailabilityLevel.outOfStock,
        )
        .length;
    final restockDate = _restockDate;
    final localizations = MaterialLocalizations.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          key: const ValueKey('variation-detail-availability-card'),
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: style.background,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: style.foreground.withValues(alpha: 0.2)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    level == StockAvailabilityLevel.outOfStock
                        ? Icons.highlight_off_rounded
                        : level == StockAvailabilityLevel.low
                        ? Icons.info_outline_rounded
                        : Icons.check_circle_outline_rounded,
                    color: style.foreground,
                    size: 26,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.t('stockCheck.availabilityTitle'),
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.grayText,
                          ),
                        ),
                        Text(
                          style.label,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: style.foreground,
                          ),
                        ),
                        if (stockedLocations > 0)
                          Text(
                            context.t(
                              stockedLocations == 1
                                  ? 'stockCheck.availableAcrossOneWarehouse'
                                  : 'stockCheck.availableAcrossWarehouses',
                              params: {'count': '$stockedLocations'},
                            ),
                            key: const ValueKey(
                              'variation-detail-warehouse-count',
                            ),
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.stockMutedText,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (restockDate != null) ...[
                const SizedBox(height: 8),
                Text(
                  context.t(
                    'home.stockExpectedBy',
                    params: {'date': formatNumericDayMonth(restockDate)},
                  ),
                  key: const ValueKey('variation-detail-restock-date'),
                  style: TextStyle(fontSize: 13, color: style.foreground),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                context.t('scanStock.availabilityByLocationLabel'),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.grayText,
                ),
              ),
              const SizedBox(height: 8),
              if (locations.isEmpty)
                Text(
                  context.t('stockCheck.noLocations'),
                  key: const ValueKey('variation-detail-no-locations'),
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.grayText,
                  ),
                )
              else
                for (var i = 0; i < locations.length; i++)
                  _LocationRow(
                    key: ValueKey('variation-detail-location-$i'),
                    availability: locations[i],
                  ),
            ],
          ),
        ),
        if (scannedAt != null) ...[
          const SizedBox(height: 8),
          Text(
            DateTime.now().difference(scannedAt).abs() <
                    const Duration(minutes: 1)
                ? context.t('stockCheck.lastCheckedJustNow')
                : context.t(
                    'stockCheck.lastChecked',
                    params: {
                      'time':
                          '${localizations.formatMediumDate(scannedAt)} '
                          '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(scannedAt))}',
                    },
                  ),
            key: const ValueKey('variation-detail-last-checked'),
            style: const TextStyle(fontSize: 12.5, color: AppColors.grayText),
          ),
        ],
      ],
    );
  }
}

/// Neutral container for the availability card's loading/error states.
class _AvailabilityShell extends StatelessWidget {
  const _AvailabilityShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F8FA),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE6E8EE)),
      ),
      child: child,
    );
  }
}

/// One location of the per-location breakdown: the location code (kept
/// LTR; a localized "Unknown location" when blank) and that location's own
/// real remaining quantity (e.g. "22 m available"), coloured by its own
/// status — "Out of stock" when nothing remains there.
class _LocationRow extends StatelessWidget {
  const _LocationRow({super.key, required this.availability});

  final StockLocationAvailability availability;

  @override
  Widget build(BuildContext context) {
    final code = availability.locationCode.trim();
    final style = stockLevelStyle(context, availability.availabilityLevel);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warehouse_outlined,
            size: 18,
            color: AppColors.grayText,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: code.isEmpty
                ? Text(
                    context.t('scanStock.unknownLocationLabel'),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textNavy,
                    ),
                  )
                : Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      code,
                      textAlign: Directionality.of(context) == TextDirection.rtl
                          ? TextAlign.right
                          : TextAlign.left,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textNavy,
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              // Business rule: the real figure only for an available
              // location; low-stock and unavailable locations show their
              // status label, never the quantity.
              availability.availabilityLevel == StockAvailabilityLevel.available
                  ? formatLocationQuantity(context, availability)
                  : style.label,
              key: ValueKey(
                'variation-detail-location-status-${style.keySuffix}',
              ),
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: style.foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Fabric Specifications" card. No specifications field exists on the
/// confirmed items/inventory contracts, so this always shows its empty
/// placeholder rather than invented composition/width/weight/finish
/// values.
class _SpecificationsCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('variation-detail-specs-card'),
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F8FA),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE6E8EE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t('stockCheck.specsTitle'),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textNavy,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: AppColors.grayText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.t('stockCheck.specsEmpty'),
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.grayText,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
