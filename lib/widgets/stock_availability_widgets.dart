import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../localization/translations.dart';
import '../models/support_region.dart';
import '../services/phone_launcher.dart';
import '../services/stock_lookup_service.dart';
import '../services/whatsapp_launcher.dart';
import '../theme/app_colors.dart';
import '../utils/responsive.dart';

/// Shared building blocks for the Stock tab (Check Availability screen and
/// Variation detail screen), following the approved design: a deep navy
/// header (title, gold initials, optional search field), an off-white
/// rounded content sheet with a drag-handle indicator, a fixed
/// Call orders / WhatsApp bar, and soft tinted status badges.

/// Navy header + rounded content sheet layout used by both Stock screens.
///
/// [headerBottom] (e.g. the search field) sits inside the navy header under
/// the title row. [bottom] (the contact bar and the footer nav) is pinned
/// below the scrollable [body].
///
/// The header and pinned bars have a fixed height, so on short windows they
/// give way to the content: on a phone in landscape the header scrolls away
/// with the page instead of staying put, and while the keyboard leaves
/// little room the [bottom] bars are hidden until it closes.
class StockSheetScaffold extends StatelessWidget {
  const StockSheetScaffold({
    super.key,
    required this.title,
    required this.body,
    this.initials,
    this.headerBottom,
    this.showBackButton = false,
    this.bottom = const [],
  });

  final String title;

  /// The signed-in user's initials, shown in gold at the header's trailing
  /// edge. Hidden while unknown (no session yet) rather than faked.
  final String? initials;

  final Widget? headerBottom;

  /// Whether to show a back button before the title (drill-down screens
  /// only — the Stock tab root has none).
  final bool showBackButton;

  final Widget body;
  final List<Widget> bottom;

  /// Window height below which the header scrolls with the content. Every
  /// phone in landscape is shorter than this; no portrait phone or tablet
  /// is.
  static const double _shortWindowHeight = 500;

  @override
  Widget build(BuildContext context) {
    final initialsText = initials;
    final header = headerBottom;
    final windowHeight = MediaQuery.sizeOf(context).height;
    final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
    // Deliberately ignores the keyboard: switching layouts while it opens
    // would rebuild the search field and drop its focus.
    final headerScrolls = windowHeight < _shortWindowHeight;
    final hideBottom =
        keyboardHeight > 0 &&
        windowHeight - keyboardHeight < _shortWindowHeight;

    final headerChildren = <Widget>[
      ClampedTextScale(
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            showBackButton ? 4 : 24,
            18,
            24,
            header == null ? 28 : 0,
          ),
          child: Row(
            children: [
              if (showBackButton)
                // Standard BackButton: directional icon flips in RTL,
                // localized tooltip, and pops via maybePop.
                const BackButton(
                  key: ValueKey('stock-header-back'),
                  color: Colors.white,
                ),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              if (initialsText != null && initialsText.isNotEmpty)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 12),
                  child: Text(
                    initialsText,
                    key: const ValueKey('stock-header-initials'),
                    style: const TextStyle(
                      color: AppColors.headerGold,
                      fontSize: 17,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 3,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      if (header != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
          child: ResponsiveMaxWidth(child: header),
        ),
    ];
    final sheet = Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: AppColors.stockSheet,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 48,
            height: 5,
            decoration: BoxDecoration(
              color: const Color(0xFFCFD2DA),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          Expanded(child: body),
          if (!headerScrolls && !hideBottom) ...bottom,
        ],
      ),
    );

    return Scaffold(
      backgroundColor: AppColors.stockNavy,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (headerScrolls) ...[
              Expanded(
                child: NestedScrollView(
                  headerSliverBuilder: (context, _) => [
                    SliverList.list(children: headerChildren),
                  ],
                  body: sheet,
                ),
              ),
              if (!hideBottom) ...bottom,
            ] else ...[
              ...headerChildren,
              Expanded(child: sheet),
            ],
          ],
        ),
      ),
    );
  }
}

