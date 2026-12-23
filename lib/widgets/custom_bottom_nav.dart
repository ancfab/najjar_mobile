import 'package:flutter/material.dart';

import '../localization/translations.dart';
import '../theme/app_colors.dart';

class _NavItemData {
  const _NavItemData(this.icon, this.labelKey);

  final IconData icon;
  final String labelKey;
}

class CustomBottomNav extends StatelessWidget {
  const CustomBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;

  /// Tab order must match `kMainNavIndex*` in `main_bottom_nav.dart`.
  /// Support is intentionally not a footer destination (moved out pending a
  /// new entry point); Stock opens the Check Availability screen.
  static const List<_NavItemData> _items = [
    _NavItemData(Icons.home_outlined, 'nav.home'),
    _NavItemData(Icons.assignment_outlined, 'nav.orders'),
    _NavItemData(Icons.search, 'nav.stock'),
    _NavItemData(Icons.person_outline_rounded, 'nav.profile'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          ...List.generate(_items.length, (index) {
            final item = _items[index];
            return Expanded(
              child: CustomBottomNavItem(
                icon: item.icon,
                label: context.t(item.labelKey),
                selected: index == currentIndex,
                onTap: () => onTap(index),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class CustomBottomNavItem extends StatelessWidget {
  const CustomBottomNavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Approved footer style: outlined icons with no filled background —
    // the selected tab is shown only by a navy icon and a bolder navy
    // label; every other tab is gray.
    final color = selected ? AppColors.textNavy : AppColors.grayText;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 24, color: color),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
