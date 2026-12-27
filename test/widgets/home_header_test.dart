// Widget checks for HomeHeader's avatar: initials/person-icon fallback when
// no shared avatar is set, and reflecting a shared CurrentUserAvatarController
// image once one is set — the same shared state EditProfileScreen writes to.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:anc_fabrics/services/current_user_avatar_controller.dart';
import 'package:anc_fabrics/widgets/home_header.dart';

import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:anc_fabrics/localization/app_translations_delegate.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Shows the person-icon fallback when no avatar is set', (
    tester,
  ) async {
    final avatarController = CurrentUserAvatarController();
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
        localizationsDelegates: const [
          AppTranslationsDelegate(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: HomeHeader(avatarController: avatarController)),
      ),
    );
    await tester.pump();

    final circleAvatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
    expect(circleAvatar.backgroundImage, isNull);
    expect(find.byIcon(Icons.person), findsOneWidget);
  });

  testWidgets(
    'Reflects the shared avatar image once CurrentUserAvatarController is '
    'updated',
    (tester) async {
      final avatarController = CurrentUserAvatarController();
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
          localizationsDelegates: const [
            AppTranslationsDelegate(),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(body: HomeHeader(avatarController: avatarController)),
        ),
      );
      await tester.pump();

      // A single pump (never pumpAndSettle) — the controller now holds a
      // network URL, and this only asserts the ImageProvider reference was
      // wired through the widget tree, not that a real fetch completed.
      // Loopback with nothing listening refuses the connection almost
      // instantly (no DNS lookup, no real round trip), unlike a real
      // internet host, which can resolve its async failure late enough to
      // be misattributed to whichever test runs next.
      avatarController.setAvatarUrl('http://127.0.0.1:9/avatars/7.jpg');
      await tester.pump();

      final circleAvatar = tester.widget<CircleAvatar>(
        find.byType(CircleAvatar),
      );
      expect(circleAvatar.backgroundImage, isNotNull);
      expect(find.byIcon(Icons.person), findsNothing);
    },
  );

  for (final (language, width) in [
    ('en', 320.0),
    ('en', 390.0),
    ('ar', 390.0),
    ('en', 1024.0),
  ]) {
    testWidgets('The logo is centred between the avatar and the language '
        'button ($language, ${width.toInt()}px)', (tester) async {
      tester.view.physicalSize = Size(width, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
          localizationsDelegates: const [
            AppTranslationsDelegate(),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: HomeHeader(avatarController: CurrentUserAvatarController()),
          ),
        ),
      );
      await tester.pump();

      final logo = find.byKey(const ValueKey('home-header-logo'));
      final avatar = tester.getCenter(
        find.byKey(const ValueKey('home-header-avatar')),
      );
      final button = tester.getCenter(
        find.byKey(const ValueKey('home-header-language-button')),
      );
      expect(tester.getCenter(logo).dx, closeTo(width / 2, 0.5));
      expect(tester.getSize(logo).height, inInclusiveRange(30, 40));
      expect(find.byIcon(Icons.settings_outlined), findsNothing);
      final isRtl = language == 'ar';
      expect(avatar.dx < width / 2, !isRtl);
      expect(button.dx > width / 2, !isRtl);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('The header does not overflow on a narrow phone '
      'width', (tester) async {
    final avatarController = CurrentUserAvatarController();
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
        localizationsDelegates: const [
          AppTranslationsDelegate(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: HomeHeader(avatarController: avatarController)),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('home-header-logo')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('home-header-language-button')),
      findsOneWidget,
    );
  });
}