/// Label + colours for one [StockAvailabilityLevel], shared by the badge,
/// the dot status lines and the per-location rows so they always agree.
({Color background, Color foreground, String keySuffix, String label})
stockLevelStyle(BuildContext context, StockAvailabilityLevel level) {
  return switch (level) {
    StockAvailabilityLevel.available => (
      background: AppColors.stockBadgeAvailableBg,
      foreground: AppColors.stockBadgeAvailableText,
      keySuffix: 'available',
      label: context.t('common.available'),
    ),
    StockAvailabilityLevel.low => (
      background: AppColors.stockBadgeLowBg,
      foreground: AppColors.stockBadgeLowText,
      keySuffix: 'low',
      label: context.t('common.contactSupportForInquiries'),
    ),
    StockAvailabilityLevel.outOfStock => (
      background: AppColors.stockBadgeOutBg,
      foreground: AppColors.stockBadgeOutText,
      keySuffix: 'out',
      label: context.t('home.stockOutOfStock'),
    ),
  };
}

/// Formats one location's remaining quantity for display, e.g.
/// "22 m available": the real figure as returned (whole numbers without
/// decimals, otherwise up to two decimals), with the unit of measure — `MT`
/// (the confirmed meters code) shown as the localized "m", every other
/// unit code shown exactly as returned.
///
/// Product decision (2026-12-23): the Stock tab shows real per-location
/// quantities. Each location is formatted on its own — never summed across
/// locations (CLAUDE.md §10).
String formatLocationQuantity(
  BuildContext context,
  StockLocationAvailability availability,
) {
  final quantity = availability.remainingQuantity;
  final String number;
  if (quantity == quantity.roundToDouble()) {
    number = quantity.round().toString();
  } else {
    number = quantity
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
  final unit = availability.isMeasuredInMeters
      ? context.t('stockCheck.unitMeters')
      : availability.unitOfMeasureCode;
  return context
      .t(
        'stockCheck.quantityAvailable',
        params: {'quantity': number, 'unit': unit},
      )
      .trim();
}

/// Rounded, soft-tinted availability badge ("Available", "Contact Support
/// for inquiries", "Out of stock").
class StockStatusBadge extends StatelessWidget {
  const StockStatusBadge({
    super.key,
    required this.level,
    this.showDot = false,
  });

  final StockAvailabilityLevel level;

  /// Whether to prefix the label with a small coloured dot (detail screen
  /// style).
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    final style = stockLevelStyle(context, level);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(999),
        border: showDot
            ? Border.all(color: style.foreground.withValues(alpha: 0.25))
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            StockStatusDot(color: style.foreground),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              style.label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: style.foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The small coloured dot used before a status/quantity line.
class StockStatusDot extends StatelessWidget {
  const StockStatusDot({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// Neutral "nothing here yet" placeholder in the design's soft card style,
/// used wherever the API has no data for a section (fabric image,
/// recommended alternatives, specifications) and for the initial "no
/// variation checked" state.
class StockEmptyPlaceholder extends StatelessWidget {
  const StockEmptyPlaceholder({
    super.key,
    required this.icon,
    required this.message,
    this.title,
    this.minHeight = 0,
  });

  final IconData icon;
  final String? title;
  final String message;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final titleText = title;
    return Container(
      width: double.infinity,
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFECECEF)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.stockSheet,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE6E8EE)),
            ),
            child: Icon(icon, color: AppColors.stockNavy, size: 26),
          ),
          if (titleText != null) ...[
            const SizedBox(height: 14),
            Text(
              titleText,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.stockNavy,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              height: 1.5,
              color: AppColors.stockMutedText,
            ),
          ),
        ],
      ),
    );
  }
}

/// Section heading in the design's navy style (e.g. "Similar fabrics
/// in stock").
class StockSectionTitle extends StatelessWidget {
  const StockSectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: AppColors.stockNavy,
      ),
    );
  }
}

