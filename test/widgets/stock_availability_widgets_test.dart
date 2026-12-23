// Unit-style widget checks for the Stock tab's per-location quantity text.
// Quantities are always formatted for ONE location — never a total.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anc_fabrics/localization/app_translations_delegate.dart';
import 'package:anc_fabrics/services/stock_lookup_service.dart';
import 'package:anc_fabrics/widgets/stock_availability_widgets.dart';

Future<String> _format(
  WidgetTester tester,
  StockLocationAvailability availability, {
  Locale locale = const Locale('en'),
}) async {
  late String result;
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
      localizationsDelegates: const [
        AppTranslationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Builder(
        builder: (context) {
          result = formatLocationQuantity(context, availability);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return result;
}

StockLocationAvailability _row(double quantity, String unit) =>
    StockLocationAvailability(
      locationCode: 'DXB-01',
      remainingQuantity: quantity,
      unitOfMeasureCode: unit,
    );

void main() {
  group('formatLocationQuantity', () {
    testWidgets('whole meters show no decimals and MT reads as "m"', (
      tester,
    ) async {
      expect(await _format(tester, _row(150, 'MT')), '150 m available');
    });

    testWidgets('fractional quantities keep up to two trimmed decimals', (
      tester,
    ) async {
      expect(await _format(tester, _row(22.5, 'MT')), '22.5 m available');
      expect(await _format(tester, _row(10.256, 'MT')), '10.26 m available');
    });

    testWidgets('non-meter units show the raw unit code, untranslated', (
      tester,
    ) async {
      expect(await _format(tester, _row(3, 'ROLL')), '3 ROLL available');
    });

    testWidgets('Arabic uses the localized template', (tester) async {
      final text = await _format(
        tester,
        _row(40, 'MT'),
        locale: const Locale('ar'),
      );
      expect(text, contains('40'));
      expect(text, isNot(contains('available')));
    });
  });
}
