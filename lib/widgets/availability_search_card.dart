import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// The Check Availability search field, in the approved Stock-tab design: a
/// soft rounded field with a leading search action (tap it, or submit from
/// the keyboard, to search), an inline spinner while a search is in flight,
/// and an error/result line below.
class AvailabilitySearchCard extends StatelessWidget {
  const AvailabilitySearchCard({
    super.key,
    required this.hintText,
    this.controller,
    this.onSearch,
    this.isLoading = false,
    this.errorText,
    this.resultText,
    this.searchTooltip,
    this.onDark = false,
  });

  final String hintText;
  final TextEditingController? controller;
  final VoidCallback? onSearch;

  /// Shows a spinner in place of the search action and disables input
  /// while a lookup is in flight.
  final bool isLoading;

  /// Validation/error message shown below the field, if any.
  final String? errorText;

  /// No-results message shown below the field, if any (ignored while
  /// [errorText] is set).
  final String? resultText;

  /// Accessibility label for the search action.
  final String? searchTooltip;

  /// Renders the field for a dark (navy) header: a translucent navy fill,
  /// white text and icon, and light hint/error text.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final fieldRadius = BorderRadius.circular(18);
    final fill = onDark ? AppColors.stockHeaderField : const Color(0xFFF7F8FA);
    final borderColor = onDark ? Colors.transparent : const Color(0xFFE2E5EC);
    final iconColor = onDark ? Colors.white : AppColors.grayText;
    final textColor = onDark ? Colors.white : AppColors.textNavy;
    final hintColor = onDark
        ? Colors.white.withValues(alpha: 0.6)
        : AppColors.grayText;
    final errorColor = onDark ? const Color(0xFFFFB4B4) : AppColors.dangerRed;
    final resultColor = onDark
        ? Colors.white.withValues(alpha: 0.85)
        : AppColors.grayText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          constraints: const BoxConstraints(minHeight: 58),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: fieldRadius,
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              // The search action — the only InkWell in this field, so it
              // stays a stable tap target across idle/loading states.
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: fieldRadius,
                  onTap: isLoading ? null : onSearch,
                  child: Tooltip(
                    message: searchTooltip ?? hintText,
                    child: SizedBox(
                      width: 56,
                      height: 58,
                      child: isLoading
                          ? Padding(
                              padding: const EdgeInsets.all(18),
                              child: CircularProgressIndicator(
                                color: iconColor,
                                strokeWidth: 2,
                              ),
                            )
                          : Icon(
                              Icons.search_rounded,
                              color: iconColor,
                              size: 26,
                            ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  enabled: !isLoading,
                  textInputAction: TextInputAction.search,
                  cursorColor: textColor,
                  style: TextStyle(fontSize: 18, color: textColor),
                  onSubmitted: (_) => onSearch?.call(),
                  decoration: InputDecoration(
                    hintText: hintText,
                    hintMaxLines: 1,
                    hintStyle: TextStyle(color: hintColor, fontSize: 17),
                    isCollapsed: true,
                    contentPadding: const EdgeInsetsDirectional.only(
                      end: 16,
                      top: 18,
                      bottom: 18,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (errorText != null) ...[
          const SizedBox(height: 8),
          Text(errorText!, style: TextStyle(fontSize: 13, color: errorColor)),
        ] else if (resultText != null) ...[
          const SizedBox(height: 8),
          Text(
            resultText!,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: resultColor,
            ),
          ),
        ],
      ],
    );
  }
}