/// Fixed "Call orders" / "WhatsApp" bar shown above the footer on both
/// Stock screens.
///
/// Numbers come only from the signed-in customer's [region] in the
/// existing, verified Support region data — never invented: Call orders
/// dials the region's first hotline number, WhatsApp opens the region's
/// WhatsApp number. Where the region (or that number) is not available the
/// bar shows a localized "not available" message instead of guessing.
class OrderContactBar extends StatefulWidget {
  const OrderContactBar({
    super.key,
    required this.region,
    this.phoneLauncher = const PhoneLauncher(),
    this.whatsAppLauncher = const WhatsAppLauncher(),
  });

  /// The customer's Support region (from their login country), or `null`
  /// while unknown.
  final SupportRegionData? region;
  final PhoneLauncher phoneLauncher;
  final WhatsAppLauncher whatsAppLauncher;

  @override
  State<OrderContactBar> createState() => _OrderContactBarState();
}

class _OrderContactBarState extends State<OrderContactBar> {
  bool _isLaunching = false;

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _callOrders() async {
    if (_isLaunching) return;
    final region = widget.region;
    final numbers = region?.hotlineNumbers ?? const <String>[];
    final number = numbers.isEmpty ? null : numbers.first;
    if (number == null || number.trim().isEmpty) {
      _showSnackBar(context.t('stockCheck.callUnavailable'));
      return;
    }
    setState(() => _isLaunching = true);
    try {
      final result = await widget.phoneLauncher.call(number);
      if (!mounted) return;
      if (!result.succeeded) {
        _showSnackBar(context.t('support.dialerUnavailable'));
      }
    } finally {
      if (mounted) setState(() => _isLaunching = false);
    }
  }

  Future<void> _openWhatsApp() async {
    if (_isLaunching) return;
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
    setState(() => _isLaunching = true);
    try {
      final result = await widget.whatsAppLauncher.open(number);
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
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(16)),
    );
    const textStyle = TextStyle(fontSize: 18, fontWeight: FontWeight.w500);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      color: AppColors.surface,
      child: ResponsiveMaxWidth(
        child: ClampedTextScale(
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('stock-call-orders-button'),
                  onPressed: _callOrders,
                  icon: const Icon(Icons.call_outlined, size: 22),
                  label: Text(
                    context.t('stockCheck.callOrders'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.stockNavy,
                    backgroundColor: AppColors.surface,
                    minimumSize: const Size(0, 54),
                    side: const BorderSide(
                      color: AppColors.stockNavy,
                      width: 1.5,
                    ),
                    shape: shape,
                    textStyle: textStyle,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('stock-whatsapp-button'),
                  onPressed: _openWhatsApp,
                  icon: const WhatsAppGlyph(size: 22, color: Colors.white),
                  label: Text(
                    context.t('stockCheck.whatsapp'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.whatsappGreen,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 54),
                    shape: shape,
                    textStyle: textStyle,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A simple WhatsApp-style glyph (round speech bubble with a tail and a
/// handset), drawn in code so no icon package or asset is needed.
class WhatsAppGlyph extends StatelessWidget {
  const WhatsAppGlyph({super.key, this.size = 22, this.color = Colors.white});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _WhatsAppBubblePainter(color),
          ),
          Icon(Icons.call, size: size * 0.5, color: color),
        ],
      ),
    );
  }
}

class _WhatsAppBubblePainter extends CustomPainter {
  const _WhatsAppBubblePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.09;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - stroke;
    // Circle open at the lower-left, where the tail attaches.
    final rect = Rect.fromCircle(center: center, radius: radius);
    const gapStart = math.pi * 0.62;
    const gapSweep = math.pi * 0.2;
    canvas.drawArc(
      rect,
      gapStart + gapSweep,
      2 * math.pi - gapSweep,
      false,
      paint,
    );
    final a = center + Offset.fromDirection(gapStart, radius);
    final b = center + Offset.fromDirection(gapStart + gapSweep, radius);
    final tip = Offset(stroke * 0.8, size.height - stroke * 0.8);
    final tail = Path()
      ..moveTo(a.dx, a.dy)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(b.dx, b.dy);
    canvas.drawPath(tail, paint);
  }

  @override
  bool shouldRepaint(_WhatsAppBubblePainter oldDelegate) =>
      oldDelegate.color != color;
}
