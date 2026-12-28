import 'package:flutter/material.dart';

import '../localization/translations.dart';
import '../models/support_region.dart';
import '../theme/app_colors.dart';

/// A single regional support representative row shown in the Contact Us
/// screen's "Regional Contacts" section (name, area, an optional tappable
/// phone number, and an optional availability window).
class SupportRegionalContactTile extends StatelessWidget {
  const SupportRegionalContactTile({
    super.key,
    required this.contact,
    required this.onCallTap,
  });

  final SupportRegionalContact contact;
  final ValueChanged<String> onCallTap;

  /// Localized area display text, or the raw
  /// [SupportRegionalContact.area] string when this area's wording hasn't
  /// been confirmed for translation yet.
  String _areaText(BuildContext context) {
    final id = contact.areaId;
    return id == null ? contact.area : context.t(id.translationKey);
  }

  /// Localized availability display text, or the raw
  /// [SupportRegionalContact.availability] string when it hasn't been
  /// confirmed for translation yet. Null when this contact has no
  /// availability window at all.
  String? _availabilityText(BuildContext context) {
    final key = contact.availabilityKey;
    if (key != null) return context.t(key);
    return contact.availability;
  }

  @override
  Widget build(BuildContext context) {
    final phone = contact.phone;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The number moves under the name when both do not fit on one
          // line (international numbers on a narrow phone).
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 2,
            children: [
              Text(
                contact.name,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textNavy,
                ),
              ),
              if (phone != null)
                Semantics(
                  button: true,
                  label: context.t(
                    'contactUs.callNumber',
                    params: {'number': phone},
                  ),
                  child: InkWell(
                    key: ValueKey(
                      'regional-contact-call-'
                      '${contact.category.name}-${contact.name}-${contact.area}',
                    ),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => onCallTap(phone),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.call_rounded,
                            size: 14,
                            color: AppColors.primaryNavy,
                          ),
                          const SizedBox(width: 4),
                          // Shrinks rather than overflows on the narrowest
                          // phones: a number is never cut off.
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Directionality(
                                textDirection: TextDirection.ltr,
                                child: Text(
                                  phone,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.primaryNavy,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (_areaText(context).isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              _areaText(context),
              style: const TextStyle(fontSize: 13, color: AppColors.grayText),
            ),
          ],
          if (_availabilityText(context) != null) ...[
            const SizedBox(height: 4),
            Text(
              _availabilityText(context)!,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.grayText,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
