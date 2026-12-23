import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_radius.dart';

/// One as-you-type catalogue suggestion shown in [AvailabilitySearchCard]'s
/// dropdown — a `commonItemNo` [code] and an optional [subtitle] (e.g. the
/// variation count).
class AvailabilitySuggestion {
  const AvailabilitySuggestion({required this.code, this.subtitle});

  final String code;
  final String? subtitle;
}

/// The Check Availability search field, in the approved Stock-tab design: a
/// soft rounded field with a leading search action (tap it, or submit from
/// the keyboard, to search), an inline spinner while a search is in flight,
/// an optional as-you-type suggestions dropdown, and an error/result line
/// below.
class AvailabilitySearchCard extends StatelessWidget {
  const AvailabilitySearchCard({
    super.key,
    required this.hintText,
    this.controller,
    this.onSearch,
    this.isLoading = false,
    this.errorText,
    this.resultText,
    this.suggestions = const [],
    this.onSuggestionSelected,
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

  /// As-you-type catalogue suggestions rendered as a bounded, scrollable
  /// dropdown directly under the field. Empty hides the dropdown entirely.
  final List<AvailabilitySuggestion> suggestions;

  /// Called when the user taps a suggestion row.
  final ValueChanged<AvailabilitySuggestion>? onSuggestionSelected;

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
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 8),
          _SuggestionsDropdown(
            suggestions: suggestions,
            onSelected: onSuggestionSelected,
          ),
        ],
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

/// The bounded, scrollable list of [AvailabilitySuggestion]s shown under the
/// field. Height-capped so a large result set scrolls internally instead of
/// pushing the rest of the screen down.
class _SuggestionsDropdown extends StatelessWidget {
  const _SuggestionsDropdown({
    required this.suggestions,
    required this.onSelected,
  });

  final List<AvailabilitySuggestion> suggestions;
  final ValueChanged<AvailabilitySuggestion>? onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('availability-suggestions'),
      constraints: const BoxConstraints(maxHeight: 216),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.smallAll,
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListView.separated(
        shrinkWrap: true,
        physics: const ClampingScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: suggestions.length,
        separatorBuilder: (_, _) =>
            const Divider(height: 1, color: AppColors.border),
        itemBuilder: (context, index) {
          final suggestion = suggestions[index];
          final subtitle = suggestion.subtitle;
          return InkWell(
            key: ValueKey('availability-suggestion-${suggestion.code}'),
            onTap: onSelected == null ? null : () => onSelected!(suggestion),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.north_west_rounded,
                    size: 15,
                    color: AppColors.grayText,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          suggestion.code,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1A1A1A),
                          ),
                        ),
                        if (subtitle != null && subtitle.isNotEmpty)
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.grayText,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
