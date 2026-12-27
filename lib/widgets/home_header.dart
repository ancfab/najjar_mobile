import 'package:flutter/material.dart';

import '../localization/translations.dart';
import '../services/current_user_avatar_controller.dart';
import '../theme/app_colors.dart';
import 'language_popup_menu.dart';

/// Home's top bar: the profile picture, the ANC mark centred in the bar, and
/// the language button.
class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key, this.onAvatarTap, this.avatarController});

  /// Called when the avatar is tapped. Typically navigates to
  /// the Profile screen.
  final VoidCallback? onAvatarTap;

  /// Shared current-user avatar state. Defaults to the app-wide
  /// [currentUserAvatarController] singleton; overridable so tests can
  /// inject a fresh instance instead of sharing that mutable singleton
  /// across test cases.
  final CurrentUserAvatarController? avatarController;

  /// Logo height. The mark is wider than it is tall, so this reads as a
  /// compact brand mark rather than a banner,
  /// and clears the header's existing minHeight of 68.
  static const double _logoHeight = 34;

  @override
  Widget build(BuildContext context) {
    final controller = avatarController ?? currentUserAvatarController;
    return Container(
      constraints: const BoxConstraints(minHeight: 68),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      // Equal flexible sides keep the logo at the bar's true centre
      // whatever the widths of the avatar and the language button.
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                button: true,
                label: context.t('nav.profile'),
                child: InkWell(
                  key: const ValueKey('home-header-avatar'),
                  onTap: onAvatarTap,
                  customBorder: const CircleBorder(),
                  // Pads the 36px avatar out to a 48px touch target.
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: ListenableBuilder(
                      listenable: controller,
                      builder: (context, _) {
                        final image = controller.imageProvider;
                        return CircleAvatar(
                          radius: 18,
                          backgroundColor: AppColors.background,
                          backgroundImage: image,
                          child: image == null
                              ? const Icon(
                                  Icons.person,
                                  color: AppColors.grayText,
                                  size: 20,
                                )
                              : null,
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            key: const ValueKey('home-header-logo'),
            height: _logoHeight,
            child: Image.asset(
              // The mark on transparency — the full logo file carries its
              // own opaque backdrop, which read as a pale panel sitting on
              // the header.
              'assets/logo/anc_mark.png',
              fit: BoxFit.contain,
            ),
          ),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: LanguagePopupMenuButton(
                key: const ValueKey('home-header-language-button'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
