import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
/// variation is reached: the status only (Available, Contact support or Out
/// of stock), any expected restock date, and when it was last checked.
/// Locations and quantities are never shown in the app.
///
/// Below it, the order request: how many meters, an optional note, and
/// "Place order", which opens WhatsApp to the region's number with a
/// message carrying the customer, the variation, the meters and the note.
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
    this.customerName,
    this.customerNo,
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

  /// The signed-in customer's name and Business Central customer number,
  /// for the order message. Left out of it while unknown.
  final String? customerName;
  final String? customerNo;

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
          region: widget.region,
          customerName: widget.customerName,
          customerNo: widget.customerNo,
          whatsAppLauncher: widget.whatsAppLauncher,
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
    required this.region,
    required this.customerName,
    required this.customerNo,
    required this.whatsAppLauncher,
  });

  final SupportRegionData? region;
  final String? customerName;
  final String? customerNo;
  final WhatsAppLauncher whatsAppLauncher;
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
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
              const SizedBox(height: 28),
              _OrderRequestSection(
                variation: widget.variation,
                commonItemNo: widget.commonItemNo,
                region: widget.region,
                customerName: widget.customerName,
                customerNo: widget.customerNo,
                whatsAppLauncher: widget.whatsAppLauncher,
              ),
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
    final scannedAt = result is StockLookupSuccess ? result.scannedAt : null;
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

/// The order request on a variation page, in the Stock tab's design: how
/// many meters (typed, or one of the 1 / 5 / 10 / 20 m choices), an
/// optional note, and "Place order".
///
/// "Place order" opens WhatsApp to the customer's region number with the
/// request written out for them to send: who they are, the variation, the
/// meters and the note. Nothing is sent by the app itself.
class _OrderRequestSection extends StatefulWidget {
  const _OrderRequestSection({
    required this.variation,
    required this.commonItemNo,
    required this.region,
    required this.customerName,
    required this.customerNo,
    required this.whatsAppLauncher,
  });

  final BusinessCentralItemVariation variation;
  final String commonItemNo;
  final SupportRegionData? region;
  final String? customerName;
  final String? customerNo;
  final WhatsAppLauncher whatsAppLauncher;

  @override
  State<_OrderRequestSection> createState() => _OrderRequestSectionState();
}

class _OrderRequestSectionState extends State<_OrderRequestSection> {
  static const List<int> _presets = [1, 5, 10, 20];

  /// At most five digits, optionally with up to two decimals.
  static final RegExp _quantityPattern = RegExp(r'^\d{0,5}([.]\d{0,2})?$');

  final TextEditingController _quantity = TextEditingController();
  final TextEditingController _note = TextEditingController();
  final FocusNode _quantityFocus = FocusNode();
  bool _isLaunching = false;

  @override
  void initState() {
    super.initState();
    // Keeps the selected choice in step with what is typed.
    _quantity.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _quantity.dispose();
    _note.dispose();
    _quantityFocus.dispose();
    super.dispose();
  }

  double? get _quantityValue {
    final value = double.tryParse(_quantity.text);
    return value == null || value <= 0 ? null : value;
  }

