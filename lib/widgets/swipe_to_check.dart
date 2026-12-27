import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../localization/translations.dart';
import '../theme/app_colors.dart';

/// Flips [child] in right-to-left layouts, for icons that point the way the
/// user should swipe (Material does not mirror these by itself).
class _Directional extends StatelessWidget {
  const _Directional({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Transform.flip(
    flipX: Directionality.of(context) == TextDirection.rtl,
    child: child,
  );
}

/// Green banner telling the user that rows can be swiped to check their
/// availability (see [SwipeToCheck]).
class SwipeToCheckHint extends StatelessWidget {
  const SwipeToCheckHint({super.key});

  @override
  Widget build(BuildContext context) {
    const color = AppColors.stockBadgeAvailableText;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: AppColors.stockBadgeAvailableBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const _Directional(child: Icon(Icons.swipe_right, color: color)),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              context.t('stockCheck.swipeHint'),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                height: 1.3,
                color: color,
              ),
            ),
          ),
          const SizedBox(width: 12),
          const _Directional(
            child: Icon(
              Icons.keyboard_double_arrow_right_rounded,
              color: color,
              size: 22,
            ),
          ),
        ],
      ),
    );
  }
}

/// The ">>" mark shown on a row that can still be swiped.
class SwipeToCheckArrows extends StatelessWidget {
  const SwipeToCheckArrows({super.key});

  @override
  Widget build(BuildContext context) => const _Directional(
    child: Icon(
      Icons.keyboard_double_arrow_right_rounded,
      color: AppColors.stockNavy,
      size: 30,
    ),
  );
}

/// Lets [child] be pulled in the reading direction (right in English and
/// French, left in Arabic) to run [onCheck].
///
/// Pulling uncovers a thread; past [_threshold] the thread is snipped, and
/// letting go there runs the check. Letting go earlier just springs back.
/// The same action is offered to screen readers as a custom action.
class SwipeToCheck extends StatefulWidget {
  const SwipeToCheck({
    super.key,
    required this.child,
    required this.onCheck,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback onCheck;

  /// When false the row does not move, e.g. once it has been checked.
  final bool enabled;

  @override
  State<SwipeToCheck> createState() => _SwipeToCheckState();
}

class _SwipeToCheckState extends State<SwipeToCheck>
    with SingleTickerProviderStateMixin {
  static const double _threshold = 84;
  static const double _maxPull = 124;

  /// How far the row is pulled, as a fraction of [_maxPull].
  late final AnimationController _pull = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );

  bool get _isSnipped => _pull.value * _maxPull >= _threshold;

  @override
  void dispose() {
    _pull.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final forward = Directionality.of(context) == TextDirection.rtl
        ? -details.delta.dx
        : details.delta.dx;
    final wasSnipped = _isSnipped;
    _pull.value += forward / _maxPull;
    if (_isSnipped && !wasSnipped) HapticFeedback.mediumImpact();
  }

  void _release({required bool check}) {
    final shouldCheck = check && _isSnipped;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pull.value = 0;
    } else {
      _pull.animateBack(0, curve: Curves.easeOut);
    }
    if (shouldCheck) widget.onCheck();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    final sign = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    return Semantics(
      customSemanticsActions: enabled
          ? {
              CustomSemanticsAction(label: context.t('stockCheck.title')):
                  widget.onCheck,
            }
          : null,
      child: GestureDetector(
        // The gaps between the texts can be pulled too.
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: enabled ? _onDragUpdate : null,
        onHorizontalDragEnd: enabled ? (_) => _release(check: true) : null,
        onHorizontalDragCancel: enabled ? () => _release(check: false) : null,
        child: ClipRect(
          child: AnimatedBuilder(
            animation: _pull,
            child: widget.child,
            builder: (context, child) {
              final offset = _pull.value * _maxPull;
              return Stack(
                children: [
                  if (offset > 0)
                    PositionedDirectional(
                      start: 0,
                      top: 0,
                      bottom: 0,
                      width: offset,
                      child: _Directional(
                        child: CustomPaint(
                          painter: _ThreadPainter(isSnipped: _isSnipped),
                          child: Center(
                            child: offset < 28
                                ? null
                                : Icon(
                                    Icons.content_cut_rounded,
                                    size: 22,
                                    color: _isSnipped
                                        ? AppColors.stockBadgeAvailableText
                                        : AppColors.stockMutedText,
                                  ),
                          ),
                        ),
                      ),
                    ),
                  Transform.translate(
                    offset: Offset(sign * offset, 0),
                    child: child,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The thread between the page edge and the pulled row: one taut dashed
/// line, or two loose ends once snipped.
class _ThreadPainter extends CustomPainter {
  const _ThreadPainter({required this.isSnipped});

  final bool isSnipped;

  static const double _scissorsHalfWidth = 15;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = isSnipped
          ? AppColors.stockBadgeAvailableText
          : AppColors.stockMutedText
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final middle = size.width / 2;
    final y = size.height / 2;
    for (double x = 2; x + 5 < size.width; x += 10) {
      final distance = (x + 2.5 - middle).abs();
      if (distance < _scissorsHalfWidth) continue;
      // Loose ends droop towards the cut.
      final droop = isSnipped
          ? (1 - (distance - _scissorsHalfWidth) / middle).clamp(0.0, 1.0) * 9
          : 0.0;
      canvas.drawLine(Offset(x, y + droop), Offset(x + 5, y + droop), paint);
    }
  }

  @override
  bool shouldRepaint(_ThreadPainter oldDelegate) =>
      oldDelegate.isSnipped != isSnipped;
}
