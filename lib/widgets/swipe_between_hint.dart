import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Green notice telling the user that they can swipe between variations.
/// A message only: it does nothing when touched.
class SwipeBetweenHint extends StatelessWidget {
  const SwipeBetweenHint({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    const color = AppColors.stockBadgeAvailableText;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.stockBadgeAvailableBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.swipe, color: color),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                height: 1.3,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