  /// Accepts Arabic-Indic digits and decimal separators as typed on an
  /// Arabic keyboard, stored as Western digits with a "." separator.
  static TextEditingValue _formatQuantity(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final buffer = StringBuffer();
    for (final rune in newValue.text.runes) {
      if (rune >= 0x0660 && rune <= 0x0669) {
        buffer.writeCharCode(0x30 + rune - 0x0660);
      } else if (rune >= 0x06F0 && rune <= 0x06F9) {
        buffer.writeCharCode(0x30 + rune - 0x06F0);
      } else if (rune == 0x2C || rune == 0x066B) {
        buffer.write('.');
      } else {
        buffer.writeCharCode(rune);
      }
    }
    final text = buffer.toString();
    if (!_quantityPattern.hasMatch(text)) return oldValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  String _formatNumber(double value) => value == value.roundToDouble()
      ? value.round().toString()
      : value
            .toStringAsFixed(2)
            .replaceFirst(RegExp(r'0+$'), '')
            .replaceFirst(RegExp(r'\.$'), '');

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// The WhatsApp message, in the app's language.
  String _buildMessage(double quantity) {
    final name = widget.customerName?.trim() ?? '';
    final customerNo = widget.customerNo?.trim() ?? '';
    final description = widget.variation.description?.trim() ?? '';
    final note = _note.text.trim();
    return [
      if (name.isEmpty)
        context.t('stockCheck.orderMessageGreetingNoName')
      else if (customerNo.isEmpty)
        context.t('stockCheck.orderMessageGreeting', params: {'name': name})
      else
        context.t(
          'stockCheck.orderMessageGreetingWithNo',
          params: {'name': name, 'customerNo': customerNo},
        ),
      context.t(
        'stockCheck.orderMessageRequest',
        params: {
          'quantity': _formatNumber(quantity),
          'itemNo': widget.variation.itemNo,
        },
      ),
      if (description.isNotEmpty)
        context.t(
          'stockCheck.orderMessageFabric',
          params: {'description': description},
        ),
      context.t(
        'stockCheck.orderMessageCatalogue',
        params: {'code': widget.commonItemNo},
      ),
      if (note.isNotEmpty)
        context.t('stockCheck.orderMessageNote', params: {'note': note}),
    ].join('\n');
  }

  Future<void> _placeOrder() async {
    if (_isLaunching) return;
    final quantity = _quantityValue;
    if (quantity == null) {
      _showSnackBar(context.t('stockCheck.orderQuantityRequired'));
      _quantityFocus.requestFocus();
      return;
    }
    final region = widget.region;
    final number = region?.whatsappNumber;
    if (region == null || number == null || number.trim().isEmpty) {
      _showSnackBar(
        region == null
            ? context.t('stockCheck.whatsappUnavailable')
            : context.t(
                'support.whatsappUnavailable',
                params: {'region': region.id.localizedName(context)},
              ),
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _isLaunching = true);
    try {
      final result = await widget.whatsAppLauncher.open(
        number,
        text: _buildMessage(quantity),
      );
      if (!mounted) return;
      if (!result.succeeded) {
        _showSnackBar(
          context.t(
            'support.whatsappOpenFailed',
            params: {'region': region.id.localizedName(context)},
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLaunching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const labelStyle = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w500,
      color: AppColors.stockMutedText,
    );
    final selected = _quantityValue;
    return Column(
      key: const ValueKey('variation-order-request'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.t('stockCheck.orderQuantityTitle'),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w500,
            color: AppColors.stockMutedText,
          ),
        ),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: _quantityFocus.requestFocus,
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(22),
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
              children: [
                TextField(
                  key: const ValueKey('variation-order-quantity'),
                  controller: _quantity,
                  focusNode: _quantityFocus,
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  textInputAction: TextInputAction.done,
                  inputFormatters: const [
                    TextInputFormatter.withFunction(_formatQuantity),
                  ],
                  style: const TextStyle(
                    fontSize: 52,
                    fontWeight: FontWeight.w700,
                    color: AppColors.stockNavy,
                  ),
                  decoration: InputDecoration(
                    hintText: context.t('stockCheck.orderQuantityHint'),
                    hintStyle: const TextStyle(
                      fontSize: 40,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFC3C7D1),
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  context.t('stockCheck.orderQuantityUnit'),
                  style: const TextStyle(
                    fontSize: 17,
                    color: AppColors.stockMutedText,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(context.t('stockCheck.orderPresetsLabel'), style: labelStyle),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: const Color(0xFFECEFF5),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            children: [
              for (final preset in _presets)
                Expanded(
                  child: _PresetChoice(
                    key: ValueKey('variation-order-preset-$preset'),
                    label: context.t(
                      'stockCheck.orderPreset',
                      params: {'quantity': '$preset'},
                    ),
                    selected: selected == preset,
                    onTap: () {
                      _quantity.text = '$preset';
                      FocusScope.of(context).unfocus();
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(context.t('stockCheck.orderNoteLabel'), style: labelStyle),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('variation-order-note'),
          controller: _note,
          minLines: 2,
          maxLines: 4,
          maxLength: 500,
          textCapitalization: TextCapitalization.sentences,
          style: const TextStyle(fontSize: 16, color: AppColors.stockNavy),
          decoration: InputDecoration(
            hintText: context.t('stockCheck.orderNoteHint'),
            hintStyle: const TextStyle(color: AppColors.stockMutedText),
            counterText: '',
            filled: true,
            fillColor: AppColors.surface,
            contentPadding: const EdgeInsets.all(16),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: const BorderSide(color: Color(0xFFE6E8EE)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: const BorderSide(
                color: AppColors.stockNavy,
                width: 1.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        SizedBox(
          height: 56,
          child: FilledButton(
            key: const ValueKey('variation-order-place'),
            onPressed: _isLaunching ? null : _placeOrder,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.stockNavy,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.stockNavy.withValues(
                alpha: 0.6,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              textStyle: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    context.t('stockCheck.placeOrder'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 10),
                // Mirrors itself in right-to-left layouts.
                const Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.headerGold,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// One of the quick meter choices, filled navy when it matches the
/// quantity entered.
class _PresetChoice extends StatelessWidget {
  const _PresetChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.stockNavy : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : AppColors.stockNavy,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
